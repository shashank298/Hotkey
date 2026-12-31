import XCTest
import Bindings

final class LaunchModeTests: XCTestCase {
    func testLoginNeverPresentsWindows() {
        for completed in [false, true] {
            XCTAssertEqual(LaunchMode(atLogin: true, completedSetup: completed), .background)
        }
    }

    func testManualLaunch() {
        XCTAssertEqual(LaunchMode(atLogin: false, completedSetup: false), .setup)
        XCTAssertEqual(LaunchMode(atLogin: false, completedSetup: true), .keyboardMap)
    }
}
