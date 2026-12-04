import XCTest
@testable import CodexTouchBar

@MainActor
final class LoginItemManagerTests: XCTestCase {
    func testAcceptsSystemAndUserApplicationsFoldersOnly() {
        XCTAssertTrue(LoginItemManager.isInstalledApplication(
            URL(fileURLWithPath: "/Applications/Codex Touch Bar.app")
        ))
        XCTAssertTrue(LoginItemManager.isInstalledApplication(
            FileManager.default.homeDirectoryForCurrentUser
                .appendingPathComponent("Applications/Codex Touch Bar.app")
        ))
        XCTAssertFalse(LoginItemManager.isInstalledApplication(
            URL(fileURLWithPath: "/tmp/dist/Codex Touch Bar.app")
        ))
        XCTAssertFalse(LoginItemManager.isInstalledApplication(
            URL(fileURLWithPath: "/Applications/CodexTouchBar.build")
        ))
    }
}
