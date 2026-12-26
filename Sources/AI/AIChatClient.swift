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

/// 服务端 `done` 事件里的用量（字段名以 ai-deepseek-api.ps1 为准）。
struct AIChatUsage: Equatable {
    var prompt: Int?
    var completion: Int?
    var reasoning: Int?
    var total: Int?
}

/// SSE 事件：通道信息 / 正文增量 / 思考心跳 / 收尾（带 finish 与 usage）。
enum AIChatEvent {
    case meta(AIChatMeta)
    case delta(String)
    case thinking
    case done(finish: String?, usage: AIChatUsage?)
}

/// 服务端 SSE 首条 meta：这次实际走的链路、是否自动回落。
struct AIChatMeta: Equatable {
    var backend: String
    var requested: String
    var fallback: Bool
    var fallbackReason: String
    var harnessBuild: String
}

/// GET /api/ai/channel 的当前状态：本地 harness 是否可用、默认会走哪条。
struct AIChannelState: Equatable {
    var harnessReady: Bool
    var harnessBuild: String
    var harnessError: String
    var backend: String
    var requested: String
    var fallback: Bool
    var fallbackReason: String
}

/// 与 Windows 主站 `POST /api/ai/deepseek/chat` 的流式客户端。
/// - 一次请求带完整多轮 messages，服务端不保存会话；
/// - 逐条解析 SSE：`delta` 追加正文、`thinking` 表示模型在思考、`done` 收尾；
/// - `finish_reason=length` 要在界面上提示「可能被截断」，不能静默丢掉；
/// - 401 直接映射成「凭据无效」，业务错误原样显示服务端中文提示。
struct AIChatClient {
    let baseURL: URL
    let user: String
    let token: String?
    var model: String = "deepseek-flash"
    var effort: String = "low"
    /// auto（本地优先、不可用回落云端并明示）/ harness（不可用直接报错、不回落）/ cloud。
    var channel: String = "auto"

    func stream(messages: [AIChatMessage], deviceKey: String? = nil) -> AsyncThrowingStream<AIChatEvent, Error> {
        AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    let direct = channel == "device"
                    let request: URLRequest
                    if direct { request = try deviceRequest(messages: messages, key: deviceKey) }
                    else { request = try makeRequest(messages: messages) }
                    let config = URLSessionConfiguration.ephemeral
                    // 长提问的 prefill 可能几十秒没有新数据，首包等待放宽到 120 秒。
                    config.timeoutIntervalForRequest = 120
                    config.timeoutIntervalForResource = 180
                    config.requestCachePolicy = .reloadIgnoringLocalCacheData
                    let session = URLSession(configuration: config, delegate: PocketNoRedirect(), delegateQueue: nil)
                    defer { session.finishTasksAndInvalidate() }

                    let (bytes, response) = try await session.bytes(for: request)
                    guard let http = response as? HTTPURLResponse else {
                        throw AIChatError.server("响应格式不兼容")
                    }
                    if http.statusCode == 401 {
                        if direct { throw AIChatError.server("直连凭据无效，请在学习助手设置中更新。") }
                        throw AIChatError.unauthorized
                    }
                    guard (200..<300).contains(http.statusCode) else {
                        throw AIChatError.http(http.statusCode)
                    }

                    let type = http.value(forHTTPHeaderField: "Content-Type") ?? ""
                    if !type.contains("text/event-stream") {
                        if direct { throw AIChatError.server("直连未返回流式回答，请稍后重试。") }
                        // 鉴权通过但上游失败时，服务端用 200 + JSON 说明原因。
                        var body = ""
                        for try await line in bytes.lines { body += line }
                        let message = Self.errorMessage(from: body)
                        // 明确选了 harness 就不能让人误以为悄悄走了云端。
                        throw AIChatError.server(channel == "harness" ? "Harness 通道请求失败，没有回落云端：" + message : message)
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
                        if direct {
                            if object["error"] != nil { throw AIChatError.server("直连服务返回错误，请稍后重试。") }
                            guard let choice = (object["choices"] as? [[String: Any]])?.first else { continue }
                            if let delta = choice["delta"] as? [String: Any] {
                                if let text = delta["content"] as? String, !text.isEmpty { continuation.yield(.delta(text)) }
                                else if let reasoning = delta["reasoning_content"] as? String, !reasoning.isEmpty {
                                    continuation.yield(.thinking)
                                }
                            }
                            if let finish = choice["finish_reason"] as? String {
                                continuation.yield(.done(finish: finish, usage: nil))
                            }
                            continue
                        }
                        if (object["ok"] as? Bool) == false {
                            let code = object["code"] as? String ?? ""
                            var message = object["error"] as? String ?? "服务端返回失败"
                            if channel == "harness", code.hasPrefix("HARNESS_") {
                                message = "Harness 通道请求失败，没有回落云端：" + message
                            }
                            throw AIChatError.server(message)
                        }
                        if (object["meta"] as? Bool) == true {
                            continuation.yield(.meta(AIChatMeta(backend: object["backend"] as? String ?? "",
                                                                 requested: object["requested"] as? String ?? "",
                                                                 fallback: (object["fallback"] as? Bool) == true,
                                                                 fallbackReason: object["fallbackReason"] as? String ?? "",
                                                                 harnessBuild: object["harnessBuild"] as? String ?? "")))
                            continue
                        }
                        if (object["thinking"] as? Bool) == true {
                            continuation.yield(.thinking)
                            continue
                        }
                        if (object["done"] as? Bool) == true {
                            continuation.yield(.done(finish: object["finish"] as? String,
                                                     usage: Self.usage(from: object["usage"])))
                            continue
                        }
                        if let delta = object["delta"] as? String, !delta.isEmpty {
                            continuation.yield(.delta(delta))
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

    /// 读取服务端当前通道状态（含 harness 探活结果）。失败返回 nil，不打扰用户。
    func loadChannelState() async -> AIChannelState? {
        let base = baseURL.absoluteString.hasSuffix("/")
            ? String(baseURL.absoluteString.dropLast())
            : baseURL.absoluteString
        guard var components = URLComponents(string: base + "/api/ai/channel") else { return nil }
        var items = [URLQueryItem(name: "user", value: user)]
        if let token, !token.isEmpty {
            items.append(URLQueryItem(name: "token", value: token))
        }
        components.queryItems = items
        guard let url = components.url else { return nil }
        var request = URLRequest(url: url)
        request.timeoutInterval = 10
        if let token, !token.isEmpty {
            request.setValue(token, forHTTPHeaderField: "X-Fxly-Token")
        }
        guard let (data, _) = try? await URLSession.shared.data(for: request),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              (object["ok"] as? Bool) == true else { return nil }
        let harness = object["harness"] as? [String: Any] ?? [:]
        let effective = object["effective"] as? [String: Any] ?? [:]
        return AIChannelState(harnessReady: (harness["ok"] as? Bool) == true,
                              harnessBuild: harness["build"] as? String ?? "",
                              harnessError: harness["error"] as? String ?? "",
                              backend: effective["backend"] as? String ?? "",
                              requested: effective["requested"] as? String ?? "",
                              fallback: (effective["fallback"] as? Bool) == true,
                              fallbackReason: effective["fallbackReason"] as? String ?? "")
    }

    private func deviceRequest(messages: [AIChatMessage], key: String?) throws -> URLRequest {
        guard let key, !key.isEmpty, let url = URL(string: "https://api.deepseek.com/chat/completions") else {
            throw AIChatError.server("请先在学习助手中设置本机直连密钥，或选择电脑通道。")
        }
        let history = messages.suffix(12).map { ["role": $0.role.rawValue, "content": $0.text] }
        guard history.reduce(0, { $0 + ($1["content"] ?? "").utf8.count }) <= 48_000 else {
            throw AIChatError.server("对话较长，请新建对话或缩短问题后再发送。")
        }
        var body: [String: Any] = [
            "stream": true,
            "max_tokens": model == StudyChatOptions.quick ? 2048 : 4096,
            "messages": [["role": "system", "content": "你是高中学习助手。用简体中文，分步骤讲解，数学符号写清楚，按需用 Markdown。"]] + history
        ]
        StudyChatOptions.configureDirect(&body, choice: model, strength: effort)
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = 120
        request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("text/event-stream", forHTTPHeaderField: "Accept")
        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        return request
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
            "model": StudyChatOptions.serviceModel(model),
            "effort": StudyChatOptions.effort(model, effort),
            "channel": channel,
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

    private static func usage(from raw: Any?) -> AIChatUsage? {
        guard let dict = raw as? [String: Any] else { return nil }
        func number(_ key: String) -> Int? {
            if let n = dict[key] as? Int { return n }
            if let n = dict[key] as? NSNumber { return n.intValue }
            return nil
        }
        return AIChatUsage(prompt: number("prompt"),
                           completion: number("completion"),
                           reasoning: number("reasoning"),
                           total: number("total"))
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
