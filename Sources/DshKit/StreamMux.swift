import Foundation

/// Every streaming endpoint (`session/follow`, `session/control`, `workspace/follow`, …)
/// shares one WebSocket at `/api/remote.mux`. Each logical stream is opened with
/// `{type:"open", streamId, endpoint, payload:{args}}`; the engine answers with `item`
/// frames and finishes with `end` or `error`; the client may `cancel`.
///
/// Shape and behaviour follow fish-pocket's `Core/StreamMux.swift` (MIT).
public final class StreamMux: NSObject, @unchecked Sendable, URLSessionWebSocketDelegate {
    private struct State {
        var task: URLSessionWebSocketTask?
        var opened = false
        var waiters: [CheckedContinuation<Void, Error>] = []
        var streams: [String: AsyncThrowingStream<JSON, Error>.Continuation] = [:]
    }

    private let client: EngineClient
    private let lock = NSLock()
    private var state = State()

    public init(client: EngineClient) {
        self.client = client
        super.init()
    }

    /// Open one logical stream. The sequence ends on the engine's `end`, throws its `error`,
    /// and cancels the engine-side stream when the consumer stops iterating.
    public func open(_ endpoint: String, _ args: JSON) -> AsyncThrowingStream<JSON, Error> {
        openDuplex(endpoint, args).items
    }

    /// A stream that also carries the client's items up (terminal input, for example):
    /// `send` delivers one `item` frame on the same logical stream.
    public func openDuplex(
        _ endpoint: String,
        _ args: JSON
    ) -> (items: AsyncThrowingStream<JSON, Error>, send: @Sendable (JSON) async throws -> Void) {
        let streamId = UUID().uuidString.lowercased()

        let items = AsyncThrowingStream<JSON, Error> { continuation in
            lock.lock(); state.streams[streamId] = continuation; lock.unlock()

            continuation.onTermination = { [weak self] reason in
                guard let self else { return }
                self.lock.lock()
                let wasOpen = self.state.streams.removeValue(forKey: streamId) != nil
                self.lock.unlock()
                if case .cancelled = reason, wasOpen {
                    Task { try? await self.send(["type": "cancel", "streamId": .string(streamId)]) }
                }
            }

            Task {
                do {
                    try await self.send([
                        "type": "open",
                        "streamId": .string(streamId),
                        "endpoint": .string(endpoint),
                        "payload": ["args": args],
                    ])
                } catch {
                    self.finish(streamId, error)
                }
            }
        }

        let send: @Sendable (JSON) async throws -> Void = { [weak self] value in
            try await self?.send(["type": "item", "streamId": .string(streamId), "value": value])
        }
        return (items, send)
    }

    // MARK: - Frames

    private func send(_ frame: JSON) async throws {
        let task = try await socket()
        let text = frame.encodedString()
        try await task.send(.string(text))
    }

    private func finish(_ streamId: String, _ error: Error?) {
        lock.lock()
        let continuation = state.streams.removeValue(forKey: streamId)
        lock.unlock()
        continuation?.finish(throwing: error)
    }

    private func socket() async throws -> URLSessionWebSocketTask {
        lock.lock()
        let existing = state.opened ? state.task : nil
        let needsCreate = state.task == nil
        lock.unlock()
        if let existing { return existing }

        if needsCreate {
            guard var components = URLComponents(url: client.origin, resolvingAgainstBaseURL: false) else {
                throw EngineError(code: "WS_URL", message: "主机地址无效")
            }
            components.scheme = components.scheme == "https" ? "wss" : "ws"
            components.path = "/api/remote.mux"
            let request = client.request(try components.url ?? client.origin)
            let session = URLSession(configuration: .default, delegate: self, delegateQueue: nil)
            let task = session.webSocketTask(with: request)
            task.maximumMessageSize = 64 * 1024 * 1024      // long snapshots are big
            lock.lock(); state.task = task; lock.unlock()
            task.resume()
            receive(on: task)
        }

        try await withCheckedThrowingContinuation { continuation in
            lock.lock()
            if state.opened {
                lock.unlock()
                continuation.resume()
            } else {
                state.waiters.append(continuation)
                lock.unlock()
            }
        }
        lock.lock()
        let task = state.task
        lock.unlock()
        guard let task else { throw EngineError(code: "WS_CLOSED", message: "连接已断开") }
        return task
    }

    private func receive(on task: URLSessionWebSocketTask) {
        task.receive { [weak self] result in
            guard let self else { return }
            switch result {
            case let .success(message):
                let data: Data
                switch message {
                case let .string(text): data = Data(text.utf8)
                case let .data(bytes): data = bytes
                @unknown default: data = Data()
                }
                if let frame = try? JSON.parse(data) { self.dispatch(frame) }
                self.receive(on: task)
            case let .failure(error):
                self.drop(task, error)
            }
        }
    }

    private func dispatch(_ frame: JSON) {
        guard let streamId = frame["streamId"].string else { return }
        switch frame["type"].string {
        case "item":
            lock.lock()
            let continuation = state.streams[streamId]
            lock.unlock()
            continuation?.yield(frame["value"])
        case "end":
            finish(streamId, nil)
        case "error":
            let error = frame["error"]
            finish(streamId, EngineError(
                code: error["code"].string,
                message: error["message"].string ?? "流读取失败",
                detail: error
            ))
        default:
            break
        }
    }

    /// The socket closed: end every stream on it; the next `open` reconnects.
    private func drop(_ task: URLSessionWebSocketTask, _ error: Error) {
        lock.lock()
        guard state.task === task else { lock.unlock(); return }
        state.task = nil
        state.opened = false
        let streams = Array(state.streams.values)
        state.streams.removeAll()
        let waiting = state.waiters
        state.waiters.removeAll()
        lock.unlock()

        streams.forEach { $0.finish(throwing: error) }
        waiting.forEach { $0.resume(throwing: error) }
    }

    public func urlSession(
        _ session: URLSession,
        webSocketTask: URLSessionWebSocketTask,
        didOpenWithProtocol protocol: String?
    ) {
        lock.lock()
        state.opened = true
        let waiting = state.waiters
        state.waiters.removeAll()
        lock.unlock()
        waiting.forEach { $0.resume() }
    }

    public func urlSession(
        _ session: URLSession,
        webSocketTask: URLSessionWebSocketTask,
        didCloseWith closeCode: URLSessionWebSocketTask.CloseCode,
        reason: Data?
    ) {
        drop(webSocketTask, EngineError(code: "WS_CLOSED", message: "连接已断开"))
    }
}
