import AppKit
import XCTest
@testable import CodexTouchBar

final class DockBarLayoutTests: XCTestCase {
    func testCardsStayOnEachSideWhenDockChangesWidth() throws {
        let screen = CGRect(x: 0, y: 0, width: 1920, height: 1080)
        let dock = CGRect(x: 729, y: 0, width: 461, height: 36)
        let original = try XCTUnwrap(DockBarLayout.make(screen: screen, dock: dock))
        let larger = dock.insetBy(dx: -160, dy: 0)
        let resized = try XCTUnwrap(DockBarLayout.make(screen: screen, dock: larger))
        XCTAssertEqual(resized.quota, original.quota)
        XCTAssertLessThan(resized.left.maxX, larger.minX)
        XCTAssertGreaterThan(resized.right.minX, larger.maxX)
        XCTAssertLessThan(resized.leftCount + resized.rightCount, original.leftCount + original.rightCount)
        let hovering = try XCTUnwrap(DockBarLayout.make(screen: screen, dock: larger, hovering: original))
        XCTAssertEqual(hovering.leftCount, original.leftCount)
        XCTAssertEqual(hovering.rightCount, original.rightCount)
    }

    func testSideDockAndOffscreenDockHaveNoPanels() {
        let screen = CGRect(x: -1920, y: -100, width: 1920, height: 1080)
        XCTAssertNil(DockBarLayout.make(screen: screen, dock: CGRect(x: -1920, y: 0, width: 50, height: 600)))
        XCTAssertNil(DockBarLayout.make(screen: screen, dock: CGRect(x: 500, y: 0, width: 400, height: 40)))
        let bottom = DockBarLayout.make(screen: screen, dock: CGRect(x: -1200, y: -100, width: 400, height: 40))
        XCTAssertEqual(bottom?.quota.minX, -1912)
    }
}
