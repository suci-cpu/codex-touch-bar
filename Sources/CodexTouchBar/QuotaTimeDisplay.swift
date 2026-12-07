import Foundation

enum QuotaTimeDisplay {
    static func clock(at now: Date, locale: Locale = .autoupdatingCurrent,
                      timeZone: TimeZone = .autoupdatingCurrent) -> String {
        let formatter = DateFormatter()
        formatter.locale = locale
        formatter.timeZone = timeZone
        formatter.setLocalizedDateFormatFromTemplate("EEE HHmm")
        return formatter.string(from: now)
    }

    static func remainingFraction(until reset: Date, windowMinutes: Int, now: Date) -> Double {
        guard windowMinutes > 0 else { return 0 }
        return min(1, max(0, reset.timeIntervalSince(now) / (Double(windowMinutes) * 60)))
    }

    static func resetText(
        for reset: Date,
        includesDate: Bool,
        now: Date = .now,
        locale: Locale = .autoupdatingCurrent,
        timeZone: TimeZone = .autoupdatingCurrent
    ) -> String {
        let formatter = DateFormatter()
        formatter.locale = locale
        formatter.timeZone = timeZone
        formatter.setLocalizedDateFormatFromTemplate("HHmm")
        let time = formatter.string(from: reset)

        var calendar = Calendar.autoupdatingCurrent
        calendar.timeZone = timeZone
        guard includesDate || !calendar.isDate(reset, inSameDayAs: now) else {
            return "↻ \(time)"
        }
        formatter.setLocalizedDateFormatFromTemplate("Md")
        return "↻ \(formatter.string(from: reset)) \(time)"
    }
}
