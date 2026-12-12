import Foundation

/// Error reported by the engine for one RPC, or by the transport itself.
public struct EngineError: LocalizedError, Sendable {
    public let code: String?
    public let message: String
    public let detail: JSON

    public init(code: String?, message: String, detail: JSON = .null) {
        self.code = code
        self.message = message
        self.detail = detail
    }

    public var errorDescription: String? { message }
}

/// The engine's HTTP API, spoken exactly the way its own web frontend speaks it:
/// the launch token is exchanged for a session cookie, then every call is
/// `POST /api/<method>` carrying a `client-request` envelope.
///
/// Shape and behaviour follow fish-pocket's `Core/EngineClient.swift` (MIT).
public final class EngineClient: NSObject, @unchecked Sendable, URLSessionTaskDelegate {
    public let origin: URL
    public private(set) var cookieHeader: String?

    private var session: URLSession!
    private let lock = NSLock()

    /// - Parameter origin: e.g. `http://192.168.1.10:9923` — no path, no query.
    public init(origin: URL) {
        self.origin = origin
        super.init()
        let configuration = URLSessionConfiguration.ephemeral
        configuration.httpShouldSetCookies = false
        configuration.httpCookieAcceptPolicy = .never
        configuration.timeoutIntervalForRequest = 600
        configuration.waitsForConnectivity = true
        session = URLSession(configuration: configuration, delegate: self, delegateQueue: nil)
    }

    /// GET `/?token=…` answers 303 with `Set-Cookie`; read the cookie instead of following it.
    public func authenticate(token: String?) async throws {
        guard let token, !token.isEmpty else { return }   // hosts on loopback may not require one
        guard var components = URLComponents(url: origin, resolvingAgainstBaseURL: false) else {
            throw EngineError(code: "AUTH", message: "主机地址无效")
        }
        components.queryItems = [URLQueryItem(name: "token", value: token)]
        guard let url = components.url else { throw EngineError(code: "AUTH", message: "令牌无法编码") }

        let (_, response) = try await session.data(for: URLRequest(url: url))
        guard let http = response as? HTTPURLResponse,
              let setCookie = http.value(forHTTPHeaderField: "Set-Cookie"),
              let pair = setCookie.split(separator: ";").first
        else {
            throw EngineError(code: "AUTH", message: "引擎拒绝了登录令牌（HTTP \((response as? HTTPURLResponse)?.statusCode ?? 0)）")
        }
        lock.lock()
        cookieHeader = String(pair).trimmingCharacters(in: .whitespaces)
        lock.unlock()
    }

    /// A request carrying the session cookie.
    public func request(_ url: URL) -> URLRequest {
        var request = URLRequest(url: url)
        lock.lock()
        let cookie = cookieHeader
        lock.unlock()
        if let cookie { request.setValue(cookie, forHTTPHeaderField: "Cookie") }
        return request
    }

    /// One RPC call; returns `result.value`, throws `result.error`.
    @discardableResult
    public func call(_ method: String, _ args: JSON = .object([:])) async throws -> JSON {
        var request = self.request(origin.appendingPathComponent("api/\(method)"))
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "content-type")
        let envelope: JSON = [
            "type": "client-request",
            "rpcId": .string(UUID().uuidString.lowercased()),
            "method": .string(method),
            "payload": ["args": args],
        ]
        request.httpBody = try envelope.encode()

        let (data, response) = try await session.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard let reply = try? JSON.parse(data) else {
            throw EngineError(code: "HTTP_\(status)", message: "\(method) 返回了无法解析的响应（HTTP \(status)）")
        }
        let result = reply["result"]
        if result["ok"].bool == true { return result["value"] }
        let error = result["error"].isNull ? reply["error"] : result["error"]
        throw EngineError(
            code: error["code"].string,
            message: error["message"].string ?? "\(method) 调用失败（HTTP \(status)）",
            detail: error
        )
    }

    /// Do not follow the 303: following it would consume the Set-Cookie we need.
    public func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest,
        completionHandler: @escaping (URLRequest?) -> Void
    ) {
        completionHandler(nil)
    }
}
