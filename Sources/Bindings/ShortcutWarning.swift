public struct ShortcutWarning: Equatable {
    public let combination: String
    public let command: String

    // Match the character on the active keyboard layout, not a US hardware key code.
    public init?(key: String, shift: Bool = false) {
        let shortcuts = [
            "a": "Select All", "c": "Copy", "x": "Cut", "v": "Paste",
            "z": "Undo", "s": "Save", "w": "Close Window", "q": "Quit",
            "f": "Find", "p": "Print", "o": "Open", "n": "New",
            "t": "New Tab", "m": "Minimize", "h": "Hide", ",": "Settings"
        ]
        let shifted = ["z": "Redo", "s": "Save As", "t": "Reopen Closed Tab"]
        guard let name = (shift ? shifted : shortcuts)[key.lowercased()] else { return nil }
        combination = (shift ? "⇧⌘" : "⌘") + key.uppercased()
        command = name
    }
}
