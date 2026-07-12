import BableCore
import Foundation
import SwiftUI
import UniformTypeIdentifiers

/// UI-facing filter configuration: an editable, reorderable row that
/// builds a BableCore filter on demand.
struct FilterConfig: Identifiable, Equatable {
    enum Kind: String, CaseIterable, Identifiable {
        case dedupe, simplify, interpolate, radius, bbox, reverse, sort, merge, split, transform
        var id: String { rawValue }

        var displayName: String {
            switch self {
            case .dedupe: "Remove duplicates"
            case .simplify: "Simplify"
            case .interpolate: "Interpolate gaps"
            case .radius: "Keep within radius"
            case .bbox: "Keep within box"
            case .reverse: "Reverse"
            case .sort: "Sort waypoints"
            case .merge: "Merge tracks"
            case .split: "Split at gaps"
            case .transform: "Convert type"
            }
        }
    }

    let id = UUID()
    var kind: Kind

    // Union of parameters across kinds; each kind reads the ones it uses.
    var value1: Double = 0     // tolerance / error / distance / lat / gap seconds
    var value2: Double = 0     // lon / max seconds
    var value3: Double = 0     // radius meters
    var count: Int = 100       // simplify point budget
    var useCount = false       // simplify: count vs error
    var exclude = false        // radius/bbox
    var flatten = false        // merge
    var boxMaxLat: Double = 0
    var boxMaxLon: Double = 0
    var sortByTime = false
    var transformKind: TransformFilter.Kind = .routesToTracks

    func build() -> any Filter {
        switch kind {
        case .dedupe:
            return DedupeFilter(tolerance: value1)
        case .simplify:
            return SimplifyFilter(target: useCount ? .maxPoints(max(count, 2)) : .maxError(max(value1, 0.1)))
        case .interpolate:
            return InterpolateFilter(
                maxDistance: value1 > 0 ? value1 : nil,
                maxSeconds: value2 > 0 ? value2 : nil)
        case .radius:
            return RadiusFilter(latitude: value1, longitude: value2,
                                radiusMeters: value3, exclude: exclude)
        case .bbox:
            return BoundingBoxFilter(minLat: value1, minLon: value2,
                                     maxLat: boxMaxLat, maxLon: boxMaxLon, exclude: exclude)
        case .reverse:
            return ReverseFilter()
        case .sort:
            return SortFilter(key: sortByTime ? .time : .name)
        case .merge:
            return MergeTracksFilter(flatten: flatten)
        case .split:
            return SplitTracksFilter(
                gapSeconds: value1 > 0 ? value1 : nil,
                gapMeters: value2 > 0 ? value2 : nil)
        case .transform:
            return TransformFilter(kind: transformKind)
        }
    }
}

@Observable
final class AppModel {
    var sourceURL: URL?
    var original: GPSDocument?
    var filters: [FilterConfig] = []
    var loadError: String?

    /// The document with the current filter chain applied.
    var filtered: GPSDocument? {
        guard let original else { return nil }
        return FilterChain(filters.map { $0.build() }).apply(to: original)
    }

    func load(url: URL) {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        do {
            original = try FormatRegistry.read(from: url)
            sourceURL = url
            loadError = nil
        } catch {
            loadError = (error as? FormatError)?.errorDescription ?? error.localizedDescription
        }
    }

    func clear() {
        sourceURL = nil
        original = nil
        filters = []
        loadError = nil
    }

    static let importableTypes: [UTType] = FormatRegistry.readable
        .flatMap(\.fileExtensions)
        .compactMap { UTType(filenameExtension: $0) }
}

func summaryLine(for doc: GPSDocument) -> String {
    let trackPoints = doc.tracks.flatMap(\.points).count
    var parts: [String] = []
    if !doc.waypoints.isEmpty { parts.append("\(doc.waypoints.count) waypoints") }
    if !doc.routes.isEmpty { parts.append("\(doc.routes.count) routes") }
    if !doc.tracks.isEmpty { parts.append("\(doc.tracks.count) tracks (\(trackPoints) pts)") }
    return parts.isEmpty ? "empty" : parts.joined(separator: " · ")
}
