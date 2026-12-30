import SwiftUI
import AppKit
import Carbon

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
        // Read the launch event here, before AppKit finishes dispatching it.
        let event = NSAppleEventManager.shared().currentAppleEvent
        let source = event?.paramDescriptor(forKeyword: AEKeyword(keyAEPropData))?.enumCodeValue
        let login = event?.eventID == AEEventID(kAEOpenApplication)
            && source == OSType(keyAELaunchedAsLogInItem)
        model.launch(atLogin: login)
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        model.launch(atLogin: false)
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
