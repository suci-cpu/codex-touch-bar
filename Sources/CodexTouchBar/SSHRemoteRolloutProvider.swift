import Foundation

/// A second source for managed SSH chats when the Desktop owner does not publish a live snapshot.
actor SSHRemoteRolloutProvider {
    private var cache: [String: [TaskIdentity: CodexDesktopThreadSnapshot]] = [:]
    private var nextRead: [String: Date] = [:]
    private var inFlight: Set<String> = []

    func snapshots(for identities: [TaskIdentity]) -> [TaskIdentity: CodexDesktopThreadSnapshot] {
        let hosts = Dictionary(grouping: identities, by: \.hostID)
        let now = Date.now
        var available: [TaskIdentity: CodexDesktopThreadSnapshot] = [:]
        for (host, threads) in hosts {
            for thread in threads { available[thread] = cache[host]?[thread] }
            guard let alias = Self.managedAlias(for: host), !inFlight.contains(host),
                  now >= (nextRead[host] ?? .distantPast) else { continue }
            inFlight.insert(host)
            Task.detached(priority: .utility) {
                let result = Self.read(host: host, alias: alias, threads: threads)
                await self.finish(host: host, result: result)
            }
        }
        return available
    }

    private func finish(host: String, result: [TaskIdentity: CodexDesktopThreadSnapshot]?) {
        inFlight.remove(host)
        if let result { cache[host] = result }
        nextRead[host] = .now.addingTimeInterval(result == nil ? 30 : 5)
    }

    static func managedAlias(for host: String) -> String? {
        let prefix = "remote-ssh-codex-managed:"
        guard host.hasPrefix(prefix) else { return nil }
        let alias = String(host.dropFirst(prefix.count))
        guard alias.range(of: #"\A[A-Za-z0-9][A-Za-z0-9_.-]{0,79}\z"#, options: .regularExpression) != nil
        else { return nil }
        return alias
    }

    private struct Record: Decodable {
        let threadID: String
        let state: String?
        let startedAt: TimeInterval?
        let lastTurnDuration: TimeInterval?
        let lastActivityAt: TimeInterval?
        let model: String?
        let effort: String?
        let serviceTier: String?
        let usedTokens: Int?
        let contextWindow: Int?
        let cumulativeTokens: Int?
        let contextObservedAt: TimeInterval?
        let modelObservedAt: TimeInterval?
    }

    private static func read(
        host: String, alias: String, threads: [TaskIdentity]
    ) -> [TaskIdentity: CodexDesktopThreadSnapshot]? {
        let ids = threads.map(\.threadID).filter { UUID(uuidString: $0) != nil }.prefix(128)
        guard !ids.isEmpty else { return [:] }
        let quotedScript = "'" + script.replacingOccurrences(of: "'", with: "'\\''") + "'"
        let remoteCommand = "python3 -c \(quotedScript) \(ids.joined(separator: " "))"
        guard let output = BoundedCommandOutput.read(
            executable: URL(filePath: "/usr/bin/ssh"),
            arguments: ["-T", "-o", "BatchMode=yes", "-o", "StrictHostKeyChecking=yes",
                        "-o", "ConnectTimeout=3", "-o", "ServerAliveInterval=3", "-o",
                        "ServerAliveCountMax=1", alias, remoteCommand],
            timeout: 8, maximumBytes: 96 * 1_024
        ), let records = try? JSONDecoder().decode([Record].self, from: output) else { return nil }
        let now = Date.now
        let accepted = Set(ids)
        return records.reduce(into: [:]) { snapshots, record in
            guard accepted.contains(record.threadID) else { return }
            let identity = TaskIdentity(hostID: host, threadID: record.threadID)
            snapshots[identity] = CodexDesktopThreadSnapshot(
                identity: identity, source: .sshRollout, observedAt: now,
                usedTokens: record.usedTokens, contextWindow: record.contextWindow,
                cumulativeTokens: record.cumulativeTokens,
                model: record.model, effort: record.effort, serviceTier: record.serviceTier,
                executionState: record.state.flatMap(SessionExecutionState.init(rawValue:)),
                activeSince: record.startedAt.map(Date.init(timeIntervalSince1970:)),
                lastTurnDuration: record.lastTurnDuration,
                lastActivityAt: record.lastActivityAt.map(Date.init(timeIntervalSince1970:)),
                contextObservedAt: record.contextObservedAt.map(Date.init(timeIntervalSince1970:)),
                modelObservedAt: record.modelObservedAt.map(Date.init(timeIntervalSince1970:))
            )
        }
    }

    // Only the selected thread's lifecycle, model and token totals leave the host.
    // Read-only SQLite indexes avoid directory scans on every poll.
    private static let script = #"""
    import datetime, json, math, os, pathlib, signal, sqlite3, sys, time

    signal.alarm(6)
    home = pathlib.Path(os.environ.get('CODEX_HOME', str(pathlib.Path.home() / '.codex')))
    root = (home / 'sessions').resolve()
    ids = set(sys.argv[1:])
    paths = {}
    stored_settings = {}
    for index in sorted(home.glob('state_*.sqlite'), reverse=True)[:3]:
        try:
            with sqlite3.connect(index.resolve().as_uri() + '?mode=ro', uri=True, timeout=1) as db:
                marks = ','.join('?' for _ in ids)
                columns = {column[1] for column in db.execute('pragma table_info(threads)')}
                model_column = 'model' if 'model' in columns else 'NULL'
                effort_column = 'reasoning_effort' if 'reasoning_effort' in columns else 'NULL'
                for thread, path, model, effort in db.execute(
                        'select id, rollout_path, ' + model_column + ', ' + effort_column + ' from threads '
                        'where archived=0 and id in (' + marks + ')', tuple(ids)):
                    if path:
                        paths.setdefault(thread, pathlib.Path(path))
                        stored_settings.setdefault(thread, (model, effort))
        except sqlite3.Error:
            continue

    for thread in ids - paths.keys():
        try:
            milliseconds = int(thread.replace('-', '')[:12], 16)
            date = datetime.datetime.fromtimestamp(milliseconds / 1000, datetime.timezone.utc)
            for offset in (0, -1, 1):
                folder = root / (date + datetime.timedelta(days=offset)).strftime('%Y/%m/%d')
                path = next(folder.glob('rollout-*-' + thread + '.jsonl'), None)
                if path is not None:
                    paths[thread] = path
                    break
        except (ValueError, OverflowError, OSError):
            continue

    def number(value):
        return type(value) in (int, float) and math.isfinite(value)

    def duration(data, started, stamp):
        milliseconds = data.get('duration_ms')
        if number(milliseconds) and milliseconds >= 0:
            return milliseconds / 1000
        start, end = data.get('started_at'), data.get('completed_at')
        start = start if number(start) and start > 0 else started
        end = end if number(end) and end > 0 else stamp
        return end - start if start is not None and end >= start else None

    def sample(thread, path, count, now):
        result = {'threadID': thread}
        last_activity = 0
        token_at = 0
        model_at = 0
        terminal = False
        turn_started = None
        with path.open('rb') as stream:
            stream.seek(-count, 2)
            for line in stream:
                try:
                    event = json.loads(line)
                    data = event.get('payload') or {}
                    stamp = datetime.datetime.fromisoformat(event['timestamp'].replace('Z', '+00:00')).timestamp()
                except (ValueError, KeyError, AttributeError, TypeError):
                    continue
                if not isinstance(data, dict) or stamp > now + 5:
                    continue
                kind = data.get('type') if event.get('type') == 'event_msg' else event.get('type')
                if kind == 'task_started':
                    turn_started = stamp
                    result.update(state='working', startedAt=stamp)
                    last_activity = stamp
                    terminal = False
                elif kind in ('task_complete', 'task_failed', 'stream_error', 'turn_aborted', 'error'):
                    succeeded = kind == 'task_complete' and data.get('error') is None
                    result.update(state='idle' if succeeded else 'error', startedAt=None)
                    last_activity = stamp
                    terminal = kind in ('task_complete', 'task_failed', 'turn_aborted')
                    if terminal:
                        measured = duration(data, turn_started, stamp)
                        if measured is not None:
                            result['lastTurnDuration'] = measured
                        turn_started = None
                elif kind in ('request_user_input', 'request_onboarding_input', 'request_option_picker'):
                    result.update(state='waiting', startedAt=turn_started)
                    last_activity = stamp
                    terminal = False
                elif kind == 'token_count' and isinstance(data.get('info'), dict):
                    info = data['info']
                    totals = info.get('total_token_usage')
                    if isinstance(totals, dict):
                        inp, out = totals.get('input_tokens'), totals.get('output_tokens')
                        count = inp + out if all(type(n) is int and n >= 0 for n in (inp, out)) else totals.get('total_tokens')
                        if type(count) is int and 0 <= count <= 2**63 - 1:
                            result['cumulativeTokens'] = max(result.get('cumulativeTokens', 0), count)
                    usage = info.get('last_token_usage') or {}
                    used, window = usage.get('total_tokens'), info.get('model_context_window')
                    if isinstance(used, int) and isinstance(window, int) and used >= 0 and window > 0:
                        result.update(usedTokens=used, contextWindow=window)
                        token_at = stamp
                        if result.get('state') == 'working':
                            last_activity = stamp
                elif kind in ('turn_context', 'thread_settings_applied'):
                    settings = data if kind == 'turn_context' else data.get('thread_settings')
                    if isinstance(settings, dict):
                        for key, value in (('model', settings.get('model')),
                                           ('effort', settings.get('effort') or settings.get('reasoning_effort')),
                                           ('serviceTier', settings.get('service_tier'))):
                            if isinstance(value, str) and len(value) <= 128:
                                result[key] = value
                        model_at = stamp

        if not terminal and now - last_activity > 45:
            result.update(state=None, startedAt=None)
        model, effort = stored_settings.get(thread, (None, None))
        for key, value in (('model', model), ('effort', effort)):
            if not result.get(key) and isinstance(value, str) and len(value) <= 128:
                result[key] = value
        if token_at > 0:
            result['contextObservedAt'] = token_at
        if model_at > 0:
            result['modelObservedAt'] = model_at
        activity = max(last_activity, token_at)
        if activity > 0:
            result['lastActivityAt'] = activity
        return result

    now = time.time()
    files = []
    for thread, path in paths.items():
        try:
            path = path.resolve(strict=True)
            stat = path.stat()
            if root in path.parents and path.is_file() and path.name.endswith('-' + thread + '.jsonl'):
                files.append((stat.st_mtime, stat.st_size, thread, path))
        except OSError:
            continue
    results = []
    budget = 24 * 1024 * 1024
    for modified, size, thread, path in sorted(files, reverse=True):
        if budget <= 0:
            break
        tail_limit = 6 * 1024 * 1024 if now - modified <= 300 else 256 * 1024
        count = min(size, budget, tail_limit)
        if count:
            try:
                results.append(sample(thread, path, count, now))
            except OSError:
                continue
            budget -= count
    print(json.dumps(results, separators=(',', ':')))
    """#
}
