import AppKit
import Bindings

@MainActor
enum ShortcutConfirmation {
    // Call on Save after duplicate validation, before registration or persistence.
    static func allowSave(key: String, modifiers: NSEvent.ModifierFlags) -> Bool {
        let flags = modifiers.intersection([.command, .shift, .control, .option, .function])
        guard flags == .command || flags == [.command, .shift],
              let warning = ShortcutWarning(key: key, shift: flags.contains(.shift))
        else { return true }

        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = "\(warning.combination) is commonly used for \(warning.command)"
        alert.informativeText = "Assigning this shortcut globally may prevent \(warning.command) from working in other apps."
        alert.addButton(withTitle: "Choose Another Shortcut")
        alert.addButton(withTitle: "Use Anyway")
        alert.buttons[0].keyEquivalent = "\r"
        return alert.runModal() == .alertSecondButtonReturn
    }
}
