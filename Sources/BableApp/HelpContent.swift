import Foundation

/// One help topic: either the general introduction or one filter.
struct HelpTopic: Identifiable, Hashable {
    let id: String
    let title: String
    let summary: String
    let body: [HelpSection]

    struct HelpSection: Hashable {
        let heading: String?
        let text: String
    }
}

enum HelpContent {
    static let general = HelpTopic(
        id: "general",
        title: "How filters work",
        summary: "Filters are cleanup steps applied to your file, in order, before export.",
        body: [
            .init(heading: nil, text: """
            When you open a file, Bable reads every waypoint, route, and track \
            into memory. Filters transform that data — the original file on disk \
            is never touched. Only what you Export is written.
            """),
            .init(heading: "The chain", text: """
            Filters run top to bottom, each one feeding the next. Add steps with \
            the ＋ Add button, drag rows to reorder, and remove them with the \
            trash icon. The sidebar counts ("After filters: …") and the map \
            preview update live as you edit, so you can see exactly what each \
            combination does before exporting.
            """),
            .init(heading: "Order matters", text: """
            "Remove duplicates" before "Simplify" gives the simplifier cleaner \
            input. "Interpolate" after "Simplify" would partially undo it. When \
            a result looks wrong, try reordering before changing parameters.
            """),
            .init(heading: "Command line", text: """
            Every filter is also available in the bable command-line tool with \
            the same behavior, using -x. Each filter topic in this help shows \
            its CLI form. Filters chain left to right: \
            bable -f in.gpx -x dedupe -x simplify,error=10 -F out.gpx
            """),
        ])

    /// Help for each filter, keyed by FilterConfig.Kind. A switch (not a
    /// dictionary) so adding a filter without help text fails to compile.
    static func topic(for kind: FilterConfig.Kind) -> HelpTopic {
        switch kind {
        case .dedupe:
            HelpTopic(
                id: kind.rawValue,
                title: kind.displayName,
                summary: "Drops consecutive points that repeat the previous position.",
                body: [
                    .init(heading: nil, text: """
                    GPS receivers often log identical or nearly identical points \
                    while you stand still, wait at a light, or when a recording \
                    is resumed. This filter walks each track, route, and the \
                    waypoint list, and removes any point that is within the \
                    tolerance distance of the point before it.
                    """),
                    .init(heading: "Parameters", text: """
                    Tolerance (m) — how close two consecutive points must be to \
                    count as duplicates. 0 removes only exact repeats; 5–10 m \
                    also collapses standing-still jitter.
                    """),
                    .init(heading: "Tip", text: """
                    Put this first in the chain: every later filter gets cleaner \
                    input and runs on fewer points.
                    """),
                    .init(heading: "Command line", text: "-x dedupe,tolerance=5"),
                ])
        case .simplify:
            HelpTopic(
                id: kind.rawValue,
                title: kind.displayName,
                summary: "Reduces the number of track points while keeping the shape.",
                body: [
                    .init(heading: nil, text: """
                    Uses the Douglas-Peucker algorithm: points whose removal \
                    barely changes the drawn line are discarded; corners and \
                    detours are kept. A 10,000-point ride typically shrinks by \
                    90% with no visible difference at normal zoom.
                    """),
                    .init(heading: "Parameters", text: """
                    Max error (m) — the most the simplified line may deviate \
                    from the original. 5–10 m is safe for hiking and cycling; \
                    larger values shrink harder.

                    Point budget — instead of an error target, keep at most N \
                    points (Bable finds the error level that fits). Use this \
                    for services or devices with hard point limits.
                    """),
                    .init(heading: "Tip", text: """
                    Simplification only affects tracks and routes; standalone \
                    waypoints are never removed.
                    """),
                    .init(heading: "Command line", text: "-x simplify,error=10   or   -x simplify,count=500"),
                ])
        case .interpolate:
            HelpTopic(
                id: kind.rawValue,
                title: kind.displayName,
                summary: "Fills gaps in tracks with evenly spaced synthetic points.",
                body: [
                    .init(heading: nil, text: """
                    Where consecutive track points are farther apart than the \
                    limits you set, new points are inserted along the straight \
                    line between them. Position, elevation, and time are all \
                    interpolated linearly.
                    """),
                    .init(heading: "Parameters", text: """
                    Max spacing (m) — no two points end up farther apart than \
                    this distance. Max time gap (s) — likewise for time. Set \
                    either or both; 0 disables that limit.
                    """),
                    .init(heading: "Tip", text: """
                    Useful before a radius or box filter, so a track that \
                    crosses the area with sparse points doesn't slip through, \
                    and for devices that expect densely sampled tracks.
                    """),
                    .init(heading: "Command line", text: "-x interpolate,distance=50   or   -x interpolate,time=10"),
                ])
        case .radius:
            HelpTopic(
                id: kind.rawValue,
                title: kind.displayName,
                summary: "Keeps only points within a distance of a center — or removes them.",
                body: [
                    .init(heading: nil, text: """
                    Measures the great-circle distance from every point to the \
                    center you give, and keeps points inside the radius. With \
                    "Exclude" switched on it does the opposite: points inside \
                    the radius are removed.
                    """),
                    .init(heading: "Parameters", text: """
                    Latitude / Longitude — the center, in decimal degrees \
                    (south and west are negative). Radius (m) — the distance. \
                    Exclude — invert the test.
                    """),
                    .init(heading: "Tip", text: """
                    Exclude mode is the privacy filter: center it on your home \
                    with a few hundred meters radius before sharing a track \
                    publicly. Tracks left empty are removed entirely.
                    """),
                    .init(heading: "Command line", text: "-x radius,lat=42.14,lon=-77.05,distance=1000[,exclude]"),
                ])
        case .bbox:
            HelpTopic(
                id: kind.rawValue,
                title: kind.displayName,
                summary: "Keeps only points inside a latitude/longitude rectangle.",
                body: [
                    .init(heading: nil, text: """
                    Like the radius filter, but the region is a rectangle \
                    aligned to latitude and longitude lines — handy when you \
                    know the map area you care about.
                    """),
                    .init(heading: "Parameters", text: """
                    Min/Max lat and Min/Max lon — the rectangle's corners in \
                    decimal degrees. Exclude — remove what's inside instead of \
                    keeping it.
                    """),
                    .init(heading: "Tip", text: """
                    Read the corner values straight from the map: the sidebar \
                    summary shows the loaded file's own bounds, which make a \
                    good starting point to tighten.
                    """),
                    .init(heading: "Command line", text: "-x bbox,minlat=42.0,minlon=-77.5,maxlat=42.5,maxlon=-76.5[,exclude]"),
                ])
        case .reverse:
            HelpTopic(
                id: kind.rawValue,
                title: kind.displayName,
                summary: "Flips the direction of every track and route.",
                body: [
                    .init(heading: nil, text: """
                    Point order is reversed in every route and track (and the \
                    segment order within each track), turning an A→B path into \
                    B→A. Useful for building a return route from an outbound \
                    recording.
                    """),
                    .init(heading: "Timestamps are removed", text: """
                    A reversed recording's times would claim you traveled the \
                    path backwards in time, so Bable drops per-point timestamps \
                    rather than exporting misleading data. Export before \
                    reversing if you need the original times.
                    """),
                    .init(heading: "Command line", text: "-x reverse"),
                ])
        case .sort:
            HelpTopic(
                id: kind.rawValue,
                title: kind.displayName,
                summary: "Sorts standalone waypoints by name or by time.",
                body: [
                    .init(heading: nil, text: """
                    Reorders the waypoint list only — tracks and routes keep \
                    their point order, which is part of their meaning. Name \
                    sorting is natural ("Camp 2" before "Camp 10"); time \
                    sorting puts undated waypoints last.
                    """),
                    .init(heading: "Command line", text: "-x sort,name   or   -x sort,time"),
                ])
        case .merge:
            HelpTopic(
                id: kind.rawValue,
                title: kind.displayName,
                summary: "Combines all tracks in the file into one.",
                body: [
                    .init(heading: nil, text: """
                    Recorders that auto-pause, multi-day trips, and files \
                    assembled from several sources all produce many small \
                    tracks. Merge joins them into a single track, keeping each \
                    original run as its own segment.
                    """),
                    .init(heading: "Flatten", text: """
                    Also joins the segments into one continuous line. When \
                    every point has a timestamp, points are sorted by time \
                    first, so out-of-order sources merge correctly.
                    """),
                    .init(heading: "Tip", text: """
                    Merge then Split (at gaps) is the standard recipe for \
                    re-cutting a messy recording into sensible per-outing \
                    tracks.
                    """),
                    .init(heading: "Command line", text: "-x merge[,flatten]"),
                ])
        case .split:
            HelpTopic(
                id: kind.rawValue,
                title: kind.displayName,
                summary: "Cuts tracks into separate tracks wherever there's a gap.",
                body: [
                    .init(heading: nil, text: """
                    Scans each track for jumps between consecutive points — in \
                    time, distance, or both — and starts a new track at every \
                    jump. Pieces are named "Name #1", "Name #2", … in order.
                    """),
                    .init(heading: "Parameters", text: """
                    Time gap (s) — split where the recording pauses longer than \
                    this (3600 = one hour separates outings nicely). Distance \
                    gap (m) — split where position jumps farther than this \
                    (catches drives between recording sites). 0 disables a \
                    limit.
                    """),
                    .init(heading: "Command line", text: "-x split,time=3600   or   -x split,distance=5000"),
                ])
        case .transform:
            HelpTopic(
                id: kind.rawValue,
                title: kind.displayName,
                summary: "Converts between waypoints, routes, and tracks.",
                body: [
                    .init(heading: nil, text: """
                    GPS data comes in three shapes: waypoints (independent \
                    named points), routes (an ordered plan), and tracks (a \
                    recorded path). Some apps and devices only accept one of \
                    them. This filter re-labels your data from one shape to \
                    another without changing the points themselves.
                    """),
                    .init(heading: "Conversions", text: """
                    Routes → Tracks and Tracks → Routes convert whole \
                    containers. Waypoints → Route strings the waypoint list \
                    into a route in its current order. Routes → Waypoints and \
                    Tracks → Waypoints break paths into standalone points.
                    """),
                    .init(heading: "Tip", text: """
                    The source data is replaced by the converted form. Combine \
                    with Simplify when turning a dense track into a route — \
                    routes want dozens of points, not thousands.
                    """),
                    .init(heading: "Command line", text: "-x transform,rte2trk   (also trk2rte, wpt2rte, rte2wpt, trk2wpt; add ,keep to keep the source)"),
                ])
        }
    }

    static let allTopics: [HelpTopic] =
        [general] + FilterConfig.Kind.allCases.map(topic(for:))
}
