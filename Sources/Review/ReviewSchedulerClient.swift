import Foundation

// MARK: - 智能复习 · 服务端接口
// 复用 APIClient 的 baseURL / user / token；与 exam-api 一样：
// GET 把 user/token 放查询串，POST 同时放请求体和 X-Fxly-Token 头。

struct ReviewWeeklyReport: Decodable, Equatable {
    var week: String
    var hasPdf: Bool
    var newMistakes: Int
    var completion: Double

    enum CodingKeys: String, CodingKey { case week, hasPdf, newMistakes, completion }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        week = try c.decodeIfPresent(String.self, forKey: .week) ?? ""
        hasPdf = try c.decodeIfPresent(Bool.self, forKey: .hasPdf) ?? false
        newMistakes = try c.decodeIfPresent(Int.self, forKey: .newMistakes) ?? 0
        completion = try c.decodeIfPresent(Double.self, forKey: .completion) ?? 0
    }
}

struct ReviewWeeklyLatest: Decodable {
    var ok: Bool
    var exists: Bool
    var report: ReviewWeeklyReport?

    enum CodingKeys: String, CodingKey { case ok, exists, report }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        ok = try c.decodeIfPresent(Bool.self, forKey: .ok) ?? false
        exists = try c.decodeIfPresent(Bool.self, forKey: .exists) ?? false
        report = try c.decodeIfPresent(ReviewWeeklyReport.self, forKey: .report)
    }
}

struct ReviewRegisterResult: Decodable {
    var ok: Bool
    var added: Int
    var updated: Int
    var total: Int

    enum CodingKeys: String, CodingKey { case ok, added, updated, total }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        ok = try c.decodeIfPresent(Bool.self, forKey: .ok) ?? false
        added = try c.decodeIfPresent(Int.self, forKey: .added) ?? 0
        updated = try c.decodeIfPresent(Int.self, forKey: .updated) ?? 0
        total = try c.decodeIfPresent(Int.self, forKey: .total) ?? 0
    }
}

extension APIClient {

    func reviewState() async throws -> ReviewServerState {
        let data = try await reviewGet(path: "api/review/state")
        let state = try JSONDecoder().decode(ReviewServerState.self, from: data)
        guard state.ok else { throw APIError.server("复习状态加载失败") }
        return state
    }

    /// 登记内容。服务端只更新展示字段与设备归类，调度状态以服务端为准。
    func reviewRegister(items: [[String: Any]]) async throws -> ReviewRegisterResult {
        let body: [String: Any] = [
            "u": user,
            "token": token ?? "",
            "items": items
        ]
        let data = try await reviewPost(path: "api/review/register", body: body, timeout: 30)
        let result = try JSONDecoder().decode(ReviewRegisterResult.self, from: data)
        guard result.ok else { throw APIError.server("复习内容登记失败") }
        return result
    }

    /// 领取本设备今日到期。服务端用当日租约保证同一内容只出现一次。
    func reviewClaim(device: String) async throws -> ReviewClaimResponse {
        let body: [String: Any] = [
            "u": user,
            "token": token ?? "",
            "device": device
        ]
        let data = try await reviewPost(path: "api/review/claim", body: body, timeout: 20)
        let result = try JSONDecoder().decode(ReviewClaimResponse.self, from: data)
        guard result.ok else { throw APIError.server("领取复习失败") }
        return result
    }

    func reviewGrade(key: String, grade: String, minutes: Int) async throws -> ReviewGradeResponse {
        let body: [String: Any] = [
            "u": user,
            "token": token ?? "",
            "key": key,
            "grade": grade,
            "minutes": minutes
        ]
        let data = try await reviewPost(path: "api/review/grade", body: body, timeout: 20)
        let result = try JSONDecoder().decode(ReviewGradeResponse.self, from: data)
        guard result.ok else { throw APIError.server("复习评分失败") }
        return result
    }

    func reviewWeeklyRun() async throws {
        let body: [String: Any] = ["u": user, "token": token ?? ""]
        let data = try await reviewPost(path: "api/review/weekly/run", body: body, timeout: 20)
        guard let obj = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              (obj["ok"] as? Bool) == true else {
            throw APIError.server("周报生成未启动")
        }
    }

    func reviewWeeklyLatest() async throws -> ReviewWeeklyLatest {
        let data = try await reviewGet(path: "api/review/weekly/latest")
        return try JSONDecoder().decode(ReviewWeeklyLatest.self, from: data)
    }

    /// 周报 PDF 链接（带 user/token，供 Safari 直接打开）。
    func reviewWeeklyPDFURL(week: String) -> URL? {
        let base = baseURL.absoluteString.hasSuffix("/") ? String(baseURL.absoluteString.dropLast()) : baseURL.absoluteString
        var comps = URLComponents(string: base + "/api/review/weekly/pdf")
        comps?.queryItems = [
            URLQueryItem(name: "week", value: week),
            URLQueryItem(name: "user", value: user),
            URLQueryItem(name: "token", value: token ?? "")
        ]
        return comps?.url
    }

    // MARK: - 最小请求层（与 ExamAPI 同构，文件内私有）

    private func reviewGet(path: String) async throws -> Data {
        let request = try reviewRequest(path: path, query: [
            URLQueryItem(name: "user", value: user),
            URLQueryItem(name: "token", value: token ?? "")
        ])
        return try await reviewSend(request)
    }

    private func reviewPost(path: String, body: [String: Any], timeout: TimeInterval) async throws -> Data {
        let payload = try JSONSerialization.data(withJSONObject: body)
        let request = try reviewRequest(path: path,
                                        method: "POST",
                                        body: payload,
                                        contentType: "application/json; charset=utf-8",
                                        timeout: timeout)
        return try await reviewSend(request)
    }

    private func reviewRequest(path: String,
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
        components.queryItems = query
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

    private func reviewSend(_ request: URLRequest) async throws -> Data {
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw APIError.badPayload }
        switch http.statusCode {
        case 200..<300: return data
        case 401: throw APIError.unauthorized
        case 403: throw APIError.forbidden
        default: throw APIError.http(http.statusCode)
        }
    }
}