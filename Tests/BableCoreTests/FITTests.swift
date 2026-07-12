import Foundation
import Testing
@testable import BableCore

/// Builds a minimal, spec-correct FIT activity in memory and decodes it.
@Suite("FIT")
struct FITTests {
    /// 42.14° N in semicircles.
    private func semicircles(_ degrees: Double) -> Int32 {
        Int32((degrees / 180.0 * 2_147_483_648.0).rounded())
    }

    private func le32(_ v: UInt32) -> [UInt8] {
        [UInt8(v & 0xFF), UInt8((v >> 8) & 0xFF), UInt8((v >> 16) & 0xFF), UInt8(v >> 24)]
    }
    private func le16(_ v: UInt16) -> [UInt8] {
        [UInt8(v & 0xFF), UInt8(v >> 8)]
    }

    private func buildFIT() -> Data {
        var records: [UInt8] = []

        // Definition message, local type 0 -> global 20 (record), little endian.
        records += [0x40]                       // definition header
        records += [0x00, 0x00]                 // reserved, arch LE
        records += le16(20)                     // global message: record
        records += [5]                          // five fields
        records += [253, 4, 0x86]               // timestamp uint32
        records += [0, 4, 0x85]                 // position_lat sint32
        records += [1, 4, 0x85]                 // position_long sint32
        records += [3, 1, 0x02]                 // heart_rate uint8
        records += [2, 2, 0x84]                 // altitude uint16 (scale 5, offset 500)

        let t0: UInt32 = 1_000_000_000          // seconds since FIT epoch

        func dataRecord(t: UInt32, lat: Double, lon: Double, hr: UInt8, altMeters: Double) -> [UInt8] {
            var r: [UInt8] = [0x00]             // data header, local type 0
            r += le32(t)
            r += le32(UInt32(bitPattern: semicircles(lat)))
            r += le32(UInt32(bitPattern: semicircles(lon)))
            r += [hr]
            r += le16(UInt16((altMeters + 500) * 5))
            return r
        }

        records += dataRecord(t: t0, lat: 42.14, lon: -77.05, hr: 121, altMeters: 290)
        records += dataRecord(t: t0 + 10, lat: 42.141, lon: -77.0505, hr: 122, altMeters: 291)

        // Compressed-timestamp record. Per spec these use a definition
        // without field 253, so declare a second definition on local type 1.
        let target = t0 + 30
        let offset5 = UInt8(target & 0x1F)
        records += [0x41]                       // definition header, local 1
        records += [0x00, 0x00]
        records += le16(20)
        records += [4]
        records += [0, 4, 0x85]
        records += [1, 4, 0x85]
        records += [3, 1, 0x02]
        records += [2, 2, 0x84]
        var compressed: [UInt8] = [0x80 | (1 << 5) | offset5]
        compressed += le32(UInt32(bitPattern: semicircles(42.142)))
        compressed += le32(UInt32(bitPattern: semicircles(-77.051)))
        compressed += [123]
        compressed += le16(UInt16((292.0 + 500) * 5))
        records += compressed

        // 12-byte header, no CRC trailer (readers must tolerate its absence).
        var header: [UInt8] = []
        header += [12, 0x10]                    // header size, protocol 1.0
        header += le16(2120)                    // profile version
        header += le32(UInt32(records.count))
        header += Array(".FIT".utf8)
        return Data(header + records)
    }

    @Test func decodesRecords() throws {
        let doc = try FITFormat().read(buildFIT())
        let points = doc.tracks[0].points
        #expect(points.count == 3)

        #expect(abs(points[0].latitude - 42.14) < 1e-6)
        #expect(abs(points[0].longitude - (-77.05)) < 1e-6)
        #expect(points[0].extensions[.heartRate] == 121)
        #expect(abs(points[0].elevation! - 290) < 0.21)  // altitude scale is 1/5 m

        // FIT epoch: 1989-12-31T00:00:00Z + 1e9 s.
        let expected = FITFormat.fitEpoch.addingTimeInterval(1_000_000_000)
        #expect(points[0].time == expected)
        #expect(points[1].time == expected.addingTimeInterval(10))

        // Compressed-timestamp record resolved to +30 s.
        #expect(points[2].time == expected.addingTimeInterval(30))
        #expect(points[2].extensions[.heartRate] == 123)
    }

    @Test func rejectsNonFIT() {
        #expect(throws: FormatError.self) {
            _ = try FITFormat().read(Data("<gpx></gpx>".utf8))
        }
    }
}
