import Foundation
import XCTest
import Bindings

final class ConfigurationTests: XCTestCase {
    private func entry(_ key: UInt32 = 8, modifiers: UInt32 = 256) -> BindingEntry {
        BindingEntry(name: "Example", target: .website(URL(string: "https://example.org")!), chord: Chord(key, modifiers))
    }

    func testDuplicateAndReservedBindings() {
        var library = Library()
        library.entries = [entry(), entry()]
        XCTAssertThrowsError(try library.validated())
        library.entries = [BindingEntry(name: "Map", target: .application("example.app"), chord: .mapShortcut)]
        XCTAssertThrowsError(try library.validated())
    }
    func testAllModifierCombinationsAndExactMatching() throws {
        let flags: [UInt32] = [256, 512, 2048, 4096]
        var library = Library()
        for mask in 1...15 {
            let mods = flags.enumerated().reduce(UInt32(0)) { result, pair in
                result | (mask & (1 << pair.offset) != 0 ? pair.element : 0)
            }
            library.entries.append(entry(modifiers: mods))
        }
        XCTAssertEqual(try library.validated().entries.count, 15)
        XCTAssertEqual(Chord(8, 256, label: "C"), Chord(8, 256, label: "Other label"))
    }
    func testClearAndRoundTrip() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = ConfigurationStore(url: dir.appendingPathComponent("shortcuts.json"))
        XCTAssertEqual(try store.load(), Library())
        var library = Library()
        library.entries = [entry()]
        try store.save(library)
        XCTAssertEqual(try store.load(), library)
        library.entries[0].chord = nil
        try store.save(library)
        XCTAssertEqual(try store.load(), library)
        try Data("invalid JSON".utf8).write(to: store.url)
        XCTAssertThrowsError(try store.load())
        XCTAssertEqual(try Data(contentsOf: store.url), Data("invalid JSON".utf8))
    }
    func testWebsiteValidation() {
        XCTAssertNotNil(Library.website("https://github.com/user/project"))
        XCTAssertNil(Library.website("file:///tmp/example"))
        XCTAssertNil(Library.website("https://user:password@example.com"))
        XCTAssertNil(Library.website("https://example.com/a b"))
    }
}

extension ConfigurationTests {
    func testMovingOneShortcutLeavesOtherRegistrationsAlone() {
        var previous = Library()
        previous.entries = [entry(8), entry(9)]
        var next = previous
        next.entries[0].chord = Chord(10, 256)
        let delta = RegistrationDelta(previous: previous, next: next)
        XCTAssertEqual(delta.added, [next.entries[0]])
        XCTAssertEqual(delta.removed, [Chord(8, 256)])
        XCTAssertEqual(delta.changedIDs, [previous.entries[0].id])
        XCTAssertTrue(delta.updated.isEmpty)
    }

    func testReusingAChordReplacesOnlyItsCallback() {
        var previous = Library()
        previous.entries = [entry()]
        var next = Library()
        next.entries = [entry()]
        let delta = RegistrationDelta(previous: previous, next: next)
        XCTAssertEqual(delta.updated, next.entries)
        XCTAssertTrue(delta.added.isEmpty)
        XCTAssertTrue(delta.removed.isEmpty)
        XCTAssertEqual(delta.changedIDs, [previous.entries[0].id, next.entries[0].id])
    }

    func testClearingShortcutAndReorderingRows() {
        var previous = Library()
        previous.entries = [entry(8), entry(9)]
        var next = previous
        next.entries.reverse()
        XCTAssertTrue(RegistrationDelta(previous: previous, next: next).changedIDs.isEmpty)
        next.entries[0].chord = nil
        let delta = RegistrationDelta(previous: previous, next: next)
        XCTAssertEqual(delta.removed, [Chord(9, 256)])
        XCTAssertTrue(delta.added.isEmpty)
        XCTAssertTrue(delta.updated.isEmpty)
    }
}

extension ConfigurationTests {
    func testCustomEditClearAndDeleteAreDistinct() throws {
        let first = entry(8), other = entry(9)
        var library = Library()
        library.entries = [first, other]
        let original = library
        var edited = first
        edited.target = .website(URL(string: "https://example.org/updated")!)
        try library.changeCustomAction(first, to: edited)
        XCTAssertEqual(library.entries, [edited, other])
        XCTAssertEqual(RegistrationDelta(previous: original, next: library).updated, [edited])
        XCTAssertThrowsError(try library.changeCustomAction(first, to: nil))
        var cleared = edited
        cleared.chord = nil
        try library.changeCustomAction(edited, to: cleared)
        XCTAssertEqual(library.entries, [cleared, other])
        try library.changeCustomAction(cleared, to: nil)
        XCTAssertEqual(library.entries, [other])
        XCTAssertEqual(RegistrationDelta(previous: original, next: library).removed, [Chord(8, 256)])
        XCTAssertThrowsError(try library.changeCustomAction(cleared, to: edited))
    }
}
