import SwiftUI
import AppKit

@main
@MainActor
struct HotkeyApp: App {
    @StateObject private var model = HotkeyModel()
    var body: some Scene {
        MenuBarExtra("Hotkey", systemImage: "command") {
            Button("Shortcuts…") { model.showSettings() }
            Button("Keyboard Map") { model.showMap() }
            if let message = model.message {
                Divider()
                Text(message).font(.caption)
            }
            Divider()
            Button("Quit Hotkey") { NSApplication.shared.terminate(nil) }
        }
    }
}
