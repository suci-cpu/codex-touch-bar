import CryptoKit
import Darwin
import Dispatch
import Foundation

/// Uses the running app-server's user-owned control socket. Connecting never
/// launches an app-server or loads a thread in a second process.
actor CodexRecoveryConnection: AutoContinueConnection {
    private let socket: RecoveryWebSocket
    private var nextID = 0

    private init(socket: RecoveryWebSocket) {
        self.socket = socket
    }

    static func open(host: AutoContinueHost) async throws -> CodexRecoveryConnection {
        switch host {
        case .local: return try await open()
        case .ssh(let alias):
            let socket = try await RecoveryWebSocket.run { try RecoveryWebSocket(sshAlias: alias) }
            let client = CodexRecoveryConnection(socket: socket)
            try await client.initialize()
            return client
        }
    }

    static func open(controlSocket: URL = defaultControlSocket()) async throws -> CodexRecoveryConnection {
        let socket = try await RecoveryWebSocket.run { try RecoveryWebSocket(url: controlSocket) }
        let client = CodexRecoveryConnection(socket: socket)
        try await client.initialize()
        return client
    }

    private static func defaultControlSocket() -> URL {
        let home = FileManager.default.homeDirectoryForCurrentUser
        return home.appending(path: ".codex/app-server-control/app-server-control.sock")
    }

    private func initialize() async throws {
        let _: Empty = try await request("initialize", [
            "clientInfo": ["name": "codex-touch-bar", "version": ApplicationVersion.current.version ?? "development"],
            "capabilities": ["experimentalApi": true, "requestAttestation": false],
        ])
        let socket = self.socket
        try await RecoveryWebSocket.run(on: socket.ioQueue) {
            try socket.send(Data(#"{"method":"initialized"}"#.utf8), opcode: 1)
        }
    }

    func loadedThreads() async throws -> Set<String> {
        struct Page: Decodable { let data: [String]; let nextCursor: String? }
        var ids = Set<String>()
        var cursors = Set<String>()
        var params: [String: Any] = ["limit": 100]
        while true {
            let page: Page = try await request("thread/loaded/list", params)
            ids.formUnion(page.data.map { $0.lowercased() })
            guard let cursor = page.nextCursor else { return ids }
            guard cursors.insert(cursor).inserted else { throw CodexAppServerError.invalidResponse }
            params["cursor"] = cursor
        }
    }

    func turns(threadID: String) async throws -> [AutoContinueTurn] {
        let result: TurnList = try await request("thread/turns/list", [
            "threadId": threadID, "limit": 8, "sortDirection": "desc", "itemsView": "notLoaded",
        ])
        return result.data
    }

    func goal(threadID: String) async throws -> AutoContinueGoal? {
        let result: GoalResult = try await request("thread/goal/get", ["threadId": threadID])
        if let goal = result.goal, goal.threadId != threadID {
            throw CodexAppServerError.invalidResponse
        }
        return result.goal
    }

    func isIdle(threadID: String) async throws -> Bool {
        let result: ThreadResult = try await request("thread/read", ["threadId": threadID])
        return result.thread.id == threadID && !result.thread.ephemeral
            && ["idle", "systemError"].contains(result.thread.status.type)
    }

    func restoreGoal(threadID: String) async throws {
        let result: GoalResult = try await request("thread/goal/set", [
            "threadId": threadID, "status": "active", "origin": "automatic",
        ])
        guard result.goal?.threadId == threadID, result.goal?.status == "active" else {
            throw CodexAppServerError.invalidResponse
        }
    }

    func continueOrdinary(threadID: String, after turn: AutoContinueTurn) async throws {
        var parameters: [String: Any] = [
            "threadId": threadID, "input": [["type": "text", "text": "继续", "text_elements": [] as [String]]],
            "clientUserMessageId": UUID().uuidString.lowercased(), "parentTurnId": turn.id,
        ]
        if let root = turn.rootTurnId, UUID(uuidString: root) != nil {
            parameters["rootTurnId"] = root
        }
        let _: TurnStarted = try await request("turn/start", parameters)
    }

    private func request<Result: Decodable & Sendable>(
        _ method: String, _ params: [String: Any]
    ) async throws -> Result {
        try Task.checkCancellation()
        nextID += 1
        let id = nextID
        let payload = try JSONSerialization.data(withJSONObject: [
            "id": id, "method": method, "params": params,
        ])
        let socket = self.socket
        return try await RecoveryWebSocket.run(on: socket.ioQueue) {
            let deadline = DispatchTime.now() + .seconds(4)
            try socket.send(payload, opcode: 1)
            for _ in 0..<128 {
                let data = try socket.receive(before: deadline)
                let decoder = JSONDecoder()
                guard let envelope = try? decoder.decode(ResponseID.self, from: data),
                      envelope.id == id else { continue }
                let response = try decoder.decode(Response<Result>.self, from: data)
                if let error = response.error { throw CodexAppServerError.serverError(code: error.code) }
                guard let result = response.result else { throw CodexAppServerError.invalidResponse }
                return result
            }
            throw CodexAppServerError.invalidResponse
        }
    }

    private struct ResponseID: Decodable { let id: Int }
    private struct Response<Result: Decodable>: Decodable {
        let result: Result?
        let error: RPCError?
    }
    private struct RPCError: Decodable { let code: Int }
    private struct Empty: Decodable, Sendable {}
    private struct TurnList: Decodable, Sendable { let data: [AutoContinueTurn] }
    private struct TurnStarted: Decodable, Sendable {
        struct Turn: Decodable, Sendable { let id: String }
        let turn: Turn
    }
    private struct ThreadResult: Decodable, Sendable {
        struct Thread: Decodable, Sendable {
            struct Status: Decodable, Sendable { let type: String }
            let id: String
            let ephemeral: Bool
            let status: Status
        }
        let thread: Thread
    }
    private struct GoalResult: Decodable, Sendable {
        let goal: AutoContinueGoal?

        enum CodingKeys: String, CodingKey { case goal }

        init(from decoder: any Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            guard container.contains(.goal) else { throw CodexAppServerError.invalidResponse }
            goal = try container.decodeIfPresent(AutoContinueGoal.self, forKey: .goal)
        }
    }
}

/// The app-server's Unix endpoint speaks WebSocket. Socket I/O is serialized on
/// the utility queue; the receiver owns the descriptor for its entire lifetime.
private final class RecoveryWebSocket: @unchecked Sendable {
    let ioQueue = DispatchQueue(label: "io.github.suci-cpu.CodexTouchBar.recovery-socket", qos: .utility)
    private static let maximumMessageBytes = 1_048_576
    private let descriptor: Int32
    private var ssh: Process?

    static func run<Value: Sendable>(
        on queue: DispatchQueue = .global(qos: .utility), _ operation: @escaping @Sendable () throws -> Value
    ) async throws -> Value {
        try Task.checkCancellation()
        return try await withCheckedThrowingContinuation { continuation in
            queue.async { continuation.resume(with: Result(catching: operation)) }
        }
    }


    init(url: URL) throws {
        let path = url.resolvingSymlinksInPath().path
        let socket = try CodexDesktopIPCClient.connectSocket(at: path, timeoutSeconds: 4)
        do {
            var owner = uid_t()
            var group = gid_t()
            guard getpeereid(socket, &owner, &group) == 0, owner == getuid() else {
                throw CodexAppServerError.unavailable
            }
            try Self.upgrade(descriptor: socket)
        } catch {
            Darwin.close(socket)
            throw error
        }
        descriptor = socket
    }

    init(sshAlias: String) throws {
        guard SSHRemoteRolloutProvider.managedAlias(for: "remote-ssh-codex-managed:" + sshAlias) == sshAlias
        else { throw CodexAppServerError.unavailable }

        var pair: [Int32] = [-1, -1]
        guard socketpair(AF_UNIX, SOCK_STREAM, 0, &pair) == 0 else { throw POSIXError(.ENOTCONN) }
        let stream = FileHandle(fileDescriptor: pair[1], closeOnDealloc: true)
        defer { try? stream.close() }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/ssh")
        // app-server proxy relays raw bytes to the existing remote control socket.
        // EOF on its stdin ends the relay even if the Touch Bar helper exits.
        process.arguments = ["-T", "-o", "BatchMode=yes", "-o", "StrictHostKeyChecking=yes",
                             "-o", "ConnectTimeout=4", "-o", "ClearAllForwardings=yes",
                             "-o", "ForwardAgent=no", "-o", "ForwardX11=no",
                             "--", sshAlias, "exec codex app-server proxy"]
        process.standardInput = stream
        process.standardOutput = stream
        process.standardError = FileHandle.nullDevice
        do {
            guard fcntl(pair[0], F_SETFD, FD_CLOEXEC) == 0 else { throw POSIXError(.EBADF) }
            try CodexDesktopIPCClient.configure(pair[0], timeoutSeconds: 4)
            try process.run()
            try Self.upgrade(descriptor: pair[0])
        } catch {
            Darwin.close(pair[0])
            if process.isRunning { process.terminate() }
            throw error
        }
        descriptor = pair[0]
        ssh = process
    }

    deinit {
        Darwin.close(descriptor)
        if let ssh, ssh.isRunning { ssh.terminate() }
    }

    private static func upgrade(descriptor: Int32) throws {
        let key = Data((0..<16).map { _ in UInt8.random(in: .min ... .max) }).base64EncodedString()
        let lines = [
            "GET / HTTP/1.1", "Host: localhost", "Upgrade: websocket", "Connection: Upgrade",
            "Sec-WebSocket-Key: \(key)", "Sec-WebSocket-Version: 13", "", "",
        ]
        try CodexDesktopIPCClient.write(Data(lines.joined(separator: "\r\n").utf8), to: descriptor)
        let deadline = DispatchTime.now() + .seconds(4)
        var header = Data()
        let separator: [UInt8] = [13, 10, 13, 10]
        while header.count < 8192, !header.suffix(4).elementsEqual(separator) {
            header.append(try CodexDesktopIPCClient.readExactly(1, from: descriptor, before: deadline))
        }
        let salt = "258EAFA5-E914-47DA-95CA-C5AB0DC85B11"
        let accept = Data(Insecure.SHA1.hash(data: Data((key + salt).utf8))).base64EncodedString()
        let response = String(decoding: header, as: UTF8.self).components(separatedBy: "\r\n")
        guard header.suffix(4).elementsEqual(separator),
              response.first?.hasPrefix("HTTP/1.1 101 ") == true,
              response.dropFirst().contains(where: { line in
                  let pair = line.split(separator: ":", maxSplits: 1)
                  return pair.count == 2 && pair[0].lowercased() == "sec-websocket-accept"
                      && pair[1].trimmingCharacters(in: .whitespaces) == accept
              }) else { throw CodexAppServerError.invalidResponse }
    }

    func send(_ payload: Data, opcode: UInt8) throws {
        guard payload.count <= UInt16.max else { throw CodexAppServerError.invalidResponse }
        var frame = Data([0x80 | opcode])
        if payload.count < 126 {
            frame.append(0x80 | UInt8(payload.count))
        } else {
            frame.append(contentsOf: [0xFE, UInt8(payload.count >> 8), UInt8(truncatingIfNeeded: payload.count)])
        }
        let mask = (0..<4).map { _ in UInt8.random(in: .min ... .max) }
        frame.append(contentsOf: mask)
        frame.append(contentsOf: payload.enumerated().map { $0.element ^ mask[$0.offset % mask.count] })
        try CodexDesktopIPCClient.write(frame, to: descriptor)
    }

    func receive(before deadline: DispatchTime) throws -> Data {
        var message = Data()
        var continuation = false
        while true {
            let header = try CodexDesktopIPCClient.readExactly(2, from: descriptor, before: deadline)
            let final = header[0] & 0x80 != 0
            let opcode = header[0] & 0x0F
            guard header[0] & 0x70 == 0, header[1] & 0x80 == 0 else {
                throw CodexAppServerError.invalidResponse
            }
            let shortLength = header[1] & 0x7F
            var length = UInt64(shortLength)
            if shortLength >= 126 {
                let bytes = try CodexDesktopIPCClient.readExactly(
                    shortLength == 126 ? 2 : 8, from: descriptor, before: deadline
                )
                length = bytes.reduce(UInt64(0)) { ($0 << 8) | UInt64($1) }
            }
            guard length <= UInt64(Self.maximumMessageBytes - message.count),
                  opcode < 8 || (final && length <= 125) else {
                throw CodexAppServerError.invalidResponse
            }
            let payload = try CodexDesktopIPCClient.readExactly(Int(length), from: descriptor, before: deadline)
            switch opcode {
            case 0 where continuation, 1 where !continuation:
                message.append(payload)
                if final { return message }
                continuation = true
            case 9: try send(payload, opcode: 10)
            case 10: continue
            case 8: throw CodexAppServerError.unavailable
            default: throw CodexAppServerError.invalidResponse
            }
        }
    }
}
