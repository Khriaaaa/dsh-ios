import SwiftUI
import DshKit

/// The question card: the agent stopped, the phone asks.
///
/// One card per `ask_user_question` call; it collapses to a line once answered so history stays short.
struct QuestionCardView: View {
    let block: QuestionBlock
    let onAnswer: ([QuestionAnswer]) -> Void

    @State private var selections: [String: Set<String>] = [:]
    @State private var customs: [String: String] = [:]
    @State private var submitting = false

    private var isReady: Bool {
        block.requests.allSatisfy { request in
            !(selections[request.id] ?? []).isEmpty ||
                !(customs[request.id] ?? "").trimmingCharacters(in: .whitespaces).isEmpty
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.normal) {
            if block.isAnswered {
                answeredLine
            } else {
                ForEach(block.requests) { request in
                    question(request)
                }
                Button {
                    submit()
                } label: {
                    HStack {
                        Spacer()
                        if submitting { ProgressView().controlSize(.mini).padding(.trailing, 6) }
                        Text("提交").font(.system(size: 14, weight: .semibold))
                        Spacer()
                    }
                }
                .buttonStyle(.borderedProminent)
                .disabled(!isReady || submitting)
            }
        }
        .padding(Theme.normal)
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous)
                .stroke(Theme.hairline, lineWidth: 0.5)
        )
    }

    private var answeredLine: some View {
        HStack(spacing: 6) {
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 12))
                .foregroundStyle(.green)
            Text("已答复")
                .font(Theme.caption)
                .foregroundStyle(Theme.secondaryText)
            Spacer(minLength: 0)
        }
    }

    @ViewBuilder
    private func question(_ request: QuestionRequest) -> some View {
        VStack(alignment: .leading, spacing: Theme.tight) {
            if let header = request.header, !header.isEmpty {
                SectionLabel(header)
            }
            Text(request.text)
                .font(Theme.bodyEmphasis)
                .fixedSize(horizontal: false, vertical: true)

            if !request.options.isEmpty {
                FlowLayout(spacing: Theme.tight) {
                    ForEach(request.options) { option in
                        optionChip(request: request, option: option)
                    }
                }
            }

            if request.allowsCustom {
                TextField("其他…", text: Binding(
                    get: { customs[request.id] ?? "" },
                    set: { customs[request.id] = $0 }
                ), axis: .vertical)
                .font(Theme.body)
                .lineLimit(1...4)
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
                .background(Color(uiColor: .tertiarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            }
        }
    }

    private func optionChip(request: QuestionRequest, option: QuestionRequest.Option) -> some View {
        let chosen = (selections[request.id] ?? []).contains(option.label)
        return Button {
            var current = selections[request.id] ?? []
            if request.multiSelect {
                if chosen { current.remove(option.label) } else { current.insert(option.label) }
            } else {
                current = [option.label]
            }
            selections[request.id] = current
        } label: {
            VStack(alignment: .leading, spacing: 2) {
                Text(option.label).font(.system(size: 14, weight: chosen ? .semibold : .regular))
                if let detail = option.detail {
                    Text(detail).font(.system(size: 11)).foregroundStyle(Theme.tertiaryText)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(
                chosen ? Color.accentColor.opacity(0.14) : Color(uiColor: .tertiarySystemGroupedBackground),
                in: RoundedRectangle(cornerRadius: 12, style: .continuous)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .stroke(chosen ? Color.accentColor.opacity(0.5) : Theme.hairline, lineWidth: 0.5)
            )
        }
        .buttonStyle(.plain)
    }

    private func submit() {
        submitting = true
        let answers = block.requests.map { request in
            QuestionAnswer(
                id: request.id,
                selected: Array(selections[request.id] ?? []),
                custom: customs[request.id]?.trimmingCharacters(in: .whitespacesAndNewlines)
            )
        }
        onAnswer(answers)
        submitting = false
    }
}

/// A minimal wrapping stack so option chips never overflow on a narrow phone.
struct FlowLayout: Layout {
    var spacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? .infinity
        var x: CGFloat = 0, y: CGFloat = 0, rowHeight: CGFloat = 0
        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x + size.width > width, x > 0 { x = 0; y += rowHeight + spacing; rowHeight = 0 }
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
        return CGSize(width: proposal.width ?? x, height: y + rowHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX, y = bounds.minY, rowHeight: CGFloat = 0
        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x + size.width > bounds.maxX, x > bounds.minX { x = bounds.minX; y += rowHeight + spacing; rowHeight = 0 }
            subview.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
    }
}
