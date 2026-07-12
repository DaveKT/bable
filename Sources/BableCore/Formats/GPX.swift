import Foundation

/// GPX 1.1 (reads 1.0 input as well). https://www.topografix.com/GPX/1/1/
public struct GPXFormat: FormatReader, FormatWriter {
    public static let format = FileFormat(
        id: "gpx", displayName: "GPX", fileExtensions: ["gpx"],
        canRead: true, canWrite: true
    )

    public init() {}

    // MARK: Reading

    public func read(_ data: Data) throws -> GPSDocument {
        let parser = GPXParser()
        return try parser.parse(data)
    }

    // MARK: Writing

    public func write(_ document: GPSDocument) throws -> Data {
        var xml = XMLBuilder(root: "gpx", attributes: [
            ("version", "1.1"),
            ("creator", document.creator ?? "bable"),
            ("xmlns", "http://www.topografix.com/GPX/1/1"),
            ("xmlns:gpxtpx", "http://www.garmin.com/xmlschemas/TrackPointExtension/v1"),
        ])

        if document.name != nil || document.description != nil || document.time != nil {
            xml.open("metadata")
            xml.elementIfPresent("name", document.name)
            xml.elementIfPresent("desc", document.description)
            xml.elementIfPresent("time", document.time.map(GPSTime.format))
            xml.close("metadata")
        }

        for wpt in document.waypoints {
            writePoint(wpt, as: "wpt", into: &xml)
        }
        for route in document.routes {
            xml.open("rte")
            xml.elementIfPresent("name", route.name)
            xml.elementIfPresent("desc", route.description)
            for pt in route.points { writePoint(pt, as: "rtept", into: &xml) }
            xml.close("rte")
        }
        for track in document.tracks {
            xml.open("trk")
            xml.elementIfPresent("name", track.name)
            xml.elementIfPresent("desc", track.description)
            for segment in track.segments {
                xml.open("trkseg")
                for pt in segment.points { writePoint(pt, as: "trkpt", into: &xml) }
                xml.close("trkseg")
            }
            xml.close("trk")
        }
        return xml.finish(root: "gpx")
    }

    private func writePoint(_ p: Waypoint, as tag: String, into xml: inout XMLBuilder) {
        let attrs = [("lat", GPSNumber.coordinate(p.latitude)),
                     ("lon", GPSNumber.coordinate(p.longitude))]
        let hasChildren = p.elevation != nil || p.time != nil || p.name != nil
            || p.comment != nil || p.description != nil || p.symbol != nil
            || !p.extensions.isEmpty
        guard hasChildren else {
            xml.element(tag, "", attributes: attrs)
            return
        }
        xml.open(tag, attributes: attrs)
        xml.elementIfPresent("ele", p.elevation.map(GPSNumber.elevation))
        xml.elementIfPresent("time", p.time.map(GPSTime.format))
        xml.elementIfPresent("name", p.name)
        xml.elementIfPresent("cmt", p.comment)
        xml.elementIfPresent("desc", p.description)
        xml.elementIfPresent("sym", p.symbol)
        xml.elementIfPresent("hdop", p.extensions[.hdop].map(GPSNumber.elevation))
        xml.elementIfPresent("vdop", p.extensions[.vdop].map(GPSNumber.elevation))
        xml.elementIfPresent("pdop", p.extensions[.pdop].map(GPSNumber.elevation))
        xml.elementIfPresent("sat", p.extensions[.satellites].map { String(Int($0)) })

        let tpx: [(ExtensionKey, String)] = [
            (.heartRate, "gpxtpx:hr"), (.cadence, "gpxtpx:cad"),
            (.speed, "gpxtpx:speed"), (.temperature, "gpxtpx:atemp"),
            (.power, "gpxtpx:power"),
        ]
        let present = tpx.filter { p.extensions[$0.0] != nil }
        if !present.isEmpty {
            xml.open("extensions")
            xml.open("gpxtpx:TrackPointExtension")
            for (key, tag) in present {
                let v = p.extensions[key]!
                let text = key == .speed || key == .temperature
                    ? GPSNumber.elevation(v) : String(Int(v))
                xml.element(tag, text)
            }
            xml.close("gpxtpx:TrackPointExtension")
            xml.close("extensions")
        }
        xml.close(tag)
    }
}

// MARK: - Stream parser

private final class GPXParser: NSObject, XMLParserDelegate {
    private var document = GPSDocument()
    private var parseError: Error?

    // Container state
    private var currentTrack: Track?
    private var currentSegment: TrackSegment?
    private var currentRoute: Route?
    private var currentPoint: Waypoint?
    private var inMetadata = false
    private var text = ""

    func parse(_ data: Data) throws -> GPSDocument {
        let parser = XMLParser(data: data)
        parser.delegate = self
        parser.shouldProcessNamespaces = false
        guard parser.parse() else {
            throw FormatError.malformed(
                "GPX parse failed: \((parser.parserError ?? parseError).map(String.init(describing:)) ?? "unknown error")")
        }
        return document
    }

    /// Strips a namespace prefix: "gpxtpx:hr" -> "hr".
    private func localName(_ name: String) -> String {
        name.contains(":") ? String(name.split(separator: ":").last!) : name
    }

    func parser(
        _ parser: XMLParser, didStartElement elementName: String,
        namespaceURI: String?, qualifiedName: String?, attributes: [String: String]
    ) {
        text = ""
        switch localName(elementName) {
        case "gpx":
            document.creator = attributes["creator"]
        case "metadata":
            inMetadata = true
        case "trk":
            currentTrack = Track()
        case "trkseg":
            currentSegment = TrackSegment()
        case "rte":
            currentRoute = Route()
        case "wpt", "trkpt", "rtept":
            let lat = attributes["lat"].flatMap(Double.init)
            let lon = attributes["lon"].flatMap(Double.init)
            guard let lat, let lon else {
                parseError = FormatError.malformed("point missing lat/lon attributes")
                parser.abortParsing()
                return
            }
            currentPoint = Waypoint(latitude: lat, longitude: lon)
        default:
            break
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        text += string
    }

    func parser(
        _ parser: XMLParser, didEndElement elementName: String,
        namespaceURI: String?, qualifiedName: String?
    ) {
        let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
        switch localName(elementName) {
        case "metadata":
            inMetadata = false
        case "trk":
            if let t = currentTrack { document.tracks.append(t) }
            currentTrack = nil
        case "trkseg":
            if let s = currentSegment { currentTrack?.segments.append(s) }
            currentSegment = nil
        case "rte":
            if let r = currentRoute { document.routes.append(r) }
            currentRoute = nil
        case "wpt":
            if let p = currentPoint { document.waypoints.append(p) }
            currentPoint = nil
        case "trkpt":
            if let p = currentPoint { currentSegment?.points.append(p) }
            currentPoint = nil
        case "rtept":
            if let p = currentPoint { currentRoute?.points.append(p) }
            currentPoint = nil

        case "ele": currentPoint?.elevation = Double(value)
        case "time":
            let date = GPSTime.parse(value)
            if currentPoint != nil { currentPoint?.time = date }
            else if inMetadata { document.time = date }
        case "name":
            if currentPoint != nil { currentPoint?.name = value }
            else if currentSegment == nil, currentTrack != nil { currentTrack?.name = value }
            else if currentRoute != nil { currentRoute?.name = value }
            else if inMetadata { document.name = value }
        case "cmt": currentPoint?.comment = value
        case "desc":
            if currentPoint != nil { currentPoint?.description = value }
            else if currentTrack != nil { currentTrack?.description = value }
            else if currentRoute != nil { currentRoute?.description = value }
            else if inMetadata { document.description = value }
        case "sym": currentPoint?.symbol = value

        case "hdop": currentPoint?.extensions[.hdop] = Double(value)
        case "vdop": currentPoint?.extensions[.vdop] = Double(value)
        case "pdop": currentPoint?.extensions[.pdop] = Double(value)
        case "sat": currentPoint?.extensions[.satellites] = Double(value)
        case "hr": currentPoint?.extensions[.heartRate] = Double(value)
        case "cad": currentPoint?.extensions[.cadence] = Double(value)
        case "speed": currentPoint?.extensions[.speed] = Double(value)
        case "atemp": currentPoint?.extensions[.temperature] = Double(value)
        case "power": currentPoint?.extensions[.power] = Double(value)
        default:
            break
        }
    }
}
