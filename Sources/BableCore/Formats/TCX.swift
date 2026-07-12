import Foundation

/// Garmin Training Center XML (TCX). Activities map to tracks (one segment
/// per lap); heart rate, cadence, speed, and power ride along as extensions.
public struct TCXFormat: FormatReader, FormatWriter {
    public static let format = FileFormat(
        id: "tcx", displayName: "Garmin Training Center TCX", fileExtensions: ["tcx"],
        canRead: true, canWrite: true
    )

    public init() {}

    public func read(_ data: Data) throws -> GPSDocument {
        try TCXParser().parse(data)
    }

    public func write(_ document: GPSDocument) throws -> Data {
        var xml = XMLBuilder(root: "TrainingCenterDatabase", attributes: [
            ("xmlns", "http://www.garmin.com/xmlschemas/TrainingCenterDatabase/v2"),
            ("xmlns:ns3", "http://www.garmin.com/xmlschemas/ActivityExtension/v2"),
        ])
        xml.open("Activities")

        // Waypoints/routes have no TCX equivalent; only tracks are written.
        for track in document.tracks where !track.points.isEmpty {
            let start = track.points.first?.time ?? document.time ?? Date(timeIntervalSince1970: 0)
            xml.open("Activity", attributes: [("Sport", "Other")])
            xml.element("Id", GPSTime.format(start))

            for segment in track.segments where !segment.points.isEmpty {
                let points = segment.points
                let lapStart = points.first?.time ?? start
                let duration = points.last?.time.map { $0.timeIntervalSince(lapStart) } ?? 0
                var distance = 0.0
                for i in 1..<max(points.count, 1) {
                    distance += Geo.distance(points[i - 1], points[i])
                }

                xml.open("Lap", attributes: [("StartTime", GPSTime.format(lapStart))])
                xml.element("TotalTimeSeconds", GPSNumber.elevation(max(duration, 0)))
                xml.element("DistanceMeters", GPSNumber.elevation(distance))
                xml.element("Calories", "0")
                xml.element("Intensity", "Active")
                xml.element("TriggerMethod", "Manual")
                xml.open("Track")
                for p in points {
                    xml.open("Trackpoint")
                    if let t = p.time { xml.element("Time", GPSTime.format(t)) }
                    xml.open("Position")
                    xml.element("LatitudeDegrees", GPSNumber.coordinate(p.latitude))
                    xml.element("LongitudeDegrees", GPSNumber.coordinate(p.longitude))
                    xml.close("Position")
                    xml.elementIfPresent("AltitudeMeters", p.elevation.map(GPSNumber.elevation))
                    if let hr = p.extensions[.heartRate] {
                        xml.open("HeartRateBpm")
                        xml.element("Value", String(Int(hr)))
                        xml.close("HeartRateBpm")
                    }
                    if let cad = p.extensions[.cadence] {
                        xml.element("Cadence", String(Int(cad)))
                    }
                    if p.extensions[.speed] != nil || p.extensions[.power] != nil {
                        xml.open("Extensions")
                        xml.open("ns3:TPX")
                        xml.elementIfPresent("ns3:Speed", p.extensions[.speed].map(GPSNumber.elevation))
                        xml.elementIfPresent("ns3:Watts", p.extensions[.power].map { String(Int($0)) })
                        xml.close("ns3:TPX")
                        xml.close("Extensions")
                    }
                    xml.close("Trackpoint")
                }
                xml.close("Track")
                xml.close("Lap")
            }
            xml.close("Activity")
        }
        xml.close("Activities")
        return xml.finish(root: "TrainingCenterDatabase")
    }
}

// MARK: - Parser

private final class TCXParser: NSObject, XMLParserDelegate {
    private var document = GPSDocument()
    private var currentTrack: Track?
    private var currentSegment: TrackSegment?
    private var currentPoint: Waypoint?
    private var inHeartRate = false
    private var text = ""

    func parse(_ data: Data) throws -> GPSDocument {
        let parser = XMLParser(data: data)
        parser.delegate = self
        guard parser.parse() else {
            throw FormatError.malformed(
                "TCX parse failed: \(parser.parserError.map(String.init(describing:)) ?? "unknown error")")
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
        case "Activity":
            currentTrack = Track(name: attributes["Sport"])
        case "Track":
            currentSegment = TrackSegment()
        case "Trackpoint":
            currentPoint = Waypoint(latitude: .nan, longitude: .nan)
        case "HeartRateBpm":
            inHeartRate = true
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
        case "Activity":
            if let t = currentTrack, !t.segments.isEmpty { document.tracks.append(t) }
            currentTrack = nil
        case "Track":
            if let s = currentSegment, !s.points.isEmpty { currentTrack?.segments.append(s) }
            currentSegment = nil
        case "Trackpoint":
            if let p = currentPoint, !p.latitude.isNaN, !p.longitude.isNaN {
                currentSegment?.points.append(p)
            }
            currentPoint = nil
        case "HeartRateBpm":
            inHeartRate = false

        case "Time": currentPoint?.time = GPSTime.parse(value)
        case "LatitudeDegrees": currentPoint?.latitude = Double(value) ?? .nan
        case "LongitudeDegrees": currentPoint?.longitude = Double(value) ?? .nan
        case "AltitudeMeters": currentPoint?.elevation = Double(value)
        case "Value":
            if inHeartRate { currentPoint?.extensions[.heartRate] = Double(value) }
        case "Cadence", "RunCadence":
            currentPoint?.extensions[.cadence] = Double(value)
        case "Speed": currentPoint?.extensions[.speed] = Double(value)
        case "Watts": currentPoint?.extensions[.power] = Double(value)
        default:
            break
        }
    }
}
