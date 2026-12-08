import XCTest
@testable import CodexTouchBar

final class CumulativeTokenDisplayTests: XCTestCase {
    func testCompactUnitsAndRoundingAcrossBoundaries() {
        XCTAssertEqual(CumulativeTokenDisplay.compact(999), "999")
        XCTAssertEqual(CumulativeTokenDisplay.compact(1_240), "1.2K")
        XCTAssertEqual(CumulativeTokenDisplay.compact(663_769), "664K")
        XCTAssertEqual(CumulativeTokenDisplay.compact(999_999), "1M")
        XCTAssertEqual(CumulativeTokenDisplay.compact(33_124_854), "33.1M")
        XCTAssertEqual(CumulativeTokenDisplay.compact(1_200_000_000), "1.2B")
    }

    func testComponentSumAndUnavailableCount() {
        XCTAssertEqual(CumulativeTokenDisplay.count(input: 100, output: 20, total: 1_000), 120)
        XCTAssertEqual(CumulativeTokenDisplay.count(input: nil, output: nil, total: 123), 123)
        XCTAssertNil(CumulativeTokenDisplay.count(input: nil, output: nil, total: nil))
        XCTAssertNil(CumulativeTokenDisplay.count(input: Int.max, output: 1, total: nil))
        XCTAssertNil(CumulativeTokenDisplay.count(input: nil, output: nil, total: -1))
    }

    func testAbsoluteSnapshotsAreNotAddedOrReplacedByOlderValues() {
        XCTAssertEqual(CumulativeTokenDisplay.merge(100, 100), 100)
        XCTAssertEqual(CumulativeTokenDisplay.merge(100, 90), 100)
        XCTAssertEqual(CumulativeTokenDisplay.merge(100, 120), 120)
        XCTAssertEqual(CumulativeTokenDisplay.merge(100, nil), 100)
        XCTAssertNil(CumulativeTokenDisplay.merge(nil, nil))
    }
}
