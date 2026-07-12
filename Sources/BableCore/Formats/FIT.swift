import Foundation

/// Garmin FIT activity files, decode-only. Implements the FIT binary
/// container (definition/data messages, little/big endian, compressed
/// timestamp headers, developer fields skipped) and extracts `record`
/// messages (global 20) into a track. Written clean-room from the public
/// FIT protocol documentation.
public struct FITFormat: FormatReader {
    public static let format = FileFormat(
        id: "fit", displayName: "Garmin FIT", fileExtensions: ["fit"],
        canRead: true, canWrite: false
    )

    public init() {}

    /// FIT timestamps count seconds from 1989-12-31T00:00:00Z.
    static let fitEpoch = Date(timeIntervalSince1970: 631_065_600)

    public func read(_ data: Data) throws -> GPSDocument {
        var reader = ByteReader(data: data)

        // --- File header ---
        guard data.count >= 12 else { throw FormatError.malformed("FIT file too short") }
        let headerSize = Int(try reader.u8())
        guard headerSize == 12 || headerSize == 14 else {
            throw FormatError.malformed("unexpected FIT header size \(headerSize)")
        }
        _ = try reader.u8()                    // protocol version
        _ = try reader.u16le()                 // profile version
        let dataSize = Int(try reader.u32le())
        let magic = try reader.bytes(4)
        guard magic == Array(".FIT".utf8) else {
            throw FormatError.malformed("missing .FIT magic")
        }
        if headerSize == 14 { _ = try reader.u16le() }  // header CRC

        let dataEnd = headerSize + dataSize
        guard dataEnd <= data.count else {
            throw FormatError.malformed("FIT data size exceeds file length")
        }

        var definitions: [UInt8: MessageDefinition] = [:]
        var points: [Waypoint] = []
        var lastTimestamp: UInt32?

        while reader.offset < dataEnd {
            let header = try reader.u8()

            if header & 0x80 != 0 {
                // Compressed timestamp header: bits 5-6 local type, 0-4 offset.
                let localType = (header >> 5) & 0x03
                let offset = UInt32(header & 0x1F)
                guard let def = definitions[localType] else {
                    throw FormatError.malformed("data message before definition (local type \(localType))")
                }
                var timestamp: UInt32?
                if let last = lastTimestamp {
                    // Roll the 5-bit offset forward relative to the last full timestamp.
                    timestamp = (last & ~0x1F) + offset + (offset < (last & 0x1F) ? 0x20 : 0)
                }
                let fields = try readDataMessage(def, &reader)
                if let ts = timestamp ?? fields[253].map({ UInt32($0) }) {
                    lastTimestamp = ts
                }
                handle(def: def, fields: fields, timestamp: lastTimestamp, points: &points)
            } else if header & 0x40 != 0 {
                // Definition message.
                let localType = header & 0x0F
                let hasDeveloperData = header & 0x20 != 0
                definitions[localType] = try readDefinition(&reader, hasDeveloperData: hasDeveloperData)
            } else {
                // Normal data message.
                let localType = header & 0x0F
                guard let def = definitions[localType] else {
                    throw FormatError.malformed("data message before definition (local type \(localType))")
                }
                var fields = try readDataMessage(def, &reader)
                if let ts = fields[253] { lastTimestamp = UInt32(ts) }
                else if let last = lastTimestamp { fields[253] = Double(last) }
                handle(def: def, fields: fields, timestamp: fields[253].map { UInt32($0) }, points: &points)
            }
        }

        guard !points.isEmpty else {
            throw FormatError.malformed("FIT file contains no positioned records")
        }
        return GPSDocument(tracks: [Track(segments: [TrackSegment(points: points)])])
    }

    // MARK: Message plumbing

    private struct FieldDefinition {
        let number: UInt8
        let size: Int
        let baseType: UInt8
    }

    private struct MessageDefinition {
        let globalNumber: UInt16
        let bigEndian: Bool
        let fields: [FieldDefinition]
        let developerBytes: Int
    }

    private func readDefinition(_ reader: inout ByteReader, hasDeveloperData: Bool) throws -> MessageDefinition {
        _ = try reader.u8()                    // reserved
        let arch = try reader.u8()
        let bigEndian = arch == 1
        let globalRaw = try reader.u16le()
        let global = bigEndian ? globalRaw.byteSwapped : globalRaw
        let fieldCount = Int(try reader.u8())
        var fields: [FieldDefinition] = []
        fields.reserveCapacity(fieldCount)
        for _ in 0..<fieldCount {
            let num = try reader.u8()
            let size = Int(try reader.u8())
            let base = try reader.u8()
            fields.append(FieldDefinition(number: num, size: size, baseType: base))
        }
        var developerBytes = 0
        if hasDeveloperData {
            let devFieldCount = Int(try reader.u8())
            for _ in 0..<devFieldCount {
                _ = try reader.u8()            // field number
                developerBytes += Int(try reader.u8())
                _ = try reader.u8()            // developer data index
            }
        }
        return MessageDefinition(
            globalNumber: global, bigEndian: bigEndian,
            fields: fields, developerBytes: developerBytes)
    }

    /// Reads one data message, returning raw numeric values keyed by field
    /// definition number. Invalid sentinel values are omitted.
    private func readDataMessage(
        _ def: MessageDefinition, _ reader: inout ByteReader
    ) throws -> [UInt8: Double] {
        var values: [UInt8: Double] = [:]
        for field in def.fields {
            let raw = try reader.bytes(field.size)
            if let v = decode(bytes: raw, baseType: field.baseType, bigEndian: def.bigEndian) {
                values[field.number] = v
            }
        }
        if def.developerBytes > 0 {
            _ = try reader.bytes(def.developerBytes)
        }
        return values
    }

    /// Decodes a single value; returns nil for the base type's invalid sentinel.
    private func decode(bytes: [UInt8], baseType: UInt8, bigEndian: Bool) -> Double? {
        let type = baseType & 0x1F
        var b = bytes
        if bigEndian { b.reverse() }

        func uint(_ count: Int) -> UInt64 {
            var v: UInt64 = 0
            for i in (0..<count).reversed() { v = (v << 8) | UInt64(b[i]) }
            return v
        }

        switch type {
        case 0x00, 0x02, 0x0A: // enum, uint8, uint8z
            guard b.count >= 1 else { return nil }
            let v = b[0]
            return (type == 0x0A ? v == 0 : v == 0xFF) ? nil : Double(v)
        case 0x01: // sint8
            guard b.count >= 1 else { return nil }
            let v = Int8(bitPattern: b[0])
            return v == Int8.max ? nil : Double(v)
        case 0x03: // sint16
            guard b.count >= 2 else { return nil }
            let v = Int16(bitPattern: UInt16(uint(2)))
            return v == Int16.max ? nil : Double(v)
        case 0x04, 0x0B: // uint16, uint16z
            guard b.count >= 2 else { return nil }
            let v = UInt16(uint(2))
            return (type == 0x0B ? v == 0 : v == 0xFFFF) ? nil : Double(v)
        case 0x05: // sint32
            guard b.count >= 4 else { return nil }
            let v = Int32(bitPattern: UInt32(uint(4)))
            return v == Int32.max ? nil : Double(v)
        case 0x06, 0x0C: // uint32, uint32z
            guard b.count >= 4 else { return nil }
            let v = UInt32(uint(4))
            return (type == 0x0C ? v == 0 : v == 0xFFFFFFFF) ? nil : Double(v)
        case 0x08: // float32
            guard b.count >= 4 else { return nil }
            let v = Float(bitPattern: UInt32(uint(4)))
            return v.isNaN ? nil : Double(v)
        case 0x09: // float64
            guard b.count >= 8 else { return nil }
            let v = Double(bitPattern: uint(8))
            return v.isNaN ? nil : v
        case 0x0E: // sint64
            guard b.count >= 8 else { return nil }
            let v = Int64(bitPattern: uint(8))
            return v == Int64.max ? nil : Double(v)
        case 0x0F, 0x10: // uint64, uint64z
            guard b.count >= 8 else { return nil }
            let v = uint(8)
            return (type == 0x10 ? v == 0 : v == UInt64.max) ? nil : Double(v)
        default: // string (0x07), byte (0x0D): not needed for records
            return nil
        }
    }

    /// Converts an interesting message's fields into model data.
    private func handle(
        def: MessageDefinition, fields: [UInt8: Double],
        timestamp: UInt32?, points: inout [Waypoint]
    ) {
        guard def.globalNumber == 20 else { return }  // record
        guard let latSemis = fields[0], let lonSemis = fields[1] else { return }

        let semicircleScale = 180.0 / 2_147_483_648.0
        var point = Waypoint(
            latitude: latSemis * semicircleScale,
            longitude: lonSemis * semicircleScale)

        if let ts = timestamp {
            point.time = FITFormat.fitEpoch.addingTimeInterval(Double(ts))
        }
        if let enhanced = fields[78] {
            point.elevation = enhanced / 5.0 - 500.0
        } else if let alt = fields[2] {
            point.elevation = alt / 5.0 - 500.0
        }
        if let hr = fields[3] { point.extensions[.heartRate] = hr }
        if let cad = fields[4] { point.extensions[.cadence] = cad }
        if let enhancedSpeed = fields[73] { point.extensions[.speed] = enhancedSpeed / 1000.0 }
        else if let speed = fields[6] { point.extensions[.speed] = speed / 1000.0 }
        if let power = fields[7] { point.extensions[.power] = power }
        if let temp = fields[13] { point.extensions[.temperature] = temp }

        points.append(point)
    }
}

// MARK: - Byte reader

private struct ByteReader {
    let data: Data
    var offset = 0

    private var base: Int { data.startIndex }

    mutating func u8() throws -> UInt8 {
        guard offset < data.count else { throw FormatError.malformed("unexpected end of FIT data") }
        defer { offset += 1 }
        return data[base + offset]
    }

    mutating func u16le() throws -> UInt16 {
        let lo = try u8(), hi = try u8()
        return UInt16(lo) | (UInt16(hi) << 8)
    }

    mutating func u32le() throws -> UInt32 {
        let a = try u8(), b = try u8(), c = try u8(), d = try u8()
        return UInt32(a) | (UInt32(b) << 8) | (UInt32(c) << 16) | (UInt32(d) << 24)
    }

    mutating func bytes(_ count: Int) throws -> [UInt8] {
        guard offset + count <= data.count else {
            throw FormatError.malformed("unexpected end of FIT data")
        }
        defer { offset += count }
        return Array(data[(base + offset)..<(base + offset + count)])
    }
}
