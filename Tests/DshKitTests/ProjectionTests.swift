import XCTest
import DshKit

/// The projector is the piece that must be right before anything is drawn,
/// so it gets tested against the event shapes documented in docs/PROTOCOL.md
/// (which come from real engine output, not from guesses).
final class ProjectionTests: XCTestCase {
    private func event(_ type: String, _ seq: Int, _ data: JSON, surfaceOp: JSON = .null) -> JSON {
        ["type": .string(type), "seq": .number(Double(seq)), "time": .number(1_794_662_436_148), "data": data, "surfaceOp": surfaceOp]
    }

    func testUserAssistantToolResult() throws {
        var projection = ChatProjection()

        let events: [JSON] = [
            event("user/message", 1, ["content": [["type": "text", "text": "看看目录"]], "source": ["kind": "user"], "id": "u1"]),
            event("turn/start", 2, ["turn": 1]),
            event("assistant/message", 3, [
                "turn": 1, "step": 1,
                "message": ["id": "m1", "role": "assistant", "content": [
                    ["type": "reasoning", "text": "先列目录"],
                    ["type": "tool-call", "id": "c1", "name": "bash", "arguments": "{\"command\":\"ls -la\"}"],
                ]],
                "usage": ["inputTokens": 120, "outputTokens": 40, "cacheReadTokens": 0, "cacheWriteTokens": 0, "reasoningTokens": 8, "totalTokens": 160],
            ]),
            event("tool/result", 4, [
                "turn": 1, "step": 1,
                "message": ["toolCallId": "c1", "source": ["kind": "tool", "callId": "c1"], "content": [["type": "text", "text": "a.txt\nb.txt"]], "isError": false],
                "meta": ["cwd": "/tmp"],
            ]),
            event("assistant/message", 5, [
                "turn": 1, "step": 1,
                "message": ["id": "m2", "role": "assistant", "content": [["type": "text", "text": "两个文件。"]]],
            ]),
            event("turn/end", 6, ["turn": 1, "reason": ["kind": "completed"]]),
        ]

        for raw in events {
            let parsed = try XCTUnwrap(SessionEvent(raw))
            projection.apply(parsed)
        }

        XCTAssertEqual(projection.messages.count, 2)
        XCTAssertEqual(projection.messages[0].role, .user)
        XCTAssertEqual(projection.messages[0].text, "看看目录")
        XCTAssertFalse(projection.running)
        XCTAssertNil(projection.failure)

        let assistant = projection.messages[1]
        XCTAssertEqual(assistant.role, .assistant)

        let tools = assistant.blocks.compactMap { block -> ToolCall? in
            if case let .tool(call) = block { return call }
            return nil
        }
        XCTAssertEqual(tools.count, 1)
        XCTAssertEqual(tools.first?.name, "bash")
        XCTAssertEqual(tools.first?.summary, "ls -la")
        XCTAssertEqual(tools.first?.status, .succeeded)
        XCTAssertEqual(tools.first?.output, "a.txt\nb.txt")

        let texts = assistant.blocks.compactMap { block -> String? in
            if case let .text(_, text) = block { return text }
            return nil
        }
        XCTAssertEqual(texts.last, "两个文件。")
        XCTAssertEqual(assistant.usage?.total, 160)
    }

    func testReplacementEventsAreIgnored() throws {
        var projection = ChatProjection()
        let raw = event("user/message", 1, ["content": [["type": "text", "text": "被替换的历史"]], "source": ["kind": "user"]], surfaceOp: ["op": "replace"])
        let parsed = try XCTUnwrap(SessionEvent(raw))
        XCTAssertFalse(parsed.isAppend)
        projection.apply(parsed)
        XCTAssertTrue(projection.messages.isEmpty)
    }

    func testFailureLandsOnTheAssistantMessage() throws {
        var projection = ChatProjection()
        projection.apply(try XCTUnwrap(SessionEvent(event("turn/start", 1, ["turn": 1]))))
        projection.apply(try XCTUnwrap(SessionEvent(event("assistant/message", 2, [
            "turn": 1, "step": 1,
            "message": ["id": "m1", "role": "assistant", "content": [["type": "text", "text": "半句"]]],
        ]))))
        projection.apply(try XCTUnwrap(SessionEvent(event("turn/end", 3, [
            "turn": 1, "reason": ["kind": "error", "error": ["code": "RATE", "message": "模型服务暂时不可用"]],
        ]))))
        XCTAssertEqual(projection.failure, "模型服务暂时不可用")
        XCTAssertEqual(projection.messages.last?.error, "模型服务暂时不可用")
    }

    func testSnapshotReplacesEverything() throws {
        var projection = ChatProjection()
        projection.apply(try XCTUnwrap(SessionEvent(event("user/message", 1, ["content": [["type": "text", "text": "旧的"]], "source": ["kind": "user"]]))))

        let snapshot = JSON([
            "type": "snapshot",
            "cursor": 9,
            "hasMore": false,
            "projections": [:],
            "records": [
                ["type": "event", "event": event("user/message", 8, ["content": [["type": "text", "text": "新的"]], "source": ["kind": "user"]])],
            ],
        ])
        let parsed = try XCTUnwrap(SessionSnapshot(snapshot))
        XCTAssertEqual(parsed.records.count, 1)
        projection.apply(parsed)
        XCTAssertEqual(projection.messages.count, 1)
        XCTAssertEqual(projection.messages[0].text, "新的")
    }
}
