import Foundation
import XCTest
@testable import CodexTouchBar

final class QuotaTimeDisplayTests: XCTestCase {
    private let shanghai = TimeZone(identifier: "Asia/Shanghai")!

    func testWeeklyResetShowsItsCalendarDateAndTime() throws {
        let reset = try XCTUnwrap(ISO8601DateFormatter().date(from: "2026-12-11T13:21:40Z"))
        let now = try XCTUnwrap(ISO8601DateFormatter().date(from: "2026-12-07T05:15:30Z"))
        XCTAssertEqual(QuotaTimeDisplay.resetText(for: reset, includesDate: true, now: now,
                                            locale: Locale(identifier: "zh_CN"), timeZone: shanghai),
                       "↻ 12/11 21:21")
    }

    func testFiveHourResetIncludesDateWhenLocalMidnightSeparatesItFromNow() throws {
        let parser = ISO8601DateFormatter()
        let now = try XCTUnwrap(parser.date(from: "2026-12-07T15:00:00Z"))
        let sameDay = try XCTUnwrap(parser.date(from: "2026-12-07T15:55:00Z"))
        let nextDay = try XCTUnwrap(parser.date(from: "2026-12-07T16:10:00Z"))
        let locale = Locale(identifier: "en_US_POSIX")

        XCTAssertEqual(QuotaTimeDisplay.resetText(for: sameDay, includesDate: false, now: now,
                                            locale: locale, timeZone: shanghai), "↻ 23:55")
        XCTAssertEqual(QuotaTimeDisplay.resetText(for: nextDay, includesDate: false, now: now,
                                            locale: locale, timeZone: shanghai), "↻ 12/8 00:10")
    }

    func testClockUsesNowAndWeeklyProgressShrinksUntilReset() throws {
        let parser = ISO8601DateFormatter()
        let now = try XCTUnwrap(parser.date(from: "2026-12-07T05:15:30Z"))
        let reset = now.addingTimeInterval(2 * 86_400)
        let locale = Locale(identifier: "en_US_POSIX")

        XCTAssertEqual(QuotaTimeDisplay.clock(at: now, locale: locale, timeZone: shanghai), "Mon 13:15")
        XCTAssertEqual(QuotaTimeDisplay.clock(at: now.addingTimeInterval(60), locale: locale, timeZone: shanghai),
                       "Mon 13:16")
        XCTAssertEqual(QuotaTimeDisplay.remainingFraction(until: reset, windowMinutes: 10_080, now: now),
                       2.0 / 7.0, accuracy: 0.0001)
        XCTAssertEqual(QuotaTimeDisplay.remainingFraction(until: reset, windowMinutes: 10_080,
                                                         now: now.addingTimeInterval(86_400)),
                       1.0 / 7.0, accuracy: 0.0001)
        XCTAssertEqual(QuotaTimeDisplay.remainingFraction(until: reset, windowMinutes: 10_080, now: reset), 0)
        XCTAssertEqual(QuotaTimeDisplay.remainingFraction(until: reset, windowMinutes: 10_080,
                                                       now: reset.addingTimeInterval(-8 * 86_400)), 1)
    }
}
