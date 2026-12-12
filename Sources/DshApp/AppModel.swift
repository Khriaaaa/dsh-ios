import Foundation
import SwiftUI
import DshKit

/// Connection settings. A real build keeps the token in the Keychain; this one keeps it in
/// UserDefaults so the sample stays runnable with zero setup — swap `Keychain` in before shipping.
struct Connection: Codable, Equatable {
    var host: String
    var token: String

    var origin: URL? { URL(string: host.contains("://") ? host : "http://\(host)") }
}

@MainActor
final class AppModel: ObservableObject {
    enum Phase: Equatable {
        case idle
        case connecting
        case ready
        case failed(String)
    }

    @Published private(set) var phase: Phase = .idle
    @Published private(set) var sessions: [SessionSummary] = []
    @Published private(set) var selected: String?
    @Published private(set) var projection = ChatProjection()

    private var engine: DshEngine?
    private var followTask: Task<Void, Never>?

    // MARK: - Connection

    func connect(host: String, token: String) async {
        guard let url = URL(string: host.contains("://") ? host : "http://\(host)") else {
            phase = .failed("主机地址无效")
            return
        }
        phase = .connecting
        let engine = DshEngine(origin: url, token: token)
        do {
            try await engine.authenticate()
            self.engine = engine
            phase = .ready
            await refreshSessions()
        } catch {
            self.engine = nil
            phase = .failed(error.localizedDescription)
        }
    }

    // MARK: - Sessions

    func refreshSessions() async {
        guard let engine else { return }
        do {
            sessions = try await engine.sessions()
            if let selected, sessions.contains(where: { $0.id == selected }) == false { self.selected = nil }
        } catch {
            phase = .failed(error.localizedDescription)
        }
    }

    func open(_ session: SessionSummary) {
        guard engine != nil else { return }
        selected = session.id
        projection = ChatProjection()
        followTask?.cancel()
        followTask = Task { [weak self] in
            await self?.follow(session.id)
        }
    }

    func createSession() async {
        guard let engine else { return }
        do {
            let id = try await engine.createSession()
            await refreshSessions()
            if let match = sessions.first(where: { $0.id == id }) {
                open(match)
            } else {
                selected = id
                projection = ChatProjection()
                followTask?.cancel()
                followTask = Task { [weak self] in await self?.follow(id) }
            }
        } catch {
            phase = .failed(error.localizedDescription)
        }
    }

    // MARK: - Turns

    func send(_ text: String) {
        guard let engine, let selected else { return }
        Task {
            do { try await engine.prompt(sessionId: selected, text: text) }
            catch { phase = .failed(error.localizedDescription) }
        }
    }

    func answer(_ block: QuestionBlock, _ answers: [QuestionAnswer]) {
        guard let engine, let selected else { return }
        Task {
            do { _ = try await engine.answer(sessionId: selected, callId: block.toolCallID, answers: answers) }
            catch { phase = .failed(error.localizedDescription) }
        }
    }

    func stop() {
        guard let engine, let selected else { return }
        Task { try? await engine.cancel(sessionId: selected) }
    }

    // MARK: - Follow

    /// Follow with a short backoff: a restarted host drops the socket, and the conversation
    /// should come back on its own.
    private func follow(_ sessionId: String) async {
        guard let engine else { return }
        var attempt = 0
        while !Task.isCancelled {
            do {
                let stream = try await engine.follow(sessionId: sessionId)
                for try await frame in stream {
                    guard !Task.isCancelled else { return }
                    projection.apply(frame)
                }
                attempt = 0
            } catch {
                if Task.isCancelled { return }
                attempt += 1
                if attempt >= 5 { phase = .failed(error.localizedDescription); return }
            }
            try? await Task.sleep(for: .seconds(min(Double(attempt + 1), 5)))
        }
    }

    func disconnect() {
        followTask?.cancel()
        followTask = nil
        engine = nil
        projection = ChatProjection()
        sessions = []
        selected = nil
        phase = .idle
    }
}
