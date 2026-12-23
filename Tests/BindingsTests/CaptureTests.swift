import XCTest
import Bindings

final class CaptureTests: XCTestCase {
    func testMenu() {
        let bindings = CaptureBindings()
        XCTAssertEqual(bindings.routes[.menuSave], .desktop)
        XCTAssertEqual(bindings.routes[.menuCopy], .clipboard)
    }

    func testOptInAndExactMatches() {
        var bindings = CaptureBindings()
        let tap = CaptureTrigger.doubleTap(fingers: 3, control: false)
        XCTAssertNil(bindings.routes[tap])
        bindings.enableTrackpadPreset()
        XCTAssertEqual(bindings.routes[tap], .desktop)
        XCTAssertEqual(bindings.routes[.doubleTap(fingers: 3, control: true)], .clipboard)
        XCTAssertNil(bindings.routes[.doubleTap(fingers: 1, control: false)])
        XCTAssertNil(bindings.routes[.doubleTap(fingers: 2, control: true)])
    }
}
