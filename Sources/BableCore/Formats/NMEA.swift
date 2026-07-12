import Foundation

/// NMEA 0183 sentence logs (read-only). Understands GGA (position, altitude,
/// hdop, satellites) and RMC (position, date, speed, course) from any talker
/// (GP/GN/GL...). Sentences are merged into a single track, matching by
/// time-of-day; RMC supplies the date.
public struct NMEAFormat: FormatReader {
    public static let format = FileFormat(
        id: "nmea", displayName: "NMEA 0183", fileExtensions: ["nmea", "log"],
        canRead: true, canWrite: false
    )

    public init() {}

    public func read(_ data: Data) throws -> GPSDocument {
        guard let content = String(data: data, encoding: .utf8)
            ?? String(data: data, encoding: .ascii) else {
            throw FormatError.malformed("NMEA log is not text")
        }

        var points: [Waypoint] = []
        var currentDate: (day: Int, month: Int, year: Int)?
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!

        func makeDate(hms: (h: Int, m: Int, s: Double)) -> Date? {
            guard let d = currentDate else { return nil }
            var comps = DateComponents()
            comps.year = d.year
            comps.month = d.month
            comps.day = d.day
            comps.hour = hms.h
            comps.minute = hms.m
            comps.second = Int(hms.s)
            guard let date = calendar.date(from: comps) else { return nil }
            return date.addingTimeInterval(hms.s.truncatingRemainder(dividingBy: 1))
        }

        for line in content.split(whereSeparator: \.isNewline) {
            guard line.hasPrefix("$"), line.count > 7 else { continue }
            // Strip and verify checksum when present.
            var body = String(line.dropFirst())
            if let starIndex = body.firstIndex(of: "*") {
                let given = String(body[body.index(after: starIndex)...])
                    .trimmingCharacters(in: .whitespaces)
                body = String(body[..<starIndex])
                var checksum: UInt8 = 0
                for byte in body.utf8 { checksum ^= byte }
                if let expected = UInt8(given, radix: 16), expected != checksum {
                    continue  // corrupt sentence; skip rather than fail the file
                }
            }

            let fields = body.split(separator: ",", omittingEmptySubsequences: false)
                .map(String.init)
            guard let type = fields.first, type.count == 5 else { continue }
            let sentence = String(type.suffix(3))

            switch sentence {
            case "RMC":
                // RMC: time, status, lat, NS, lon, EW, speed(kn), course, date(ddmmyy), ...
                guard fields.count >= 10, fields[2] == "A" else { continue }
                if let date = parseDMY(fields[9]) { currentDate = date }
                guard
                    let hms = parseHMS(fields[1]),
                    let lat = parseCoordinate(fields[3], hemisphere: fields[4]),
                    let lon = parseCoordinate(fields[5], hemisphere: fields[6])
                else { continue }
                var p = Waypoint(latitude: lat, longitude: lon, time: makeDate(hms: hms))
                if let knots = Double(fields[7]) { p.extensions[.speed] = knots * 0.514444 }
                if let course = Double(fields[8]) { p.extensions[.course] = course }
                // Merge into the GGA point for the same time-of-day if present.
                if let last = points.last, last.time == p.time, p.time != nil {
                    points[points.count - 1].extensions.merge(p.extensions) { a, _ in a }
                } else {
                    points.append(p)
                }

            case "GGA":
                // GGA: time, lat, NS, lon, EW, quality, sats, hdop, alt, M, ...
                guard fields.count >= 10, let quality = Int(fields[6]), quality > 0 else { continue }
                guard
                    let hms = parseHMS(fields[1]),
                    let lat = parseCoordinate(fields[2], hemisphere: fields[3]),
                    let lon = parseCoordinate(fields[4], hemisphere: fields[5])
                else { continue }
                var p = Waypoint(latitude: lat, longitude: lon, time: makeDate(hms: hms))
                p.elevation = Double(fields[9])
                if let sats = Double(fields[7]) { p.extensions[.satellites] = sats }
                if let hdop = Double(fields[8]) { p.extensions[.hdop] = hdop }
                if let last = points.last, last.time == p.time, p.time != nil {
                    var merged = points[points.count - 1]
                    merged.elevation = merged.elevation ?? p.elevation
                    merged.extensions.merge(p.extensions) { a, _ in a }
                    points[points.count - 1] = merged
                } else {
                    points.append(p)
                }

            default:
                continue
            }
        }

        guard !points.isEmpty else {
            throw FormatError.malformed("no usable GGA/RMC sentences found")
        }
        return GPSDocument(tracks: [Track(segments: [TrackSegment(points: points)])])
    }

    /// "4807.038" + "N" -> 48.1173 degrees.
    private func parseCoordinate(_ value: String, hemisphere: String) -> Double? {
        guard let raw = Double(value), !value.isEmpty else { return nil }
        let degrees = (raw / 100).rounded(.down)
        let minutes = raw - degrees * 100
        var result = degrees + minutes / 60
        if hemisphere == "S" || hemisphere == "W" { result = -result }
        return result
    }

    /// "123519.50" -> (12, 35, 19.5)
    private func parseHMS(_ value: String) -> (h: Int, m: Int, s: Double)? {
        guard value.count >= 6,
              let h = Int(value.prefix(2)),
              let m = Int(value.dropFirst(2).prefix(2)),
              let s = Double(value.dropFirst(4)) else { return nil }
        return (h, m, s)
    }

    /// "230394" -> 23 March 1994 (two-digit years pivot at 70).
    private func parseDMY(_ value: String) -> (day: Int, month: Int, year: Int)? {
        guard value.count == 6,
              let d = Int(value.prefix(2)),
              let m = Int(value.dropFirst(2).prefix(2)),
              let y = Int(value.suffix(2)) else { return nil }
        return (day: d, month: m, year: y >= 70 ? 1900 + y : 2000 + y)
    }
}
