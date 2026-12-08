import Foundation

enum CumulativeTokenDisplay {
    /// The context counter may be normalized by Codex. Use input plus output when
    /// available, without adding cached input or reasoning output a second time.
    static func count(input: Int?, output: Int?, total: Int?) -> Int? {
        if let input, let output, input >= 0, output >= 0 {
            let (sum, overflow) = input.addingReportingOverflow(output)
            return overflow ? nil : sum
        }
        return total.flatMap { $0 >= 0 ? $0 : nil }
    }

    /// These are absolute snapshots, not deltas. A stale IPC or SSH snapshot
    /// must not replace a larger count from the same task identity.
    static func merge(_ lhs: Int?, _ rhs: Int?) -> Int? {
        [lhs, rhs].compactMap { $0 }.filter { $0 >= 0 }.max()
    }

    static func compact(_ count: Int) -> String {
        guard count >= 1_000 else { return String(count) }
        let units = [(1_000.0, "K"), (1_000_000.0, "M"), (1_000_000_000.0, "B")]
        let value = Double(count)
        var index = units.lastIndex { value >= $0.0 } ?? 0
        if index < units.count - 1, (value / units[index].0).rounded() >= 1_000 {
            index += 1
        }
        let (scale, suffix) = units[index]
        let scaled = value / scale
        let precision = scaled >= 100 ? 0 : 1
        return scaled.formatted(.number.locale(Locale(identifier: "en_US_POSIX"))
            .grouping(.never).precision(.fractionLength(0...precision))) + suffix
    }
}
