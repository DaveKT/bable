import BableCore
import SwiftUI

/// Editable, reorderable list of filter steps.
struct FilterChainView: View {
    @Binding var filters: [FilterConfig]
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("Filters")
                    .font(.headline)
                Button {
                    openWindow(id: "help")
                } label: {
                    Image(systemName: "questionmark.circle")
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.borderless)
                .help("What does each filter do? (⌘?)")
                Spacer()
                Menu {
                    ForEach(FilterConfig.Kind.allCases) { kind in
                        Button(kind.displayName) {
                            filters.append(defaultConfig(for: kind))
                        }
                    }
                } label: {
                    Label("Add", systemImage: "plus")
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
            }
            .padding([.horizontal, .top])

            if filters.isEmpty {
                Text("No filters — output matches input.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .padding()
                Spacer()
            } else {
                List {
                    ForEach($filters) { $config in
                        FilterRow(config: $config) {
                            filters.removeAll { $0.id == config.id }
                        }
                    }
                    .onMove { from, to in
                        filters.move(fromOffsets: from, toOffset: to)
                    }
                }
                .listStyle(.inset)
                .scrollContentBackground(.hidden)
            }
        }
    }

    /// Sensible starting parameters so a freshly added filter does something.
    private func defaultConfig(for kind: FilterConfig.Kind) -> FilterConfig {
        var config = FilterConfig(kind: kind)
        switch kind {
        case .simplify: config.value1 = 10           // 10 m error
        case .interpolate: config.value1 = 50        // fill gaps > 50 m
        case .split: config.value1 = 3600            // 1 h gap
        case .radius: config.value3 = 1000           // 1 km
        default: break
        }
        return config
    }
}

private struct FilterRow: View {
    @Binding var config: FilterConfig
    var onDelete: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Image(systemName: "line.3.horizontal")
                    .foregroundStyle(.tertiary)
                Text(config.kind.displayName)
                    .font(.subheadline.weight(.medium))
                Spacer()
                Button(role: .destructive, action: onDelete) {
                    Image(systemName: "trash")
                }
                .buttonStyle(.borderless)
            }
            parameters
        }
        .padding(.vertical, 4)
    }

    @ViewBuilder
    private var parameters: some View {
        switch config.kind {
        case .dedupe:
            numberField("Tolerance (m)", $config.value1)
        case .simplify:
            Picker("Mode", selection: $config.useCount) {
                Text("Max error (m)").tag(false)
                Text("Point budget").tag(true)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            if config.useCount {
                HStack {
                    Text("Keep at most")
                    TextField("Count", value: $config.count, format: .number)
                        .frame(width: 70)
                    Text("points")
                }
                .font(.caption)
            } else {
                numberField("Max error (m)", $config.value1)
            }
        case .interpolate:
            numberField("Max spacing (m)", $config.value1)
            numberField("Max time gap (s)", $config.value2)
        case .radius:
            numberField("Latitude", $config.value1)
            numberField("Longitude", $config.value2)
            numberField("Radius (m)", $config.value3)
            Toggle("Exclude instead of keep", isOn: $config.exclude)
                .font(.caption)
        case .bbox:
            numberField("Min lat", $config.value1)
            numberField("Min lon", $config.value2)
            numberField("Max lat", $config.boxMaxLat)
            numberField("Max lon", $config.boxMaxLon)
            Toggle("Exclude instead of keep", isOn: $config.exclude)
                .font(.caption)
        case .reverse:
            Text("Reverses direction; timestamps are removed.")
                .font(.caption)
                .foregroundStyle(.secondary)
        case .sort:
            Picker("Sort by", selection: $config.sortByTime) {
                Text("Name").tag(false)
                Text("Time").tag(true)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
        case .merge:
            Toggle("Flatten into one segment (sorts by time)", isOn: $config.flatten)
                .font(.caption)
        case .split:
            numberField("Time gap (s)", $config.value1)
            numberField("Distance gap (m)", $config.value2)
        case .transform:
            Picker("Conversion", selection: $config.transformKind) {
                Text("Routes → Tracks").tag(TransformFilter.Kind.routesToTracks)
                Text("Tracks → Routes").tag(TransformFilter.Kind.tracksToRoutes)
                Text("Waypoints → Route").tag(TransformFilter.Kind.waypointsToRoute)
                Text("Routes → Waypoints").tag(TransformFilter.Kind.routesToWaypoints)
                Text("Tracks → Waypoints").tag(TransformFilter.Kind.tracksToWaypoints)
            }
            .labelsHidden()
        }
    }

    private func numberField(_ label: String, _ value: Binding<Double>) -> some View {
        HStack {
            Text(label)
            Spacer()
            TextField(label, value: value, format: .number)
                .multilineTextAlignment(.trailing)
                .frame(width: 90)
        }
        .font(.caption)
    }
}
