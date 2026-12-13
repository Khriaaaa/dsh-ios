import SwiftUI
import DshKit
import DshUI

#if os(iOS)

@main
struct DshApp: App {
    @StateObject private var model = AppModel()
    @AppStorage("dsh.host") private var host = "http://127.0.0.1:9923"
    @AppStorage("dsh.token") private var token = ""
    @State private var showSettings = false

    var body: some Scene {
        WindowGroup {
            NavigationStack {
                RootView(model: model, openSettings: { showSettings = true })
                    .navigationDestination(for: SessionSummary.self) { session in
                        ChatScreen(
                            title: session.title,
                            messages: model.projection.messages,
                            running: model.projection.running,
                            failure: model.projection.failure,
                            retryNotice: model.projection.retryNotice,
                            onSend: { model.send($0) },
                            onStop: { model.stop() },
                            onAnswer: { block, answers in model.answer(block, answers) }
                        )
                    }
            }
            .task { await model.connect(host: host, token: token) }
            .sheet(isPresented: $showSettings) {
                ConnectSheet(host: $host, token: $token) {
                    showSettings = false
                    Task { await model.connect(host: host, token: token) }
                }
            }
        }
    }
}

struct RootView: View {
    @ObservedObject var model: AppModel
    let openSettings: () -> Void

    var body: some View {
        SessionListView(
            sessions: model.sessions,
            selected: model.selected,
            onSelect: { model.open($0) },
            onCreate: { Task { await model.createSession() } },
            onRefresh: { Task { await model.refreshSessions() } }
        )
        .overlay(alignment: .bottom) {
            if case let .failed(message) = model.phase {
                Text(message)
                    .font(.caption)
                    .foregroundStyle(.white)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(.red.opacity(0.85), in: Capsule())
                    .padding(.bottom, 16)
            }
        }
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                Button { openSettings() } label: { Image(systemName: "gearshape") }
                    .accessibilityLabel("连接设置")
            }
        }
    }
}

struct ConnectSheet: View {
    @Binding var host: String
    @Binding var token: String
    let onConnect: () -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section("引擎地址") {
                    TextField("http://192.168.1.10:9923", text: $host)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .keyboardType(.URL)
                }
                Section("启动令牌") {
                    TextField("启动时地址里的 token", text: $token)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                } footer: {
                    Text("在电脑上运行的 DSH 启动时会打印带 token 的地址，把 token 部分填在这里。回环地址通常不需要。")
                }
            }
            .navigationTitle("连接 DSH")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("连接", action: onConnect)
                }
            }
        }
    }
}

#endif

#if !os(iOS)

/// The app itself is iOS-only. Other platforms still get a valid executable so `swift build`
/// and `swift test` stay green on a Mac or in CI without an iOS toolchain.
@main
struct DshDesktopStub {
    static func main() {
        print("DSH for iOS — build with xtool (see BUILD-WINDOWS.md); nothing to run here.")
    }
}

#endif
