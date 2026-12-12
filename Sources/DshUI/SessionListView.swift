import SwiftUI
import DshKit

/// The sidebar: sessions, newest first, with the running marker the engine reports.
public struct SessionListView: View {
    public let sessions: [SessionSummary]
    public let selected: String?
    public let onSelect: (SessionSummary) -> Void
    public let onCreate: () -> Void
    public let onRefresh: () -> Void

    public init(
        sessions: [SessionSummary],
        selected: String?,
        onSelect: @escaping (SessionSummary) -> Void,
        onCreate: @escaping () -> Void,
        onRefresh: @escaping () -> Void
    ) {
        self.sessions = sessions
        self.selected = selected
        self.onSelect = onSelect
        self.onCreate = onCreate
        self.onRefresh = onRefresh
    }

    public var body: some View {
        List {
            ForEach(sessions) { session in
                Button { onSelect(session) } label: {
                    HStack(spacing: Theme.tight) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(session.title)
                                .font(.system(size: 15, weight: session.id == selected ? .semibold : .regular))
                                .lineLimit(1)
                            if let date = session.updatedAt {
                                Text(date, format: .relative(presentation: .named))
                                    .font(.system(size: 12))
                                    .foregroundStyle(Theme.tertiaryText)
                            }
                        }
                        Spacer(minLength: 0)
                        if session.isRunning {
                            Circle().fill(Color.green).frame(width: 6, height: 6)
                        }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .listStyle(.plain)
        .refreshable { onRefresh() }
        .navigationTitle("会话")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button(action: onCreate) {
                    Image(systemName: "square.and.pencil")
                }
                .accessibilityLabel("新会话")
            }
        }
    }
}
