import Foundation
import XCTest
@testable import CodexTouchBar

final class ApplicationUpdateTests: XCTestCase {
    func testVersionDisplayUsesMarketingVersionAndBuildWithoutInventingMissingValues() {
        let packaged = ApplicationVersion(info: [
            "CFBundleDisplayName": "Codex Touch Bar", "CFBundleName": "CodexTouchBar",
            "CFBundleShortVersionString": "0.2.0", "CFBundleVersion": "4",
        ])
        XCTAssertEqual(packaged.displayText, "Codex Touch Bar 0.2.0 (4)")
        let development = ApplicationVersion(info: [:])
        XCTAssertNil(development.version)
        XCTAssertNil(development.build)
        XCTAssertEqual(development.displayText, "Codex Touch Bar version unavailable")
        XCTAssertNil(ApplicationVersion(info: ["CFBundleVersion": "  "]).build)
    }

    func testClientInitializationUsesTheSuppliedVersionAndEscapesJSON() throws {
        let version = "0.2.0\"test"
        let data = CodexAppServerClient.makeInitializeRequest(version: version)
        let object = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        let parameters = try XCTUnwrap(object["params"] as? [String: Any])
        let client = try XCTUnwrap(parameters["clientInfo"] as? [String: Any])
        XCTAssertEqual(client["version"] as? String, version)
        XCTAssertEqual(client["name"] as? String, "codex-touch-bar")
        XCTAssertEqual(data.last, 0x0A)
        let developmentData = CodexAppServerClient.makeInitializeRequest(version: nil)
        let development = try XCTUnwrap(JSONSerialization.jsonObject(with: developmentData) as? [String: Any])
        let developmentParameters = try XCTUnwrap(development["params"] as? [String: Any])
        let developmentClient = try XCTUnwrap(developmentParameters["clientInfo"] as? [String: Any])
        XCTAssertEqual(developmentClient["version"] as? String, "development")
    }
}
