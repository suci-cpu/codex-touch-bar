import Foundation

struct CurrentSessionProvider: SessionFetching, Sendable {
    private let root: URL
    private let now: @Sendable () -> Date
    private let selectedThread: SelectedThreadState?
    private let metadata: (any ThreadMetadataReading)?
    private let snapshots: any SessionSnapshotCaching

    init(
        root: URL = FileManager.default.homeDirectoryForCurrentUser.appending(path: ".codex"),
        now: @escaping @Sendable () -> Date = { .now },
        selectedThread: SelectedThreadState? = nil,
        metadata: (any ThreadMetadataReading)? = nil,
        snapshots: any SessionSnapshotCaching = SessionSnapshotCache()
    ) {
        self.root = root
        self.now = now
        self.selectedThread = selectedThread
        self.metadata = metadata
        self.snapshots = snapshots
    }

    func fetchSession() async throws -> CurrentSessionSnapshot {
        let root = root
        let now = now
        let selectedThread = selectedThread
        let metadata = metadata
        let snapshots = snapshots
        try Task.checkCancellation()
        let (candidates, archivedIDs) = try await Task.detached(priority: .utility) {
            (SessionLogUsageProvider.candidateFiles(root: root, includingArchived: false),
             try CodexArchivedThreads.read(root: root))
        }.value
        if let threadID = selectedThread?.threadID {
            guard !archivedIDs.contains(threadID) else { throw UsageError.unavailable }
            let threadMetadata = await Task.detached(priority: .utility) {
                Self.metadata(for: threadID, using: metadata)
            }.value
            let exactCandidates = candidates.filter {
                Self.threadID(inRolloutFilename: $0.file) == threadID
                    || $0.file.standardizedFileURL == threadMetadata?.rolloutURL.standardizedFileURL
            }
            let candidatesToRead = exactCandidates.isEmpty ? candidates : exactCandidates
            var matching: [CurrentSessionSnapshot] = []
            for candidate in candidatesToRead {
                try Task.checkCancellation()
                if let snapshot = await snapshots.snapshot(in: candidate),
                   snapshot.threadID == threadID {
                    matching.append(snapshot)
                }
            }
            if let snapshot = matching.max(by: { $0.observedAt < $1.observedAt }) {
                return snapshot.with(metadata: threadMetadata)
            }
            return CurrentSessionSnapshot(
                sessionID: threadMetadata?.rolloutURL.path ?? "selected-thread",
                threadID: threadID,
                title: threadMetadata?.title,
                usedTokens: 0,
                contextWindow: 0,
                model: threadMetadata?.model,
                effort: threadMetadata?.effort,
                observedAt: now(),
                isPlaceholder: true
            )
        }

        var newest: CurrentSessionSnapshot?
        for candidate in candidates {
            try Task.checkCancellation()
            guard let snapshot = await snapshots.snapshot(in: candidate),
                  !archivedIDs.contains(snapshot.threadID ?? "") else { continue }
            if newest == nil || snapshot.observedAt > newest!.observedAt { newest = snapshot }
        }
        guard var snapshot = newest,
              now().timeIntervalSince(snapshot.observedAt) <= 900
        else { throw UsageError.unavailable }
        if let threadID = snapshot.threadID {
            let threadMetadata = await Task.detached(priority: .utility) {
                Self.metadata(for: threadID, using: metadata)
            }.value
            snapshot = snapshot.with(metadata: threadMetadata)
        }
        return snapshot
    }

    private static func metadata(
        for threadID: String,
        using reader: (any ThreadMetadataReading)?
    ) -> CodexThreadMetadata? {
        do { return try reader?.metadata(for: threadID) }
        catch { return nil }
    }

    static func executionState(in data: Data) -> SessionExecutionState? {
        runtimeState(in: data)?.state
    }

    static func activeSince(in data: Data) -> Date? {
        runtimeState(in: data)?.activeSince
    }

    private static func runtimeState(
        in data: Data
    ) -> SessionRuntimeObservation? {
        var completedCalls = Set<String>()
        for line in data.split(separator: 0x0A).reversed() {
            guard let event = try? JSONDecoder.currentSession.decode(
                SessionRuntimeEvent.self,
                from: Data(line)
            ) else { continue }

            if event.type == "response_item" {
                if event.payload.type == "custom_tool_call_output",
                   let callID = event.payload.callID {
                    completedCalls.insert(callID)
                    continue
                }
                if event.payload.type == "custom_tool_call",
                   let name = event.payload.name?.lowercased(),
                   Self.attentionToolNames.contains(name),
                   event.payload.callID.map({ !completedCalls.contains($0) }) != false {
                    return .init(state: .waiting, observedAt: event.timestamp, activeSince: nil)
                }
            }

            guard event.type == "event_msg", let runtimeType = event.payload.type else {
                continue
            }
            switch runtimeType {
            case "task_complete":
                return .init(state: event.payload.hasError ? .error : .idle,
                             observedAt: event.timestamp, activeSince: nil)
            case "task_started":
                return .init(
                    state: .working,
                    observedAt: event.timestamp,
                    activeSince: event.timestamp
                )
            case "task_failed", "stream_error", "turn_aborted", "error":
                return .init(state: .error, observedAt: event.timestamp, activeSince: nil)
            case "request_user_input", "request_onboarding_input", "request_option_picker":
                return .init(state: .waiting, observedAt: event.timestamp, activeSince: nil)
            default: continue
            }
        }
        return nil
    }

    fileprivate static let attentionToolNames: Set<String> = [
        "request_user_input",
        "request_onboarding_input",
        "request_option_picker",
        "setup_codex_step",
    ]

    fileprivate static func normalizedThreadID(_ value: String?) -> String? {
        guard let value, let identifier = UUID(uuidString: value) else { return nil }
        return identifier.uuidString.lowercased()
    }

    static func threadID(inRolloutFilename file: URL) -> String? {
        let name = file.deletingPathExtension().lastPathComponent
        return normalizedThreadID(String(name.suffix(36)))
    }
}

struct SessionSnapshotAccumulator {
    private var identity: String?
    private var metadata: [SessionMetadataEvent] = []
    private var settings: [SessionSettingsEvent] = []
    private var latestToken: SessionTokenEvent?
    private var cumulativeTokens: Int?
    private var cumulativeTokensAt: Date?
    private var runtime: SessionRuntimeObservation?
    private var taskStartedAt: Date?
    private var lastTurnDuration: TimeInterval?
    private var pendingAttentionCalls = Set<String>()

    mutating func consume(_ data: Data) {
        for line in data.split(separator: 0x0A) {
            consumeLine(Data(line))
        }
    }

    func snapshot(in candidate: SafeSessionCandidate) -> CurrentSessionSnapshot? {
        let token = latestToken
        let context = metadata.max(by: { $0.timestamp < $1.timestamp })
        let appliedSettings = settings.max(by: { $0.timestamp < $1.timestamp })
        guard token != nil || cumulativeTokens != nil || runtime != nil || context != nil || appliedSettings != nil else { return nil }
        let modelObservedAt = [context?.timestamp, appliedSettings?.timestamp].compactMap { $0 }.max()
        let contextEffort = context?.payload.effort ?? context?.payload.collaborationMode?.settings?.reasoningEffort
        let applied = appliedSettings?.payload.threadSettings
        let latestIsSettings = appliedSettings.map { $0.timestamp >= (context?.timestamp ?? .distantPast) } ?? false
        let model = latestIsSettings ? (applied?.model ?? context?.payload.model) : (context?.payload.model ?? applied?.model)
        let effort = latestIsSettings ? (applied?.reasoningEffort ?? contextEffort) : (contextEffort ?? applied?.reasoningEffort)
        let serviceTier = latestIsSettings ? applied?.serviceTier : context?.payload.serviceTier
        return CurrentSessionSnapshot(
            sessionID: candidate.file.path,
            threadID: CurrentSessionProvider.normalizedThreadID(identity)
                ?? CurrentSessionProvider.threadID(inRolloutFilename: candidate.file),
            usedTokens: token?.payload.info.lastTokenUsage?.totalTokens ?? 0,
            contextWindow: token?.payload.info.modelContextWindow ?? 0,
            cumulativeTokens: cumulativeTokens,
            model: model,
            effort: effort,
            serviceTier: serviceTier,
            observedAt: [token?.timestamp, cumulativeTokensAt].compactMap { $0 }.max() ?? runtime?.observedAt ?? modelObservedAt ?? .distantPast,
            lastActivityAt: [token?.timestamp, runtime?.observedAt].compactMap { $0 }.max(),
            contextObservedAt: token?.timestamp,
            modelObservedAt: modelObservedAt,
            activeSince: runtime?.activeSince,
            lastTurnDuration: lastTurnDuration,
            executionStateObservedAt: runtime?.observedAt,
            executionState: runtime?.state ?? .unknown
        )
    }

    private mutating func consumeLine(_ bytes: Data) {
        if identity == nil,
           let event = try? JSONDecoder.currentSession.decode(SessionIdentityEvent.self, from: bytes),
           event.type == "session_meta" {
            identity = event.payload.sessionID
        }
        if let event = try? JSONDecoder.currentSession.decode(SessionMetadataEvent.self, from: bytes),
           event.type == "turn_context" {
            metadata.append(event)
            if metadata.count > 64 { metadata.removeFirst(metadata.count - 64) }
        }
        if let event = try? JSONDecoder.currentSession.decode(SessionSettingsEvent.self, from: bytes),
           event.type == "event_msg", event.payload.type == "thread_settings_applied" {
            settings.append(event)
            if settings.count > 64 { settings.removeFirst(settings.count - 64) }
        }
        if let event = try? JSONDecoder.currentSession.decode(SessionTokenEvent.self, from: bytes),
           event.type == "event_msg", event.payload.type == "token_count" {
            if let total = event.payload.info.totalTokenUsage?.cumulative {
                cumulativeTokens = CumulativeTokenDisplay.merge(cumulativeTokens, total)
                cumulativeTokensAt = max(cumulativeTokensAt ?? .distantPast, event.timestamp)
            }
            if (event.payload.info.lastTokenUsage?.totalTokens ?? -1) >= 0,
               (event.payload.info.modelContextWindow ?? 0) > 0,
               latestToken == nil || event.timestamp >= latestToken!.timestamp {
                latestToken = event
            }
            // Progress confirms an already-running turn is still publishing.
            // Do not let a long task age out solely because task_started is old,
            // and never revive a completed/waiting turn from a later token count.
            if runtime?.state == .working,
               event.timestamp >= (runtime?.observedAt ?? .distantPast) {
                runtime = .init(state: .working, observedAt: event.timestamp,
                                activeSince: taskStartedAt)
            }
        }
        guard let event = try? JSONDecoder.currentSession.decode(
            SessionRuntimeEvent.self,
            from: bytes
        ) else { return }
        consumeRuntime(event)
    }

    private mutating func consumeRuntime(_ event: SessionRuntimeEvent) {
        if event.type == "response_item" {
            if event.payload.type == "custom_tool_call_output",
               let callID = event.payload.callID {
                pendingAttentionCalls.remove(callID)
                if pendingAttentionCalls.isEmpty, runtime?.state == .waiting {
                    runtime = .init(
                        state: .working,
                        observedAt: event.timestamp,
                        activeSince: taskStartedAt
                    )
                }
                return
            }
            if event.payload.type == "custom_tool_call",
               let name = event.payload.name?.lowercased(),
               CurrentSessionProvider.attentionToolNames.contains(name),
               let callID = event.payload.callID {
                pendingAttentionCalls.insert(callID)
                runtime = .init(state: .waiting, observedAt: event.timestamp, activeSince: taskStartedAt)
                return
            }
        }

        guard event.type == "event_msg", let runtimeType = event.payload.type else { return }
        switch runtimeType {
        case "task_complete":
            pendingAttentionCalls.removeAll()
            lastTurnDuration = event.duration(since: taskStartedAt) ?? lastTurnDuration
            taskStartedAt = nil
            runtime = .init(state: event.payload.hasError ? .error : .idle,
                            observedAt: event.timestamp, activeSince: nil)
        case "task_started":
            pendingAttentionCalls.removeAll()
            taskStartedAt = event.timestamp
            runtime = .init(
                state: .working,
                observedAt: event.timestamp,
                activeSince: event.timestamp
            )
        case "task_failed", "stream_error", "turn_aborted", "error":
            pendingAttentionCalls.removeAll()
            if runtimeType == "task_failed" || runtimeType == "turn_aborted" {
                lastTurnDuration = event.duration(since: taskStartedAt) ?? lastTurnDuration
            }
            taskStartedAt = nil
            runtime = .init(state: .error, observedAt: event.timestamp, activeSince: nil)
        case "request_user_input", "request_onboarding_input", "request_option_picker":
            runtime = .init(state: .waiting, observedAt: event.timestamp, activeSince: taskStartedAt)
        default:
            break
        }
    }
}

private extension CurrentSessionSnapshot {
    func with(metadata: CodexThreadMetadata?) -> Self {
        .init(
            sessionID: sessionID,
            threadID: threadID,
            title: metadata?.title,
            usedTokens: usedTokens,
            contextWindow: contextWindow,
            cumulativeTokens: cumulativeTokens,
            model: model ?? metadata?.model,
            effort: effort ?? metadata?.effort,
            serviceTier: serviceTier,
            observedAt: observedAt,
            lastActivityAt: lastActivityAt,
            contextObservedAt: contextObservedAt,
            modelObservedAt: modelObservedAt,
            activeSince: activeSince,
            lastTurnDuration: lastTurnDuration,
            isCompactingContext: isCompactingContext,
            projectName: projectName,
            projectID: projectID,
            hostName: hostName,
            providerID: providerID,
            hostID: hostID,
            hostKind: hostKind,
            openURL: openURL,
            isPlaceholder: isPlaceholder,
            executionStateObservedAt: executionStateObservedAt,
            executionState: executionState
        )
    }
}

private struct SessionRuntimeObservation: Sendable {
    let state: SessionExecutionState
    let observedAt: Date?
    let activeSince: Date?
}

private struct SessionSettingsEvent: Decodable {
    let timestamp: Date
    let type: String
    let payload: Payload

    struct Payload: Decodable {
        let type: String
        let threadSettings: ThreadSettings
        enum CodingKeys: String, CodingKey {
            case type
            case threadSettings = "thread_settings"
        }
    }

    struct ThreadSettings: Decodable {
        let model: String?
        let reasoningEffort: String?
        let serviceTier: String?
        enum CodingKeys: String, CodingKey {
            case model
            case reasoningEffort = "reasoning_effort"
            case serviceTier = "service_tier"
        }
    }
}

private struct SessionIdentityEvent: Decodable {
    let type: String
    let payload: Payload

    struct Payload: Decodable {
        let sessionID: String
        enum CodingKeys: String, CodingKey { case sessionID = "session_id" }
    }
}

private struct SessionTokenEvent: Decodable {
    let timestamp: Date
    let type: String
    let payload: Payload

    struct Payload: Decodable {
        let type: String
        let info: Info
    }

    struct Info: Decodable {
        let lastTokenUsage: TokenUsage?
        let totalTokenUsage: TokenUsage?
        let modelContextWindow: Int?

        enum CodingKeys: String, CodingKey {
            case lastTokenUsage = "last_token_usage"
            case totalTokenUsage = "total_token_usage"
            case modelContextWindow = "model_context_window"
        }
    }

    struct TokenUsage: Decodable {
        let totalTokens: Int?
        let inputTokens: Int?
        let outputTokens: Int?

        var cumulative: Int? {
            CumulativeTokenDisplay.count(input: inputTokens, output: outputTokens, total: totalTokens)
        }

        enum CodingKeys: String, CodingKey {
            case totalTokens = "total_tokens"
            case inputTokens = "input_tokens"
            case outputTokens = "output_tokens"
        }
    }
}

private struct SessionMetadataEvent: Decodable {
    let timestamp: Date
    let type: String
    let payload: Payload

    struct Payload: Decodable {
        let model: String?
        let effort: String?
        let serviceTier: String?
        let collaborationMode: CollaborationMode?
        enum CodingKeys: String, CodingKey {
            case model, effort
            case serviceTier = "service_tier"
            case collaborationMode = "collaboration_mode"
        }
    }

    struct CollaborationMode: Decodable {
        let settings: Settings?
    }

    struct Settings: Decodable {
        let reasoningEffort: String?
        enum CodingKeys: String, CodingKey { case reasoningEffort = "reasoning_effort" }
    }
}

private struct SessionRuntimeEvent: Decodable {
    let timestamp: Date?
    let type: String
    let payload: Payload

    func duration(since startedAt: Date?) -> TimeInterval? {
        if let milliseconds = payload.durationMilliseconds, milliseconds.isFinite, milliseconds >= 0 {
            return milliseconds / 1_000
        }
        func date(_ seconds: TimeInterval?) -> Date? {
            seconds.flatMap { $0.isFinite && $0 > 0 ? Date(timeIntervalSince1970: $0) : nil }
        }
        guard let start = date(payload.startedAt) ?? startedAt,
              let end = date(payload.completedAt) ?? timestamp, end >= start else { return nil }
        return end.timeIntervalSince(start)
    }

    struct Payload: Decodable {
        let type: String?
        let name: String?
        let callID: String?
        let durationMilliseconds: TimeInterval?
        let startedAt: TimeInterval?
        let completedAt: TimeInterval?
        let hasError: Bool

        enum CodingKeys: String, CodingKey {
            case type, name
            case callID = "call_id"
            case durationMilliseconds = "duration_ms"
            case startedAt = "started_at"
            case completedAt = "completed_at"
            case error
        }

        init(from decoder: Decoder) throws {
            let values = try decoder.container(keyedBy: CodingKeys.self)
            type = try values.decodeIfPresent(String.self, forKey: .type)
            name = try values.decodeIfPresent(String.self, forKey: .name)
            callID = try values.decodeIfPresent(String.self, forKey: .callID)
            durationMilliseconds = try? values.decode(TimeInterval.self, forKey: .durationMilliseconds)
            startedAt = try? values.decode(TimeInterval.self, forKey: .startedAt)
            completedAt = try? values.decode(TimeInterval.self, forKey: .completedAt)
            hasError = values.contains(.error) && (try? values.decodeNil(forKey: .error)) != true
        }
    }
}

private extension JSONDecoder {
    static var currentSession: JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }
}
