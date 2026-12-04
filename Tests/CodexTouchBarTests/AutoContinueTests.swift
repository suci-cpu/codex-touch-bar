import Foundation
import XCTest
@testable import CodexTouchBar

@MainActor
final class AutoContinueTests: XCTestCase {
    private let threadID = "45819d88-0ac3-4393-836a-b96650934cf4"
    private let turnID = "ed48d38c-d3df-405c-953c-7684071ea18e"
    private let now = Date(timeIntervalSince1970: 2_000)

    func testGoalAndOrdinaryRecoveryRequireSeparateOptIn() async throws {
        let suite = "CodexTouchBar.AutoContinue.\(UUID())"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let settings = AutoContinueSettings(defaults: defaults)
        let coordinator = AutoContinueCoordinator(settings: settings, now: { self.now })
        let goal = AutoContinueGoal(threadId: threadID, status: "blocked", createdAt: 1_000, updatedAt: 1_990)
        let connection = RecoverySpy(turns: [try turn()], goal: goal)

        try await coordinator.recover(threadID: threadID, using: connection)
        settings.toggle(.ordinary)
        try await coordinator.recover(threadID: threadID, using: connection)
        var writes = await connection.writes
        XCTAssertEqual(writes, [])

        settings.toggle(.goal)
        try await coordinator.recover(threadID: threadID, using: connection)
        writes = await connection.writes
        XCTAssertEqual(writes, [.goal])
        await connection.setGoal(nil)
        try await coordinator.recover(threadID: threadID, using: connection)
        writes = await connection.writes
        XCTAssertEqual(writes, [.goal])
    }

    func testUnsupportedErrorsAndAmbiguousStateNeverWrite() async throws {
        let suite = "CodexTouchBar.AutoContinue.\(UUID())"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let settings = AutoContinueSettings(defaults: defaults)
        settings.toggle(.ordinary)
        settings.toggle(.goal)
        let coordinator = AutoContinueCoordinator(settings: settings, now: { self.now })

        let failures = [
            try turn(error: #""usageLimitExceeded""#),
            try turn(error: #"{"responseStreamDisconnected":{"httpStatusCode":403}}"#),
            try turn(error: #""misalignmentPolicyViolation""#),
            try turn(status: "interrupted"),
            try turn(completedAt: 1_600),
        ]
        for failure in failures {
            let connection = RecoverySpy(turns: [failure])
            try await coordinator.recover(threadID: threadID, using: connection)
            let writes = await connection.writes
            XCTAssertEqual(writes, [])
        }

        let paused = AutoContinueGoal(threadId: threadID, status: "paused", createdAt: 1_000, updatedAt: 1_990)
        let connection = RecoverySpy(turns: [try turn()], goal: paused)
        try await coordinator.recover(threadID: threadID, using: connection)
        await connection.setGoal(nil)
        await connection.setIdle(false)
        try await coordinator.recover(threadID: threadID, using: connection)
        await connection.setIdle(true)
        await connection.setGoalUnavailable()
        do {
            try await coordinator.recover(threadID: threadID, using: connection)
            XCTFail("Unknown Goal state must fail closed")
        } catch CodexAppServerError.unavailable {}
        let writes = await connection.writes
        XCTAssertEqual(writes, [])
    }

    func testUnconfirmedDeliveryDoesNotRepeatAfterRestart() async throws {
        let suite = "CodexTouchBar.AutoContinue.\(UUID())"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let settings = AutoContinueSettings(defaults: defaults)
        settings.toggle(.ordinary)
        let connection = RecoverySpy(turns: [try turn()], loseAcknowledgement: true)
        let first = AutoContinueCoordinator(settings: settings, now: { self.now })
        do {
            try await first.recover(threadID: threadID, using: connection)
            XCTFail("Fixture should drop the acknowledgement")
        } catch CodexAppServerError.unavailable {}

        let restored = AutoContinueCoordinator(
            settings: AutoContinueSettings(defaults: defaults), now: { self.now }
        )
        try await restored.recover(threadID: threadID, using: connection)
        let writes = await connection.writes
        XCTAssertEqual(writes, [.ordinary])
    }

    private func turn(
        status: String = "failed",
        completedAt: Int = 1_990,
        error: String = #"{"responseStreamDisconnected":{"httpStatusCode":null}}"#
    ) throws -> AutoContinueTurn {
        try JSONDecoder().decode(AutoContinueTurn.self, from: Data("""
            {"id":"\(turnID)","status":"\(status)","completedAt":\(completedAt),
            "error":{"codexErrorInfo":\(error),"misalignment":null}}
            """.utf8))
    }
}

private actor RecoverySpy: AutoContinueConnection {
    private let turns: [AutoContinueTurn]
    private var goal: AutoContinueGoal?
    private var goalAvailable = true
    private var idle = true
    private let loseAcknowledgement: Bool
    private(set) var writes: [AutoContinueOption] = []

    init(turns: [AutoContinueTurn], goal: AutoContinueGoal? = nil, loseAcknowledgement: Bool = false) {
        self.turns = turns
        self.goal = goal
        self.loseAcknowledgement = loseAcknowledgement
    }

    func setGoal(_ goal: AutoContinueGoal?) { self.goal = goal }
    func setIdle(_ idle: Bool) { self.idle = idle }
    func setGoalUnavailable() { goalAvailable = false }
    func turns(threadID: String) -> [AutoContinueTurn] { turns }
    func goal(threadID: String) throws -> AutoContinueGoal? {
        guard goalAvailable else { throw CodexAppServerError.unavailable }
        return goal
    }
    func isIdle(threadID: String) -> Bool { idle }
    func restoreGoal(threadID: String) { writes.append(.goal) }
    func continueOrdinary(threadID: String, after turn: AutoContinueTurn) throws {
        writes.append(.ordinary)
        if loseAcknowledgement { throw CodexAppServerError.unavailable }
    }
}
