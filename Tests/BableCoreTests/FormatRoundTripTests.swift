import Foundation
import Testing
@testable import BableCore

// MARK: - Shared sample data

func sampleDocument() -> GPSDocument {
    let base = Date(timeIntervalSince1970: 1_750_000_000) // 2025-06-15T15:06:40Z
    var doc = GPSDocument(name: "Sample", description: "Round-trip fixture", creator: "bable-tests")

    doc.waypoints = [
        Waypoint(latitude: 42.1427, longitude: -77.0547, elevation: 291.5,
                 time: base, name: "Corning", description: "Home base"),
        Waypoint(latitude: 42.161, longitude: -77.0958, name: "Painted Post, \"quoted\" & <escaped>"),
    ]
    doc.routes = [
        Route(name: "To the glass museum", points: [
            Waypoint(latitude: 42.1427, longitude: -77.0547),
            Waypoint(latitude: 42.15, longitude: -77.05),
        ]),
    ]
    var trackPoints: [Waypoint] = []
    for i in 0..<20 {
        let d = Double(i)
        var p = Waypoint(latitude: 42.14 + d * 0.001, longitude: -77.05 - d * 0.0005)
        p.elevation = 290 + d
        p.time = base.addingTimeInterval(d * 10)
        p.extensions = [.heartRate: 120 + d, .cadence: 85]
        trackPoints.append(p)
    }
    doc.tracks = [
        Track(name: "Morning walk", segments: [
            TrackSegment(points: Array(trackPoints[0..<10])),
            TrackSegment(points: Array(trackPoints[10...])),
        ]),
    ]
    return doc
}

/// Position equality within ~1 cm (formats round-trip through 7-decimal text).
func assertSamePositions(_ a: [Waypoint], _ b: [Waypoint],
                         sourceLocation: SourceLocation = #_sourceLocation) {
    #expect(a.count == b.count, sourceLocation: sourceLocation)
    for (x, y) in zip(a, b) {
        #expect(abs(x.latitude - y.latitude) < 1e-7, sourceLocation: sourceLocation)
        #expect(abs(x.longitude - y.longitude) < 1e-7, sourceLocation: sourceLocation)
    }
}

// MARK: - GPX

@Suite("GPX")
struct GPXTests {
    @Test func roundTrip() throws {
        let original = sampleDocument()
        let data = try GPXFormat().write(original)
        let parsed = try GPXFormat().read(data)

        #expect(parsed.name == original.name)
        #expect(parsed.creator == "bable-tests")
        #expect(parsed.waypoints.count == 2)
        #expect(parsed.routes.count == 1)
        #expect(parsed.tracks.count == 1)
        #expect(parsed.tracks[0].segments.count == 2)
        #expect(parsed.tracks[0].name == "Morning walk")
        assertSamePositions(parsed.allPoints, original.allPoints)

        // Times, elevations, extensions survive.
        let p = parsed.tracks[0].segments[0].points[3]
        let o = original.tracks[0].segments[0].points[3]
        #expect(p.time == o.time)
        #expect(p.elevation == o.elevation)
        #expect(p.extensions[.heartRate] == o.extensions[.heartRate])
        #expect(p.extensions[.cadence] == o.extensions[.cadence])

        // Special characters escape correctly.
        #expect(parsed.waypoints[1].name == "Painted Post, \"quoted\" & <escaped>")
    }

    @Test func readsGPX10() throws {
        let gpx10 = """
        <?xml version="1.0"?>
        <gpx version="1.0" creator="legacy" xmlns="http://www.topografix.com/GPX/1/0">
        <wpt lat="42.5" lon="-77.5"><name>Old</name><ele>100</ele></wpt>
        <trk><name>T</name><trkseg>
        <trkpt lat="42.51" lon="-77.51"><time>2020-01-02T03:04:05Z</time></trkpt>
        <trkpt lat="42.52" lon="-77.52"></trkpt>
        </trkseg></trk>
        </gpx>
        """
        let doc = try GPXFormat().read(Data(gpx10.utf8))
        #expect(doc.waypoints.count == 1)
        #expect(doc.waypoints[0].elevation == 100)
        #expect(doc.tracks[0].points.count == 2)
        #expect(doc.tracks[0].points[0].time != nil)
    }

    @Test func rejectsGarbage() {
        #expect(throws: FormatError.self) {
            _ = try GPXFormat().read(Data("not xml at all".utf8))
        }
    }
}

// MARK: - CSV

@Suite("CSV")
struct CSVTests {
    @Test func roundTripWaypoints() throws {
        let original = sampleDocument()
        let data = try CSVFormat().write(original)
        let parsed = try CSVFormat().read(data)
        // CSV flattens everything to points; count must match.
        assertSamePositions(parsed.allPoints, original.allPoints)
    }

    @Test func readsHeaderSynonyms() throws {
        let csv = """
        Lat,Lng,Alt,Label
        42.10,-77.10,300,"First, with comma"
        42.20,-77.20,,Second
        """
        let doc = try CSVFormat().read(Data(csv.utf8))
        #expect(doc.waypoints.count == 2)
        #expect(doc.waypoints[0].elevation == 300)
        #expect(doc.waypoints[0].name == "First, with comma")
        #expect(doc.waypoints[1].elevation == nil)
    }

    @Test func timestampedRowsBecomeTrack() throws {
        let csv = """
        latitude,longitude,time
        42.10,-77.10,2025-01-01T00:00:00Z
        42.11,-77.11,2025-01-01T00:00:10Z
        """
        let doc = try CSVFormat().read(Data(csv.utf8))
        #expect(doc.tracks.count == 1)
        #expect(doc.tracks[0].points.count == 2)
    }

    @Test func rejectsMissingCoordinates() {
        #expect(throws: FormatError.self) {
            _ = try CSVFormat().read(Data("name,elevation\nfoo,100\n".utf8))
        }
    }
}

// MARK: - KML / KMZ

@Suite("KML")
struct KMLTests {
    @Test func roundTrip() throws {
        let original = sampleDocument()
        let data = try KMLFormat().write(original)
        let parsed = try KMLFormat().read(data)

        #expect(parsed.waypoints.count == 2)
        // Route + track both come back as tracks (KML has no route concept).
        #expect(parsed.tracks.count == 2)
        let track = parsed.tracks.first { $0.name == "Morning walk" }
        #expect(track != nil)
        assertSamePositions(track!.points, original.tracks[0].points)
        #expect(track!.points[0].time == original.tracks[0].points[0].time)
    }

    @Test func kmzRoundTrip() throws {
        let original = sampleDocument()
        let data = try KMZFormat().write(original)
        // Must be a real ZIP: PK magic.
        #expect(data.prefix(2) == Data([0x50, 0x4B]))
        let parsed = try KMZFormat().read(data)
        #expect(parsed.waypoints.count == 2)
        let track = parsed.tracks.first { $0.name == "Morning walk" }
        assertSamePositions(track!.points, original.tracks[0].points)
    }

    @Test func readsPlainLineString() throws {
        let kml = """
        <?xml version="1.0" encoding="UTF-8"?>
        <kml xmlns="http://www.opengis.net/kml/2.2"><Document>
        <Placemark><name>Path</name><LineString><coordinates>
          -77.05,42.14,290 -77.051,42.141,291
          -77.052,42.142
        </coordinates></LineString></Placemark>
        </Document></kml>
        """
        let doc = try KMLFormat().read(Data(kml.utf8))
        #expect(doc.tracks.count == 1)
        #expect(doc.tracks[0].points.count == 3)
        #expect(doc.tracks[0].points[0].elevation == 290)
        #expect(doc.tracks[0].points[2].elevation == nil)
    }
}

// MARK: - TCX

@Suite("TCX")
struct TCXTests {
    @Test func roundTripTrack() throws {
        let original = sampleDocument()
        let data = try TCXFormat().write(original)
        let parsed = try TCXFormat().read(data)

        // Only tracks survive TCX (waypoints/routes have no equivalent).
        #expect(parsed.tracks.count == 1)
        #expect(parsed.tracks[0].segments.count == 2)
        assertSamePositions(parsed.tracks[0].points, original.tracks[0].points)
        let p = parsed.tracks[0].points[5]
        let o = original.tracks[0].points[5]
        #expect(p.time == o.time)
        #expect(p.elevation == o.elevation)
        #expect(p.extensions[.heartRate] == o.extensions[.heartRate])
    }
}

// MARK: - NMEA

@Suite("NMEA")
struct NMEATests {
    @Test func readsRMCAndGGA() throws {
        let log = """
        $GPRMC,123519,A,4807.038,N,01131.000,E,022.4,084.4,230394,003.1,W*6A
        $GPGGA,123519,4807.038,N,01131.000,E,1,08,0.9,545.4,M,46.9,M,,*47
        $GPRMC,123529,A,4807.100,N,01131.100,E,021.0,084.0,230394,003.1,W
        """
        let doc = try NMEAFormat().read(Data(log.utf8))
        let points = doc.tracks[0].points
        #expect(points.count == 2)

        // 4807.038 = 48° 7.038' = 48.1173°
        #expect(abs(points[0].latitude - 48.1173) < 1e-4)
        #expect(abs(points[0].longitude - 11.516666) < 1e-4)
        // GGA merged into the RMC point: altitude present.
        #expect(points[0].elevation == 545.4)
        // Date from RMC: 23 March 1994, 12:35:19 UTC.
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "UTC")!
        let comps = cal.dateComponents([.year, .month, .day, .hour, .minute, .second],
                                       from: points[0].time!)
        #expect(comps.year == 1994)
        #expect(comps.month == 3)
        #expect(comps.day == 23)
        #expect(comps.hour == 12)
        #expect(comps.minute == 35)
        #expect(comps.second == 19)
        // Speed: 22.4 knots ≈ 11.52 m/s.
        #expect(abs(points[0].extensions[.speed]! - 11.5235) < 1e-3)
    }

    @Test func skipsCorruptChecksums() throws {
        let log = """
        $GPRMC,123519,A,4807.038,N,01131.000,E,022.4,084.4,230394,003.1,W*00
        $GPGGA,123529,4807.100,N,01131.100,E,1,08,0.9,545.4,M,46.9,M,,
        """
        let doc = try NMEAFormat().read(Data(log.utf8))
        // RMC has a wrong checksum and is dropped; unchecksummed GGA survives.
        #expect(doc.tracks[0].points.count == 1)
    }
}

// MARK: - Registry

@Suite("FormatRegistry")
struct RegistryTests {
    @Test func extensionLookup() {
        #expect(FormatRegistry.format(forPath: "/a/b/Track.GPX")?.id == "gpx")
        #expect(FormatRegistry.format(forPath: "ride.fit")?.id == "fit")
        #expect(FormatRegistry.format(forPath: "notes.docx") == nil)
    }

    @Test func writersRejectReadOnlyFormats() {
        #expect(throws: FormatError.self) { _ = try FormatRegistry.writer(for: "fit") }
        #expect(throws: FormatError.self) { _ = try FormatRegistry.writer(for: "nmea") }
    }
}
