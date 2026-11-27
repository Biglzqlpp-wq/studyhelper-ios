import Foundation

/// 听力接口只负责同步教材进度与判分；每日分钟数和离线队列留在主存档。
enum ListeningAPI {
    struct Endpoint {
        let baseURL: URL
        let user: String
        let token: String
    }

    static func load(_ endpoint: Endpoint, book: String? = nil) async throws -> ListeningAPIResponse {
        var body: [String: Any] = [:]
        if let book, !book.isEmpty { body["action"] = "select"; body["book"] = book }
        return try await request(endpoint, method: body.isEmpty ? "GET" : "POST", body: body)
    }

    static func action(_ endpoint: Endpoint, action: String, id: String? = nil,
                       choice: Int? = nil) async throws -> ListeningAPIResponse {
        var body: [String: Any] = ["action": action]
        if let id { body["id"] = id }
        if let choice { body["choice"] = choice }
        return try await request(endpoint, method: "POST", body: body)
    }

    private static func request(_ endpoint: Endpoint, method: String,
                                body: [String: Any]) async throws -> ListeningAPIResponse {
        guard var components = URLComponents(
            url: endpoint.baseURL.appendingPathComponent("api/exam/listening"),
            resolvingAgainstBaseURL: false
        ) else { throw APIError.badURL }
        components.queryItems = [
            URLQueryItem(name: "user", value: endpoint.user),
            URLQueryItem(name: "token", value: endpoint.token)
        ]
        guard let url = components.url else { throw APIError.badURL }

        var request = URLRequest(url: url)
        request.httpMethod = method
        request.timeoutInterval = 12
        if method == "POST" {
            request.httpBody = try JSONSerialization.data(withJSONObject: body)
            request.setValue("application/json; charset=utf-8", forHTTPHeaderField: "Content-Type")
        }

        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw APIError.badPayload }
        if http.statusCode == 401 { throw APIError.unauthorized }
        if http.statusCode == 403 { throw APIError.forbidden }
        guard (200..<300).contains(http.statusCode) else { throw APIError.http(http.statusCode) }
        let decoded = try JSONDecoder().decode(ListeningAPIResponse.self, from: data)
        guard decoded.ok else { throw APIError.server(decoded.error ?? "听力服务暂时不可用") }
        return decoded
    }
}
