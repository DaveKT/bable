import BableCore
import SwiftUI
import UniformTypeIdentifiers

/// Wraps encoded output bytes for SwiftUI's fileExporter (kept
/// platform-neutral so the same flow works on iOS later).
struct ExportDocument: FileDocument {
    static let readableContentTypes: [UTType] = []
    static let writableContentTypes: [UTType] =
        FormatRegistry.writable
            .flatMap(\.fileExtensions)
            .compactMap { UTType(filenameExtension: $0) }

    var data: Data

    init(data: Data) {
        self.data = data
    }

    init(configuration: ReadConfiguration) throws {
        data = configuration.file.regularFileContents ?? Data()
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}
