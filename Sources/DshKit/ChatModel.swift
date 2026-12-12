import Foundation

/// What the UI renders. Deliberately independent of the wire types: the projection owns the
/// translation, so the views never touch protocol details.
public struct ChatMessage: Identifiable, Sendable {
    public enum Role: String, Sendable { case user, assistant }
    public let id: String
    public let role: Role
    public var blocks: [ChatBlock]
    public var error: String?
    /// Live preview from `assistant-stream`, replaced by the durable message when it lands.
    public var liveText: String?
    public var liveReasoning: String?
    public var usage: TokenUsage?
    public var isRunning: Bool

    public init(id: String = UUID().uuidString, role: Role, blocks: [ChatBlock] = [], isRunning: Bool = false) {
        self.id = id
        self.role = role
        self.blocks = blocks
        self.isRunning = isRunning
    }

    public var text: String {
        blocks.compactMap { block in
            if case let .text(_, value) = block { return value }
            return nil
        }.joined()
    }
}

public struct TokenUsage: Sendable {
    public let input: Int
    public let output: Int
    public let cacheRead: Int
    public let cacheWrite: Int
    public let reasoning: Int
    public let total: Int
}

public enum ChatBlock: Identifiable, Sendable {
    case text(id: String, String)
    case reasoning(id: String, String)
    case tool(ToolCall)
    case notice(id: String, String)
    /// A question the agent is blocked on. Answering it is the UI's job, not the model's.
    case question(QuestionBlock)

    public var id: String {
        switch self {
        case let .text(id, _), let .reasoning(id, _), let .notice(id, _): return id
        case let .tool(call): return call.id
        case let .question(block): return block.toolCallID
        }
    }
}

public struct QuestionBlock: Identifiable, Sendable {
    public let toolCallID: String
    public let requests: [QuestionRequest]
    public var isAnswered: Bool
    public var id: String { toolCallID }

    public init(toolCallID: String, requests: [QuestionRequest], isAnswered: Bool = false) {
        self.toolCallID = toolCallID
        self.requests = requests
        self.isAnswered = isAnswered
    }
}

public struct ToolCall: Identifiable, Sendable {
    public enum Status: String, Sendable {
        case running      // call announced, result not in yet
        case succeeded
        case failed       // tool returned isError, or the engine reported an error
    }

    public let id: String
    public let name: String
    /// The raw `arguments` string the model produced (JSON text).
    public let arguments: String
    public var status: Status
    public var output: String?
    public var meta: JSON
    public var errorText: String?
    /// Nested calls dispatched by `run_code`, keyed by subCallId.
    public var children: [ToolCall]

    public init(id: String, name: String, arguments: String) {
        self.id = id
        self.name = name
        self.arguments = arguments
        self.status = .running
        self.meta = .null
        self.children = []
    }

    /// One-line summary for the collapsed card.
    public var summary: String {
        let fields = JSON.string(arguments).embeddedJSON?.object
        if let command = fields?["command"]?.string { return command }
        if let path = fields?["file_path"]?.string { return path }
        if let path = fields?["path"]?.string { return path }
        if let pattern = fields?["pattern"]?.string { return pattern }
        if let query = fields?["url"]?.string { return query }
        if let description = fields?["description"]?.string { return description }
        return ""
    }
}

/// One Session row from `session/list`.
public struct SessionSummary: Identifiable, Hashable, Sendable {
    public let id: String
    public let title: String
    public let workspaceId: String?
    public let updatedAt: Date?
    public let isRunning: Bool

    public init(id: String, title: String, workspaceId: String? = nil, updatedAt: Date? = nil, isRunning: Bool = false) {
        self.id = id
        self.title = title
        self.workspaceId = workspaceId
        self.updatedAt = updatedAt
        self.isRunning = isRunning
    }
}
