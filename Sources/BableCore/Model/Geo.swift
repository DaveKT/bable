import Foundation

/// Geodesic helpers shared by filters and formats.
public enum Geo {
    /// Mean earth radius in meters (IUGG).
    public static let earthRadius = 6_371_008.8

    /// Great-circle distance in meters between two points (haversine).
    public static func distance(
        lat1: Double, lon1: Double, lat2: Double, lon2: Double
    ) -> Double {
        let φ1 = lat1 * .pi / 180, φ2 = lat2 * .pi / 180
        let dφ = (lat2 - lat1) * .pi / 180
        let dλ = (lon2 - lon1) * .pi / 180
        let a = sin(dφ / 2) * sin(dφ / 2) + cos(φ1) * cos(φ2) * sin(dλ / 2) * sin(dλ / 2)
        return 2 * earthRadius * atan2(sqrt(a), sqrt(1 - a))
    }

    public static func distance(_ a: Waypoint, _ b: Waypoint) -> Double {
        distance(lat1: a.latitude, lon1: a.longitude, lat2: b.latitude, lon2: b.longitude)
    }

    /// Perpendicular distance in meters from `p` to the segment `a`–`b`,
    /// using a local equirectangular projection (accurate for the short
    /// segments track simplification deals with).
    public static func crossTrackDistance(of p: Waypoint, from a: Waypoint, to b: Waypoint) -> Double {
        let cosLat = cos(a.latitude * .pi / 180)
        let ax = 0.0, ay = 0.0
        let bx = (b.longitude - a.longitude) * cosLat
        let by = b.latitude - a.latitude
        let px = (p.longitude - a.longitude) * cosLat
        let py = p.latitude - a.latitude

        let lengthSquared = (bx - ax) * (bx - ax) + (by - ay) * (by - ay)
        var t = 0.0
        if lengthSquared > 0 {
            t = ((px - ax) * (bx - ax) + (py - ay) * (by - ay)) / lengthSquared
            t = min(1, max(0, t))
        }
        let cx = ax + t * (bx - ax), cy = ay + t * (by - ay)
        let degrees = sqrt((px - cx) * (px - cx) + (py - cy) * (py - cy))
        return degrees * .pi / 180 * earthRadius
    }
}
