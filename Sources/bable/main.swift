import BableCore
import Foundation

// bable CLI — argument style intentionally mirrors gpsbabel so existing
// muscle memory and scripts port over:
//   bable -i gpx -f in.gpx -x simplify,error=10 -o kml -F out.kml
// Format flags are optional when the file extension is unambiguous.

func usage() -> Never {
    let readers = FormatRegistry.readable.map(\.id).joined(separator: ", ")
    let writers = FormatRegistry.writable.map(\.id).joined(separator: ", ")
    print("""
    usage: bable [-i informat] -f infile [-x filter[,opt=val...]]... [-o outformat] -F outfile
           bable -f in.gpx -F out.kml            (formats inferred from extensions)
           bable formats                          list supported formats

    input formats:  \(readers)
    output formats: \(writers)

    filters:
      dedupe[,tolerance=M][,time]      drop consecutive duplicate points
      simplify,count=N | error=M       Douglas-Peucker track simplification
      interpolate,distance=M | time=S  fill gaps with synthetic points
      radius,lat=L,lon=L,distance=M[,exclude]
      bbox,minlat=..,minlon=..,maxlat=..,maxlon=..[,exclude]
      reverse                          reverse tracks/routes (drops times)
      sort,name | sort,time            sort waypoints
      merge[,flatten]                  merge all tracks into one
      split[,time=S][,distance=M]      split tracks at gaps
      transform,rte2trk|trk2rte|wpt2rte|rte2wpt|trk2wpt[,keep]
    """)
    exit(64)
}

func fail(_ message: String) -> Never {
    FileHandle.standardError.write(Data("bable: \(message)\n".utf8))
    exit(1)
}

func parseFilter(_ spec: String) throws -> any Filter {
    var parts = spec.split(separator: ",").map(String.init)
    let name = parts.removeFirst()
    var options: [String: String] = [:]
    for part in parts {
        if let eq = part.firstIndex(of: "=") {
            options[String(part[..<eq]).lowercased()] = String(part[part.index(after: eq)...])
        } else {
            options[part.lowercased()] = "true"
        }
    }
    func double(_ key: String) -> Double? { options[key].flatMap(Double.init) }
    func flag(_ key: String) -> Bool { options[key] == "true" }

    switch name {
    case "dedupe":
        return DedupeFilter(tolerance: double("tolerance") ?? 0, byTime: flag("time"))
    case "simplify":
        if let n = options["count"].flatMap(Int.init) {
            return SimplifyFilter(target: .maxPoints(n))
        }
        if let e = double("error") {
            return SimplifyFilter(target: .maxError(e))
        }
        throw FormatError.malformed("simplify needs count=N or error=METERS")
    case "interpolate":
        let f = InterpolateFilter(maxDistance: double("distance"), maxSeconds: double("time"))
        if f.maxDistance == nil && f.maxSeconds == nil {
            throw FormatError.malformed("interpolate needs distance=M or time=S")
        }
        return f
    case "radius":
        guard let lat = double("lat"), let lon = double("lon"), let d = double("distance") else {
            throw FormatError.malformed("radius needs lat=, lon=, distance=")
        }
        return RadiusFilter(latitude: lat, longitude: lon, radiusMeters: d, exclude: flag("exclude"))
    case "bbox":
        guard let a = double("minlat"), let b = double("minlon"),
              let c = double("maxlat"), let d = double("maxlon") else {
            throw FormatError.malformed("bbox needs minlat=, minlon=, maxlat=, maxlon=")
        }
        return BoundingBoxFilter(minLat: a, minLon: b, maxLat: c, maxLon: d, exclude: flag("exclude"))
    case "reverse":
        return ReverseFilter()
    case "sort":
        return SortFilter(key: flag("time") ? .time : .name)
    case "merge":
        return MergeTracksFilter(flatten: flag("flatten"))
    case "split":
        return SplitTracksFilter(gapSeconds: double("time"), gapMeters: double("distance"))
    case "transform":
        guard let kind = transformKinds.first(where: { options[$0.rawValue] == "true" }) else {
            throw FormatError.malformed("transform needs one of rte2trk, trk2rte, wpt2rte, rte2wpt, trk2wpt")
        }
        return TransformFilter(kind: kind, deleteSource: !flag("keep"))
    default:
        throw FormatError.malformed("unknown filter '\(name)'")
    }
}

let transformKinds: [TransformFilter.Kind] =
    [.routesToTracks, .tracksToRoutes, .waypointsToRoute, .routesToWaypoints, .tracksToWaypoints]

// MARK: - Argument parsing

var arguments = Array(CommandLine.arguments.dropFirst())
if arguments.isEmpty || arguments == ["-h"] || arguments == ["--help"] { usage() }

if arguments == ["formats"] {
    for f in FormatRegistry.all {
        let caps = [f.canRead ? "read" : nil, f.canWrite ? "write" : nil]
            .compactMap(\.self).joined(separator: "/")
        print("\(f.id.padding(toLength: 6, withPad: " ", startingAt: 0)) \(caps.padding(toLength: 10, withPad: " ", startingAt: 0)) \(f.displayName) (.\(f.fileExtensions.joined(separator: ", .")))")
    }
    exit(0)
}

var inputFormat: String?
var outputFormat: String?
var inputPath: String?
var outputPath: String?
var filterSpecs: [String] = []

var index = 0
while index < arguments.count {
    let arg = arguments[index]
    func value() -> String {
        index += 1
        guard index < arguments.count else { fail("\(arg) needs a value") }
        return arguments[index]
    }
    switch arg {
    case "-i": inputFormat = value()
    case "-o": outputFormat = value()
    case "-f": inputPath = value()
    case "-F": outputPath = value()
    case "-x": filterSpecs.append(value())
    default: fail("unknown argument '\(arg)' (try bable --help)")
    }
    index += 1
}

guard let inputPath else { fail("no input file (-f)") }

do {
    let inputURL = URL(fileURLWithPath: inputPath)
    var document = try FormatRegistry.read(from: inputURL, formatID: inputFormat)

    let chain = FilterChain(try filterSpecs.map(parseFilter))
    document = chain.apply(to: document)

    let waypointCount = document.waypoints.count
    let trackPointCount = document.tracks.flatMap(\.points).count
    let summary = "\(waypointCount) waypoints, \(document.routes.count) routes, \(document.tracks.count) tracks (\(trackPointCount) points)"

    if let outputPath {
        let outputURL = URL(fileURLWithPath: outputPath)
        try FormatRegistry.write(document, to: outputURL, formatID: outputFormat)
        print("\(inputURL.lastPathComponent) -> \(outputURL.lastPathComponent): \(summary)")
    } else {
        print(summary)
    }
} catch let error as FormatError {
    fail(error.errorDescription ?? "\(error)")
} catch {
    fail("\(error.localizedDescription)")
}
