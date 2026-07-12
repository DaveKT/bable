import Foundation
import Testing
@testable import BableCore

private func trackDocument(_ points: [Waypoint]) -> GPSDocument {
    GPSDocument(tracks: [Track(name: "T", segments: [TrackSegment(points: points)])])
}

private func point(_ lat: Double, _ lon: Double, ele: Double? = nil, t: TimeInterval? = nil) -> Waypoint {
    Waypoint(latitude: lat, longitude: lon, elevation: ele,
             time: t.map { Date(timeIntervalSince1970: $0) })
}

@Suite("Geo")
struct GeoTests {
    @Test func haversineKnownDistance() {
        // Corning NY to Painted Post NY is about 3.9 km.
        let d = Geo.distance(lat1: 42.1427, lon1: -77.0547, lat2: 42.1620, lon2: -77.0942)
        #expect(d > 3_500 && d < 4_500)
    }

    @Test func crossTrackOfMidpointOnLineIsZero() {
        let a = point(42.0, -77.0), b = point(42.0, -76.0)
        let mid = point(42.0, -76.5)
        #expect(Geo.crossTrackDistance(of: mid, from: a, to: b) < 1)
    }

    @Test func crossTrackKnownOffset() {
        // 0.01° of latitude ≈ 1111 m north of an east-west line.
        let a = point(42.0, -77.0), b = point(42.0, -76.0)
        let off = point(42.01, -76.5)
        let d = Geo.crossTrackDistance(of: off, from: a, to: b)
        #expect(abs(d - 1_112) < 15)
    }
}

@Suite("DedupeFilter")
struct DedupeTests {
    @Test func dropsExactDuplicates() {
        let doc = trackDocument([
            point(42.0, -77.0), point(42.0, -77.0), point(42.1, -77.1),
            point(42.1, -77.1), point(42.2, -77.2),
        ])
        let out = DedupeFilter().apply(to: doc)
        #expect(out.tracks[0].points.count == 3)
    }

    @Test func toleranceMerges() {
        let doc = trackDocument([
            point(42.0, -77.0),
            point(42.00001, -77.0),   // ~1.1 m away
            point(42.001, -77.0),     // ~111 m away
        ])
        let out = DedupeFilter(tolerance: 5).apply(to: doc)
        #expect(out.tracks[0].points.count == 2)
    }
}

@Suite("SimplifyFilter")
struct SimplifyTests {
    /// A straight line with one big detour: simplify must keep the detour
    /// vertex and endpoints, dropping collinear points.
    @Test func keepsShape() {
        var pts: [Waypoint] = []
        for i in 0...10 { pts.append(point(42.0, -77.0 + Double(i) * 0.01)) }
        pts.insert(point(42.05, -76.955), at: 5)  // ~5.5 km detour spike

        let out = SimplifyFilter(target: .maxError(100)).apply(to: trackDocument(pts))
        let kept = out.tracks[0].points
        // Endpoints, the spike, and the spike's two neighbors (which deviate
        // from the chords created by splitting at the spike).
        #expect(kept.count == 5)
        #expect(kept.contains { abs($0.latitude - 42.05) < 1e-9 })
        #expect(kept.first!.longitude == -77.0)
        #expect(abs(kept.last!.longitude - (-76.9)) < 1e-9)
    }

    @Test func maxPointsBudget() {
        var pts: [Waypoint] = []
        for i in 0...100 {
            // Gentle sine wiggle so no points are exactly collinear.
            pts.append(point(42.0 + 0.001 * sin(Double(i) / 3), -77.0 + Double(i) * 0.001))
        }
        let out = SimplifyFilter(target: .maxPoints(20)).apply(to: trackDocument(pts))
        let n = out.tracks[0].points.count
        #expect(n <= 20)
        #expect(n >= 2)
    }
}

@Suite("InterpolateFilter")
struct InterpolateTests {
    @Test func fillsDistanceGaps() {
        // Two points ~1111 m apart; cap spacing at 300 m -> 3 inserted.
        let doc = trackDocument([point(42.0, -77.0, ele: 100, t: 0),
                                 point(42.01, -77.0, ele: 200, t: 100)])
        let out = InterpolateFilter(maxDistance: 300).apply(to: doc)
        let pts = out.tracks[0].points
        #expect(pts.count == 5)
        // Linear interpolation of position, elevation, and time.
        #expect(abs(pts[2].latitude - 42.005) < 1e-9)
        #expect(abs(pts[2].elevation! - 150) < 1e-9)
        #expect(pts[2].time == Date(timeIntervalSince1970: 50))
    }

    @Test func fillsTimeGaps() {
        let doc = trackDocument([point(42.0, -77.0, t: 0), point(42.001, -77.0, t: 60)])
        let out = InterpolateFilter(maxSeconds: 15).apply(to: doc)
        #expect(out.tracks[0].points.count == 5)
    }
}

@Suite("Radius and bbox")
struct RegionTests {
    let doc = GPSDocument(waypoints: [
        point(42.0, -77.0), point(42.001, -77.0), point(43.0, -78.0),
    ])

    @Test func radiusKeep() {
        let out = RadiusFilter(latitude: 42.0, longitude: -77.0, radiusMeters: 500).apply(to: doc)
        #expect(out.waypoints.count == 2)
    }

    @Test func radiusExclude() {
        let out = RadiusFilter(latitude: 42.0, longitude: -77.0, radiusMeters: 500, exclude: true)
            .apply(to: doc)
        #expect(out.waypoints.count == 1)
        #expect(out.waypoints[0].latitude == 43.0)
    }

    @Test func bbox() {
        let out = BoundingBoxFilter(minLat: 41.9, minLon: -77.5, maxLat: 42.5, maxLon: -76.5)
            .apply(to: doc)
        #expect(out.waypoints.count == 2)
    }

    @Test func emptyTracksPruned() {
        let trackDoc = trackDocument([point(43.0, -78.0)])
        let out = RadiusFilter(latitude: 42.0, longitude: -77.0, radiusMeters: 500).apply(to: trackDoc)
        #expect(out.tracks.isEmpty)
    }
}

@Suite("Structure filters")
struct StructureTests {
    @Test func reverseDropsTimesAndFlipsOrder() {
        let doc = trackDocument([point(42.0, -77.0, t: 0), point(42.1, -77.1, t: 10)])
        let out = ReverseFilter().apply(to: doc)
        let pts = out.tracks[0].points
        #expect(pts[0].latitude == 42.1)
        #expect(pts.allSatisfy { $0.time == nil })
    }

    @Test func sortByName() {
        var doc = GPSDocument()
        doc.waypoints = [
            Waypoint(latitude: 0, longitude: 0, name: "Charlie"),
            Waypoint(latitude: 0, longitude: 0, name: "alpha"),
            Waypoint(latitude: 0, longitude: 0, name: "Bravo"),
        ]
        let out = SortFilter(key: .name).apply(to: doc)
        #expect(out.waypoints.map(\.name) == ["alpha", "Bravo", "Charlie"])
    }

    @Test func mergeFlattenSortsByTime() {
        var doc = GPSDocument()
        doc.tracks = [
            Track(segments: [TrackSegment(points: [point(42.2, -77.0, t: 100)])]),
            Track(segments: [TrackSegment(points: [point(42.0, -77.0, t: 0)])]),
        ]
        let out = MergeTracksFilter(flatten: true).apply(to: doc)
        #expect(out.tracks.count == 1)
        #expect(out.tracks[0].segments.count == 1)
        #expect(out.tracks[0].points.first?.time == Date(timeIntervalSince1970: 0))
    }

    @Test func splitAtTimeGap() {
        let doc = trackDocument([
            point(42.0, -77.0, t: 0), point(42.001, -77.0, t: 10),
            point(42.1, -77.1, t: 10_000),  // big gap
            point(42.101, -77.1, t: 10_010),
        ])
        let out = SplitTracksFilter(gapSeconds: 3600).apply(to: doc)
        #expect(out.tracks.count == 2)
        #expect(out.tracks[0].points.count == 2)
        #expect(out.tracks[1].points.count == 2)
        #expect(out.tracks[0].name == "T #1")
    }

    @Test func transformRouteToTrack() {
        var doc = GPSDocument()
        doc.routes = [Route(name: "R", points: [point(42.0, -77.0), point(42.1, -77.1)])]
        let out = TransformFilter(kind: .routesToTracks).apply(to: doc)
        #expect(out.routes.isEmpty)
        #expect(out.tracks.count == 1)
        #expect(out.tracks[0].name == "R")
        #expect(out.tracks[0].points.count == 2)
    }

    @Test func chainComposes() {
        let doc = trackDocument([
            point(42.0, -77.0, t: 0), point(42.0, -77.0, t: 0),  // dupe
            point(42.001, -77.0, t: 10),
            point(42.2, -77.2, t: 99_999),                       // far + late
        ])
        let chain = FilterChain([
            DedupeFilter(),
            SplitTracksFilter(gapSeconds: 3600),
        ])
        let out = chain.apply(to: doc)
        #expect(out.tracks.count == 2)
        #expect(out.tracks[0].points.count == 2)
    }
}
