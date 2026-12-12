import SwiftUI
import DshKit

/// The conversation surface.
///
/// Data in, intents out: the screen knows nothing about the engine, so it previews cleanly and
/// the transport can change without touching it.
public struct ChatScreen: View {
    public let title: String
    public let messages: [ChatMessage]
    public let running: Bool
    public let failure: String?
    public let retryNotice: String?
    public let onSend: (String) -> Void
    public let onStop: () -> Void
    /// Question card answers: (the block, the chosen answers).
    public let onAnswer: (QuestionBlock, [QuestionAnswer]) -> Void

    @State private var draft = ""
    @FocusState private var composing: Bool

    public init(
        title: String,
        messages: [ChatMessage],
        running: Bool,
        failure: String?,
        retryNotice: String?,
        onSend: @escaping (String) -> Void,
        onStop: @escaping () -> Void,
        onAnswer: @escaping (QuestionBlock, [QuestionAnswer]) -> Void = { _, _ in }
    ) {
        self.title = title
        self.messages = messages
        self.running = running
        self.failure = failure
        self.retryNotice = retryNotice
        self.onSend = onSend
        self.onStop = onStop
        self.onAnswer = onAnswer
    }

    private var bottomAnchor: String { "bottom" }

    public var body: some View {
        VStack(spacing: 0) {
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 22) {
                        if messages.isEmpty {
                            EmptyStateView()
                        }
                        ForEach(messages) { message in
                            MessageRow(message: message, onAnswer: onAnswer)
                        }
                        if let retryNotice {
                            HStack(spacing: 6) {
                                ProgressView().controlSize(.mini)
                                Text(retryNotice).font(Theme.caption).foregroundStyle(Theme.secondaryText)
                            }
                        }
                        if let failure {
                            HStack(spacing: 6) {
                                Image(systemName: "exclamationmark.triangle.fill").font(.system(size: 11))
                                Text(failure).font(Theme.caption)
                                Spacer(minLength: 0)
                            }
                            .foregroundStyle(.red.opacity(0.9))
                        }
                        Color.clear.frame(height: 1).id(bottomAnchor)
                    }
                    .padding(.horizontal, Theme.gutter)
                    .padding(.top, Theme.loose)
                    .padding(.bottom, Theme.loose)
                }
                .scrollDismissesKeyboard(.interactively)
                .onChange(of: messages.count) { _, _ in scroll(proxy, animated: true) }
                .onChange(of: messages.last?.liveText) { _, _ in scroll(proxy, animated: false) }
                .onChange(of: running) { _, _ in scroll(proxy, animated: true) }
            }
            ComposerBar(
                draft: $draft,
                running: running,
                focused: $composing,
                onSend: {
                    let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !text.isEmpty else { return }
                    draft = ""
                    onSend(text)
                },
                onStop: onStop
            )
        }
        .background(Theme.canvas)
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
    }

    private func scroll(_ proxy: ScrollViewProxy, animated: Bool) {
        let action = { proxy.scrollTo(bottomAnchor, anchor: .bottom) }
        if animated { withAnimation(.easeOut(duration: 0.2)) { action() } } else { action() }
    }
}

/// One row: the user gets a bubble on the right, the assistant gets the full width.
struct MessageRow: View {
    let message: ChatMessage
    let onAnswer: (QuestionBlock, [QuestionAnswer]) -> Void

    var body: some View {
        switch message.role {
        case .user:
            HStack {
                Spacer(minLength: 48)
                VStack(alignment: .trailing, spacing: 6) {
                    ForEach(message.blocks) { block in
                        switch block {
                        case let .text(_, text):
                            Text(text)
                                .font(Theme.body)
                                .textSelection(.enabled)
                                .padding(.horizontal, 14)
                                .padding(.vertical, 10)
                                .background(Theme.bubble, in: RoundedRectangle(cornerRadius: Theme.bubbleRadius, style: .continuous))
                        case let .notice(_, text):
                            Text(text).font(Theme.caption).foregroundStyle(Theme.tertiaryText)
                        default:
                            EmptyView()
                        }
                    }
                }
            }
        case .assistant:
            AssistantMessageView(message: message, onAnswer: onAnswer)
        }
    }
}

struct EmptyStateView: View {
    var body: some View {
        VStack(spacing: Theme.normal) {
            Image(systemName: "sparkles")
                .font(.system(size: 26, weight: .light))
                .foregroundStyle(Theme.tertiaryText)
            Text("说点什么，让它动手")
                .font(Theme.caption)
                .foregroundStyle(Theme.tertiaryText)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 72)
    }
}
