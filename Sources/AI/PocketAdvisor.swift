import Foundation
import CryptoKit

final class PocketNoRedirect: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask,
                    willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest,
                    completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}

/// Only handles explicitly confirmed short planning requests. Never persists prompts or replies.
@MainActor
final class PocketAdvisor {
    static let shared = PocketAdvisor()
    enum Model: String, CaseIterable {
        case flash, pro
        var label: String { self == .flash ? "Flash" : "Pro" }
        var identifier: String { self == .flash ? "deepseek-flash" : "deepseek-v4-pro" }
        var cap: Int { self == .flash ? 1200 : 1800 }
        var ceiling: Int { self == .flash ? 40_000 : 120_000 }
        func price(_ input: Int, _ output: Int) -> Int {
            input * (self == .flash ? 2 : 9) + output * (self == .flash ? 8 : 27)
        }
    }
    struct Reply: Decodable {
        let summary: String
        let action: String
        let task: Int
    }
    struct Result {
        let reply: Reply
        let fee: Int
        let cache: Bool
    }
    struct Failure: LocalizedError {
        let message: String
        var errorDescription: String? { message }
        init(_ text: String) { message = text }
    }

    private var cached: (key: String, until: TimeInterval, value: Reply)?
    private var busy = false
    private let defaults = UserDefaults.standard
    private let instruction = #"你是 Today OS（高中生全栈学习与生活系统）的总指挥官。你完全理解用户的整套系统模块：心流计时器、Do Sports 运动馆、电子书与漫画书架、记账本与多阶段存钱心愿、B 站学习/娱乐双轨、CS2 预约看赛与每周归因周报。请根据用户提供的【全系统实时状态快照】与问题，给出详细、具体到分钟与执行步骤的作战安排（先说明为什么这样排，再列出分时段步骤与明确验收标准；若久坐疲劳优先插入5分钟Do Sports拉伸；若命中薄弱科优先引用书架对应讲义或B站知识区讲解；若今晚预约了CS2比赛请把学习排在开赛前收工；完成后可提示顺手存入存钱心愿）。只输出一行 JSON {"summary":"360字内分时段详细作战安排（含时间段、具体步骤与验收标准）","action":"plan","task":0}。action 只能是 plan、focus、mistake、exam、drive、rest、sports、bookshelf、ledger。task 只能是已提供的编号，无则 0。"#

    private func digest(_ s: String) -> String {
        SHA256.hash(data: Data(s.utf8)).map { String(format: "%02x", $0) }.joined()
    }
    private func key(_ space: String) -> String { "sh.pocket.v1." + digest(space) }
    private func meter(_ space: String) -> String { key(space) + "." + TaskDate.dayKey(for: Date()).prefix(7) }
    func limit(_ space: String) -> Int {
        let value = defaults.object(forKey: key(space) + ".limit") as? Int ?? 15
        return [0,5,15].contains(value) ? value : 0
    }
    func setLimit(_ value: Int, space: String) {
        guard [0,5,15].contains(value) else { return }
        defaults.set(value, forKey: key(space) + ".limit")
        if value == 0 { cached = nil }
    }
    func clear() { cached = nil }
    func spent(_ space: String) -> Int { defaults.integer(forKey: meter(space)) }
    static func yuan(_ n: Int) -> String { String(format: "¥%.4f", Double(n) / 1_000_000) }
    static func blocked(_ prompt: String) -> Bool {
        prompt.utf8.count > 3600 || prompt.range(of: #"(?i)sk-[a-z0-9_-]{8}|password|token|密钥|密码|家庭经历|日记|病历|身份证|手机号|[0-9]{11}"#, options: .regularExpression) != nil
    }
    private func allowed(_ url: URL) -> Bool {
        guard url.user == nil, url.password == nil, url.query == nil, url.fragment == nil,
              let host = url.host?.lowercased() else { return false }
        if url.scheme == "https" { return true }
        guard url.scheme == "http" else { return false }
        if host == "localhost" || host.hasSuffix(".local") { return true }
        let parts = host.split(separator: ".", omittingEmptySubsequences: false)
        let bytes = parts.compactMap { UInt8($0) }
        guard parts.count == 4, bytes.count == 4 else { return false }
        return bytes[0] == 10 || bytes[0] == 127 || (bytes[0] == 192 && bytes[1] == 168) ||
            (bytes[0] == 172 && (16...31).contains(bytes[1]))
    }

    private func parseReply(from raw: String) -> Reply? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if let direct = try? JSONDecoder().decode(Reply.self, from: Data(trimmed.utf8)) {
            return direct
        }
        if let s = trimmed.firstIndex(of: "{"), let e = trimmed.lastIndex(of: "}"), s < e {
            let sub = String(trimmed[s...e])
            if let extracted = try? JSONDecoder().decode(Reply.self, from: Data(sub.utf8)) {
                return extracted
            }
        }
        let plain = trimmed.replacingOccurrences(of: "\n", with: " ").prefix(180)
        guard !plain.isEmpty else { return nil }
        return Reply(summary: String(plain), action: "plan", task: 0)
    }

    private let questionOnlyInstruction = #"你是帮高二走读生安排当下学习的管家。只使用用户核对的消息，可能含有限的时间和专题摘要。先给一个具体动作、材料、分钟与收尾标准，再简述一条依据和时间缩短时的保底动作。不得编造用户状态或声称已落库。学科提问则先给解题突破口。输出 JSON，格式 {"summary":"简短分段建议","action":"plan","task":0}。summary 最多 360 字。"#

    func ask(_ prompt: String, model: Model, sync: SyncEngine, store: LocalStore,
             space: String, version: Int, signature: String, confirmed: Bool, directQuestionOnly: Bool = false) async throws -> Result {
        guard confirmed, !Self.blocked(prompt), !prompt.isEmpty else { throw Failure("请检查发送内容与隐私信息。") }
        guard !busy else { throw Failure("上一条请求仍在处理中。") }
        guard store.spaceID == space, version == store.dataVersion else {
            throw Failure("先核对当前计划后再发送。")
        }
        let directKey = try DeepSeekKeychain.key(for: space) ?? ""
        if directQuestionOnly && directKey.isEmpty { throw Failure("未配置本机 DeepSeek Key。") }
        if directKey.isEmpty && space == LocalStore.anonymousSpace {
            throw Failure("请先登录账号，或在助手设置中填写本机 DeepSeek API Key 即可独立直连。")
        }
        guard limit(space) > 0 else { throw Failure("本机助手的云端额度已关闭。") }
        let id = digest([space, String(version), signature, String(directQuestionOnly), model.rawValue, digest(directKey), prompt].joined(separator: "\n"))
        if let item = cached, item.key == id, item.until > ProcessInfo.processInfo.systemUptime {
            return Result(reply: item.value, fee: 0, cache: true)
        }
        busy = true
        defer { busy = false }

        let config = URLSessionConfiguration.ephemeral
        config.httpCookieStorage = nil
        config.urlCache = nil
        config.timeoutIntervalForResource = 45
        let session = URLSession(configuration: config, delegate: PocketNoRedirect(), delegateQueue: nil)
        defer { session.invalidateAndCancel() }

        let monthKey = meter(space)
        let total = defaults.integer(forKey: monthKey)

        // 通道 1：本机已配置 DeepSeek API Key → 手机独立直连 DeepSeek 官方接口（无需连接电脑）
        if !directKey.isEmpty {
            guard let url = URL(string: "https://api.deepseek.com/chat/completions") else {
                throw Failure("直连接口地址无效。")
            }
            var body: [String: Any] = [
                "model": model.identifier,
                "max_tokens": model.cap,
                "messages": [
                    ["role": "system", "content": directQuestionOnly ? questionOnlyInstruction : instruction],
                    ["role": "user", "content": prompt]
                ]
            ]
            body["response_format"] = ["type": "json_object"]
            if model == .flash {
                body["thinking"] = ["type": "disabled"]
                body["temperature"] = 0.4
            }
            let data = try JSONSerialization.data(withJSONObject: body)
            let deposit = model.price(data.count + 512, model.cap)
            guard deposit <= model.ceiling, total >= 0, total <= limit(space) * 1_000_000 - deposit else {
                throw Failure("额度不足或内容过长，已保留本地建议。")
            }
            guard version == store.dataVersion else { throw Failure("任务已变化，请重新确认。") }
            var request = URLRequest(url: url)
            request.httpMethod = "POST"
            request.httpBody = data
            request.timeoutInterval = directQuestionOnly ? 20 : 40
            request.setValue("application/json; charset=utf-8", forHTTPHeaderField: "Content-Type")
            request.setValue("Bearer \(directKey)", forHTTPHeaderField: "Authorization")
            defaults.set(total + deposit, forKey: monthKey)
            let (response, metadata) = try await session.data(for: request)
            guard let http = metadata as? HTTPURLResponse else { throw Failure("没有收到完整响应，暂留预扣。") }
            if http.statusCode == 401 || http.statusCode == 403 {
                defaults.set(total, forKey: monthKey)
                throw Failure("DeepSeek API Key 无效或已失效，请在助手设置中重新核对。")
            }
            guard http.statusCode == 200, response.count < 128 * 1024,
                  let obj = try? JSONSerialization.jsonObject(with: response) as? [String: Any],
                  let choices = obj["choices"] as? [[String: Any]],
                  let first = choices.first,
                  let msg = first["message"] as? [String: Any],
                  let content = msg["content"] as? String else {
                throw Failure("DeepSeek 返回异常（HTTP \(http.statusCode)），暂留预扣。")
            }
            guard let usage = obj["usage"] as? [String: Any],
                  let inputTok = usage["prompt_tokens"] as? Int, (1...1_000_000).contains(inputTok),
                  let outputTok = usage["completion_tokens"] as? Int, (1...model.cap).contains(outputTok),
                  model.price(inputTok, outputTok) <= deposit else {
                throw Failure("未收到完整用量，暂留预扣。")
            }
            let fee = model.price(inputTok, outputTok)
            defaults.set(total + fee, forKey: monthKey)
            try Task.checkCancellation()
            guard space == store.spaceID, version == store.dataVersion else { throw Failure("计划已更新，已舍弃旧建议。") }
            guard let reply = parseReply(from: content),
                  ["plan","focus","mistake","exam","drive","rest","sports","bookshelf","ledger"].contains(reply.action),
                  (0...6).contains(reply.task), (1...600).contains(reply.summary.count) else {
                throw Failure("返回格式不完整，未执行操作。")
            }
            cached = (id, ProcessInfo.processInfo.systemUptime + 180, reply)
            return Result(reply: reply, fee: fee, cache: false)
        }

        // 通道 2：未填本机 Key 时回退经电脑端代理发送
        guard let ep = await sync.chatEndpoint(),
              LocalStore.accountSpace(ep.user).lowercased() == space.lowercased(),
              store.spaceID == space, !ep.token.isEmpty, allowed(ep.baseURL) else {
            throw Failure("未连接电脑服务。可在助手右上角设置里填入 DeepSeek API Key，实现手机独立直连。")
        }
        try Task.checkCancellation()
        let body: [String: Any] = [
            "user": ep.user, "model": model.identifier, "maxTokens": model.cap, "channel": "cloud",
            "stream": false, "guard": "off", "effort": "low", "system": instruction,
            "messages": [["role":"user","content":prompt]]
        ]
        let data = try JSONSerialization.data(withJSONObject: body)
        let deposit = model.price(data.count + 512, model.cap)
        guard deposit <= model.ceiling, total >= 0, total <= limit(space) * 1_000_000 - deposit else {
            throw Failure("额度不足或内容过长，已保留本地建议。")
        }
        guard version == store.dataVersion else { throw Failure("任务已变化，请重新确认。") }
        var request = URLRequest(url: ep.baseURL.appendingPathComponent("api/ai/deepseek/chat"))
        request.httpMethod = "POST"
        request.httpBody = data
        request.timeoutInterval = 32
        request.setValue("application/json; charset=utf-8", forHTTPHeaderField: "Content-Type")
        request.setValue("ios", forHTTPHeaderField: "X-Fxly-Client")
        request.setValue(ep.token, forHTTPHeaderField: "X-Fxly-Token")
        defaults.set(total + deposit, forKey: monthKey)
        let (response, metadata) = try await session.data(for: request)
        guard let http = metadata as? HTTPURLResponse else { throw Failure("没有收到完整响应，暂留预扣。") }
        if http.statusCode == 401 || http.statusCode == 403 {
            defaults.set(total, forKey: monthKey)
            throw Failure("登录已失效，请先连接当前账号。")
        }
        guard response.count < 64 * 1024,
              let obj = try? JSONSerialization.jsonObject(with: response) as? [String: Any] else {
            throw Failure("服务返回异常，暂留预扣。")
        }
        if let code = obj["code"] as? String, ["NO_KEY","LOGIN","401"].contains(code) {
            defaults.set(total, forKey: monthKey)
            throw Failure("当前账号尚未开通分析服务。")
        }
        guard http.statusCode == 200, obj["ok"] as? Bool == true,
              let usage = obj["usage"] as? [String: Any], let input = usage["prompt"] as? Int,
              let output = usage["completion"] as? Int, (1...100_000).contains(input), (1...model.cap).contains(output),
              model.price(input, output) <= deposit else { throw Failure("未收到完整用量，暂留预扣。") }
        let fee = model.price(input, output)
        defaults.set(total + fee, forKey: monthKey)
        try Task.checkCancellation()
        guard space == store.spaceID, version == store.dataVersion else { throw Failure("计划已更新，已舍弃旧建议。") }
        guard obj["finish"] as? String != "length", let answer = obj["answer"] as? String,
              let reply = parseReply(from: answer),
              ["plan","focus","mistake","exam","drive","rest"].contains(reply.action),
              (0...6).contains(reply.task), (1...200).contains(reply.summary.count) else {
            throw Failure("返回格式不完整，未执行操作。")
        }
        cached = (id, ProcessInfo.processInfo.systemUptime + 180, reply)
        return Result(reply: reply, fee: fee, cache: false)
    }
}
