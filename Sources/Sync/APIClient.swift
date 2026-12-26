import Foundation

enum APIError: LocalizedError {
    case badURL
    case unauthorized
    case forbidden
    case http(Int)
    case badPayload
    /// 业务失败：服务端以 HTTP 200 + `{ok:false,error}` 返回，这里把原始提示交给界面。
    case server(String)

    var errorDescription: String? {
        switch self {
        case .badURL: return "同步地址格式不正确"
        case .unauthorized: return "凭据无效，请检查设置里的 token"
        case .forbidden: return "服务端拒绝访问（检查跨站配置）"
        case .http(let code): return "服务端返回 HTTP \(code)"
        case .badPayload: return "响应格式不兼容"
        case .server(let message): return message
        }
    }
}

/// 探测失败的可读分类。
/// 目的：把笼统的「离线」拆成 ATS 拦截 / 本地网络权限被拒 / 连不上 / 超时，
/// 让用户一眼知道该改哪一处，而不是反复重试。
enum ProbeFailure: Equatable {
    case invalidURL
    case atsBlocked
    case localPermissionDenied
    case cannotConnect
    case noNetwork
    case timedOut
    case tls
    case http(Int)
    case other(String)

    var title: String {
        switch self {
        case .invalidURL: return "地址格式不对"
        case .atsBlocked: return "被 ATS 拦截"
        case .localPermissionDenied: return "本地网络权限被拒"
        case .cannotConnect: return "连不上服务"
        case .noNetwork: return "手机没有联网"
        case .timedOut: return "连接超时"
        case .tls: return "HTTPS 证书校验失败"
        case .http(let code): return "服务返回 HTTP \(code)"
        case .other(let text): return "网络错误：\(text)"
        }
    }

    var advice: String {
        switch self {
        case .invalidURL:
            return "填完整的 http://IP:8000，或只填 IP:8000。"
        case .atsBlocked:
            return "App 的 ATS 配置不允许明文 HTTP。本版已放开局域网明文；若仍出现，把地址改成 https 再试。"
        case .localPermissionDenied:
            return "到 iPhone 设置 → 隐私与安全性 → 本地网络，把「学习助手」打开。"
        case .cannotConnect:
            return "确认电脑上的 8000 服务已启动、手机和电脑同一 Wi-Fi、防火墙放行 8000，IP 填电脑的局域网地址。"
        case .noNetwork:
            return "检查 Wi-Fi 或蜂窝网络是否可用。"
        case .timedOut:
            return "检查 IP 是否正确、电脑是否休眠、防火墙是否拦截 8000。"
        case .tls:
            return "公网证书可能过期或不匹配（fxerly.asia 证书约每 80 天要更新一次）。"
        case .http(let code):
            if code == 401 || code == 403 {
                return "token 不一致：把设置里的 token 填到电脑端配置，或重新生成后两端同步。"
            }
            return "服务端自身报错，去看电脑端日志。"
        case .other:
            return "把这条错误原文发出来再判断。"
        }
    }
}

struct ProbeResult: Equatable {
    let ok: Bool
    let failure: ProbeFailure?
    let latencyMs: Int

    var message: String {
        guard let failure else { return "可达 · \(latencyMs) ms" }
        return failure.title
    }

    static func success(_ latencyMs: Int) -> ProbeResult {
        ProbeResult(ok: true, failure: nil, latencyMs: latencyMs)
    }

    static func failed(_ failure: ProbeFailure, _ latencyMs: Int) -> ProbeResult {
        ProbeResult(ok: false, failure: failure, latencyMs: latencyMs)
    }
}

/// 账号接口的统一返回。失败时 `code` 是机器可读错误码，`error` 是人话。
struct AuthResult: Decodable {
    let ok: Bool
    let user: String?
    let token: String?
    let code: String?
    let error: String?
    let message: String?
}

/// 头像元信息（头像本体走单独的二进制接口）。
struct AvatarInfo: Decodable {
    let ok: Bool
    let hasAvatar: Bool?
    let version: Int?
    let bytes: Int?
    let mime: String?
    let updatedAt: String?
    let code: String?
    let error: String?
}

/// 与 Windows 主站 `/api/*` 的薄客户端。
/// 只做传输与状态映射，不含通道选择与重试策略（那部分在 SyncEngine）。
struct APIClient {
    let baseURL: URL
    let user: String
    let token: String?
    /// 探测路径可配置：默认 `api/ping`（服务端免鉴权）。
    var probePath: String = "api/ping"
    var session: URLSession = .shared

    // MARK: - 接口

    /// 探测存活：不要求 token，避免「token 没配好」被误判成不在家。
    func ping(timeout: TimeInterval = 3) async -> Bool {
        await probe(timeout: timeout).ok
    }

    /// 带原因探测。超时给 3 秒：局域网正常在 100ms 内，3 秒足够，
    /// 又不会像 1.5 秒那样在电脑刚唤醒时误判成离线。
    func probe(timeout: TimeInterval = 3) async -> ProbeResult {
        let started = Date()
        guard let request = try? makeRequest(path: probePath, timeout: timeout) else {
            return .failed(.invalidURL, 0)
        }
        do {
            let (_, response) = try await session.data(for: request)
            let ms = Int(Date().timeIntervalSince(started) * 1000)
            guard let http = response as? HTTPURLResponse else {
                return .failed(.other("不是 HTTP 响应"), ms)
            }
            return http.statusCode == 200 ? .success(ms) : .failed(.http(http.statusCode), ms)
        } catch {
            let ms = Int(Date().timeIntervalSince(started) * 1000)
            return .failed(Self.classify(error as NSError), ms)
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
    /// 携带可选 `mutationId` 供支持 `StudySavePair` 的后端做掉线重传幂等去重；旧后端会安全忽略。
    func save(data: Data, baseRev: Int, clientName: String = "ios", mutationId: String? = nil) async throws -> SaveResult {
        var query = [
            URLQueryItem(name: "baseRev", value: String(baseRev)),
            URLQueryItem(name: "client", value: clientName)
        ]
        if let mutationId, !mutationId.isEmpty {
            query.append(URLQueryItem(name: "mutationId", value: mutationId))
        }
        var request = try makeRequest(
            path: "api/save",
            method: "POST",
            query: query,
            body: data,
            contentType: "application/json; charset=utf-8"
        )
        if let mutationId, !mutationId.isEmpty {
            request.setValue(mutationId, forHTTPHeaderField: "X-Fxly-Mutation-Id")
        }
        let (payload, _) = try await send(request)
        guard let object = try JSONSerialization.jsonObject(with: payload) as? [String: Any],
              let ok = object["ok"] as? Bool,
              let rev = Self.intValue(object["rev"]) else {
            throw APIError.badPayload
        }
        return SaveResult(ok: ok, rev: rev)
    }

    /// 睡眠是独立接口（不并入 Fxerly.json）。
    /// 服务端失败也返回 HTTP 200 + `{ok:false,error}`，必须解析响应体，不能当成功。
    func pushSleep(date: String, hours: Double) async throws {
        let request = try makeRequest(
            path: "api/sleep",
            method: "POST",
            query: [URLQueryItem(name: "date", value: date),
                    URLQueryItem(name: "hours", value: String(format: "%.1f", hours))]
        )
        let (payload, _) = try await send(request)
        guard let object = try JSONSerialization.jsonObject(with: payload) as? [String: Any] else {
            throw APIError.badPayload
        }
        if let ok = object["ok"] as? Bool, ok == false {
            throw APIError.server((object["error"] as? String) ?? "睡眠数据推送失败")
        }
    }

    // MARK: - 试卷工坊

    /// 题库概况 + 历史试卷。GET 走查询串 user，token 由请求头 X-Fxly-Token 兜底。
    func examState() async throws -> ExamState {
        let data = try await getData(path: "api/exam/state")
        return try JSONDecoder().decode(ExamState.self, from: try examPayload(data))
    }

    /// 按科目取题；可再按知识点标签（knowledge）或题干关键词（kw）收窄。
    func examBank(subject: String, knowledge: String? = nil, kw: String? = nil,
                  point: String? = nil, limit: Int = 100) async throws -> ExamBankResponse {
        var query = [
            URLQueryItem(name: "subject", value: subject),
            URLQueryItem(name: "limit", value: String(limit))
        ]
        if let knowledge, !knowledge.isEmpty {
            query.append(URLQueryItem(name: "knowledge", value: knowledge))
        }
        if let kw, !kw.isEmpty {
            query.append(URLQueryItem(name: "kw", value: kw))
        }
        if let point, !point.isEmpty {
            query.append(URLQueryItem(name: "point", value: point))
        }
        let data = try await getData(path: "api/exam/bank", query: query)
        return try JSONDecoder().decode(ExamBankResponse.self, from: try examPayload(data))
    }

    /// 按考点取完整题目；与 /bank 不同，这个接口保留解析，供每日三题即时讲评使用。
    func examByKnowledge(point: String, limit: Int = 200) async throws -> ExamKnowledgeResponse {
        let data = try await getData(path: "api/exam/by-knowledge",
                                    query: [URLQueryItem(name: "point", value: point),
                                            URLQueryItem(name: "limit", value: String(limit))])
        let response = try JSONDecoder().decode(ExamKnowledgeResponse.self, from: try examPayload(data))
        guard response.ok else {
            throw APIError.server(response.error ?? "考点题目加载失败")
        }
        return response
    }

    /// BKT + Elo 自适应推荐，只返回摘要；完整题目由调用方按 id 补齐。
    func modelPick(subject: String, count: Int = 3) async throws -> [DailyModelPick] {
        let data = try await getData(path: "api/model/pick",
                                    query: [URLQueryItem(name: "subject", value: subject),
                                            URLQueryItem(name: "n", value: String(count))])
        let response = try JSONDecoder().decode(DailyModelPickResponse.self, from: try examPayload(data))
        guard response.ok else {
            throw APIError.server(response.error ?? "自适应选题失败")
        }
        return response.picks
    }

    /// 上报一次作答；失败由 DailyThreeStore 留在本机队列，后续联网重试。
    func modelEvent(_ event: DailyThreeModelEvent) async throws {
        let body: [String: Any] = [
            "u": user,
            "token": token ?? "",
            "event": event.dictionary
        ]
        let data = try await postData(path: "api/model/event", body: body, timeout: 20)
        let response = try JSONDecoder().decode(DailyModelEventResponse.self, from: try examPayload(data))
        guard response.ok else {
            throw APIError.server(response.error ?? "学习事件上报失败")
        }
    }

    /// 2.0 P0 幂等复习证据写入（对应 Windows `today-review-bridge.ps1` 的 `POST /api/today/review-evidence`）。
    /// 404 视为旧服务端尚未启用该路由，由本地队列保留等待；503/网络抖动返回 `.retryable`。
    func postTodayReviewEvidence(_ event: LearningEventV1) async -> TodayReviewEvidenceOutcome {
        guard let bodyData = try? JSONEncoder().encode(event),
              var request = try? makeRequest(
                path: "api/today/review-evidence",
                method: "POST",
                body: bodyData,
                contentType: "application/json; charset=utf-8",
                timeout: 20
              ) else {
            return .retryable
        }
        request.cachePolicy = .reloadIgnoringLocalCacheData
        request.setValue(user, forHTTPHeaderField: "X-Study-User")
        if let token, !token.isEmpty {
            request.setValue(token, forHTTPHeaderField: "X-Study-Token")
        }

        do {
            let (data, response) = try await session.data(for: request)
            guard let http = response as? HTTPURLResponse else { return .retryable }
            if http.statusCode == 401 || http.statusCode == 403 { return .authRequired }
            if http.statusCode == 404 { return .unsupported }
            if http.statusCode >= 500 { return .retryable }

            let obj = (try? JSONSerialization.jsonObject(with: data) as? [String: Any]) ?? [:]
            if (200..<300).contains(http.statusCode), (obj["ok"] as? Bool) == true {
                let disposition = (obj["disposition"] as? String) ?? "scheduled"
                let nextDue = obj["nextDue"] as? String
                let reviewDate = obj["reviewDate"] as? String
                if disposition == "history_only" || (disposition == "scheduled" && nextDue != nil) {
                    return .saved(disposition: disposition, nextDue: nextDue, reviewDate: reviewDate)
                }
            }
            if http.statusCode == 409 || http.statusCode == 422 {
                if (obj["retryable"] as? Bool) == true { return .retryable }
                let code = (obj["code"] as? String) ?? "review_rejected"
                return .rejected(code: code)
            }
            return .retryable
        } catch {
            return .retryable
        }
    }

    /// 选题组卷。服务端只按 `spec.onlyIds` 从题库取题，组好的卷会落盘。
    /// POST 鉴权读的是请求体里的 `u` / `token`，所以这里显式带上。
    func examGenerate(subject: String,
                      questionIDs: [String],
                      types: [String],
                      title: String,
                      perScore: Int,
                      minutes: Int) async throws -> ExamGenerateResponse {
        let spec: [String: Any] = [
            "subject": subject,
            "types": types.isEmpty ? ["single", "solve"] : types,
            "count": questionIDs.count,
            "perScore": perScore,
            "difficulty": 0,
            "title": title,
            "minutes": minutes,
            "stage": "高中",
            "knowledge": [],
            "onlyIds": questionIDs,
            // 题目已按科目筛过，跳过服务端的二次学科猜测，避免误杀。
            "skipSubjectCheck": true
        ]
        let body: [String: Any] = [
            "u": user,
            "token": token ?? "",
            "spec": spec
        ]
        let data = try await postData(path: "api/exam/generate", body: body, timeout: 120)
        let response = try JSONDecoder().decode(ExamGenerateResponse.self, from: data)
        guard response.ok else {
            throw APIError.server(response.error ?? "组卷失败")
        }
        return response
    }

    /// 试卷详情。服务端为了防作弊不下发答案与解析。
    func examPaper(id: String) async throws -> ExamPaper {
        let data = try await getData(path: "api/exam/paper",
                                    query: [URLQueryItem(name: "id", value: id)])
        return try JSONDecoder().decode(ExamPaper.self, from: try examPayload(data))
    }

    // MARK: - 账号与头像

    func login(username: String, password: String) async throws -> AuthResult {
        let data = try await postData(path: "api/auth/login",
                                      body: ["u": username, "p": password],
                                      timeout: 30)
        return try JSONDecoder().decode(AuthResult.self, from: data)
    }

    func register(username: String, password: String, inviteCode: String) async throws -> AuthResult {
        let data = try await postData(path: "api/auth/register",
                                      body: ["u": username, "p": password, "code": inviteCode],
                                      timeout: 30)
        return try JSONDecoder().decode(AuthResult.self, from: data)
    }

    /// 校验登录态。成功时返回 ok/user；token 失效时服务端回 code = UNAUTHORIZED。
    func me() async throws -> AuthResult {
        let data = try await getData(path: "api/auth/me")
        return try JSONDecoder().decode(AuthResult.self, from: data)
    }

    func avatarInfo() async throws -> AvatarInfo {
        let data = try await getData(path: "api/avatar/info")
        return try JSONDecoder().decode(AvatarInfo.self, from: data)
    }

    /// 上传已经裁剪好的 JPEG 原始字节。
    func uploadAvatar(_ jpeg: Data) async throws -> AvatarInfo {
        let request = try makeRequest(path: "api/avatar/upload",
                                      method: "POST",
                                      body: jpeg,
                                      contentType: "image/jpeg",
                                      timeout: 60)
        let (data, _) = try await send(request)
        return try JSONDecoder().decode(AvatarInfo.self, from: data)
    }

    /// 下载头像本体。服务端在「没有头像 / 未登录」时仍返回 200 + JSON，这里要识别出来。
    func fetchAvatar() async throws -> Data {
        let data = try await getData(path: "api/avatar")
        if data.first == 0x7B,
           let info = try? JSONDecoder().decode(AvatarInfo.self, from: data),
           info.ok == false {
            if info.code == "UNAUTHORIZED" { throw APIError.unauthorized }
            throw APIError.server(info.error ?? "这个账号还没有头像")
        }
        return data
    }

    func deleteAvatar() async throws {
        _ = try await postData(path: "api/avatar/delete", body: [:], timeout: 20)
    }

    /// 默认只做客户端清态；allDevices = true 才轮换服务端 token（所有设备重新登录）。
    func logout(allDevices: Bool = false) async throws {
        _ = try await postData(path: "api/auth/logout",
                               body: ["u": user, "token": token ?? "", "all": allDevices],
                               timeout: 20)
    }

    // MARK: - 作文批改

    /// 文本在本机 OCR 后提交；接口不接收图片，也不把作文内容送进扫描链路。
    func gradeEssay(kind: String, prompt: String, text: String, clientID: String, consent: Bool = true) async throws -> EssayEnvelope {
        let data = try await postData(path: "api/essay/grade", body: [
            "u": user,
            "token": token ?? "",
            "kind": kind,
            "prompt": prompt,
            "text": text,
            "submissionId": clientID,
            "clientId": clientID,
            "consent": consent
        ], timeout: 140)
        let result = try JSONDecoder().decode(EssayEnvelope.self, from: examPayload(data))
        try ensureEssayOK(result)
        return result
    }

    func localGradeEssay(kind: String, prompt: String, text: String, submissionID: String) async throws -> EssayEnvelope {
        let data = try await postData(path: "api/essay/local", body: [
            "u": user,
            "token": token ?? "",
            "kind": kind,
            "prompt": prompt,
            "text": text,
            "submissionId": submissionID
        ], timeout: 25)
        let result = try JSONDecoder().decode(EssayEnvelope.self, from: examPayload(data))
        try ensureEssayOK(result)
        return result
    }

    func startOfflineDeepEssay(kind: String, prompt: String, text: String, submissionID: String) async throws -> EssayJobEnvelope {
        let data = try await postData(path: "api/essay/offline-deep", body: [
            "u": user,
            "token": token ?? "",
            "kind": kind,
            "prompt": prompt,
            "text": text,
            "submissionId": submissionID,
            "model": "qwen2.5:1.5b"
        ], timeout: 20)
        let result = try JSONDecoder().decode(EssayJobEnvelope.self, from: examPayload(data))
        if !result.ok { throw APIError.server(result.error ?? "启动电脑离线深评失败") }
        return result
    }

    func pollEssayJob(id: String) async throws -> EssayJobEnvelope {
        let data = try await getData(path: "api/essay/job", query: [
            URLQueryItem(name: "id", value: id)
        ])
        let result = try JSONDecoder().decode(EssayJobEnvelope.self, from: examPayload(data))
        if !result.ok { throw APIError.server(result.error ?? "查询深评进度失败") }
        return result
    }

    func saveEssayRevision(id: String, text: String, accepted: [String], rejected: [String]) async throws -> EssayEnvelope {
        let data = try await postData(path: "api/essay/revision", body: [
            "u": user,
            "token": token ?? "",
            "id": id,
            "text": text,
            "acceptedIssueIds": accepted,
            "rejectedIssueIds": rejected
        ], timeout: 25)
        let result = try JSONDecoder().decode(EssayEnvelope.self, from: examPayload(data))
        try ensureEssayOK(result)
        return result
    }

    func essayHistory(limit: Int = 30) async throws -> [EssayHistorySummary] {
        let data = try await getData(path: "api/essay/history", query: [
            URLQueryItem(name: "limit", value: String(limit))
        ])
        let result = try JSONDecoder().decode(EssayEnvelope.self, from: examPayload(data))
        try ensureEssayOK(result)
        return result.entries ?? []
    }

    func essayDetail(id: String) async throws -> EssayEntry {
        let data = try await getData(path: "api/essay/detail", query: [
            URLQueryItem(name: "id", value: id)
        ])
        let result = try JSONDecoder().decode(EssayEnvelope.self, from: examPayload(data))
        try ensureEssayOK(result)
        guard let entry = result.entry else { throw APIError.badPayload }
        return entry
    }

    private func ensureEssayOK(_ result: EssayEnvelope) throws {
        if !result.ok { throw APIError.server(result.error ?? "作文批改失败，请稍后重试") }
    }

    // MARK: - 更新日志

    /// 只读更新日志。服务端返回 `{ok,count,entries}`；业务失败仍走 HTTP 200 + `{ok:false}`。
    func changelog(limit: Int = 50) async throws -> Data {
        let data = try await getData(path: "api/changelog",
                                     query: [URLQueryItem(name: "limit", value: String(limit))])
        return try examPayload(data)
    }

    // MARK: - 管理员（入口显隐只是体验，服务端逐项校验管理员身份）

    private func adminGet<T: Decodable>(_ path: String, query: [URLQueryItem] = []) async throws -> T {
        let data = try await getData(path: path, query: query)
        return try JSONDecoder().decode(T.self, from: data)
    }

    private func adminPost<T: Decodable>(_ path: String, body: [String: Any]) async throws -> T {
        var payload = body
        // 管理接口的 POST 同样认请求体里的 u/token，显式带上更稳。
        payload["u"] = user
        payload["token"] = token ?? ""
        let data = try await postData(path: path, body: payload, timeout: 60)
        return try JSONDecoder().decode(T.self, from: data)
    }

    private func ensureAdminOK(_ ok: Bool, _ error: String?) throws {
        if !ok { throw APIError.server(error ?? "仅管理员可用：当前账号不是管理员") }
    }

    func adminStatus() async throws -> AdminStatus {
        let r: AdminStatus = try await adminGet("api/admin/status")
        try ensureAdminOK(r.ok, r.error)
        return r
    }

    // 成员管理
    func adminMembers() async throws -> AdminMembersResponse {
        let r: AdminMembersResponse = try await adminGet("api/admin/members")
        try ensureAdminOK(r.ok, r.error)
        return r
    }

    func adminRemoveMember(user target: String) async throws -> AdminActionResult {
        let r: AdminActionResult = try await adminPost("api/admin/members/remove", body: ["user": target])
        try ensureAdminOK(r.ok, r.error)
        return r
    }

    func adminCleanTempMembers() async throws -> AdminTempCleanResult {
        let r: AdminTempCleanResult = try await adminPost("api/admin/members/clean-temp", body: [:])
        try ensureAdminOK(r.ok, r.error)
        return r
    }

    // 云盘清理
    func adminDriveUsage() async throws -> AdminDriveUsage {
        let r: AdminDriveUsage = try await adminGet("api/admin/drive/usage")
        try ensureAdminOK(r.ok, r.error)
        return r
    }

    func adminDriveClean(mode: String) async throws -> AdminDriveCleanResult {
        let r: AdminDriveCleanResult = try await adminPost("api/admin/drive/clean", body: ["mode": mode])
        try ensureAdminOK(r.ok, r.error)
        return r
    }

    // 热更新发布
    func adminContentStatus() async throws -> AdminContentStatus {
        let r: AdminContentStatus = try await adminGet("api/admin/content/status")
        try ensureAdminOK(r.ok, r.error)
        return r
    }

    func adminPublishContent() async throws -> AdminContentStatus {
        let r: AdminContentStatus = try await adminPost("api/admin/content/publish", body: [:])
        try ensureAdminOK(r.ok, r.error)
        return r
    }

    // 更新日志
    func adminChangelog(limit: Int = 50) async throws -> AdminChangelogResponse {
        let r: AdminChangelogResponse = try await adminGet("api/admin/changelog",
                                                          query: [URLQueryItem(name: "limit", value: String(limit))])
        try ensureAdminOK(r.ok, r.error)
        return r
    }

    func adminAppendChangelog(version: String, build: String, date: String, items: [String]) async throws -> AdminChangelogAppendResult {
        let r: AdminChangelogAppendResult = try await adminPost("api/admin/changelog", body: [
            "version": version,
            "build": build,
            "date": date,
            "items": items
        ])
        try ensureAdminOK(r.ok, r.error)
        return r
    }

    // 题库导入
    func adminImportQuestions(text: String, subject: String, stage: String, grade: String) async throws -> AdminExamImportResult {
        let r: AdminExamImportResult = try await adminPost("api/admin/exam/import", body: [
            "text": text,
            "subject": subject,
            "stage": stage,
            "grade": grade
        ])
        try ensureAdminOK(r.ok, r.error)
        return r
    }

    // 审核入库
    func adminIntakeList(status: String = "pending", limit: Int = 80) async throws -> AdminIntakeListResponse {
        let r: AdminIntakeListResponse = try await adminGet("api/exam/intake/list", query: [
            URLQueryItem(name: "status", value: status),
            URLQueryItem(name: "limit", value: String(limit))
        ])
        try ensureAdminOK(r.ok, r.error)
        return r
    }

    func adminIntakeReview(ids: [String], action: String, reason: String) async throws -> AdminActionResult {
        let r: AdminActionResult = try await adminPost("api/exam/intake/review", body: [
            "ids": ids,
            "action": action,
            "reason": reason
        ])
        try ensureAdminOK(r.ok, r.error)
        return r
    }

    // 邀请码（契约由账号线提供，存储在后端 data\invite-codes.json）
    func inviteCreate(count: Int, maxUses: Int, expiresInDays: Int, note: String) async throws -> InviteCreateResult {
        let r: InviteCreateResult = try await adminPost("api/invite/create", body: [
            "count": count,
            "maxUses": maxUses,
            "expiresInDays": expiresInDays,
            "note": note
        ])
        try ensureAdminOK(r.ok, r.error)
        return r
    }

    func inviteList(status: String = "all", limit: Int = 100) async throws -> InviteListResult {
        let r: InviteListResult = try await adminGet("api/invite/list", query: [
            URLQueryItem(name: "status", value: status),
            URLQueryItem(name: "limit", value: String(limit))
        ])
        try ensureAdminOK(r.ok, r.error)
        return r
    }

    func inviteRevoke(code: String, reason: String) async throws -> AdminActionResult {
        let r: AdminActionResult = try await adminPost("api/invite/revoke", body: [
            "code": code,
            "reason": reason
        ])
        try ensureAdminOK(r.ok, r.error)
        return r
    }

    // MARK: - 传输

    private func get(path: String) async throws -> Data {
        let request = try makeRequest(path: path)
        let (data, _) = try await send(request)
        return data
    }

    func getData(path: String, query: [URLQueryItem] = []) async throws -> Data {
        var request = try makeRequest(path: path, query: query)
        if path.hasPrefix("api/e2ee/") {
            request.cachePolicy = .reloadIgnoringLocalCacheData
            request.setValue("no-store, no-cache", forHTTPHeaderField: "Cache-Control")
        }
        let (data, _) = try await send(request)
        return data
    }

    func postData(path: String, body: [String: Any], timeout: TimeInterval = 18) async throws -> Data {
        let payload = try JSONSerialization.data(withJSONObject: body)
        let request = try makeRequest(path: path,
                                      method: "POST",
                                      body: payload,
                                      contentType: "application/json; charset=utf-8",
                                      timeout: timeout)
        let (data, _) = try await send(request)
        return data
    }

    /// 服务端业务失败统一是 HTTP 200 + `{ok:false,error}`。
    /// 这里把错误体翻成 `APIError.server`，避免界面拿到 200 就当成功。
    private func examPayload(_ data: Data) throws -> Data {
        if let envelope = try? JSONDecoder().decode(ExamEnvelope.self, from: data),
           envelope.ok == false {
            throw APIError.server(envelope.error ?? "服务端返回失败")
        }
        return data
    }

    private struct ExamEnvelope: Decodable {
        let ok: Bool?
        let error: String?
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
        // 容忍用户把探测路径写成 "/api/ping"。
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

    // MARK: - 内容热更新（纯数据）

    func contentManifest(etag: String?) async throws -> ContentFetch {
        try await contentFetch(path: "api/content/manifest", query: [], etag: etag)
    }

    func contentDataset(id: String, etag: String?) async throws -> ContentFetch {
        try await contentFetch(path: "api/content/dataset",
                               query: [URLQueryItem(name: "id", value: id)],
                               etag: etag)
    }

    private func contentFetch(path: String,
                              query: [URLQueryItem],
                              etag: String?) async throws -> ContentFetch {
        var request = try makeRequest(path: path, query: query, timeout: 30)
        request.cachePolicy = .reloadIgnoringLocalCacheData
        if let etag, !etag.isEmpty {
            request.setValue(etag, forHTTPHeaderField: "If-None-Match")
        }
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw APIError.badPayload }
        let newEtag = http.value(forHTTPHeaderField: "ETag")
        if http.statusCode == 304 {
            return ContentFetch(notModified: true, data: Data(), etag: newEtag)
        }
        switch http.statusCode {
        case 200..<300:
            return ContentFetch(notModified: false, data: data, etag: newEtag)
        case 401:
            throw APIError.unauthorized
        case 403:
            throw APIError.forbidden
        default:
            throw APIError.http(http.statusCode)
        }
    }

    // MARK: - 错误归类

    /// 把 URLSession 的错误翻译成可操作的分类。
    static func classify(_ error: NSError) -> ProbeFailure {
        if error.domain == NSURLErrorDomain {
            switch error.code {
            case NSURLErrorAppTransportSecurityRequiresSecureConnection:
                return .atsBlocked
            case NSURLErrorTimedOut:
                return .timedOut
            case NSURLErrorNotConnectedToInternet, NSURLErrorDataNotAllowed:
                return .noNetwork
            case NSURLErrorCannotFindHost, NSURLErrorDNSLookupFailed:
                return .cannotConnect
            case NSURLErrorCannotConnectToHost, NSURLErrorNetworkConnectionLost:
                // 本地网络权限被拒时，系统常在底层塞一个 POSIX EPERM(1) / EACCES(13)。
                if let underlying = error.userInfo[NSUnderlyingErrorKey] as? NSError,
                   underlying.domain == NSPOSIXErrorDomain,
                   underlying.code == 1 || underlying.code == 13 {
                    return .localPermissionDenied
                }
                return .cannotConnect
            case NSURLErrorSecureConnectionFailed,
                 NSURLErrorServerCertificateHasBadDate,
                 NSURLErrorServerCertificateUntrusted,
                 NSURLErrorServerCertificateHasUnknownRoot,
                 NSURLErrorServerCertificateNotYetValid,
                 NSURLErrorClientCertificateRejected,
                 NSURLErrorClientCertificateRequired:
                return .tls
            case NSURLErrorCancelled:
                return .other("请求被取消")
            default:
                return .other("NSURLError \(error.code)")
            }
        }
        if error.domain == NSPOSIXErrorDomain && (error.code == 1 || error.code == 13) {
            return .localPermissionDenied
        }
        return .other("\(error.domain) \(error.code)")
    }

    private static func intValue(_ any: Any?) -> Int? {
        if let number = any as? NSNumber { return number.intValue }
        if let text = any as? String { return Int(text) }
        return nil
    }
}
