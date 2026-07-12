import Foundation
import Testing
@testable import BableCore

/// Differential tests against the reference implementation: GPSBabel itself
/// (`brew install gpsbabel`). Skipped when the binary isn't on the machine.
///
/// The contract tested is interoperability, not byte equality: GPSBabel must
/// accept our output, and data that survives its round trip must match what
/// we wrote.
@Suite("GPSBabel oracle", .enabled(if: gpsbabelPath != nil))
struct GPSBabelOracleTests {
    @Test func gpxSurvivesGPSBabelRoundTrip() throws {
        let original = sampleDocument()
        let ours = try GPXFormat().write(original)

        let theirs = try runGPSBabel(input: ours, inFormat: "gpx", outFormat: "gpx")
        let parsed = try GPXFormat().read(theirs)

        #expect(parsed.waypoints.count == original.waypoints.count)
        #expect(parsed.tracks.flatMap(\.points).count == original.tracks.flatMap(\.points).count)
        assertSamePositions(parsed.allPoints.sorted { $0.latitude < $1.latitude },
                            original.allPoints.sorted { $0.latitude < $1.latitude })
    }

    @Test func gpsbabelReadsOurKML() throws {
        let original = sampleDocument()
        let kml = try KMLFormat().write(original)

        // KML back to GPX through gpsbabel, then into our model.
        let gpx = try runGPSBabel(input: kml, inFormat: "kml", outFormat: "gpx")
        let parsed = try GPXFormat().read(gpx)
        #expect(parsed.tracks.flatMap(\.points).count >= original.tracks.flatMap(\.points).count)
    }

    @Test func weReadGPSBabelKML() throws {
        let original = sampleDocument()
        let ours = try GPXFormat().write(original)

        let kml = try runGPSBabel(input: ours, inFormat: "gpx", outFormat: "kml")
        let parsed = try KMLFormat().read(kml)
        #expect(!parsed.allPoints.isEmpty)
        // Waypoint placemarks must survive with their names.
        #expect(parsed.waypoints.contains { $0.name == "Corning" })
    }

    /// The strongest FIT check available without hardware: decode a FIT file
    /// produced by the reference implementation.
    @Test func weDecodeGPSBabelFIT() throws {
        let original = sampleDocument()
        let ours = try GPXFormat().write(original)

        let fit = try runGPSBabel(input: ours, inFormat: "gpx", outFormat: "garmin_fit")
        let parsed = try FITFormat().read(fit)

        let originalTrack = original.tracks.flatMap(\.points)
        let decoded = parsed.tracks.flatMap(\.points)
        #expect(decoded.count == originalTrack.count)
        assertSamePositions(decoded, originalTrack)
        // FIT timestamps are whole seconds since the FIT epoch.
        #expect(decoded.first?.time == originalTrack.first?.time)
    }

    @Test func gpsbabelReadsOurTCX() throws {
        let original = sampleDocument()
        let tcx = try TCXFormat().write(original)

        let gpx = try runGPSBabel(input: tcx, inFormat: "gtrnctr", outFormat: "gpx")
        let parsed = try GPXFormat().read(gpx)
        #expect(parsed.tracks.flatMap(\.points).count == original.tracks.flatMap(\.points).count)
    }
}

// MARK: - Harness

let gpsbabelPath: String? = {
    for candidate in ["/opt/homebrew/bin/gpsbabel", "/usr/local/bin/gpsbabel", "/usr/bin/gpsbabel"] {
        if FileManager.default.isExecutableFile(atPath: candidate) { return candidate }
    }
    return nil
}()

func runGPSBabel(input: Data, inFormat: String, outFormat: String) throws -> Data {
    let dir = FileManager.default.temporaryDirectory
        .appendingPathComponent("bable-oracle-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: dir) }

    let inURL = dir.appendingPathComponent("in.\(inFormat)")
    let outURL = dir.appendingPathComponent("out.\(outFormat)")
    try input.write(to: inURL)

    let process = Process()
    process.executableURL = URL(fileURLWithPath: gpsbabelPath!)
    process.arguments = [
        "-w", "-r", "-t",
        "-i", inFormat, "-f", inURL.path,
        "-o", outFormat, "-F", outURL.path,
    ]
    let stderrPipe = Pipe()
    process.standardError = stderrPipe
    try process.run()
    process.waitUntilExit()
    guard process.terminationStatus == 0 else {
        let message = String(data: stderrPipe.fileHandleForReading.readDataToEndOfFile(),
                             encoding: .utf8) ?? ""
        throw FormatError.malformed("gpsbabel exited \(process.terminationStatus): \(message)")
    }
    return try Data(contentsOf: outURL)
}
