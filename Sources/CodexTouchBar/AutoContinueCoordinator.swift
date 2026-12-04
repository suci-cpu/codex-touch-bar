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

enum AutoContinueHost: Hashable, Sendable {
    case local
    case ssh(String)

    init?(session: CurrentSessionSnapshot) {
        switch session.hostKind {
        case .local where session.hostID == "local":
            self = .local
        case .ssh:
            guard let alias = SSHRemoteRolloutProvider.managedAlias(for: session.hostID) else { return nil }
            self = .ssh(alias)
        default: return nil
        }
    }

    func attemptKey(threadID: String) -> String {
        switch self {
        case .local: threadID // Preserve the existing local attempt history.
        case .ssh(let alias): "remote-ssh-codex-managed:\(alias)/\(threadID)"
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

    private struct Attempt: Codable {
        let turnID: String
        let sentAt: Date
        let failureDate: Date
        let nextDelay: TimeInterval
    }

    func claim(key: String, failed: AutoContinueTurn, history: [AutoContinueTurn], now: Date) -> Bool {
        guard failed.isRecoverable(at: now), let failureDate = failed.completedDate else { return false }
        var attempts = defaults.dictionary(forKey: Self.attemptsKey) ?? [:]
        var nextDelay: TimeInterval = 15
        if let stored = attempts[key] {
            if let legacyDate = stored as? Date {
                // Version 0.3.1 stored only the time of dispatch.
                guard failureDate > legacyDate else { return false }
            } else {
                guard let data = stored as? Data,
                      let previous = try? PropertyListDecoder().decode(Attempt.self, from: data),
                      failed.id != previous.turnID, failureDate >= previous.failureDate else { return false }

                // History is newest first. Prefer turn order over second-resolution
                // timestamps when a successful turn and a dispatch share a second.
                let endedChain: Bool
                if let index = history.firstIndex(where: { $0.id == previous.turnID }) {
                    endedChain = history[..<index].contains { $0.status == "completed" }
                } else {
                    endedChain = history.contains {
                        $0.status == "completed" && ($0.completedDate ?? .distantPast) > previous.sentAt
                    }
                }
                if !endedChain {
                    guard now.timeIntervalSince(failureDate) >= previous.nextDelay else { return false }
                    nextDelay = min(120, previous.nextDelay * 2)
                }
            }
        }
        // A lost acknowledgement can hide a successful dispatch. Only a new
        // failed turn can trigger the next recovery, including after relaunch.
        let attempt = Attempt(turnID: failed.id, sentAt: now, failureDate: failureDate, nextDelay: nextDelay)
        guard let encoded = try? PropertyListEncoder().encode(attempt) else { return false }
        attempts[key] = encoded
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
                if let status = detail.httpStatusCode {
                    recoverable = [408, 500, 502, 503, 504].contains(status)
                } else {
                    recoverable = code != "responseTooManyFailedAttempts"
                }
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
    func loadedThreads() async throws -> Set<String>
    func turns(threadID: String) async throws -> [AutoContinueTurn]
    func goal(threadID: String) async throws -> AutoContinueGoal?
    func isIdle(threadID: String) async throws -> Bool
    func restoreGoal(threadID: String) async throws
    func continueOrdinary(threadID: String, after turn: AutoContinueTurn) async throws
}

@MainActor
final class AutoContinueCoordinator {
    private let settings: AutoContinueSettings
    private let connect: @Sendable (AutoContinueHost) async throws -> any AutoContinueConnection
    private let now: @MainActor () -> Date
    private var tasks: [AutoContinueHost: Task<Void, Never>] = [:]
    private var nextCheck: [AutoContinueHost: Date] = [:]

    init(
        settings: AutoContinueSettings,
        connect: @escaping @Sendable (AutoContinueHost) async throws -> any AutoContinueConnection = {
            try await CodexRecoveryConnection.open(host: $0)
        },
        now: @escaping @MainActor () -> Date = { .now }
    ) {
        self.settings = settings
        self.connect = connect
        self.now = now
    }

    func observe(_ sessions: [CurrentSessionSnapshot]) {
        guard AutoContinueOption.allCases.contains(where: settings.isEnabled) else { return }
        var groups: [AutoContinueHost: Set<String>] = [:]
        for session in sessions {
            guard session.providerID == "codex", !session.isPlaceholder, session.executionState != .waiting,
                  let host = AutoContinueHost(session: session), let id = session.threadID,
                  let uuid = UUID(uuidString: id) else { continue }
            groups[host, default: []].insert(uuid.uuidString.lowercased())
        }
        for (host, ids) in groups where tasks[host] == nil && now() >= (nextCheck[host] ?? .distantPast) {
            nextCheck[host] = now().addingTimeInterval(12)
            tasks[host] = Task { [weak self] in
                guard let self else { return }
                defer { self.tasks[host] = nil }
                guard let connection = try? await self.connect(host),
                      let loaded = try? await connection.loadedThreads() else { return }
                // Rollout task_complete can also close a failed turn. The owner
                // supplies the latest turn status and the authoritative error.
                for id in ids.intersection(loaded).sorted() {
                    guard !Task.isCancelled,
                          AutoContinueOption.allCases.contains(where: self.settings.isEnabled) else { return }
                    try? await self.recover(threadID: id, host: host, using: connection)
                }
            }
        }
    }

    func stop() {
        for task in tasks.values { task.cancel() }
        nextCheck.removeAll()
    }

    func recover(threadID: String, host: AutoContinueHost, using connection: any AutoContinueConnection) async throws {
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
        guard settings.claim(key: host.attemptKey(threadID: threadID), failed: failed, history: turns, now: now()) else { return }
        switch option {
        case .goal: try await connection.restoreGoal(threadID: threadID)
        case .ordinary: try await connection.continueOrdinary(threadID: threadID, after: failed)
        }
    }
}
