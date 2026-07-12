import Foundation

/// A document-in, document-out processing step. Filters are pure value
/// transformations so chains compose trivially and the UI can preview
/// intermediate results.
public protocol Filter: Sendable {
    /// Stable identifier used by the CLI (`-x dedupe,...`) and for UI state.
    static var id: String { get }
    static var displayName: String { get }

    func apply(to document: GPSDocument) -> GPSDocument
}

/// An ordered chain of filters.
public struct FilterChain: Sendable {
    public var filters: [any Filter]

    public init(_ filters: [any Filter] = []) {
        self.filters = filters
    }

    public func apply(to document: GPSDocument) -> GPSDocument {
        filters.reduce(document) { $1.apply(to: $0) }
    }
}

/// Helpers for filters that operate point-by-point on every container.
extension GPSDocument {
    /// Applies a transform to every point list (waypoints, each route,
    /// each track segment) independently.
    func mappingPointLists(_ transform: ([Waypoint]) -> [Waypoint]) -> GPSDocument {
        var doc = self
        doc.waypoints = transform(waypoints)
        doc.routes = routes.map { route in
            var r = route
            r.points = transform(route.points)
            return r
        }
        doc.tracks = tracks.map { track in
            var t = track
            t.segments = track.segments.map { TrackSegment(points: transform($0.points)) }
            return t
        }
        return doc
    }

    /// Removes empty segments, routes, and tracks left behind by filters.
    func prunedEmpty() -> GPSDocument {
        var doc = self
        doc.routes = doc.routes.filter { !$0.points.isEmpty }
        doc.tracks = doc.tracks.compactMap { track in
            var t = track
            t.segments = track.segments.filter { !$0.points.isEmpty }
            return t.segments.isEmpty ? nil : t
        }
        return doc
    }
}
