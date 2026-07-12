import Foundation

/// KML 2.2 with Google's gx:Track extension for timestamped tracks.
/// Reads a practical subset: Placemarks containing Point, LineString, or
/// gx:Track. Writes waypoints as Point placemarks, tracks as gx:Track when
/// timestamps are present (LineString otherwise), routes as LineString.
public struct KMLFormat: FormatReader, FormatWriter {
    public static let format = FileFormat(
        id: "kml", displayName: "Google Earth KML", fileExtensions: ["kml"],
        canRead: true, canWrite: true
    )

    public init() {}

    public func read(_ data: Data) throws -> GPSDocument {
        try KMLParser().parse(data)
    }

    public func write(_ document: GPSDocument) throws -> Data {
        var xml = XMLBuilder(root: "kml", attributes: [
            ("xmlns", "http://www.opengis.net/kml/2.2"),
            ("xmlns:gx", "http://www.google.com/kml/ext/2.2"),
        ])
        xml.open("Document")
        xml.elementIfPresent("name", document.name)
        xml.elementIfPresent("description", document.description)

        for wpt in document.waypoints {
            xml.open("Placemark")
            xml.elementIfPresent("name", wpt.name)
            xml.elementIfPresent("description", wpt.description)
            if let t = wpt.time {
                xml.open("TimeStamp")
                xml.element("when", GPSTime.format(t))
                xml.close("TimeStamp")
            }
            xml.open("Point")
            xml.element("coordinates", coordinate(wpt))
            xml.close("Point")
            xml.close("Placemark")
        }

        for route in document.routes {
            writeLine(points: route.points, name: route.name,
                      description: route.description, into: &xml)
        }

        for track in document.tracks {
            let points = track.points
            let timestamped = !points.isEmpty && points.allSatisfy { $0.time != nil }
            if timestamped {
                xml.open("Placemark")
                xml.elementIfPresent("name", track.name)
                xml.elementIfPresent("description", track.description)
                xml.open("gx:Track")
                for p in points { xml.element("when", GPSTime.format(p.time!)) }
                for p in points {
                    let ele = p.elevation.map(GPSNumber.elevation) ?? "0"
                    xml.element("gx:coord",
                        "\(GPSNumber.coordinate(p.longitude)) \(GPSNumber.coordinate(p.latitude)) \(ele)")
                }
                xml.close("gx:Track")
                xml.close("Placemark")
            } else {
                writeLine(points: points, name: track.name,
                          description: track.description, into: &xml)
            }
        }

        xml.close("Document")
        return xml.finish(root: "kml")
    }

    private func coordinate(_ p: Waypoint) -> String {
        var s = "\(GPSNumber.coordinate(p.longitude)),\(GPSNumber.coordinate(p.latitude))"
        if let ele = p.elevation { s += ",\(GPSNumber.elevation(ele))" }
        return s
    }

    private func writeLine(
        points: [Waypoint], name: String?, description: String?, into xml: inout XMLBuilder
    ) {
        xml.open("Placemark")
        xml.elementIfPresent("name", name)
        xml.elementIfPresent("description", description)
        xml.open("LineString")
        xml.element("tessellate", "1")
        xml.element("coordinates", points.map(coordinate).joined(separator: " "))
        xml.close("LineString")
        xml.close("Placemark")
    }
}

// MARK: - Parser

private final class KMLParser: NSObject, XMLParserDelegate {
    private var document = GPSDocument()

    private var placemarkName: String?
    private var placemarkDescription: String?
    private var geometry: Geometry?
    private var whens: [Date?] = []
    private var coords: [(lon: Double, lat: Double, ele: Double?)] = []
    private var inPlacemark = false
    private var text = ""

    private enum Geometry { case point, line, gxTrack }

    func parse(_ data: Data) throws -> GPSDocument {
        let parser = XMLParser(data: data)
        parser.delegate = self
        guard parser.parse() else {
            throw FormatError.malformed(
                "KML parse failed: \(parser.parserError.map(String.init(describing:)) ?? "unknown error")")
        }
        return document
    }

    private func localName(_ name: String) -> String {
        name.contains(":") ? String(name.split(separator: ":").last!) : name
    }

    func parser(
        _ parser: XMLParser, didStartElement elementName: String,
        namespaceURI: String?, qualifiedName: String?, attributes: [String: String]
    ) {
        text = ""
        switch localName(elementName) {
        case "Placemark":
            inPlacemark = true
            placemarkName = nil
            placemarkDescription = nil
            geometry = nil
            whens = []
            coords = []
        case "Point": geometry = .point
        case "LineString", "LinearRing": geometry = .line
        case "Track": geometry = .gxTrack
        default: break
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
        case "name":
            if inPlacemark { placemarkName = value }
            else if document.name == nil { document.name = value }
        case "description":
            if inPlacemark { placemarkDescription = value }
        case "when":
            if inPlacemark { whens.append(GPSTime.parse(value)) }
        case "coord":
            let parts = value.split(separator: " ").compactMap { Double($0) }
            if parts.count >= 2 {
                coords.append((lon: parts[0], lat: parts[1], ele: parts.count > 2 ? parts[2] : nil))
            }
        case "coordinates":
            // Whitespace-separated tuples of lon,lat[,ele]
            for tuple in value.split(whereSeparator: { $0 == " " || $0 == "\n" || $0 == "\t" || $0 == "\r" }) {
                let parts = tuple.split(separator: ",").compactMap { Double($0) }
                if parts.count >= 2 {
                    coords.append((lon: parts[0], lat: parts[1], ele: parts.count > 2 ? parts[2] : nil))
                }
            }
        case "Placemark":
            finishPlacemark()
            inPlacemark = false
        default:
            break
        }
    }

    private func finishPlacemark() {
        func waypoint(_ c: (lon: Double, lat: Double, ele: Double?), time: Date? = nil) -> Waypoint {
            Waypoint(latitude: c.lat, longitude: c.lon, elevation: c.ele, time: time)
        }
        switch geometry {
        case .point:
            guard let c = coords.first else { return }
            var w = waypoint(c, time: whens.first ?? nil)
            w.name = placemarkName
            w.description = placemarkDescription
            document.waypoints.append(w)
        case .line:
            guard !coords.isEmpty else { return }
            let points = coords.map { waypoint($0) }
            document.tracks.append(Track(
                name: placemarkName, description: placemarkDescription,
                segments: [TrackSegment(points: points)]))
        case .gxTrack:
            guard !coords.isEmpty else { return }
            let points = coords.enumerated().map { i, c in
                waypoint(c, time: i < whens.count ? whens[i] : nil)
            }
            document.tracks.append(Track(
                name: placemarkName, description: placemarkDescription,
                segments: [TrackSegment(points: points)]))
        case nil:
            break
        }
    }
}
