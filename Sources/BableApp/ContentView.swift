import BableCore
import SwiftUI
import UniformTypeIdentifiers

struct ContentView: View {
    @State private var model = AppModel()
    @State private var showImporter = false

    var body: some View {
        Group {
            if model.original != nil {
                LoadedView(model: model)
            } else {
                DropZoneView(model: model, showImporter: $showImporter)
            }
        }
        .frame(minWidth: 760, minHeight: 480)
        .fileImporter(
            isPresented: $showImporter,
            allowedContentTypes: AppModel.importableTypes
        ) { result in
            if case .success(let url) = result { model.load(url: url) }
        }
    }
}

// MARK: - Drop zone

struct DropZoneView: View {
    var model: AppModel
    @Binding var showImporter: Bool
    @State private var isTargeted = false

    var body: some View {
        VStack(spacing: 16) {
            Image(systemName: "point.topleft.down.to.point.bottomright.curvepath.fill")
                .font(.system(size: 56))
                .foregroundStyle(isTargeted ? Color.accentColor : .secondary)
            Text("Drop a GPS file here")
                .font(.title2)
            Text("GPX · KML · KMZ · TCX · FIT · CSV · NMEA")
                .font(.callout)
                .foregroundStyle(.secondary)
            Button("Open File…") { showImporter = true }
                .keyboardShortcut("o")
            if let error = model.loadError {
                Label(error, systemImage: "exclamationmark.triangle.fill")
                    .foregroundStyle(.red)
                    .textSelection(.enabled)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(
            RoundedRectangle(cornerRadius: 16)
                .strokeBorder(style: StrokeStyle(lineWidth: 2, dash: [8]))
                .foregroundStyle(isTargeted ? Color.accentColor : Color.secondary.opacity(0.4))
                .padding(24)
        )
        .onDrop(of: [.fileURL], isTargeted: $isTargeted) { providers in
            guard let provider = providers.first else { return false }
            _ = provider.loadObject(ofClass: URL.self) { url, _ in
                if let url {
                    Task { @MainActor in model.load(url: url) }
                }
            }
            return true
        }
    }
}

// MARK: - Loaded document

struct LoadedView: View {
    @Bindable var model: AppModel
    @State private var exporting = false
    @State private var exportDocument: ExportDocument?
    @State private var exportType: UTType = .init(filenameExtension: "gpx")!
    @State private var exportFormatID = "gpx"
    @State private var exportError: String?

    var body: some View {
        HSplitView {
            sidebar
                .frame(minWidth: 320, idealWidth: 360, maxWidth: 480)
            MapPreview(document: model.filtered ?? GPSDocument())
                .frame(minWidth: 320, maxWidth: .infinity, maxHeight: .infinity)
        }
        .toolbar {
            ToolbarItem(placement: .navigation) {
                Button {
                    model.clear()
                } label: {
                    Label("Close file", systemImage: "xmark.circle")
                }
                .help("Close this file")
            }
        }
        .fileExporter(
            isPresented: $exporting,
            document: exportDocument,
            contentType: exportType,
            defaultFilename: defaultExportName
        ) { result in
            if case .failure(let error) = result {
                exportError = error.localizedDescription
            }
        }
    }

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 6) {
                Text(model.sourceURL?.lastPathComponent ?? "Untitled")
                    .font(.headline)
                if let doc = model.original {
                    Text("Loaded: \(summaryLine(for: doc))")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                if let doc = model.filtered, !model.filters.isEmpty {
                    Text("After filters: \(summaryLine(for: doc))")
                        .font(.caption)
                        .foregroundStyle(Color.accentColor)
                }
                if let range = model.filtered?.timeRange {
                    Text("\(range.lowerBound.formatted()) – \(range.upperBound.formatted())")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
            .padding()

            Divider()

            FilterChainView(filters: $model.filters)

            Divider()

            HStack {
                Picker("Format", selection: $exportFormatID) {
                    ForEach(FormatRegistry.writable) { format in
                        Text(format.displayName).tag(format.id)
                    }
                }
                .labelsHidden()
                Button("Export…") { export() }
                    .keyboardShortcut("e")
                    .buttonStyle(.borderedProminent)
                    .disabled(model.filtered?.isEmpty ?? true)
            }
            .padding()

            if let exportError {
                Text(exportError)
                    .font(.caption)
                    .foregroundStyle(.red)
                    .padding(.horizontal)
            }
        }
    }

    private var defaultExportName: String {
        let base = model.sourceURL?.deletingPathExtension().lastPathComponent ?? "converted"
        let ext = FormatRegistry.format(forID: exportFormatID)?.fileExtensions.first ?? "gpx"
        return "\(base).\(ext)"
    }

    private func export() {
        guard let doc = model.filtered else { return }
        do {
            let data = try FormatRegistry.writer(for: exportFormatID).write(doc)
            let ext = FormatRegistry.format(forID: exportFormatID)?.fileExtensions.first ?? "gpx"
            exportDocument = ExportDocument(data: data)
            exportType = UTType(filenameExtension: ext) ?? .data
            exportError = nil
            exporting = true
        } catch {
            exportError = (error as? FormatError)?.errorDescription ?? error.localizedDescription
        }
    }
}
