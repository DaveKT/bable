import Foundation

public struct FileFormat: Sendable, Equatable, Identifiable {
    public let id: String
    public let displayName: String
    public let fileExtensions: [String]
    public let canRead: Bool
    public let canWrite: Bool

    public init(id: String, displayName: String, fileExtensions: [String], canRead: Bool, canWrite: Bool) {
        self.id = id
        self.displayName = displayName
        self.fileExtensions = fileExtensions
        self.canRead = canRead
        self.canWrite = canWrite
    }
}

public protocol FormatReader: Sendable {
    static var format: FileFormat { get }
    func read(_ data: Data) throws -> GPSDocument
}

public protocol FormatWriter: Sendable {
    static var format: FileFormat { get }
    func write(_ document: GPSDocument) throws -> Data
}

public enum FormatError: Error, LocalizedError, Equatable {
    case unknownFormat(String)
    case notReadable(String)
    case notWritable(String)
    case malformed(String)

    public var errorDescription: String? {
        switch self {
        case .unknownFormat(let hint): "Unknown format: \(hint)"
        case .notReadable(let id): "Format '\(id)' does not support reading"
        case .notWritable(let id): "Format '\(id)' does not support writing"
        case .malformed(let detail): "Malformed input: \(detail)"
        }
    }
}

/// Central registry: everything the app or CLI needs to enumerate and
/// dispatch formats. Adding a format means adding one entry here.
public enum FormatRegistry {
    public static let all: [FileFormat] = [
        GPXFormat.format, KMLFormat.format, KMZFormat.format,
        TCXFormat.format, FITFormat.format, CSVFormat.format, NMEAFormat.format,
    ]

    public static var readable: [FileFormat] { all.filter(\.canRead) }
    public static var writable: [FileFormat] { all.filter(\.canWrite) }

    public static func format(forID id: String) -> FileFormat? {
        all.first { $0.id == id }
    }

    public static func format(forExtension ext: String) -> FileFormat? {
        let lower = ext.lowercased()
        return all.first { $0.fileExtensions.contains(lower) }
    }

    public static func format(forPath path: String) -> FileFormat? {
        format(forExtension: (path as NSString).pathExtension)
    }

    public static func reader(for id: String) throws -> any FormatReader {
        switch id {
        case GPXFormat.format.id: GPXFormat()
        case KMLFormat.format.id: KMLFormat()
        case KMZFormat.format.id: KMZFormat()
        case TCXFormat.format.id: TCXFormat()
        case FITFormat.format.id: FITFormat()
        case CSVFormat.format.id: CSVFormat()
        case NMEAFormat.format.id: NMEAFormat()
        default: throw FormatError.unknownFormat(id)
        }
    }

    public static func writer(for id: String) throws -> any FormatWriter {
        switch id {
        case GPXFormat.format.id: GPXFormat()
        case KMLFormat.format.id: KMLFormat()
        case KMZFormat.format.id: KMZFormat()
        case TCXFormat.format.id: TCXFormat()
        case CSVFormat.format.id: CSVFormat()
        default: throw FormatError.notWritable(id)
        }
    }

    /// One-call convenience used by both the CLI and the app.
    public static func read(from url: URL, formatID: String? = nil) throws -> GPSDocument {
        let id = formatID ?? format(forPath: url.path)?.id
        guard let id else { throw FormatError.unknownFormat(url.lastPathComponent) }
        guard format(forID: id)?.canRead == true else { throw FormatError.notReadable(id) }
        return try reader(for: id).read(try Data(contentsOf: url))
    }

    public static func write(_ document: GPSDocument, to url: URL, formatID: String? = nil) throws {
        let id = formatID ?? format(forPath: url.path)?.id
        guard let id else { throw FormatError.unknownFormat(url.lastPathComponent) }
        try writer(for: id).write(document).write(to: url)
    }
}
