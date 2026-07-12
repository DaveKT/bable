import Foundation

/// A single point on the earth, used for standalone waypoints, route points,
/// and track points alike (mirroring GPX's `wptType`).
public struct Waypoint: Sendable, Equatable {
    public var latitude: Double
    public var longitude: Double
    public var elevation: Double?
    public var time: Date?
    public var name: String?
    public var comment: String?
    public var description: String?
    public var symbol: String?

    /// Format-specific extras (heart rate, cadence, speed, …) carried across
    /// conversions when both sides understand the key.
    public var extensions: [ExtensionKey: Double]

    public init(
        latitude: Double,
        longitude: Double,
        elevation: Double? = nil,
        time: Date? = nil,
        name: String? = nil,
        comment: String? = nil,
        description: String? = nil,
        symbol: String? = nil,
        extensions: [ExtensionKey: Double] = [:]
    ) {
        self.latitude = latitude
        self.longitude = longitude
        self.elevation = elevation
        self.time = time
        self.name = name
        self.comment = comment
        self.description = description
        self.symbol = symbol
        self.extensions = extensions
    }
}

/// Well-known per-point extension values shared across formats.
public enum ExtensionKey: String, Sendable, CaseIterable {
    case heartRate      // beats per minute
    case cadence        // revolutions per minute
    case power          // watts
    case speed          // meters per second
    case temperature    // degrees Celsius
    case course         // degrees true
    case hdop, vdop, pdop
    case satellites
}

public struct TrackSegment: Sendable, Equatable {
    public var points: [Waypoint]
    public init(points: [Waypoint] = []) { self.points = points }
}

public struct Track: Sendable, Equatable {
    public var name: String?
    public var description: String?
    public var segments: [TrackSegment]

    public init(name: String? = nil, description: String? = nil, segments: [TrackSegment] = []) {
        self.name = name
        self.description = description
        self.segments = segments
    }

    public var points: [Waypoint] { segments.flatMap(\.points) }
}

public struct Route: Sendable, Equatable {
    public var name: String?
    public var description: String?
    public var points: [Waypoint]

    public init(name: String? = nil, description: String? = nil, points: [Waypoint] = []) {
        self.name = name
        self.description = description
        self.points = points
    }
}

/// The canonical in-memory representation every format reads into and writes
/// from. Modeled on GPX 1.1: standalone waypoints, ordered routes, and
/// tracks made of segments.
public struct GPSDocument: Sendable, Equatable {
    public var name: String?
    public var description: String?
    public var creator: String?
    public var time: Date?
    public var waypoints: [Waypoint]
    public var routes: [Route]
    public var tracks: [Track]

    public init(
        name: String? = nil,
        description: String? = nil,
        creator: String? = nil,
        time: Date? = nil,
        waypoints: [Waypoint] = [],
        routes: [Route] = [],
        tracks: [Track] = []
    ) {
        self.name = name
        self.description = description
        self.creator = creator
        self.time = time
        self.waypoints = waypoints
        self.routes = routes
        self.tracks = tracks
    }

    public var allPoints: [Waypoint] {
        waypoints + routes.flatMap(\.points) + tracks.flatMap(\.points)
    }

    public var isEmpty: Bool { allPoints.isEmpty }

    /// Geographic bounding box over every point in the document.
    public var bounds: (minLat: Double, minLon: Double, maxLat: Double, maxLon: Double)? {
        let pts = allPoints
        guard let first = pts.first else { return nil }
        var box = (minLat: first.latitude, minLon: first.longitude,
                   maxLat: first.latitude, maxLon: first.longitude)
        for p in pts.dropFirst() {
            box.minLat = min(box.minLat, p.latitude)
            box.minLon = min(box.minLon, p.longitude)
            box.maxLat = max(box.maxLat, p.latitude)
            box.maxLon = max(box.maxLon, p.longitude)
        }
        return box
    }

    /// Earliest and latest timestamps present, if any.
    public var timeRange: ClosedRange<Date>? {
        let times = allPoints.compactMap(\.time)
        guard let lo = times.min(), let hi = times.max() else { return nil }
        return lo...hi
    }
}
