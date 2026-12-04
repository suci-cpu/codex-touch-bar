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

        try await coordinator.recover(threadID: threadID, host: .local, using: connection)
        settings.toggle(.ordinary)
        try await coordinator.recover(threadID: threadID, host: .local, using: connection)
        var writes = await connection.writes
        XCTAssertEqual(writes, [])

        settings.toggle(.goal)
        try await coordinator.recover(threadID: threadID, host: .local, using: connection)
        writes = await connection.writes
        XCTAssertEqual(writes, [.goal])
        await connection.setGoal(nil)
        try await coordinator.recover(threadID: threadID, host: .local, using: connection)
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
            try await coordinator.recover(threadID: threadID, host: .local, using: connection)
            let writes = await connection.writes
            XCTAssertEqual(writes, [])
        }

        let paused = AutoContinueGoal(threadId: threadID, status: "paused", createdAt: 1_000, updatedAt: 1_990)
        let connection = RecoverySpy(turns: [try turn()], goal: paused)
        try await coordinator.recover(threadID: threadID, host: .local, using: connection)
        await connection.setGoal(nil)
        await connection.setIdle(false)
        try await coordinator.recover(threadID: threadID, host: .local, using: connection)
        await connection.setIdle(true)
        await connection.setGoalUnavailable()
        do {
            try await coordinator.recover(threadID: threadID, host: .local, using: connection)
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
            try await first.recover(threadID: threadID, host: .local, using: connection)
            XCTFail("Fixture should drop the acknowledgement")
        } catch CodexAppServerError.unavailable {}

        let restored = AutoContinueCoordinator(
            settings: AutoContinueSettings(defaults: defaults), now: { self.now }
        )
        try await restored.recover(threadID: threadID, host: .local, using: connection)
        let writes = await connection.writes
        XCTAssertEqual(writes, [.ordinary])
    }

    func testObserveRoutesSameThreadIDToEachOwnerEvenWhenCardLooksIdle() async throws {
        let suite = "CodexTouchBar.RecoveryRouting.\(UUID())"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let settings = AutoContinueSettings(defaults: defaults)
        settings.toggle(.ordinary)
        settings.toggle(.goal)
        let local = RecoverySpy(turns: [try turn()], loaded: [threadID])
        let goal = AutoContinueGoal(threadId: threadID, status: "active", createdAt: 1_000, updatedAt: 1_980)
        let remote = RecoverySpy(turns: [try turn()], goal: goal, loaded: [threadID])
        let coordinator = AutoContinueCoordinator(settings: settings, connect: { host in
            switch host {
            case .local: return local
            case .ssh("test-host"): return remote
            default: throw CodexAppServerError.unavailable
            }
        }, now: { self.now })
        func card(host: String, kind: CodexHostKind) -> CurrentSessionSnapshot {
            .init(sessionID: threadID, threadID: threadID, usedTokens: 0, contextWindow: 0,
                  model: nil, effort: nil, observedAt: now, hostID: host, hostKind: kind, executionState: .idle)
        }
        let localCard = card(host: "local", kind: .local)
        let remoteCard = card(host: "remote-ssh-codex-managed:test-host", kind: .ssh)
        coordinator.observe([remoteCard, localCard, remoteCard])
        let clock = ContinuousClock()
        let deadline = clock.now.advanced(by: .seconds(2))
        while clock.now < deadline {
            let localWrites = await local.writes
            let remoteWrites = await remote.writes
            if !localWrites.isEmpty && !remoteWrites.isEmpty { break }
            try await Task.sleep(for: .milliseconds(10))
        }
        let localWrites = await local.writes
        let remoteWrites = await remote.writes
        XCTAssertEqual(localWrites, [.ordinary])
        XCTAssertEqual(remoteWrites, [.goal])
        XCTAssertNil(AutoContinueHost(session: card(host: "remote-ssh-codex-managed:test-host", kind: .local)))
        XCTAssertNil(AutoContinueHost(session: card(host: "local", kind: .ssh)))
        XCTAssertNil(AutoContinueHost(session: card(host: "remote-ssh-codex-managed:-bad", kind: .ssh)))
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
    private let loaded: Set<String>
    private let turns: [AutoContinueTurn]
    private var goal: AutoContinueGoal?
    private var goalAvailable = true
    private var idle = true
    private let loseAcknowledgement: Bool
    private(set) var writes: [AutoContinueOption] = []

    init(turns: [AutoContinueTurn], goal: AutoContinueGoal? = nil, loseAcknowledgement: Bool = false, loaded: Set<String> = []) {
        self.loaded = loaded
        self.turns = turns
        self.goal = goal
        self.loseAcknowledgement = loseAcknowledgement
    }

    func loadedThreads() -> Set<String> { loaded }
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
