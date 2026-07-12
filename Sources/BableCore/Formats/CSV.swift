import Foundation

/// Comma-separated waypoints/trackpoints with a configurable column mapping.
/// Reading: expects a header row naming the columns (synonyms accepted).
/// Writing: emits `latitude,longitude,elevation,time,name` (columns with no
/// data anywhere in the document are dropped).
public struct CSVFormat: FormatReader, FormatWriter {
    public static let format = FileFormat(
        id: "csv", displayName: "CSV", fileExtensions: ["csv", "txt"],
        canRead: true, canWrite: true
    )

    /// Column roles bable understands, with the header names mapped to each.
    public enum Column: String, CaseIterable, Sendable {
        case latitude, longitude, elevation, time, name, description

        static let synonyms: [Column: Set<String>] = [
            .latitude: ["lat", "latitude", "y"],
            .longitude: ["lon", "lng", "long", "longitude", "x"],
            .elevation: ["ele", "elev", "elevation", "alt", "altitude"],
            .time: ["time", "timestamp", "date", "datetime", "utc"],
            .name: ["name", "label", "title", "waypoint"],
            .description: ["desc", "description", "comment", "notes"],
        ]

        static func match(_ header: String) -> Column? {
            let h = header.lowercased().trimmingCharacters(in: .whitespaces)
            return synonyms.first { $0.value.contains(h) }?.key
        }
    }

    public init() {}

    // MARK: Reading

    public func read(_ data: Data) throws -> GPSDocument {
        guard let content = String(data: data, encoding: .utf8) else {
            throw FormatError.malformed("CSV is not valid UTF-8")
        }
        let rows = CSVFormat.parseRows(content)
        guard let header = rows.first else {
            throw FormatError.malformed("CSV is empty")
        }

        var mapping: [Int: Column] = [:]
        for (i, cell) in header.enumerated() {
            if let col = Column.match(cell) { mapping[i] = col }
        }
        guard mapping.values.contains(.latitude), mapping.values.contains(.longitude) else {
            throw FormatError.malformed(
                "CSV header must include latitude and longitude columns (got: \(header.joined(separator: ", ")))")
        }

        var points: [Waypoint] = []
        for row in rows.dropFirst() where !row.allSatisfy(\.isEmpty) {
            var lat: Double?, lon: Double?
            var point = Waypoint(latitude: 0, longitude: 0)
            for (i, cell) in row.enumerated() {
                guard let col = mapping[i], !cell.isEmpty else { continue }
                switch col {
                case .latitude: lat = Double(cell)
                case .longitude: lon = Double(cell)
                case .elevation: point.elevation = Double(cell)
                case .time: point.time = GPSTime.parse(cell)
                case .name: point.name = cell
                case .description: point.description = cell
                }
            }
            guard let lat, let lon else { continue }
            point.latitude = lat
            point.longitude = lon
            points.append(point)
        }

        // Timestamped points are almost certainly a track log; bare points
        // are waypoints. (Same heuristic gpsbabel's unicsv applies.)
        if points.count > 1, points.allSatisfy({ $0.time != nil }), points.allSatisfy({ $0.name == nil }) {
            return GPSDocument(tracks: [Track(segments: [TrackSegment(points: points)])])
        }
        return GPSDocument(waypoints: points)
    }

    // MARK: Writing

    public func write(_ document: GPSDocument) throws -> Data {
        let points = document.allPoints
        let hasEle = points.contains { $0.elevation != nil }
        let hasTime = points.contains { $0.time != nil }
        let hasName = points.contains { $0.name != nil }
        let hasDesc = points.contains { $0.description != nil }

        var header = ["latitude", "longitude"]
        if hasEle { header.append("elevation") }
        if hasTime { header.append("time") }
        if hasName { header.append("name") }
        if hasDesc { header.append("description") }

        var out = header.joined(separator: ",") + "\n"
        for p in points {
            var cells = [GPSNumber.coordinate(p.latitude), GPSNumber.coordinate(p.longitude)]
            if hasEle { cells.append(p.elevation.map(GPSNumber.elevation) ?? "") }
            if hasTime { cells.append(p.time.map(GPSTime.format) ?? "") }
            if hasName { cells.append(CSVFormat.quote(p.name ?? "")) }
            if hasDesc { cells.append(CSVFormat.quote(p.description ?? "")) }
            out += cells.joined(separator: ",") + "\n"
        }
        return Data(out.utf8)
    }

    // MARK: CSV mechanics

    static func quote(_ s: String) -> String {
        if s.contains(",") || s.contains("\"") || s.contains("\n") {
            return "\"\(s.replacingOccurrences(of: "\"", with: "\"\""))\""
        }
        return s
    }

    /// RFC 4180-style parse: quoted fields, escaped quotes, CRLF or LF.
    static func parseRows(_ content: String) -> [[String]] {
        var rows: [[String]] = []
        var row: [String] = []
        var field = ""
        var inQuotes = false
        var i = content.startIndex

        while i < content.endIndex {
            let c = content[i]
            if inQuotes {
                if c == "\"" {
                    let next = content.index(after: i)
                    if next < content.endIndex, content[next] == "\"" {
                        field.append("\"")
                        i = next
                    } else {
                        inQuotes = false
                    }
                } else {
                    field.append(c)
                }
            } else {
                switch c {
                case "\"": inQuotes = true
                case ",":
                    row.append(field.trimmingCharacters(in: .whitespaces))
                    field = ""
                case "\n", "\r":
                    if c == "\r" {
                        let next = content.index(after: i)
                        if next < content.endIndex, content[next] == "\n" { i = next }
                    }
                    row.append(field.trimmingCharacters(in: .whitespaces))
                    field = ""
                    if !(row.count == 1 && row[0].isEmpty) { rows.append(row) }
                    row = []
                default:
                    field.append(c)
                }
            }
            i = content.index(after: i)
        }
        if !field.isEmpty || !row.isEmpty {
            row.append(field.trimmingCharacters(in: .whitespaces))
            rows.append(row)
        }
        return rows
    }
}
