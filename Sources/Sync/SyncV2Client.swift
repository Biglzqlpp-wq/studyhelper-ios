import Foundation

/// `/api/sync/*` 的薄客户端。
///
/// 请求头、查询参数与 `APIClient` 完全一致（`X-Fxly-Token` / `X-Fxly-Client` / `user`），
/// 只做传输与错误映射；路线选择、重试与合并都在 `SyncV2Engine`。
struct SyncV2Client {
    let baseURL: URL
    let user: String
    let token: String?
    var session: URLSession = .shared

    private var deviceName: String { "ios" }

    // MARK: - 状态 / 健康

    func status() async throws -> SyncStatusResponse {
        let data = try await get(path: "api/sync/status")
        return try decode(SyncStatusResponse.self, from: data)
    }

    /// 损坏存档体检。writable=false 时调用方必须停止推送。
    func health() async throws -> SyncHealthResponse {
        let data = try await get(path: "api/sync/health")
        return try decode(SyncHealthResponse.self, from: data)
    }

    // MARK: - 增量

    func changes(since: Int, limit: Int = 500) async throws -> SyncChangePage {
        let data = try await get(path: "api/sync/changes", query: [
            URLQueryItem(name: "since", value: String(since)),
            URLQueryItem(name: "limit", value: String(limit))
        ])
        return try decode(SyncChangePage.self, from: data)
    }

    func push(ops: [SyncPushOp], device: String? = nil) async throws -> SyncPushResponse {
        let body = try encode(SyncPushRequest(device: device ?? deviceName, ops: ops))
        let data = try await post(path: "api/sync/push", body: body, timeout: 40)
        let response = try decode(SyncPushResponse.self, from: data)
        try ensureOK(response.ok, response.error)
        return response
    }

    // MARK: - 冲突 / 偏好 / 审计

    func conflicts(limit: Int = 200) async throws -> [SyncConflict] {
        let data = try await get(path: "api/sync/conflicts", query: [
            URLQueryItem(name: "limit", value: String(limit))
        ])
        let response = try decode(SyncConflictListResponse.self, from: data)
        try ensureOK(response.ok, response.error)
        return response.conflicts ?? response.items ?? []
    }

    /// 逐条冲突的人工裁决。服务端按 key 记录胜者并写审计。
    func resolveConflict(id: String,
                         winner: String,
                         data: SyncJSONValue? = nil,
                         deleted: Bool = false,
                         note: String = "",
                         actor: String = "ios") async throws -> SyncResolveResponse {
        let body = try encode(SyncResolveRequest(id: id,
                                                 winner: winner,
                                                 data: data,
                                                 deleted: deleted,
                                                 note: note,
                                                 actor: actor))
        let payload = try await post(path: "api/sync/conflicts/resolve", body: body, timeout: 30)
        let response = try decode(SyncResolveResponse.self, from: payload)
        try ensureOK(response.ok, response.error)
        return response
    }

    func prefs() async throws -> SyncPrefsResponse {
        let data = try await get(path: "api/sync/prefs")
        return try decode(SyncPrefsResponse.self, from: data)
    }

    func setPriority(_ priority: SyncPriority) async throws -> SyncPrefsResponse {
        let body = try encode(SyncPrefsRequest(priority: priority))
        let data = try await post(path: "api/sync/prefs", body: body, timeout: 20)
        let response = try decode(SyncPrefsResponse.self, from: data)
        try ensureOK(response.ok, response.error)
        return response
    }

    func audit(limit: Int = 50) async throws -> [SyncAuditEntry] {
        let data = try await get(path: "api/sync/audit", query: [
            URLQueryItem(name: "limit", value: String(limit))
        ])
        let response = try decode(SyncAuditResponse.self, from: data)
        try ensureOK(response.ok, response.error)
        return response.entries
    }

    // MARK: - 资产

    func assetInit(name: String, size: Int, sha256: String, kind: String) async throws -> SyncAssetInit {
        let body = try encode(SyncAssetInitRequest(name: name, size: size, sha256: sha256, kind: kind))
        let data = try await post(path: "api/sync/asset/init", body: body, timeout: 30)
        let response = try decode(SyncAssetInit.self, from: data)
        try ensureOK(response.ok, response.error)
        return response
    }

    /// 原始字节提交；`offset` 必须等于服务端已收字节数（重复提交幂等）。
    func assetChunk(assetId: String, offset: Int, data: Data) async throws -> SyncAssetChunk {
        let raw = try await postRaw(
            path: "api/sync/asset/chunk",
            query: [
                URLQueryItem(name: "assetId", value: assetId),
                URLQueryItem(name: "offset", value: String(offset))
            ],
            body: data,
            contentType: "application/octet-stream",
            timeout: 120
        )
        let response = try decode(SyncAssetChunk.self, from: raw)
        try ensureOK(response.ok, response.error)
        return response
    }

    func assetFinish(assetId: String) async throws -> SyncAssetFinish {
        let data = try await post(path: "api/sync/asset/finish",
                                  query: [URLQueryItem(name: "assetId", value: assetId)],
                                  body: nil,
                                  timeout: 60)
        let response = try decode(SyncAssetFinish.self, from: data)
        try ensureOK(response.ok, response.error)
        return response
    }

    func assetStatus(assetId: String) async throws -> SyncAssetStatus {
        let data = try await get(path: "api/sync/asset/status",
                                 query: [URLQueryItem(name: "assetId", value: assetId)])
        return try decode(SyncAssetStatus.self, from: data)
    }

    // MARK: - 传输

    private func get(path: String, query: [URLQueryItem] = []) async throws -> Data {
        let request = try makeRequest(path: path, query: query)
        return try await send(request)
    }

    private func post(path: String,
                      query: [URLQueryItem] = [],
                      body: Data?,
                      timeout: TimeInterval) async throws -> Data {
        let request = try makeRequest(path: path,
                                      method: "POST",
                                      query: query,
                                      body: body,
                                      contentType: "application/json; charset=utf-8",
                                      timeout: timeout)
        return try await send(request)
    }

    private func postRaw(path: String,
                         query: [URLQueryItem],
                         body: Data,
                         contentType: String,
                         timeout: TimeInterval) async throws -> Data {
        let request = try makeRequest(path: path,
                                      method: "POST",
                                      query: query,
                                      body: body,
                                      contentType: contentType,
                                      timeout: timeout)
        return try await send(request)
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

    private func send(_ request: URLRequest) async throws -> Data {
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

    private func encode<T: Encodable>(_ value: T) throws -> Data {
        do {
            return try JSONEncoder().encode(value)
        } catch {
            throw APIError.badPayload
        }
    }

    /// 服务端业务失败是 HTTP 200 + `{ok:false,error}`；先看失败信封再严格解码。
    private func decode<T: Decodable>(_ type: T.Type, from data: Data) throws -> T {
        if let envelope = try? JSONDecoder().decode(SyncErrorEnvelope.self, from: data),
           envelope.ok == false {
            throw APIError.server(envelope.error ?? envelope.message ?? "同步服务返回失败")
        }
        do {
            return try JSONDecoder().decode(type, from: data)
        } catch {
            throw APIError.badPayload
        }
    }

    private func ensureOK(_ ok: Bool?, _ error: String?, _ code: String? = nil) throws {
        guard ok != false else {
            if let code, !code.isEmpty {
                throw APIError.server(error ?? "同步失败（\(code)）")
            }
            throw APIError.server(error ?? "同步失败")
        }
    }

    // MARK: - 内部信封

    private struct SyncErrorEnvelope: Decodable {
        let ok: Bool?
        let error: String?
        let message: String?
        let code: String?
    }

    private struct SyncConflictListResponse: Decodable {
        let ok: Bool?
        let conflicts: [SyncConflict]?
        let items: [SyncConflict]?
        let error: String?
        let code: String?
    }

    private struct SyncResolveRequest: Encodable {
        let id: String
        let winner: String
        let data: SyncJSONValue?
        let deleted: Bool
        let note: String
        let actor: String
    }

    private struct SyncPrefsRequest: Encodable {
        let priority: SyncPriority
    }

    private struct SyncAssetInitRequest: Encodable {
        let name: String
        let size: Int
        let sha256: String
        let kind: String
    }
}