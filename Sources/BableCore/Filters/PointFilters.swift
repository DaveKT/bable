import Foundation

/// Drops consecutive points that duplicate their predecessor by position
/// (within `tolerance` meters) and/or share its timestamp.
public struct DedupeFilter: Filter {
    public static let id = "dedupe"
    public static let displayName = "Remove duplicates"

    public var tolerance: Double  // meters; 0 = exact position match only
    public var byTime: Bool

    public init(tolerance: Double = 0, byTime: Bool = false) {
        self.tolerance = tolerance
        self.byTime = byTime
    }

    public func apply(to document: GPSDocument) -> GPSDocument {
        document.mappingPointLists { points in
            guard points.count > 1 else { return points }
            var out = [points[0]]
            for p in points.dropFirst() {
                let prev = out.last!
                let samePlace = Geo.distance(prev, p) <= tolerance
                let sameTime = byTime && p.time != nil && p.time == prev.time
                if samePlace || sameTime { continue }
                out.append(p)
            }
            return out
        }.prunedEmpty()
    }
}

/// Douglas-Peucker track simplification. Two stopping modes, mirroring
/// gpsbabel's `simplify`: keep at most N points, or drop points whose
/// removal changes the shape by less than `errorMeters`.
public struct SimplifyFilter: Filter {
    public static let id = "simplify"
    public static let displayName = "Simplify tracks"

    public enum Target: Sendable, Equatable {
        case maxPoints(Int)
        case maxError(Double)  // meters of crosstrack error
    }

    public var target: Target

    public init(target: Target) {
        self.target = target
    }

    public func apply(to document: GPSDocument) -> GPSDocument {
        var doc = document
        doc.tracks = document.tracks.map { track in
            var t = track
            t.segments = track.segments.map { TrackSegment(points: simplify($0.points)) }
            return t
        }
        // Routes benefit from the same treatment.
        doc.routes = document.routes.map { route in
            var r = route
            r.points = simplify(route.points)
            return r
        }
        return doc
    }

    private func simplify(_ points: [Waypoint]) -> [Waypoint] {
        guard points.count > 2 else { return points }
        switch target {
        case .maxError(let tolerance):
            return douglasPeucker(points, tolerance: tolerance)
        case .maxPoints(let n):
            guard points.count > n, n >= 2 else { return points }
            // Binary-search the tolerance that yields <= n points.
            var lo = 0.0, hi = 100_000.0
            var best = douglasPeucker(points, tolerance: hi)
            for _ in 0..<40 {
                let mid = (lo + hi) / 2
                let candidate = douglasPeucker(points, tolerance: mid)
                if candidate.count > n {
                    lo = mid
                } else {
                    best = candidate
                    hi = mid
                }
            }
            return best
        }
    }

    private func douglasPeucker(_ points: [Waypoint], tolerance: Double) -> [Waypoint] {
        guard points.count > 2 else { return points }
        var keep = [Bool](repeating: false, count: points.count)
        keep[0] = true
        keep[points.count - 1] = true
        var stack: [(Int, Int)] = [(0, points.count - 1)]

        while let (start, end) = stack.popLast() {
            guard end > start + 1 else { continue }
            var maxDistance = -1.0
            var maxIndex = start + 1
            for i in (start + 1)..<end {
                let d = Geo.crossTrackDistance(of: points[i], from: points[start], to: points[end])
                if d > maxDistance {
                    maxDistance = d
                    maxIndex = i
                }
            }
            if maxDistance > tolerance {
                keep[maxIndex] = true
                stack.append((start, maxIndex))
                stack.append((maxIndex, end))
            }
        }
        return zip(points, keep).compactMap { $1 ? $0 : nil }
    }
}

/// Inserts synthetic points so consecutive track points are never more than
/// `maxDistance` meters (or `maxSeconds` seconds) apart. Positions, times,
/// and elevations are linearly interpolated.
public struct InterpolateFilter: Filter {
    public static let id = "interpolate"
    public static let displayName = "Interpolate track gaps"

    public var maxDistance: Double?  // meters
    public var maxSeconds: Double?

    public init(maxDistance: Double? = nil, maxSeconds: Double? = nil) {
        self.maxDistance = maxDistance
        self.maxSeconds = maxSeconds
    }

    public func apply(to document: GPSDocument) -> GPSDocument {
        var doc = document
        doc.tracks = document.tracks.map { track in
            var t = track
            t.segments = track.segments.map { TrackSegment(points: interpolate($0.points)) }
            return t
        }
        return doc
    }

    private func interpolate(_ points: [Waypoint]) -> [Waypoint] {
        guard points.count > 1 else { return points }
        var out: [Waypoint] = [points[0]]
        for pair in zip(points, points.dropFirst()) {
            let (a, b) = pair
            var needed = 0
            if let maxDistance, maxDistance > 0 {
                needed = max(needed, Int(ceil(Geo.distance(a, b) / maxDistance)) - 1)
            }
            if let maxSeconds, maxSeconds > 0, let ta = a.time, let tb = b.time {
                let dt = tb.timeIntervalSince(ta)
                needed = max(needed, Int(ceil(dt / maxSeconds)) - 1)
            }
            if needed > 0 {
                for i in 1...needed {
                    let f = Double(i) / Double(needed + 1)
                    var p = Waypoint(
                        latitude: a.latitude + (b.latitude - a.latitude) * f,
                        longitude: a.longitude + (b.longitude - a.longitude) * f)
                    if let ea = a.elevation, let eb = b.elevation {
                        p.elevation = ea + (eb - ea) * f
                    }
                    if let ta = a.time, let tb = b.time {
                        p.time = ta.addingTimeInterval(tb.timeIntervalSince(ta) * f)
                    }
                    out.append(p)
                }
            }
            out.append(b)
        }
        return out
    }
}

/// Keeps (or excludes) points within `radiusMeters` of a center.
public struct RadiusFilter: Filter {
    public static let id = "radius"
    public static let displayName = "Filter by radius"

    public var latitude: Double
    public var longitude: Double
    public var radiusMeters: Double
    public var exclude: Bool

    public init(latitude: Double, longitude: Double, radiusMeters: Double, exclude: Bool = false) {
        self.latitude = latitude
        self.longitude = longitude
        self.radiusMeters = radiusMeters
        self.exclude = exclude
    }

    public func apply(to document: GPSDocument) -> GPSDocument {
        let center = Waypoint(latitude: latitude, longitude: longitude)
        return document.mappingPointLists { points in
            points.filter { (Geo.distance(center, $0) <= radiusMeters) != exclude }
        }.prunedEmpty()
    }
}

/// Keeps (or excludes) points inside a lat/lon bounding box.
public struct BoundingBoxFilter: Filter {
    public static let id = "bbox"
    public static let displayName = "Filter by bounding box"

    public var minLat, minLon, maxLat, maxLon: Double
    public var exclude: Bool

    public init(minLat: Double, minLon: Double, maxLat: Double, maxLon: Double, exclude: Bool = false) {
        self.minLat = minLat
        self.minLon = minLon
        self.maxLat = maxLat
        self.maxLon = maxLon
        self.exclude = exclude
    }

    public func apply(to document: GPSDocument) -> GPSDocument {
        document.mappingPointLists { points in
            points.filter { p in
                let inside = p.latitude >= minLat && p.latitude <= maxLat
                    && p.longitude >= minLon && p.longitude <= maxLon
                return inside != exclude
            }
        }.prunedEmpty()
    }
}
