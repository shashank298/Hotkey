import Bindings
import Foundation
import XCTest

final class ShortcutMapTests: XCTestCase {
    private func fixture() -> Library {
        var library = Library()
        library.entries = [
            BindingEntry(name: "Cursor", target: .application("cursor"), chord: Chord(8, 256)),
            BindingEntry(name: "Twitter", target: .website(URL(string: "https://x.com")!), chord: Chord(8, 2304)),
            BindingEntry(name: "Calendar", target: .application("calendar"), chord: Chord(8, 6400)),
            BindingEntry(name: "Finder", target: .application("finder"), chord: Chord(3, 256)),
            BindingEntry(name: "Draft", target: .shortcut("Draft"))
        ]
        return library
    }

    func testSharedKeyAndExactModifiers() throws {
        let library = try fixture().validated()
        let all = ShortcutMap(library, unavailable: [:], modifiers: 0)
        XCTAssertEqual(all.rows(for: nil).count, 4)
        XCTAssertEqual(all.rows(for: 8).map(\.name), ["Cursor", "Twitter", "Calendar"])
        XCTAssertEqual(all.combinations, [256, 2304, 6400])
        for (index, mask) in all.combinations.enumerated() {
            let filtered = ShortcutMap(library, unavailable: [:], modifiers: mask)
            XCTAssertEqual(filtered.rows(for: 8), [library.entries[index]])
            XCTAssertTrue(filtered.rows(for: 9).isEmpty)
        }
    }

    func testUnavailableShortcutsAreExcludedFromMapAndMenu() {
        let library = fixture()
        let map = ShortcutMap(library, unavailable: [library.entries[1].id: "Conflict"], modifiers: 0)
        XCTAssertEqual(map.combinations, [256, 6400])
        XCTAssertEqual(map.rows(for: 8).map(\.name), ["Cursor", "Calendar"])
    }

    func testIconURLContainsOnlyOriginAndIconPath() throws {
        let url = try XCTUnwrap(URL(string: "https://example.org:8443/private/a?q=abc#part"))
        XCTAssertEqual(Library.faviconURL(for: url)?.absoluteString, "https://example.org:8443/favicon.ico")
        XCTAssertNil(Library.faviconURL(for: URL(fileURLWithPath: "/tmp/test")))
        XCTAssertNil(Library.faviconURL(for: try XCTUnwrap(URL(string: "https://user:pass@example.org"))))
    }
}
