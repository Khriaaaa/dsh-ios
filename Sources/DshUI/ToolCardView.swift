import SwiftUI
import DshKit

/// One tool call, collapsed to a single line until it matters.
/// Icon + name + the one argument a human recognises (command, path, query), status as colour.
struct ToolCardView: View {
    let call: ToolCall
    @State private var expanded = false

    private var symbol: String {
        switch call.name {
        case "bash", "shell": return "terminal"
        case "read": return "doc.text"
        case "write", "edit": return "square.and.pencil"
        case "grep": return "magnifyingglass"
        case "glob": return "folder"
        case "web_search": return "globe"
        case "web_fetch": return "link"
        case "todo_write": return "checklist"
        case "ask_user_question": return "questionmark.bubble"
        case "run_code": return "curlybraces"
        default: return "wrench.and.screwdriver"
        }
    }

    private var statusText: String {
        switch call.status {
        case .running: return "运行中"
        case .succeeded: return "完成"
        case .failed: return "失败"
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button {
                withAnimation(.easeInOut(duration: 0.18)) { expanded.toggle() }
            } label: {
                HStack(spacing: Theme.tight) {
                    Image(systemName: symbol)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(Theme.toolTint(call))
                        .frame(width: 16)
                    Text(call.name)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.primary)
                    if !call.summary.isEmpty {
                        Text(call.summary)
                            .font(Theme.mono)
                            .foregroundStyle(Theme.secondaryText)
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                    Spacer(minLength: 4)
                    if call.status == .running {
                        ProgressView().controlSize(.mini)
                    } else {
                        Text(statusText)
                            .font(.system(size: 11))
                            .foregroundStyle(Theme.tertiaryText)
                    }
                    Image(systemName: expanded ? "chevron.up" : "chevron.down")
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(Theme.tertiaryText)
                }
                .padding(.horizontal, Theme.normal)
                .padding(.vertical, 10)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if expanded {
                VStack(alignment: .leading, spacing: Theme.tight) {
                    if !call.arguments.isEmpty, call.arguments != "{}" {
                        SectionLabel("参数")
                        CodeBlock(text: call.arguments.prettyPrintedJSON, maxHeight: 160)
                    }
                    if let output = call.output, !output.isEmpty {
                        SectionLabel(call.status == .failed ? "错误" : "输出")
                        CodeBlock(text: output, maxHeight: 260)
                    }
                    ForEach(call.children) { child in
                        HStack(spacing: 6) {
                            Image(systemName: "arrow.turn.down.right")
                                .font(.system(size: 9))
                                .foregroundStyle(Theme.tertiaryText)
                            Text(child.name).font(Theme.mono)
                            Text(child.status == .failed ? "失败" : "完成")
                                .font(.system(size: 10))
                                .foregroundStyle(Theme.tertiaryText)
                            Spacer(minLength: 0)
                        }
                    }
                }
                .padding(.horizontal, Theme.normal)
                .padding(.bottom, Theme.normal)
            }
        }
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous)
                .stroke(Theme.hairline, lineWidth: 0.5)
        )
    }
}

struct SectionLabel: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View {
        Text(text)
            .font(.system(size: 11, weight: .semibold))
            .foregroundStyle(Theme.tertiaryText)
            .textCase(.uppercase)
    }
}

struct CodeBlock: View {
    let text: String
    var maxHeight: CGFloat = 240

    var body: some View {
        ScrollView([.horizontal, .vertical]) {
            Text(text)
                .font(Theme.mono)
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(maxHeight: maxHeight)
        .padding(10)
        .background(Color(uiColor: .tertiarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }
}

extension String {
    /// Tool arguments arrive as a JSON string; show them indented when they parse.
    var prettyPrintedJSON: String {
        guard let data = data(using: .utf8),
              let value = try? JSON.parse(data) else { return self }
        return value.prettyPrinted
    }
}
