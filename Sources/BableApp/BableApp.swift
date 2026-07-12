import SwiftUI

@main
struct BableApp: App {
    var body: some Scene {
        WindowGroup {
            ContentView()
        }
        .commands {
            HelpCommands()
        }

        Window("Bable Help", id: "help") {
            HelpView()
        }
    }
}

private struct HelpCommands: Commands {
    @Environment(\.openWindow) private var openWindow

    var body: some Commands {
        CommandGroup(replacing: .help) {
            Button("Bable Help") {
                openWindow(id: "help")
            }
            .keyboardShortcut("?")
        }
    }
}
