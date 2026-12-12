import Foundation

/// Folds engine events into the shape the chat UI renders.
///
/// Rules learned from the protocol (see `docs/PROTOCOL.md`):
/// - only append-origin events grow the conversation;
/// - `assistant/message` is authoritative, live `assistant-stream` text is only a preview;
/// - tool results pair by `toolCallId`/`callId`, never by position.
public struct ChatProjection: Sendable {
    public private(set) var messages: [ChatMessage] = []
    public private(set) var title: String?
    public private(set) var running = false
    public private(set) var failure: String?
    public private(set) var retryNotice: String?
    public private(set) var lastSeq = 0

    /// The assistant message being written for the current turn.
    private var assistantID: String?
    private var toolIndex: [String: (message: String, block: String)] = [:]
    private var liveAttempt: String?

    public init() {}

    // MARK: - Frames

    public mutating func apply(_ frame: FollowFrame) {
        switch frame {
        case let .snapshot(snapshot):
            apply(snapshot)
        case let .event(event):
            apply(event)
        case let .assistant(assistant):
            apply(assistant)
        case .unknown:
            break
        }
    }

    public mutating func apply(_ snapshot: SessionSnapshot) {
        messages.removeAll()
        toolIndex.removeAll()
        assistantID = nil
        lastSeq = snapshot.cursor
        for event in snapshot.records { apply(event) }
    }

    // MARK: - Durable events

    public mutating func apply(_ event: SessionEvent) {
        guard event.isAppend else { return }
        switch event.type {
        case "user/message":
            appendUser(event)
        case "turn/start":
            running = true
            failure = nil
            assertAssistant()
        case "step/start":
            retryNotice = nil
        case "assistant/message":
            appendAssistant(event)
        case "tool/result":
            applyToolResult(event)
        case "tool/ptc-dispatch-start":
            applyDispatch(event, finished: false)
        case "tool/ptc-dispatch":
            applyDispatch(event, finished: true)
        case "turn/end":
            running = false
            liveAttempt = nil
            if let id = assistantID, let index = messages.firstIndex(where: { $0.id == id }) {
                messages[index].isRunning = false
                messages[index].liveText = nil
                messages[index].liveReasoning = nil
            }
            let kind = event.data["reason"]["kind"].string ?? "completed"
            if kind != "completed" && kind != "max-tokens" {
                let message = event.data["reason"]["error"]["message"].string
                failure = message ?? (kind == "aborted" ? nil : "回合结束：\(kind)")
                if let id = assistantID, let index = messages.firstIndex(where: { $0.id == id }) {
                    messages[index].error = failure
                }
            }
        case "session/title":
            title = event.data["title"].string ?? title
        case "llm/retry":
            let retry = event.data["retry"].int ?? 0
            let maxRetries = event.data["maxRetries"].int ?? 0
            retryNotice = maxRetries > 0 ? "重试 \(retry)/\(maxRetries)" : "重试中"
        case "compaction/end":
            if !event.data["error"].isNull { break }
            let tokenCount = event.data["shadowedTokenCount"].int ?? 0
            appendNotice("上下文已压缩" + (tokenCount > 0 ? "（\(tokenCount) tokens）" : ""))
        default:
            break
        }
        lastSeq = max(lastSeq, event.seq)
    }

    // MARK: - Live preview

    public mutating func apply(_ frame: AssistantFrame) {
        switch frame.kind {
        case .start:
            liveAttempt = frame.attemptId
            assertAssistant()
        case .chunk:
            guard frame.attemptId == liveAttempt, let delta = frame.textDelta else { return }
            guard let id = assistantID, let index = messages.firstIndex(where: { $0.id == id }) else { return }
            if frame.isReasoning {
                messages[index].liveReasoning = (messages[index].liveReasoning ?? "") + delta
            } else {
                messages[index].liveText = (messages[index].liveText ?? "") + delta
            }
        case .end:
            if frame.outcome == "abandoned", let id = assistantID,
               let index = messages.firstIndex(where: { $0.id == id }) {
                messages[index].liveText = nil
                messages[index].liveReasoning = nil
            }
            liveAttempt = nil
        case .unknown:
            break
        }
    }

    // MARK: - Pieces

    private mutating func appendUser(_ event: SessionEvent) {
        let content = event.data["content"].array
        let text = content
            .filter { $0["type"].string == "text" }
            .compactMap { $0["text"].string }
            .joined(separator: "\n")
        let attachments = content
            .filter { $0["type"].string != "text" }
            .compactMap { part -> String? in
                if let name = part["attachment"]["name"].string { return name }
                if let name = part["name"].string { return name }
                return part["type"].string == "image" ? "图片" : nil
            }
        guard !text.isEmpty || !attachments.isEmpty else { return }
        let kind = event.data["source"]["kind"].string
        if kind == "compact-checkpoint" || kind == "voice-call-idle" { return }

        var blocks: [ChatBlock] = [.text(id: UUID().uuidString, text)]
        if !attachments.isEmpty {
            blocks.append(.notice(id: UUID().uuidString, "附件：" + attachments.joined(separator: "、")))
        }
        messages.append(ChatMessage(id: event.data["id"].string ?? UUID().uuidString, role: .user, blocks: blocks))
        assistantID = nil
    }

    private mutating func appendAssistant(_ event: SessionEvent) {
        let content = event.data["message"]["content"].array
        assertAssistant()
        guard let id = assistantID, let index = messages.firstIndex(where: { $0.id == id }) else { return }

        var blocks: [ChatBlock] = []
        for part in content {
            switch part["type"].string {
            case "text":
                guard let text = part["text"].string, !text.isEmpty else { continue }
                blocks.append(.text(id: UUID().uuidString, text))
            case "reasoning":
                guard let text = part["text"].string, !text.isEmpty else { continue }
                blocks.append(.reasoning(id: UUID().uuidString, text))
            case "tool-call":
                let callID = part["id"].string ?? UUID().uuidString
                let name = part["name"].string ?? "tool"
                let arguments = part["arguments"].encodedString()
                let blockID = UUID().uuidString
                toolIndex[callID] = (message: id, block: blockID)

                // A question is a tool call the agent is blocked on: show the card instead of a tool row.
                if name == "ask_user_question" || name == "askUserQuestion" {
                    let requests = QuestionRequest.parse(toolCallID: callID, arguments: arguments)
                    if !requests.isEmpty {
                        blocks.append(.question(QuestionBlock(toolCallID: callID, requests: requests)))
                        continue
                    }
                }
                blocks.append(.tool(ToolCall(id: callID, name: name, arguments: arguments)))
            default:
                continue
            }
        }
        if !blocks.isEmpty { messages[index].blocks.append(contentsOf: blocks) }

        // Durable content replaces the live preview.
        messages[index].liveText = nil
        messages[index].liveReasoning = nil
        messages[index].isRunning = true
        if let usage = event.data["usage"].object {
            messages[index].usage = TokenUsage(
                input: usage["inputTokens"]?.int ?? 0,
                output: usage["outputTokens"]?.int ?? 0,
                cacheRead: usage["cacheReadTokens"]?.int ?? 0,
                cacheWrite: usage["cacheWriteTokens"]?.int ?? 0,
                reasoning: usage["reasoningTokens"]?.int ?? 0,
                total: usage["totalTokens"]?.int ?? 0
            )
        }
    }

    private mutating func applyToolResult(_ event: SessionEvent) {
        let message = event.data["message"]
        let callID = message["toolCallId"].string ?? message["source"]["callId"].string ?? ""
        guard let (messageID, _) = toolIndex[callID],
              let messageIndex = messages.firstIndex(where: { $0.id == messageID })
        else { return }

        let text = message["content"].array.compactMap { $0["text"].string }.joined()
        let isError = message["isError"].bool ?? false
        let meta = event.data["meta"]

        // Answering closes the card: the tool result for that call id is the record of it.
        for blockIndex in messages[messageIndex].blocks.indices {
            guard case var .question(block) = messages[messageIndex].blocks[blockIndex],
                  block.toolCallID == callID else { continue }
            block.isAnswered = true
            messages[messageIndex].blocks[blockIndex] = .question(block)
        }

        for blockIndex in messages[messageIndex].blocks.indices {
            guard case var .tool(call) = messages[messageIndex].blocks[blockIndex], call.id == callID else { continue }
            call.output = text
            call.meta = meta
            call.status = isError ? .failed : .succeeded
            if isError { call.errorText = event.data["error"]["message"].string ?? text }
            messages[messageIndex].blocks[blockIndex] = .tool(call)
        }
    }

    private mutating func applyDispatch(_ event: SessionEvent, finished: Bool) {
        let subID = event.data["subCallId"].string ?? ""
        let rootID = event.data["rootCallId"].string ?? ""
        guard let (messageID, _) = toolIndex[rootID],
              let messageIndex = messages.firstIndex(where: { $0.id == messageID })
        else { return }

        for blockIndex in messages[messageIndex].blocks.indices {
            guard case var .tool(root) = messages[messageIndex].blocks[blockIndex], root.id == rootID else { continue }
            if let childIndex = root.children.firstIndex(where: { $0.id == subID }) {
                if finished {
                    root.children[childIndex].output = event.data["content"].array.compactMap { $0["text"].string }.joined()
                    root.children[childIndex].meta = event.data["meta"]
                    root.children[childIndex].status = (event.data["isError"].bool ?? false) ? .failed : .succeeded
                }
            } else {
                var child = ToolCall(id: subID, name: event.data["name"].string ?? "tool", arguments: event.data["arguments"].encodedString())
                if finished {
                    child.output = event.data["content"].array.compactMap { $0["text"].string }.joined()
                    child.meta = event.data["meta"]
                    child.status = (event.data["isError"].bool ?? false) ? .failed : .succeeded
                }
                root.children.append(child)
            }
            messages[messageIndex].blocks[blockIndex] = .tool(root)
        }
    }

    private mutating func appendNotice(_ text: String) {
        assertAssistant()
        guard let id = assistantID, let index = messages.firstIndex(where: { $0.id == id }) else { return }
        messages[index].blocks.append(.notice(id: UUID().uuidString, text))
    }

    @discardableResult
    private mutating func assertAssistant() -> String {
        if let id = assistantID, messages.contains(where: { $0.id == id }) { return id }
        let id = UUID().uuidString
        messages.append(ChatMessage(id: id, role: .assistant, isRunning: true))
        assistantID = id
        return id
    }
}
