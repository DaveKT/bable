import Foundation

/// Reverses the direction of every track and route. Timestamps are dropped
/// (a reversed log's times would lie about the direction of travel) —
/// matching gpsbabel's warning about its own `reverse` filter.
public struct ReverseFilter: Filter {
    public static let id = "reverse"
    public static let displayName = "Reverse paths"

    public init() {}

    public func apply(to document: GPSDocument) -> GPSDocument {
        var doc = document
        doc.routes = document.routes.map { route in
            var r = route
            r.points = route.points.reversed().map(stripTime)
            return r
        }
        doc.tracks = document.tracks.map { track in
            var t = track
            t.segments = track.segments.reversed().map { seg in
                TrackSegment(points: seg.points.reversed().map(stripTime))
            }
            return t
        }
        return doc
    }

    private func stripTime(_ p: Waypoint) -> Waypoint {
        var q = p
        q.time = nil
        return q
    }
}

/// Sorts standalone waypoints by name or time.
public struct SortFilter: Filter {
    public static let id = "sort"
    public static let displayName = "Sort waypoints"

    public enum Key: String, Sendable { case name, time }
    public var key: Key

    public init(key: Key) {
        self.key = key
    }

    public func apply(to document: GPSDocument) -> GPSDocument {
        var doc = document
        switch key {
        case .name:
            doc.waypoints.sort {
                ($0.name ?? "").localizedStandardCompare($1.name ?? "") == .orderedAscending
            }
        case .time:
            doc.waypoints.sort {
                ($0.time ?? .distantFuture) < ($1.time ?? .distantFuture)
            }
        }
        return doc
    }
}

/// Merges all tracks into one. Segments are preserved unless `flatten`,
/// which joins everything into a single segment sorted by time when
/// timestamps are available.
public struct MergeTracksFilter: Filter {
    public static let id = "merge"
    public static let displayName = "Merge tracks"

    public var flatten: Bool

    public init(flatten: Bool = false) {
        self.flatten = flatten
    }

    public func apply(to document: GPSDocument) -> GPSDocument {
        var doc = document
        guard !document.tracks.isEmpty else { return doc }
        let name = document.tracks.first?.name
        if flatten {
            var points = document.tracks.flatMap(\.points)
            if points.allSatisfy({ $0.time != nil }) {
                points.sort { $0.time! < $1.time! }
            }
            doc.tracks = [Track(name: name, segments: [TrackSegment(points: points)])]
        } else {
            let segments = document.tracks.flatMap(\.segments)
            doc.tracks = [Track(name: name, segments: segments)]
        }
        return doc
    }
}

/// Splits track segments wherever consecutive points are separated by more
/// than `gapSeconds` (or `gapMeters`), turning each run into its own track.
public struct SplitTracksFilter: Filter {
    public static let id = "split"
    public static let displayName = "Split tracks at gaps"

    public var gapSeconds: Double?
    public var gapMeters: Double?

    public init(gapSeconds: Double? = nil, gapMeters: Double? = nil) {
        self.gapSeconds = gapSeconds
        self.gapMeters = gapMeters
    }

    public func apply(to document: GPSDocument) -> GPSDocument {
        var doc = document
        var newTracks: [Track] = []
        for track in document.tracks {
            var runs: [[Waypoint]] = []
            for segment in track.segments {
                var current: [Waypoint] = []
                for p in segment.points {
                    if let last = current.last, isGap(last, p) {
                        runs.append(current)
                        current = []
                    }
                    current.append(p)
                }
                if !current.isEmpty { runs.append(current) }
            }
            if runs.count <= 1 {
                newTracks.append(track)
            } else {
                for (i, run) in runs.enumerated() {
                    let name = track.name.map { "\($0) #\(i + 1)" } ?? "Track #\(i + 1)"
                    newTracks.append(Track(name: name, description: track.description,
                                           segments: [TrackSegment(points: run)]))
                }
            }
        }
        doc.tracks = newTracks
        return doc
    }

    private func isGap(_ a: Waypoint, _ b: Waypoint) -> Bool {
        if let gapSeconds, gapSeconds > 0, let ta = a.time, let tb = b.time,
           tb.timeIntervalSince(ta) > gapSeconds {
            return true
        }
        if let gapMeters, gapMeters > 0, Geo.distance(a, b) > gapMeters {
            return true
        }
        return false
    }
}

/// Converts between the three container kinds (gpsbabel's `transform`):
/// e.g. turn a route into a track for devices that only accept tracks.
public struct TransformFilter: Filter {
    public static let id = "transform"
    public static let displayName = "Transform data type"

    public enum Kind: String, Sendable {
        case routesToTracks = "rte2trk"
        case tracksToRoutes = "trk2rte"
        case waypointsToRoute = "wpt2rte"
        case routesToWaypoints = "rte2wpt"
        case tracksToWaypoints = "trk2wpt"
    }

    public var kind: Kind
    /// Remove the source containers after converting (gpsbabel's `del`).
    public var deleteSource: Bool

    public init(kind: Kind, deleteSource: Bool = true) {
        self.kind = kind
        self.deleteSource = deleteSource
    }

    public func apply(to document: GPSDocument) -> GPSDocument {
        var doc = document
        switch kind {
        case .routesToTracks:
            doc.tracks += document.routes.map {
                Track(name: $0.name, description: $0.description,
                      segments: [TrackSegment(points: $0.points)])
            }
            if deleteSource { doc.routes = [] }
        case .tracksToRoutes:
            doc.routes += document.tracks.map {
                Route(name: $0.name, description: $0.description, points: $0.points)
            }
            if deleteSource { doc.tracks = [] }
        case .waypointsToRoute:
            doc.routes.append(Route(name: "Route", points: document.waypoints))
            if deleteSource { doc.waypoints = [] }
        case .routesToWaypoints:
            doc.waypoints += document.routes.flatMap(\.points)
            if deleteSource { doc.routes = [] }
        case .tracksToWaypoints:
            doc.waypoints += document.tracks.flatMap(\.points)
            if deleteSource { doc.tracks = [] }
        }
        return doc
    }
}
