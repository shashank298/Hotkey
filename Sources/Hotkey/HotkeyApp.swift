import SwiftUI
import AppKit

@main
@MainActor
struct HotkeyApp: App {
    @NSApplicationDelegateAdaptor(HotkeyDelegate.self) private var delegate
    var body: some Scene {
        MenuBarExtra {
            HotkeyMenu(model: delegate.model)
        } label: {
            // Native text keeps the same brand mark readable in light and dark menu bars.
            Text("⌘ H")
                .accessibilityLabel("Hotkey")
        }
    }
}

@MainActor
private final class HotkeyDelegate: NSObject, NSApplicationDelegate {
    lazy var model = HotkeyModel()

    func applicationDidFinishLaunching(_ notification: Notification) {
        model.presentFirstLaunch()
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        model.showSettings()
        return false
    }
}

@MainActor
private struct HotkeyMenu: View {
    @ObservedObject var model: HotkeyModel

    var body: some View {
        Button("Shortcuts…") { model.showSettings() }
        Button("Keyboard Map") { model.showMap() }
        Button("Permissions…") { model.showPermissions() }
        if let message = model.message {
            Divider()
            Text(message).font(.caption)
        }
        Divider()
        Button("Quit Hotkey") { NSApplication.shared.terminate(nil) }
    }
}
