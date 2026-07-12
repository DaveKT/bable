import BableCore
import MapKit
import SwiftUI

/// Read-only MapKit preview of the (filtered) document: tracks and routes
/// as polylines, waypoints as markers.
struct MapPreview: View {
    let document: GPSDocument

    /// Cap rendered geometry so huge logs stay responsive.
    private static let maxLinePoints = 4_000
    private static let maxMarkers = 200

    var body: some View {
        Map(initialPosition: position) {
            ForEach(Array(lines.enumerated()), id: \.offset) { _, coords in
                MapPolyline(coordinates: coords)
                    .stroke(.blue, lineWidth: 3)
            }
            ForEach(Array(markers.prefix(Self.maxMarkers).enumerated()), id: \.offset) { i, wpt in
                Marker(wpt.name ?? "Waypoint \(i + 1)",
                       coordinate: CLLocationCoordinate2D(latitude: wpt.latitude,
                                                          longitude: wpt.longitude))
            }
        }
        .id(mapIdentity)
    }

    /// Rebuild the map (and its camera) when the geometry changes shape.
    private var mapIdentity: String {
        "\(document.allPoints.count)-\(document.tracks.count)-\(document.waypoints.count)"
    }

    private var markers: [Waypoint] { document.waypoints }

    private var lines: [[CLLocationCoordinate2D]] {
        let paths = document.tracks.flatMap(\.segments).map(\.points)
            + document.routes.map(\.points)
        let total = paths.reduce(0) { $0 + $1.count }
        let stride = max(1, total / Self.maxLinePoints)
        return paths.compactMap { points in
            guard points.count > 1 else { return nil }
            var sampled: [CLLocationCoordinate2D] = []
            for (i, p) in points.enumerated() where i % stride == 0 || i == points.count - 1 {
                sampled.append(CLLocationCoordinate2D(latitude: p.latitude, longitude: p.longitude))
            }
            return sampled
        }
    }

    private var position: MapCameraPosition {
        guard let b = document.bounds else { return .automatic }
        let center = CLLocationCoordinate2D(
            latitude: (b.minLat + b.maxLat) / 2,
            longitude: (b.minLon + b.maxLon) / 2)
        let span = MKCoordinateSpan(
            latitudeDelta: max((b.maxLat - b.minLat) * 1.4, 0.005),
            longitudeDelta: max((b.maxLon - b.minLon) * 1.4, 0.005))
        return .region(MKCoordinateRegion(center: center, span: span))
    }
}
