import XCTest
import Bindings

final class ShortcutWarningTests: XCTestCase {
    func testCopy() {
        XCTAssertEqual(ShortcutWarning(key: "c")?.command, "Copy")
        XCTAssertEqual(ShortcutWarning(key: "C")?.combination, "⌘C")
    }
    func testShiftChangesMeaning() {
        XCTAssertEqual(ShortcutWarning(key: "z")?.command, "Undo")
        XCTAssertEqual(ShortcutWarning(key: "z", shift: true)?.command, "Redo")
        XCTAssertNil(ShortcutWarning(key: "c", shift: true))
    }
}
