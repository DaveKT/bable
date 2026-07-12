import Foundation
import Compression

/// Minimal ZIP archive support — just enough for KMZ (one `doc.kml` entry,
/// deflate or stored). Apple's Compression framework provides raw DEFLATE
/// (COMPRESSION_ZLIB is headerless), which is exactly what ZIP entries use.
enum Zip {
    struct Entry {
        let name: String
        let data: Data
    }

    // MARK: Writing

    static func archive(entries: [Entry]) -> Data {
        var out = Data()
        var centralDirectory = Data()

        for entry in entries {
            let nameBytes = Data(entry.name.utf8)
            let crc = crc32(entry.data)
            let deflated = deflate(entry.data)
            // Fall back to stored if deflate doesn't help (tiny inputs).
            let useDeflate = deflated.count < entry.data.count
            let payload = useDeflate ? deflated : entry.data
            let method: UInt16 = useDeflate ? 8 : 0
            let headerOffset = UInt32(out.count)

            var local = Data()
            local.appendLE(UInt32(0x04034b50))
            local.appendLE(UInt16(20))          // version needed
            local.appendLE(UInt16(0))           // flags
            local.appendLE(method)
            local.appendLE(UInt16(0))           // DOS time
            local.appendLE(UInt16(0x21))        // DOS date (1980-01-01)
            local.appendLE(crc)
            local.appendLE(UInt32(payload.count))
            local.appendLE(UInt32(entry.data.count))
            local.appendLE(UInt16(nameBytes.count))
            local.appendLE(UInt16(0))           // extra length
            local.append(nameBytes)
            local.append(payload)
            out.append(local)

            var central = Data()
            central.appendLE(UInt32(0x02014b50))
            central.appendLE(UInt16(20))        // version made by
            central.appendLE(UInt16(20))        // version needed
            central.appendLE(UInt16(0))         // flags
            central.appendLE(method)
            central.appendLE(UInt16(0))         // DOS time
            central.appendLE(UInt16(0x21))      // DOS date
            central.appendLE(crc)
            central.appendLE(UInt32(payload.count))
            central.appendLE(UInt32(entry.data.count))
            central.appendLE(UInt16(nameBytes.count))
            central.appendLE(UInt16(0))         // extra
            central.appendLE(UInt16(0))         // comment
            central.appendLE(UInt16(0))         // disk
            central.appendLE(UInt16(0))         // internal attrs
            central.appendLE(UInt32(0))         // external attrs
            central.appendLE(headerOffset)
            central.append(nameBytes)
            centralDirectory.append(central)
        }

        let centralOffset = UInt32(out.count)
        out.append(centralDirectory)

        var eocd = Data()
        eocd.appendLE(UInt32(0x06054b50))
        eocd.appendLE(UInt16(0))                // disk
        eocd.appendLE(UInt16(0))                // central dir disk
        eocd.appendLE(UInt16(entries.count))
        eocd.appendLE(UInt16(entries.count))
        eocd.appendLE(UInt32(centralDirectory.count))
        eocd.appendLE(centralOffset)
        eocd.appendLE(UInt16(0))                // comment length
        out.append(eocd)
        return out
    }

    // MARK: Reading

    static func entries(in archive: Data) throws -> [Entry] {
        // Locate end-of-central-directory (scan backwards; no comment support
        // beyond 64 KB, which no KMZ writer produces).
        let eocdSig: [UInt8] = [0x50, 0x4b, 0x05, 0x06]
        var eocdOffset: Int?
        let scanStart = max(0, archive.count - 65_557)
        if archive.count >= 22 {
            var i = archive.count - 22
            while i >= scanStart {
                if archive[i] == eocdSig[0], archive[i + 1] == eocdSig[1],
                   archive[i + 2] == eocdSig[2], archive[i + 3] == eocdSig[3] {
                    eocdOffset = i
                    break
                }
                i -= 1
            }
        }
        guard let eocd = eocdOffset else {
            throw FormatError.malformed("not a ZIP archive (no end-of-central-directory)")
        }

        let entryCount = Int(archive.readLE16(at: eocd + 10))
        var offset = Int(archive.readLE32(at: eocd + 16))
        var result: [Entry] = []

        for _ in 0..<entryCount {
            guard archive.readLE32(at: offset) == 0x02014b50 else {
                throw FormatError.malformed("corrupt ZIP central directory")
            }
            let method = archive.readLE16(at: offset + 10)
            let compressedSize = Int(archive.readLE32(at: offset + 20))
            let uncompressedSize = Int(archive.readLE32(at: offset + 24))
            let nameLength = Int(archive.readLE16(at: offset + 28))
            let extraLength = Int(archive.readLE16(at: offset + 30))
            let commentLength = Int(archive.readLE16(at: offset + 32))
            let localOffset = Int(archive.readLE32(at: offset + 42))
            let name = String(
                data: archive.subdata(in: (offset + 46)..<(offset + 46 + nameLength)),
                encoding: .utf8) ?? ""

            // The local header repeats name/extra with possibly different
            // extra length; compute the data start from it.
            guard archive.readLE32(at: localOffset) == 0x04034b50 else {
                throw FormatError.malformed("corrupt ZIP local header")
            }
            let localNameLength = Int(archive.readLE16(at: localOffset + 26))
            let localExtraLength = Int(archive.readLE16(at: localOffset + 28))
            let dataStart = localOffset + 30 + localNameLength + localExtraLength
            let raw = archive.subdata(in: dataStart..<(dataStart + compressedSize))

            let data: Data
            switch method {
            case 0: data = raw
            case 8: data = try inflate(raw, expectedSize: uncompressedSize)
            default: throw FormatError.malformed("unsupported ZIP compression method \(method)")
            }
            result.append(Entry(name: name, data: data))
            offset += 46 + nameLength + extraLength + commentLength
        }
        return result
    }

    // MARK: Deflate via Compression framework

    private static func deflate(_ data: Data) -> Data {
        guard !data.isEmpty else { return data }
        var dst = Data(count: data.count + 1024)
        let written = dst.withUnsafeMutableBytes { dstPtr in
            data.withUnsafeBytes { srcPtr in
                compression_encode_buffer(
                    dstPtr.bindMemory(to: UInt8.self).baseAddress!, dstPtr.count,
                    srcPtr.bindMemory(to: UInt8.self).baseAddress!, srcPtr.count,
                    nil, COMPRESSION_ZLIB)
            }
        }
        guard written > 0 else { return data }
        return dst.prefix(written)
    }

    private static func inflate(_ data: Data, expectedSize: Int) throws -> Data {
        guard expectedSize > 0 else { return Data() }
        var dst = Data(count: expectedSize)
        let written = dst.withUnsafeMutableBytes { dstPtr in
            data.withUnsafeBytes { srcPtr in
                compression_decode_buffer(
                    dstPtr.bindMemory(to: UInt8.self).baseAddress!, dstPtr.count,
                    srcPtr.bindMemory(to: UInt8.self).baseAddress!, srcPtr.count,
                    nil, COMPRESSION_ZLIB)
            }
        }
        guard written == expectedSize else {
            throw FormatError.malformed("ZIP entry failed to decompress")
        }
        return dst
    }

    // MARK: CRC-32 (IEEE, as ZIP requires)

    private static let crcTable: [UInt32] = (0..<256).map { i -> UInt32 in
        var c = UInt32(i)
        for _ in 0..<8 {
            c = (c & 1) == 1 ? 0xEDB88320 ^ (c >> 1) : c >> 1
        }
        return c
    }

    static func crc32(_ data: Data) -> UInt32 {
        var crc: UInt32 = 0xFFFFFFFF
        for byte in data {
            crc = crcTable[Int((crc ^ UInt32(byte)) & 0xFF)] ^ (crc >> 8)
        }
        return crc ^ 0xFFFFFFFF
    }
}

private extension Data {
    mutating func appendLE(_ v: UInt16) {
        append(UInt8(v & 0xFF)); append(UInt8(v >> 8))
    }
    mutating func appendLE(_ v: UInt32) {
        append(UInt8(v & 0xFF)); append(UInt8((v >> 8) & 0xFF))
        append(UInt8((v >> 16) & 0xFF)); append(UInt8(v >> 24))
    }
    func readLE16(at offset: Int) -> UInt16 {
        UInt16(self[startIndex + offset]) | (UInt16(self[startIndex + offset + 1]) << 8)
    }
    func readLE32(at offset: Int) -> UInt32 {
        UInt32(self[startIndex + offset])
            | (UInt32(self[startIndex + offset + 1]) << 8)
            | (UInt32(self[startIndex + offset + 2]) << 16)
            | (UInt32(self[startIndex + offset + 3]) << 24)
    }
}

/// KMZ is a ZIP archive whose main entry is a KML document (`doc.kml`).
public struct KMZFormat: FormatReader, FormatWriter {
    public static let format = FileFormat(
        id: "kmz", displayName: "Google Earth KMZ", fileExtensions: ["kmz"],
        canRead: true, canWrite: true
    )

    public init() {}

    public func read(_ data: Data) throws -> GPSDocument {
        let entries = try Zip.entries(in: data)
        guard let kml = entries.first(where: { $0.name.lowercased().hasSuffix(".kml") }) else {
            throw FormatError.malformed("KMZ contains no .kml entry")
        }
        return try KMLFormat().read(kml.data)
    }

    public func write(_ document: GPSDocument) throws -> Data {
        let kml = try KMLFormat().write(document)
        return Zip.archive(entries: [Zip.Entry(name: "doc.kml", data: kml)])
    }
}
