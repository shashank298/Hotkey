import SwiftUI
import AppKit

@main
@MainActor
struct HotkeyApp: App {
    @StateObject private var model = HotkeyModel()
    var body: some Scene {
        MenuBarExtra {
            Button("Shortcuts…") { model.showSettings() }
            Button("Keyboard Map") { model.showMap() }
            Button("Permissions…") { model.showPermissions() }
            if let message = model.message {
                Divider()
                Text(message).font(.caption)
            }
            Divider()
            Button("Quit Hotkey") { NSApplication.shared.terminate(nil) }
        } label: {
            // Native text keeps the same brand mark readable in light and dark menu bars.
            Text("⌘ H")
                .accessibilityLabel("Hotkey")
        }
    }
}
