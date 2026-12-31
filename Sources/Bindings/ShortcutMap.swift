import Foundation

public struct ShortcutMap {
    public let entries: [BindingEntry]
    public let groups: [UInt32: [BindingEntry]]
    public let combinations: [UInt32]

    public init(_ library: Library, unavailable: [UUID: String], modifiers: UInt32) {
        let active = library.entries.filter { $0.chord != nil && unavailable[$0.id] == nil }
        combinations = Set(active.compactMap { $0.chord?.modifiers }).sorted()
        let filtered = active.filter { modifiers == 0 || $0.chord?.modifiers == modifiers }
        entries = filtered
        groups = Dictionary(grouping: filtered, by: { $0.chord?.code ?? UInt32.max })
    }

    public func rows(for selection: UInt32?) -> [BindingEntry] {
        guard let selection else { return entries }
        return groups[selection] ?? []
    }
}

public extension Library {
    static func faviconURL(for url: URL) -> URL? {
        guard website(url.absoluteString) != nil,
              var parts = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return nil }
        parts.path = "/favicon.ico"
        parts.query = nil
        parts.fragment = nil
        return parts.url
    }
}
