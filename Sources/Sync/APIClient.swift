import Foundation

enum APIError: LocalizedError {
    case badURL
    case unauthorized
    case forbidden
    case http(Int)
    case badPayload

    var errorDescription: String? {
        switch self {
        case .badURL: return "同步地址格式不正确"
        case .unauthorized: return "凭据无效，请检查设置里的 token"
        case .forbidden: return "服务端拒绝访问（检查跨站配置）"
        case .http(let code): return "服务端返回 HTTP \(code)"
        case .badPayload: return "响应格式不兼容"
        }
    }
}

/// 与 Windows 主站 `/api/*` 的薄客户端。
/// 只做传输与状态映射，不含通道选择与重试策略（那部分在 SyncEngine）。
struct APIClient {
    let baseURL: URL
    let user: String
    let token: String?
    var session: URLSession = .shared

    // MARK: - 接口

    /// 探测存活：不要求 token，避免「token 没配好」被误判成不在家。
    func ping(timeout: TimeInterval = 1.5) async -> Bool {
        guard let request = try? makeRequest(path: "api/ping", timeout: timeout) else { return false }
        do {
            let (_, response) = try await session.data(for: request)
            return (response as? HTTPURLResponse)?.statusCode == 200
        } catch {
            return false
        }
    }

    func meta() async throws -> RemoteMeta {
        let data = try await get(path: "api/meta")
        guard let object = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let rev = Self.intValue(object["rev"]) else {
            throw APIError.badPayload
        }
        return RemoteMeta(rev: rev,
                          updatedBy: object["updatedBy"] as? String,
                          updatedAt: object["updatedAt"] as? String)
    }

    func load() async throws -> Data {
        try await get(path: "api/load")
    }

    /// `baseRev` 不匹配时服务端返回 `{ok:false, rev}`，这里原样交给上层，不重试、不覆盖。
    func save(data: Data, baseRev: Int, clientName: String = "ios") async throws -> SaveResult {
        let request = try makeRequest(
            path: "api/save",
            method: "POST",
            query: [URLQueryItem(name: "baseRev", value: String(baseRev)),
                    URLQueryItem(name: "client", value: clientName)],
            body: data,
            contentType: "application/json; charset=utf-8"
        )
        let (payload, _) = try await send(request)
        guard let object = try JSONSerialization.jsonObject(with: payload) as? [String: Any],
              let ok = object["ok"] as? Bool,
              let rev = Self.intValue(object["rev"]) else {
            throw APIError.badPayload
        }
        return SaveResult(ok: ok, rev: rev)
    }

    /// 睡眠是独立接口（不并入 Fxerly.json）。
    func pushSleep(date: String, hours: Double) async throws {
        let request = try makeRequest(
            path: "api/sleep",
            method: "POST",
            query: [URLQueryItem(name: "date", value: date),
                    URLQueryItem(name: "hours", value: String(format: "%.1f", hours))]
        )
        _ = try await send(request)
    }

    // MARK: - 传输

    private func get(path: String) async throws -> Data {
        let request = try makeRequest(path: path)
        let (data, _) = try await send(request)
        return data
    }

    private func makeRequest(path: String,
                             method: String = "GET",
                             query: [URLQueryItem] = [],
                             body: Data? = nil,
                             contentType: String? = nil,
                             timeout: TimeInterval = 20) throws -> URLRequest {
        let base = baseURL.absoluteString.hasSuffix("/")
            ? String(baseURL.absoluteString.dropLast())
            : baseURL.absoluteString
        guard var components = URLComponents(string: base + "/" + path) else {
            throw APIError.badURL
        }
        components.queryItems = query + [URLQueryItem(name: "user", value: user)]
        guard let url = components.url else { throw APIError.badURL }

        var request = URLRequest(url: url)
        request.httpMethod = method
        request.timeoutInterval = timeout
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("ios/1.0.0", forHTTPHeaderField: "X-Fxly-Client")
        if let token, !token.isEmpty {
            request.setValue(token, forHTTPHeaderField: "X-Fxly-Token")
        }
        if let body {
            request.httpBody = body
            request.setValue(contentType ?? "application/json", forHTTPHeaderField: "Content-Type")
        }
        return request
    }

    private func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw APIError.badPayload }
        switch http.statusCode {
        case 200..<300:
            return (data, http)
        case 401:
            throw APIError.unauthorized
        case 403:
            throw APIError.forbidden
        default:
            throw APIError.http(http.statusCode)
        }
    }

    private static func intValue(_ any: Any?) -> Int? {
        if let number = any as? NSNumber { return number.intValue }
        if let text = any as? String { return Int(text) }
        return nil
    }
}
