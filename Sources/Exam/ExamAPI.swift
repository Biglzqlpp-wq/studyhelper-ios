import Foundation

// MARK: - 智能组卷接口
// APIClient 的请求辅助是 private，跨文件用不了；这里在同一个 struct 的扩展里
// 自建最小请求层，只复用 baseURL / user / token / session。

extension APIClient {

    /// 考点清单（含题量；空考点 empty = true，界面标「题目待补」）。
    func examPoints(subject: String) async throws -> ExamPointOverview {
        let data = try await examGet(path: "api/exam/points",
                                     query: [URLQueryItem(name: "subject", value: subject)])
        let response = try JSONDecoder().decode(ExamPointOverview.self, from: data)
        guard response.ok else {
            throw APIError.server(response.error ?? "考点清单加载失败")
        }
        return response
    }

    /// 默认蓝图 + 用户蓝图。
    func examBlueprints(subject: String) async throws -> ExamBlueprintList {
        let data = try await examGet(path: "api/exam/blueprints",
                                     query: [URLQueryItem(name: "subject", value: subject)])
        let response = try JSONDecoder().decode(ExamBlueprintList.self, from: data)
        guard response.ok else {
            throw APIError.server(response.error ?? "蓝图加载失败")
        }
        return response
    }

    /// 智能组卷：按考点 / 题型 / 难度 / 蓝图生成试卷，返回组卷报告。
    func examSmart(spec: [String: Any]) async throws -> ExamSmartResponse {
        let body: [String: Any] = [
            "u": user,
            "token": token ?? "",
            "spec": spec
        ]
        let data = try await examPost(path: "api/exam/smart", body: body, timeout: 180)
        let response = try JSONDecoder().decode(ExamSmartResponse.self, from: data)
        guard response.ok else {
            throw APIError.server(response.error ?? "智能组卷失败")
        }
        return response
    }

    /// 交卷：客观题服务端判分并返回对错 / 参考答案 / 解析；主观题标待批改。
    func examSubmit(paperID: String, answers: [String: String]) async throws -> ExamSubmitResult {
        let body: [String: Any] = [
            "u": user,
            "token": token ?? "",
            "id": paperID,
            "answers": answers
        ]
        let data = try await examPost(path: "api/exam/submit", body: body, timeout: 60)
        let result = try JSONDecoder().decode(ExamSubmitResult.self, from: data)
        guard result.ok else {
            throw APIError.server(result.error ?? "交卷失败")
        }
        return result
    }

    /// 成绩档案：GET 直接返回原始 JSON 数组，没有 ok / rows 包装。
    func examScores() async throws -> [ExamScoreEntry] {
        let data = try await examGet(path: "api/exam/scores", query: [])
        return try JSONDecoder().decode([ExamScoreEntry].self, from: data)
    }

    /// 新增成绩。clientId 供新服务端幂等；旧服务端会忽略它并返回完整 rows。
    func examScoreAdd(name: String, subject: String, score: Double, full: Double,
                      date: String, clientID: String?) async throws -> [ExamScoreEntry] {
        var body: [String: Any] = [
            "u": user,
            "token": token ?? "",
            "action": "add",
            "name": name,
            "subject": subject,
            "score": score,
            "full": full,
            "date": date
        ]
        if let clientID { body["clientId"] = clientID }
        let data = try await examPost(path: "api/exam/scores", body: body, timeout: 30)
        let response = try JSONDecoder().decode(ExamScoreRowsResponse.self, from: data)
        guard response.ok else {
            throw APIError.server(response.error ?? "成绩上传失败")
        }
        return response.rows
    }

    private struct ExamScoreRowsResponse: Decodable {
        let ok: Bool
        let rows: [ExamScoreEntry]
        let error: String?
    }

    /// 为整卷模拟考复制一份独立试卷；答案仍留在服务端，题面不会提前下发答案。
    func examMockStart(sourcePaperID: String) async throws -> ExamPaper {
        let body: [String: Any] = [
            "u": user,
            "token": token ?? "",
            "id": sourcePaperID
        ]
        let data = try await examPost(path: "api/exam/mock/start", body: body, timeout: 45)
        let response = try JSONDecoder().decode(ExamMockStartResponse.self, from: data)
        guard response.ok, let paper = response.paper else {
            throw APIError.server(response.error ?? "模拟考开局失败")
        }
        return paper
    }

    private struct ExamMockStartResponse: Decodable {
        let ok: Bool
        let paper: ExamPaper?
        let error: String?
    }

    /// 读取已交卷的结果；没交过会抛出服务端提示，调用方自行吞掉。
    func examResult(paperID: String) async throws -> ExamSubmitResult {
        let data = try await examGet(path: "api/exam/result",
                                     query: [URLQueryItem(name: "id", value: paperID)])
        let result = try JSONDecoder().decode(ExamSubmitResult.self, from: data)
        guard result.ok else {
            throw APIError.server(result.error ?? "还没有交过这份卷")
        }
        return result
    }

    /// 单元列表：服务端按考点图推导，客户端不维护单元归属表。
    func examUnits(subject: String) async throws -> ExamUnitList {
        let data = try await examGet(path: "api/exam/units",
                                     query: [URLQueryItem(name: "subject", value: subject)])
        let response = try JSONDecoder().decode(ExamUnitList.self, from: data)
        guard response.ok else {
            throw APIError.server(response.error ?? "单元列表加载失败")
        }
        return response
    }

    /// 单元讲评：知识脉络 / 掌握度 / 典型错题 / 推荐补练；refresh = true 强制重新生成讲评。
    func examUnitReview(subject: String, unit: String, refresh: Bool = false) async throws -> ExamUnitReview {
        var query: [URLQueryItem] = [
            URLQueryItem(name: "subject", value: subject),
            URLQueryItem(name: "unit", value: unit)
        ]
        if refresh { query.append(URLQueryItem(name: "refresh", value: "1")) }
        let data = try await examGet(path: "api/exam/unit/review", query: query)
        let response = try JSONDecoder().decode(ExamUnitReview.self, from: data)
        guard response.ok else {
            throw APIError.server(response.error ?? "单元讲评加载失败")
        }
        return response
    }

    // MARK: - 考试冲刺（会话状态存服务端，客户端只推进）

    /// 开局：科目 + 范围（考点名或单元 id）+ 截止时间/可用时长，返回速览与会话。
    func examSprintStart(subject: String,
                         points: [String],
                         chapters: [String],
                         deadline: String?,
                         durationMin: Int,
                         ai: Bool) async throws -> ExamSprintView {
        var body: [String: Any] = [
            "u": user,
            "token": token ?? "",
            "subject": subject,
            "points": points,
            "chapters": chapters,
            "durationMin": durationMin,
            "ai": ai ? "auto" : "off"
        ]
        if let deadline, !deadline.isEmpty { body["deadline"] = deadline }
        let data = try await examPost(path: "api/exam/sprint/start", body: body, timeout: 240)
        return try decodeSprint(data, fallback: "冲刺开局失败")
    }

    /// 指定会话；用于断点续做。
    func examSprint(id: String) async throws -> ExamSprintView {
        let data = try await examGet(path: "api/exam/sprint",
                                     query: [URLQueryItem(name: "id", value: id)])
        return try decodeSprint(data, fallback: "冲刺会话加载失败")
    }

    /// 最近一份未结束的会话；没有时返回 nil。
    func examSprintLatest() async throws -> ExamSprintView? {
        let data = try await examGet(path: "api/exam/sprint", query: [])
        let view = try JSONDecoder().decode(ExamSprintView.self, from: data)
        if view.ok { return view }
        if view.code == "SPRINT_NONE" { return nil }
        throw APIError.server(view.error ?? "冲刺会话加载失败")
    }

    /// 下发一轮题：首轮按范围，后续按薄弱点。
    func examSprintRound(id: String, count: Int = 0) async throws -> ExamSprintView {
        var body: [String: Any] = ["u": user, "token": token ?? "", "id": id]
        if count > 0 { body["count"] = count }
        let data = try await examPost(path: "api/exam/sprint/round", body: body, timeout: 180)
        return try decodeSprint(data, fallback: "本轮出题失败")
    }

    /// 用现有 /submit 交卷后，把结果挂回冲刺会话。
    func examSprintAttach(id: String, paperID: String? = nil) async throws -> ExamSprintView {
        var body: [String: Any] = ["u": user, "token": token ?? "", "id": id]
        if let paperID, !paperID.isEmpty { body["paperId"] = paperID }
        let data = try await examPost(path: "api/exam/sprint/attach", body: body, timeout: 120)
        return try decodeSprint(data, fallback: "本轮结果回填失败")
    }

    /// 主动结束并生成收尾小结。
    func examSprintFinish(id: String) async throws -> ExamSprintView {
        let body: [String: Any] = ["u": user, "token": token ?? "", "id": id, "reason": "user"]
        let data = try await examPost(path: "api/exam/sprint/finish", body: body, timeout: 180)
        return try decodeSprint(data, fallback: "冲刺收尾失败")
    }

    private func decodeSprint(_ data: Data, fallback: String) throws -> ExamSprintView {
        let view = try JSONDecoder().decode(ExamSprintView.self, from: data)
        guard view.ok else { throw APIError.server(view.error ?? fallback) }
        // 本地只留一份原始响应副本，断网时还能看到上次的进度。
        if view.sprint != nil {
            UserDefaults.standard.set(data, forKey: "sprint.raw.\(user).last")
        }
        return view
    }

    // MARK: - 最小请求层

    private func examGet(path: String, query: [URLQueryItem]) async throws -> Data {
        let request = try examRequest(path: path, query: query)
        return try await examSend(request)
    }

    private func examPost(path: String, body: [String: Any], timeout: TimeInterval) async throws -> Data {
        let payload = try JSONSerialization.data(withJSONObject: body)
        let request = try examRequest(path: path,
                                      method: "POST",
                                      body: payload,
                                      contentType: "application/json; charset=utf-8",
                                      timeout: timeout)
        return try await examSend(request)
    }

    private func examRequest(path: String,
                             method: String = "GET",
                             query: [URLQueryItem] = [],
                             body: Data? = nil,
                             contentType: String? = nil,
                             timeout: TimeInterval = 30) throws -> URLRequest {
        let base = baseURL.absoluteString.hasSuffix("/")
            ? String(baseURL.absoluteString.dropLast())
            : baseURL.absoluteString
        let cleanPath = path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        guard var components = URLComponents(string: base + "/" + cleanPath) else {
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

    private func examSend(_ request: URLRequest) async throws -> Data {
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw APIError.badPayload }
        switch http.statusCode {
        case 200..<300:
            return data
        case 401:
            throw APIError.unauthorized
        case 403:
            throw APIError.forbidden
        default:
            throw APIError.http(http.statusCode)
        }
    }
}
