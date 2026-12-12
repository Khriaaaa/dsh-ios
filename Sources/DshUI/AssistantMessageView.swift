import SwiftUI
import DshKit

/// One assistant message: full-width blocks, no bubble — the text is the interface.
struct AssistantMessageView: View {
    let message: ChatMessage
    let onAnswer: (QuestionBlock, [QuestionAnswer]) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.normal) {
            if let reasoning = message.liveReasoning, !reasoning.isEmpty {
                ReasoningView(text: reasoning, isLive: message.isRunning)
            }

            ForEach(message.blocks) { block in
                switch block {
                case let .text(id, text):
                    MarkdownText(text: text).id(id)
                case let .reasoning(id, text):
                    ReasoningView(text: text, isLive: false).id(id)
                case let .tool(call):
                    ToolCardView(call: call)
                case let .question(block):
                    QuestionCardView(block: block) { answers in onAnswer(block, answers) }
                case let .notice(id, text):
                    NoticeRow(text: text).id(id)
                }
            }

            if let live = message.liveText, !live.isEmpty {
                MarkdownText(text: live)
                    .opacity(0.9)
            }

            if message.isRunning && (message.liveText ?? "").isEmpty {
                ThinkingDots()
            }

            if let error = message.error {
                NoticeRow(text: error, isFailure: true)
            }

            if let usage = message.usage {
                Text("↑\(usage.input) ↓\(usage.output)" + (usage.cacheRead > 0 ? " · 缓存 \(usage.cacheRead)" : ""))
                    .font(Theme.caption)
                    .foregroundStyle(Theme.tertiaryText)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Markdown, with a plain-text fallback so a stray bracket never blanks an answer.
struct MarkdownText: View {
    let text: String

    var body: some View {
        if let attributed = try? AttributedString(
            markdown: text,
            options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        ) {
            Text(attributed)
                .font(Theme.body)
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
        } else {
            Text(text)
                .font(Theme.body)
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

/// Collapsed by default: reasoning is context, not the answer.
struct ReasoningView: View {
    let text: String
    let isLive: Bool
    @State private var expanded = false

    private var preview: String {
        text.split(separator: "\n").first.map(String.init) ?? text
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.tight) {
            Button {
                withAnimation(.easeInOut(duration: 0.18)) { expanded.toggle() }
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: expanded ? "chevron.down" : "chevron.right")
                        .font(.system(size: 10, weight: .semibold))
                    Text(isLive ? "正在思考" : "思考过程")
                        .font(Theme.caption)
                    Spacer(minLength: 0)
                }
                .foregroundStyle(Theme.secondaryText)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if expanded {
                Text(text)
                    .font(Theme.caption)
                    .foregroundStyle(Theme.secondaryText)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.leading, 16)
            } else if isLive {
                Text(preview)
                    .font(Theme.caption)
                    .foregroundStyle(Theme.tertiaryText)
                    .lineLimit(1)
                    .padding(.leading, 16)
            }
        }
        .padding(.vertical, 2)
    }
}

/// A quiet line for compression notes, attachments and errors.
struct NoticeRow: View {
    let text: String
    var isFailure: Bool = false

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: isFailure ? "exclamationmark.triangle" : "info.circle")
                .font(.system(size: 11))
            Text(text).font(Theme.caption)
            Spacer(minLength: 0)
        }
        .foregroundStyle(isFailure ? Color.red.opacity(0.85) : Theme.tertiaryText)
        .padding(.vertical, 2)
    }
}

struct ThinkingDots: View {
    @State private var phase = 0
    private let timer = Timer.publish(every: 0.45, on: .main, in: .common).autoconnect()

    var body: some View {
        HStack(spacing: 4) {
            ForEach(0..<3) { index in
                Circle()
                    .fill(Theme.tertiaryText)
                    .frame(width: 5, height: 5)
                    .opacity(phase == index ? 1 : 0.3)
            }
        }
        .onReceive(timer) { _ in phase = (phase + 1) % 3 }
        .accessibilityLabel("正在生成")
    }
}
