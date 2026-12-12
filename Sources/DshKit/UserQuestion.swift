import Foundation

/// One `ask_user_question` call the model is waiting on.
///
/// The question arrives as a tool call whose arguments carry `questions`; the answer goes back
/// through `userQuestions/answer`, and the tool result for that call id closes it.
public struct QuestionRequest: Identifiable, Sendable, Equatable {
    public struct Option: Identifiable, Sendable, Equatable {
        public let label: String
        public let detail: String?
        public var id: String { label }
    }

    public let id: String
    public let text: String
    public let header: String?
    public let options: [Option]
    public let multiSelect: Bool
    public let allowsCustom: Bool

    /// Decode the `questions` array out of one `ask_user_question` tool call.
    /// Shape (from real engine output): `{ questions: [{ id, question, header?, options?, multi_select? }] }`
    public static func parse(toolCallID: String, arguments: String) -> [QuestionRequest] {
        guard let data = arguments.data(using: .utf8),
              let payload = try? JSON.parse(data) else { return [] }

        let raw = payload["questions"].array.isEmpty ? payload["items"].array : payload["questions"].array
        return raw.enumerated().compactMap { index, item in
            let id = item["id"].string ?? "\(toolCallID)#\(index)"
            guard let text = item["question"].string ?? item["text"].string else { return nil }
            let options = item["options"].array.compactMap { option -> Option? in
                if let label = option.string { return Option(label: label, detail: nil) }
                guard let label = option["label"].string ?? option["value"].string else { return nil }
                return Option(label: label, detail: option["description"].string)
            }
            return QuestionRequest(
                id: id,
                text: text,
                header: item["header"].string,
                options: options,
                multiSelect: item["multi_select"].bool ?? item["multiSelect"].bool ?? false,
                allowsCustom: item["allows_custom"].bool ?? true
            )
        }
    }
}

/// One answered question, in the shape `userQuestions/answer` wants.
public struct QuestionAnswer: Sendable, Equatable {
    public let id: String
    public let selected: [String]
    public let custom: String?

    public init(id: String, selected: [String], custom: String? = nil) {
        self.id = id
        self.selected = selected
        self.custom = custom
    }
}
