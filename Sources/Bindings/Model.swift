import Foundation

// Carbon virtual key codes and modifier masks. The label is presentation only.
public struct Chord: Hashable, Codable {
    public let code: UInt32
    public let modifiers: UInt32
    public var label: String?
    public init(_ code: UInt32, _ modifiers: UInt32, label: String? = nil) {
        self.code = code
        self.modifiers = modifiers
        self.label = label
    }
    public static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.code == rhs.code && lhs.modifiers == rhs.modifiers
    }
    public func hash(into hasher: inout Hasher) {
        hasher.combine(code)
        hasher.combine(modifiers)
    }
    public var modifierLabel: String {
        [(UInt32(4096), "⌃"), (2048, "⌥"), (512, "⇧"), (256, "⌘")]
            .filter { modifiers & $0.0 != 0 }.map { $0.1 }.joined()
    }
    public static let mapShortcut = Chord(49, 4096 | 2048, label: "Space")
}

public enum CaptureDestination: String, Codable, Equatable { case desktop, clipboard }

public enum Target: Codable, Equatable {
    case application(String)
    case website(URL)
    case item(Data)
    case shortcut(String)
    case screenshot(CaptureDestination)
    case window(WindowAction)
}
public enum WindowAction: String, Codable, CaseIterable {
    case leftHalf = "Move window left"
    case rightHalf = "Move window right"
    case maximize = "Maximize window"
}

public struct BindingEntry: Identifiable, Codable, Equatable {
    public var id: UUID
    public var name: String
    public var target: Target
    public var chord: Chord?
    public init(id: UUID = UUID(), name: String, target: Target, chord: Chord? = nil) {
        self.id = id
        self.name = name
        self.target = target
        self.chord = chord
    }
}

public struct Library: Codable, Equatable {
    public var version = 1
    public var entries: [BindingEntry] = []
    public init() {}
    // An unassigned action is still a saved entry. Only deletion removes the row.
    public mutating func changeCustomAction(_ original: BindingEntry, to replacement: BindingEntry?) throws {
        guard let index = entries.firstIndex(where: { $0.id == original.id }),
              entries[index] == original else {
            throw Failure("This action changed. Reopen it to edit the latest version.")
        }
        if case .application = original.target { throw Failure("Use Apps to edit an application.") }
        if let replacement {
            guard replacement.id == original.id else { throw Failure("Invalid action ID.") }
            if case .application = replacement.target { throw Failure("Use Apps to assign an application.") }
            entries[index] = replacement
        } else {
            entries.remove(at: index)
        }
    }

    public func validated() throws -> Self {
        guard version == 1 else { throw Failure("Unsupported library version.") }
        var keys = Set<Chord>()
        var ids = Set<UUID>()
        var apps = Set<String>()
        for entry in entries {
            guard ids.insert(entry.id).inserted, !entry.name.isEmpty else { throw Failure("Invalid shortcut data.") }
            if case .application(let bundle) = entry.target {
                guard !bundle.isEmpty, apps.insert(bundle).inserted else { throw Failure("Duplicate application.") }
            }
            if case .website(let url) = entry.target {
                guard Self.website(url.absoluteString) != nil else { throw Failure("Invalid website URL.") }
            }
            if let chord = entry.chord {
                guard chord.code <= 127, chord.modifiers != 0, chord.modifiers & ~UInt32(6912) == 0 else {
                    throw Failure("Use Command, Control, Option or Shift with a key.")
                }
                guard chord != .mapShortcut else { throw Failure("Control + Option + Space opens the Keyboard Map.") }
                guard keys.insert(chord).inserted else { throw Failure("That combination is already assigned. Choose another.") }
            }
        }
        return self
    }
    public static func website(_ text: String) -> URL? {
        let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.contains(where: { $0.isWhitespace }), let url = URL(string: value),
              ["https","http"].contains(url.scheme?.lowercased() ?? ""), url.host?.isEmpty == false,
              url.user == nil, url.password == nil else { return nil }
        return url
    }
}

public struct ConfigurationStore {
    public let url: URL
    public init(url: URL) { self.url = url }
    public func load() throws -> Library {
        do { return try JSONDecoder().decode(Library.self, from: Data(contentsOf: url)).validated() }
        catch let error as CocoaError where error.code == .fileReadNoSuchFile { return Library() }
    }
    public func save(_ library: Library) throws {
        let valid = try library.validated()
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(valid).write(to: url, options: .atomic)
    }
}

public struct Failure: LocalizedError {
    public let errorDescription: String?
    public init(_ message: String) { errorDescription = message }
}

// Compare physical chords, ignoring presentation labels. A replacement that
// reuses a live chord only needs a new callback, not another Carbon registration.
public struct RegistrationDelta {
    public let added: [BindingEntry]
    public let removed: Set<Chord>
    public let updated: [BindingEntry]
    public let changedIDs: Set<UUID>

    public init(previous: Library, next: Library) {
        var before = [Chord: BindingEntry]()
        for entry in previous.entries {
            if let key = entry.chord { before[key] = entry }
        }
        var additions = [BindingEntry]()
        var updates = [BindingEntry]()
        var changed = Set<UUID>()
        for entry in next.entries {
            guard let key = entry.chord else { continue }
            if let old = before.removeValue(forKey: key) {
                if old != entry {
                    updates.append(entry)
                    changed.insert(old.id)
                    changed.insert(entry.id)
                }
            } else {
                additions.append(entry)
                changed.insert(entry.id)
            }
        }
        changed.formUnion(before.values.map(\.id))
        added = additions
        removed = Set(before.keys)
        updated = updates
        changedIDs = changed
    }
}
