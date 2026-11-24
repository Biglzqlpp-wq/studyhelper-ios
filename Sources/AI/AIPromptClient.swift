import Foundation

// =========================================================
// 问 AI · 提示配置档客户端
// 只读写服务端独立接口 /api/ai/prompt/*，不碰 /api/ai/deepseek/chat 的契约。
// 这里能改的只有本层拼出来的 system 提示词；工具放行、审批绕过、重试回滚
// 在服务端没有对应结构，上游模型自身的安全判断也不受这层控制。
// =========================================================

struct AIPromptPreset: Codable, Identifiable, Equatable {
    var id: String
    var name: String
    var builtin: Bool?
    var personaPrefix: String?
    var personaSuffix: String?
    var clearIdentity: Bool?
    var priority: String?
    var position: String?
}

struct AIPromptConfig: Codable, Equatable {
    var version: Int?
    var enabled: Bool?
    var activePreset: String?
    var presets: [AIPromptPreset]
    var applySeq: Int?
    var appliedAt: String?
    var updatedAt: String?
}

struct AIPromptEffective: Codable, Equatable {
    var enabled: Bool?
    var source: String?
    var presetId: String?
    var presetName: String?
    var position: String?
    var clearIdentity: Bool?
    var priority: String?
    var fingerprint: String?
    var system: String?
    var systemChars: Int?
    var changed: Bool?
    var appliedAt: String?
    var applySeq: Int?
}

struct AIPromptResponse: Codable {
    var ok: Bool
    var config: AIPromptConfig?
    var effective: AIPromptEffective?
    var error: String?
    var defaultSystem: String?
}

/// 与 Windows 主站的提示配置档接口通信。
struct AIPromptClient {
    let baseURL: URL
    let user: String
    let token: String

    func load() async throws -> AIPromptResponse {
        try await send(path: "config", method: "GET", body: nil)
    }

    func save(_ config: AIPromptConfig) async throws -> AIPromptResponse {
        let data = try JSONEncoder().encode(config)
        let object = try JSONSerialization.jsonObject(with: data)
        return try await send(path: "config", method: "POST", body: ["config": object])
    }

    func apply() async throws -> AIPromptResponse {
        try await send(path: "apply", method: "POST", body: [:])
    }

    /// 独立开关：只改 enabled 与 activePreset，不动预设内容。
    func toggle(presetId: String, enabled: Bool) async throws -> AIPromptResponse {
        try await send(path: "toggle", method: "POST", body: ["presetId": presetId, "enabled": enabled])
    }

    func reset() async throws -> AIPromptResponse {
        try await send(path: "reset", method: "POST", body: [:])
    }

    private func send(path: String, method: String, body: [String: Any]?) async throws -> AIPromptResponse {
        var base = baseURL.absoluteString
        if base.hasSuffix("/") { base.removeLast() }
        var urlString = base + "/api/ai/prompt/" + path
        if method == "GET" {
            var allowed = CharacterSet.urlQueryAllowed
            allowed.remove(charactersIn: "&=?+/")
            let u = user.addingPercentEncoding(withAllowedCharacters: allowed) ?? user
            let t = token.addingPercentEncoding(withAllowedCharacters: allowed) ?? token
            urlString += "?user=" + u + "&token=" + t
        }
        guard let url = URL(string: urlString) else { throw AIChatError.server("服务地址格式不对") }

        var request = URLRequest(url: url)
        request.httpMethod = method
        request.timeoutInterval = 45
        request.cachePolicy = .reloadIgnoringLocalCacheData
        if !token.isEmpty { request.setValue(token, forHTTPHeaderField: "X-Fxly-Token") }
        if method == "POST" {
            var payload = body ?? [:]
            payload["user"] = user
            payload["token"] = token
            request.setValue("application/json; charset=utf-8", forHTTPHeaderField: "Content-Type")
            request.httpBody = try JSONSerialization.data(withJSONObject: payload)
        }

        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw AIChatError.server("响应格式不兼容")
        }
        if http.statusCode == 401 { throw AIChatError.unauthorized }
        let decoded = try? JSONDecoder().decode(AIPromptResponse.self, from: data)
        guard let result = decoded else {
            throw AIChatError.http(http.statusCode)
        }
        guard (200..<300).contains(http.statusCode), result.ok else {
            throw AIChatError.server(result.error ?? "提示配置档接口返回失败（HTTP \(http.statusCode)）")
        }
        return result
    }
}
