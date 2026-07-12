import SwiftUI

/// The Bable Help window: topic list on the left, explanation on the right.
struct HelpView: View {
    @State private var selection: HelpTopic? = HelpContent.general

    var body: some View {
        NavigationSplitView {
            List(selection: $selection) {
                Section {
                    NavigationLink(value: HelpContent.general) {
                        Label(HelpContent.general.title, systemImage: "questionmark.circle")
                    }
                }
                Section("Filters") {
                    ForEach(FilterConfig.Kind.allCases) { kind in
                        let topic = HelpContent.topic(for: kind)
                        NavigationLink(value: topic) {
                            Text(topic.title)
                        }
                    }
                }
            }
            .navigationSplitViewColumnWidth(min: 180, ideal: 210)
        } detail: {
            if let topic = selection {
                HelpDetailView(topic: topic)
            } else {
                Text("Select a topic")
                    .foregroundStyle(.secondary)
            }
        }
        .frame(minWidth: 620, minHeight: 420)
        .navigationTitle("Bable Help")
    }
}

private struct HelpDetailView: View {
    let topic: HelpTopic

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text(topic.title)
                    .font(.title.weight(.semibold))
                Text(topic.summary)
                    .font(.title3)
                    .foregroundStyle(.secondary)
                Divider()
                ForEach(Array(topic.body.enumerated()), id: \.offset) { _, section in
                    VStack(alignment: .leading, spacing: 5) {
                        if let heading = section.heading {
                            Text(heading)
                                .font(.headline)
                        }
                        if section.heading == "Command line" {
                            Text(section.text)
                                .font(.system(.body, design: .monospaced))
                                .padding(10)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(.quaternary.opacity(0.5),
                                            in: RoundedRectangle(cornerRadius: 6))
                                .textSelection(.enabled)
                        } else {
                            Text(section.text)
                                .textSelection(.enabled)
                        }
                    }
                }
            }
            .padding(24)
            .frame(maxWidth: 560, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}
