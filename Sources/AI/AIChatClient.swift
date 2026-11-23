import Foundation

/// 「问 AI」的对话消息（只在本地渲染，不落盘、不上报）。
struct AIChatMessage: Identifiable, Equatable {
    enum Role: String {
        case user
        case assistant
    }

    let id: UUID
    var role: Role
    var text: String

    init(id: UUID = UUID(), role: Role, text: String) {
        self.id = id
        self.role = role
        self.text = text
    }
}

/// 问 AI 的可读错误：服务端已经把上游错误翻成中文，这里只做兜底分类。
enum AIChatError: LocalizedError {
    case offline
    case unauthorized
    case server(String)
    case http(Int)

    var errorDescription: String? {
        switch self {
        case .offline:
            return "现在连不上电脑端服务：确认电脑开着、同一个 Wi-Fi，或在设置里换一个候选地址。"
        case .unauthorized:
            return "凭据无效：设置里的 token 和电脑端 users.json 不一致。"
        case .server(let message):
            return message
        case .http(let code):
            return "服务端返回 HTTP \(code)"
        }
    }
}

/// 与 Windows 主站 `POST /api/ai/deepseek/chat` 的流式客户端。
/// - 一次请求带完整多轮 messages，服务端不保存会话；
/// - 逐条解析 SSE：`delta` 追加正文、`thinking` 表示模型在思考、`done` 收尾；
/// - 401 直接映射成「凭据无效」，业务错误原样显示服务端中文提示。
struct AIChatClient {
    let baseURL: URL
    let user: String
    let token: String?
    var model: String = "deepseek-flash"
    var effort: String = "low"

    func stream(messages: [AIChatMessage]) -> AsyncThrowingStream<String, Error> {
        AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    let request = try makeRequest(messages: messages)
                    let config = URLSessionConfiguration.default
                    config.timeoutIntervalForRequest = 45
                    config.timeoutIntervalForResource = 180
                    config.requestCachePolicy = .reloadIgnoringLocalCacheData
                    let session = URLSession(configuration: config)
                    defer { session.finishTasksAndInvalidate() }

                    let (bytes, response) = try await session.bytes(for: request)
                    guard let http = response as? HTTPURLResponse else {
                        throw AIChatError.server("响应格式不兼容")
                    }
                    if http.statusCode == 401 { throw AIChatError.unauthorized }
                    guard (200..<300).contains(http.statusCode) else {
                        throw AIChatError.http(http.statusCode)
                    }

                    let type = http.value(forHTTPHeaderField: "Content-Type") ?? ""
                    if !type.contains("text/event-stream") {
                        // 鉴权通过但上游失败时，服务端用 200 + JSON 说明原因。
                        var body = ""
                        for try await line in bytes.lines { body += line }
                        throw AIChatError.server(Self.errorMessage(from: body))
                    }

                    for try await line in bytes.lines {
                        guard line.hasPrefix("data:") else { continue }
                        let payload = String(line.dropFirst(5)).trimmingCharacters(in: .whitespaces)
                        if payload.isEmpty { continue }
                        if payload == "[DONE]" { break }
                        guard let data = payload.data(using: .utf8),
                              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                            continue
                        }
                        if (object["ok"] as? Bool) == false {
                            let message = object["error"] as? String ?? "服务端返回失败"
                            throw AIChatError.server(message)
                        }
                        if let delta = object["delta"] as? String, !delta.isEmpty {
                            continuation.yield(delta)
                        }
                    }
                    continuation.finish()
                } catch is CancellationError {
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    private func makeRequest(messages: [AIChatMessage]) throws -> URLRequest {
        let base = baseURL.absoluteString.hasSuffix("/")
            ? String(baseURL.absoluteString.dropLast())
            : baseURL.absoluteString
        guard let url = URL(string: base + "/api/ai/deepseek/chat") else {
            throw AIChatError.server("服务地址格式不对")
        }
        let body: [String: Any] = [
            "user": user,
            "token": token ?? "",
            "model": model,
            "effort": effort,
            "stream": true,
            "messages": messages.map { ["role": $0.role.rawValue, "content": $0.text] }
        ]
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = 180
        request.setValue("application/json; charset=utf-8", forHTTPHeaderField: "Content-Type")
        request.setValue("text/event-stream", forHTTPHeaderField: "Accept")
        request.setValue("ios", forHTTPHeaderField: "X-Fxly-Client")
        if let token, !token.isEmpty {
            request.setValue(token, forHTTPHeaderField: "X-Fxly-Token")
        }
        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        return request
    }

    private static func errorMessage(from body: String) -> String {
        if let data = body.data(using: .utf8),
           let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let message = object["error"] as? String,
           !message.isEmpty {
            return message
        }
        let trimmed = body.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { return "这次没拿到回答，请再试一次。" }
        return trimmed.count > 160 ? String(trimmed.prefix(160)) : trimmed
    }
}
