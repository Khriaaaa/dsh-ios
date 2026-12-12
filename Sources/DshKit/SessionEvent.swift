import Foundation

/// One committed Session log entry: what the host hands out as `{type:"event", event}`.
public struct SessionEvent: Sendable, Identifiable {
    public let type: String
    public let seq: Int
    public let time: Date
    public let data: JSON
    /// Canonical placement of a current-surface event. Anything but `append` rewrites history.
    public let surfaceOp: JSON

    public var id: Int { seq }
    /// Only append-origin events grow the conversation; replacements and pruning must be skipped.
    public var isAppend: Bool { surfaceOp.isNull || surfaceOp.string == "append" }

    public init(type: String, seq: Int, time: Date, data: JSON, surfaceOp: JSON = .null) {
        self.type = type
        self.seq = seq
        self.time = time
        self.data = data
        self.surfaceOp = surfaceOp
    }

    /// Decode one raw event object.
    public init?(_ json: JSON) {
        guard let type = json["type"].string else { return nil }
        self.type = type
        self.seq = json["seq"].int ?? 0
        self.time = Date(timeIntervalSince1970: (json["time"].double ?? 0) / 1000)
        self.data = json["data"]
        self.surfaceOp = json["surfaceOp"]
    }
}

/// The opening snapshot of `session/follow`.
public struct SessionSnapshot: Sendable {
    public let cursor: Int
    public let records: [SessionEvent]
    public let hasMore: Bool
    public let projections: JSON

    public init?( _ json: JSON) {
        guard json["type"].string == "snapshot" else { return nil }
        cursor = json["cursor"].int ?? 0
        hasMore = json["hasMore"].bool ?? false
        projections = json["projections"]
        records = json["records"].array.compactMap { SessionEvent($0["event"]) }
    }
}

/// One process-local assistant frame (`assistantStream: true`): token-level preview.
public struct AssistantFrame: Sendable {
    public enum Kind: Sendable { case start, chunk, end, unknown }
    public let kind: Kind
    public let attemptId: String
    public let revision: Int
    public let index: Int?
    /// Present on `chunk`: the provider's raw delta.
    public let chunk: JSON
    /// On `end`: `committed` (a durable `assistant/message` follows) or `abandoned`.
    public let outcome: String?

    public init?(_ json: JSON) {
        switch json["type"].string {
        case "start": kind = .start
        case "chunk": kind = .chunk
        case "end": kind = .end
        default: kind = .unknown
        }
        attemptId = json["attemptId"].string ?? ""
        revision = json["revision"].int ?? 0
        index = json["index"].int
        chunk = json["chunk"]
        outcome = json["outcome"]["kind"].string
    }

    /// Best-effort text of one delta. Provider deltas differ; an unknown shape is simply ignored.
    public var textDelta: String? {
        if let direct = chunk["text"].string ?? chunk["textDelta"].string { return direct }
        if let delta = chunk["delta"] {
            if let text = delta.string { return text }
            if let text = delta["text"].string { return text }
        }
        if let content = chunk["content"].array {
            return content.compactMap { $0["text"].string }.joined()
        }
        return nil
    }

    public var isReasoning: Bool {
        let marker = (chunk["type"].string ?? "") + (chunk["delta"]["type"].string ?? "")
        return marker.contains("reasoning") || marker.contains("thinking")
    }
}

/// One item pulled off `session/follow`.
public enum FollowFrame: Sendable {
    case snapshot(SessionSnapshot)
    case event(SessionEvent)
    case assistant(AssistantFrame)
    case unknown(JSON)

    public init(_ value: JSON) {
        if let snapshot = SessionSnapshot(value) { self = .snapshot(snapshot); return }
        switch value["type"].string {
        case "event":
            if let event = SessionEvent(value["event"]) { self = .event(event); return }
        case "assistant-stream":
            if let frame = AssistantFrame(value["frame"]) { self = .assistant(frame); return }
        default:
            break
        }
        self = .unknown(value)
    }
}
