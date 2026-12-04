import Foundation

enum AutoContinueOption: String, CaseIterable {
    case goal = "autoContinueGoal"
    case ordinary = "autoContinueOrdinary"

    var title: String {
        switch self {
        case .goal: "自动恢复 Goal"
        case .ordinary: "普通会话自动发送「继续」"
        }
    }
}

@MainActor
final class AutoContinueSettings {
    private static let attemptsKey = "autoContinueAttempts"
    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    func isEnabled(_ option: AutoContinueOption) -> Bool {
        defaults.bool(forKey: option.rawValue)
    }

    func toggle(_ option: AutoContinueOption) {
        defaults.set(!isEnabled(option), forKey: option.rawValue)
    }

    func claim(threadID: String, after lastSuccessfulTurn: Date?, now: Date) -> Bool {
        var attempts = defaults.dictionary(forKey: Self.attemptsKey) as? [String: Date] ?? [:]
        if let attempt = attempts[threadID], (lastSuccessfulTurn ?? .distantPast) <= attempt {
            return false
        }
        // Record the attempt before any write. A disconnect can hide a successful
        // delivery, and a second failure must not create a retry loop.
        attempts[threadID] = now
        defaults.set(attempts, forKey: Self.attemptsKey)
        return true
    }
}

struct AutoContinueTurn: Decodable {
    let id: String
    let rootTurnId: String?
    let status: String
    let completedAt: TimeInterval?
    let error: Failure?

    struct Failure: Decodable {
        let recoverable: Bool

        enum CodingKeys: String, CodingKey {
            case codexErrorInfo, misalignment
        }

        init(from decoder: any Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            if container.contains(.misalignment), try !container.decodeNil(forKey: .misalignment) {
                recoverable = false
                return
            }
            if let code = try? container.decode(String.self, forKey: .codexErrorInfo) {
                recoverable = ["internalServerError", "serverOverloaded"].contains(code)
                return
            }
            let transport = try? container.decode([String: TransportError].self, forKey: .codexErrorInfo)
            if let transport, transport.count == 1, let (code, detail) = transport.first,
               ["httpConnectionFailed", "responseStreamConnectionFailed",
                "responseStreamDisconnected", "responseTooManyFailedAttempts"].contains(code) {
                recoverable = detail.httpStatusCode.map { $0 == 408 || (500...599).contains($0) } ?? true
            } else {
                recoverable = false
            }
        }

        private struct TransportError: Decodable {
            let httpStatusCode: Int?

            enum CodingKeys: String, CodingKey { case httpStatusCode }

            init(from decoder: any Decoder) throws {
                let container = try decoder.container(keyedBy: CodingKeys.self)
                guard container.contains(.httpStatusCode) else {
                    throw CodexAppServerError.invalidResponse
                }
                httpStatusCode = try container.decodeIfPresent(Int.self, forKey: .httpStatusCode)
            }
        }
    }

    var completedDate: Date? {
        guard let completedAt, completedAt.isFinite, completedAt > 0 else { return nil }
        return Date(timeIntervalSince1970: completedAt)
    }

    func isRecoverable(at now: Date) -> Bool {
        guard status == "failed", UUID(uuidString: id) != nil, error?.recoverable == true,
              let completedDate else { return false }
        return (0...300).contains(now.timeIntervalSince(completedDate))
    }
}

struct AutoContinueGoal: Decodable, Equatable {
    let threadId: String
    let status: String
    let createdAt: TimeInterval
    let updatedAt: TimeInterval

    func canRestore(failure: AutoContinueTurn) -> Bool {
        guard let completedAt = failure.completedAt, createdAt > 0, createdAt <= completedAt else {
            return false
        }
        // Paused goals can reflect an explicit user stop. A quota or budget
        // state requires separate evidence or user action before continuing.
        return status == "active" || (status == "blocked" && updatedAt <= completedAt)
    }
}

protocol AutoContinueConnection: Sendable {
    func turns(threadID: String) async throws -> [AutoContinueTurn]
    func goal(threadID: String) async throws -> AutoContinueGoal?
    func isIdle(threadID: String) async throws -> Bool
    func restoreGoal(threadID: String) async throws
    func continueOrdinary(threadID: String, after turn: AutoContinueTurn) async throws
}

@MainActor
final class AutoContinueCoordinator {
    private let settings: AutoContinueSettings
    private let connect: @Sendable () async throws -> any AutoContinueConnection
    private let now: @MainActor () -> Date
    private var task: Task<Void, Never>?

    init(
        settings: AutoContinueSettings,
        connect: @escaping @Sendable () async throws -> any AutoContinueConnection = {
            try await CodexRecoveryConnection.open()
        },
        now: @escaping @MainActor () -> Date = { .now }
    ) {
        self.settings = settings
        self.connect = connect
        self.now = now
    }

    func observe(_ sessions: [CurrentSessionSnapshot]) {
        guard task == nil, AutoContinueOption.allCases.contains(where: settings.isEnabled) else { return }
        var seen = Set<String>()
        let candidates = sessions.compactMap { session -> String? in
            guard !session.isPlaceholder, session.providerID == "codex", session.hostKind == .local,
                  session.hostID == "local", session.executionState == .error,
                  let observed = session.executionStateObservedAt,
                  (0...300).contains(now().timeIntervalSince(observed)),
                  let id = session.threadID, let uuid = UUID(uuidString: id),
                  seen.insert(uuid.uuidString.lowercased()).inserted else { return nil }
            return uuid.uuidString.lowercased()
        }
        guard !candidates.isEmpty else { return }
        task = Task { [weak self] in
            guard let self else { return }
            defer { self.task = nil }
            guard let connection = try? await self.connect() else { return }
            for threadID in candidates {
                guard !Task.isCancelled,
                      AutoContinueOption.allCases.contains(where: self.settings.isEnabled) else { return }
                try? await self.recover(threadID: threadID, using: connection)
            }
        }
    }

    func stop() {
        task?.cancel()
    }

    func recover(threadID: String, using connection: any AutoContinueConnection) async throws {
        let turns = try await connection.turns(threadID: threadID)
        guard let failed = turns.first, failed.isRecoverable(at: now()) else { return }
        let goal = try await connection.goal(threadID: threadID)
        let option: AutoContinueOption = goal == nil ? .ordinary : .goal
        guard settings.isEnabled(option),
              goal.map({ $0.threadId == threadID && $0.canRestore(failure: failed) }) ?? true,
              try await connection.isIdle(threadID: threadID) else { return }

        // Re-read the newest turn after querying Goal and runtime status.
        let latest = try await connection.turns(threadID: threadID).first
        guard latest?.id == failed.id, latest?.isRecoverable(at: now()) == true,
              try await connection.goal(threadID: threadID) == goal,
              try await connection.isIdle(threadID: threadID),
              settings.isEnabled(option), !Task.isCancelled else { return }
        let lastSuccess = turns.first { $0.status == "completed" }?.completedDate
        guard settings.claim(threadID: threadID, after: lastSuccess, now: now()) else { return }
        switch option {
        case .goal: try await connection.restoreGoal(threadID: threadID)
        case .ordinary: try await connection.continueOrdinary(threadID: threadID, after: failed)
        }
    }
}
