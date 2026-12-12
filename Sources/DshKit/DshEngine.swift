import Foundation

/// The eleven calls a chat client actually needs, plus the follow stream.
/// Everything else in the engine's API surface (`docs/api-schemas.json`) is optional for a first app.
public actor DshEngine {
    public enum PromptMode: String, Sendable {
        case queue
        case steer
    }

    public let origin: URL
    private let client: EngineClient
    private let mux: StreamMux
    private var authenticated = false
    private var token: String?

    public init(origin: URL, token: String? = nil) {
        self.origin = origin
        self.token = token
        self.client = EngineClient(origin: origin)
        self.mux = StreamMux(client: client)
    }

    public func authenticate() async throws {
        guard !authenticated else { return }
        try await client.authenticate(token: token)
        authenticated = true
    }

    public func updateToken(_ token: String?) async throws {
        self.token = token
        authenticated = false
        try await authenticate()
    }

    // MARK: - Sessions

    public func sessions() async throws -> [SessionSummary] {
        try await authenticate()
        let value = try await client.call("session/list", ["_request": [:]])
        // The host has used both a bare array and an object with a `sessions` field across versions.
        let rows = value.array.isEmpty ? value["sessions"].array : value.array
        return rows.compactMap { row in
            guard let id = row["id"].string ?? row["sessionId"].string else { return nil }
            return SessionSummary(
                id: id,
                title: row["title"].string ?? "新会话",
                workspaceId: row["workspaceId"].string,
                updatedAt: row["updatedAt"].double.map { Date(timeIntervalSince1970: $0 / 1000) },
                isRunning: row["running"].bool ?? row["isRunning"].bool ?? false
            )
        }
    }

    @discardableResult
    public func createSession(
        workspaceId: String? = nil,
        cwd: String? = nil,
        agentPreset: String? = nil
    ) async throws -> String {
        try await authenticate()
        var request: JSON = [:]
        if let workspaceId { request = request.setting("workspaceId", .string(workspaceId)) }
        if let cwd { request = request.setting("cwd", .string(cwd)) }
        if let agentPreset { request = request.setting("agentPreset", .string(agentPreset)) }

        let value = try await client.call("session/create", ["request": request])
        if let id = value.string { return id }
        if let id = value["sessionId"].string ?? value["id"].string { return id }
        throw EngineError(code: "session/create", message: "引擎没有返回会话 id", detail: value)
    }

    /// One backwards history page. `beforeSeq` is exclusive; pass `nil` for the newest page.
    public func page(
        sessionId: String,
        beforeSeq: Int? = nil,
        maxMessages: Int = 200,
        minTurns: Int = 2
    ) async throws -> (events: [SessionEvent], hasMore: Bool) {
        try await authenticate()
        var request: JSON = [
            "address": ["kind": "session", "sessionId": .string(sessionId)],
            "maxMessages": .number(Double(maxMessages)),
            "turnWindow": ["minMessages": .number(Double(minTurns)), "minTurns": .number(Double(minTurns))],
        ]
        if let beforeSeq { request = request.setting("beforeSeq", .number(Double(beforeSeq))) }

        let value = try await client.call("session/page", ["request": request])
        let events = value["records"].array.compactMap { SessionEvent($0["event"] ?? $0) }
        return (events, value["hasMore"].bool ?? false)
    }

    // MARK: - Turns

    public func prompt(sessionId: String, text: String, mode: PromptMode = .queue) async throws {
        try await authenticate()
        try await client.call("session/prompt", ["request": [
            "requestId": .string(UUID().uuidString.lowercased()),
            "sessionId": .string(sessionId),
            "mode": .string(mode.rawValue),
            "content": .array([["type": "text", "text": .string(text)]]),
            "clientTimeZone": .string(TimeZone.current.identifier),
        ]])
    }

    public func cancel(sessionId: String) async throws {
        try await authenticate()
        try await client.call("session/cancel", ["request": ["sessionId": .string(sessionId)]])
    }

    public func rename(sessionId: String, title: String) async throws {
        try await authenticate()
        try await client.call("session/rename", ["request": [
            "sessionId": .string(sessionId),
            "title": .string(title),
        ]])
    }

    // MARK: - Questions

    /// Answer one `ask_user_question` call. Returns whether the question is still continued
    /// (an accepted reply stays queued until the agent admits its user message).
    ///
    /// The host keys this on `agentId` + `callId` — that is what the shipping client sends.
    @discardableResult
    public func answer(sessionId: String, callId: String, answers: [QuestionAnswer]) async throws -> Bool {
        try await authenticate()
        let values: [JSON] = answers.map { answer in
            var fields: JSON = [
                "id": .string(answer.id),
                "selected": .array(answer.selected.map { .string($0) }),
            ]
            if let custom = answer.custom, !custom.isEmpty {
                fields = fields.setting("custom", .string(custom))
            }
            return fields
        }
        let value = try await client.call("userQuestions/answer", [
            "agentId": .string(sessionId),
            "callId": .string(callId),
            "answer": ["answers": .array(values)],
        ])
        return value.bool ?? true
    }

    /// Hold the countdown for one open question; closing the stream releases the claim.
    public func waitForQuestion(sessionId: String, callId: String) async throws -> AsyncThrowingStream<Int, Error> {
        try await authenticate()
        let raw = mux.open("userQuestions/attachWait", [
            "agentId": .string(sessionId),
            "callId": .string(callId),
        ])
        return AsyncThrowingStream<Int, Error> { continuation in
            let task = Task {
                do {
                    for try await value in raw { continuation.yield(value["remainingMs"].int ?? 0) }
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    // MARK: - Models

    public func modelCatalog() async throws -> JSON {
        try await authenticate()
        return try await client.call("session/modelCatalog")
    }

    public func selectModel(sessionId: String, provider: String, model: String, reasoningEffort: String? = nil) async throws {
        try await authenticate()
        var request: JSON = [
            "sessionId": .string(sessionId),
            "provider": .string(provider),
            "model": .string(model),
        ]
        if let reasoningEffort { request = request.setting("reasoningEffort", .string(reasoningEffort)) }
        try await client.call("session/selectModel", ["request": request])
    }

    // MARK: - Follow

    /// Follow one Session. The opening snapshot carries the recent history, then committed events
    /// and (optionally) live assistant preview frames arrive in order.
    ///
    /// The caller is responsible for reconnecting after an error; reconnect with a short backoff.
    public func follow(
        sessionId: String,
        assistantStream: Bool = true,
        maxMessages: Int = 500
    ) async throws -> AsyncThrowingStream<FollowFrame, Error> {
        try await authenticate()
        let raw = mux.open("session/follow", ["request": [
            "address": ["kind": "session", "sessionId": .string(sessionId)],
            "assistantStream": .bool(assistantStream),
            "maxMessages": .number(Double(maxMessages)),
            "turnWindow": ["minMessages": 50, "minTurns": 2],
        ]])
        return AsyncThrowingStream<FollowFrame, Error> { continuation in
            let task = Task {
                do {
                    for try await value in raw { continuation.yield(FollowFrame(value)) }
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }
}
