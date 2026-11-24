import Foundation

// MARK: - 成绩档案服务端接口
//
// 沿用现有 `user + token` 鉴权：GET 用查询串，POST 用 body。
// 只新增 /api/exam/placement*，不改任何已有路由。

struct PlacementRemoteRecord: Decodable {
    let id: String
    let subject: String
    let subjectCode: String
    let score: Double
    let fullScore: Double
    let examName: String?
    let examDate: String?
    let source: String?
    let createdAt: String?
    let updatedAt: String?
    let hasImage: Bool?
    let imageUpdatedAt: String?

    enum CodingKeys: String, CodingKey {
        case id, subject, subjectCode, score, fullScore, examName, examDate,
             source, createdAt, updatedAt, hasImage, imageUpdatedAt
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = (try? c.decode(String.self, forKey: .id)) ?? ""
        subject = (try? c.decode(String.self, forKey: .subject)) ?? ""
        subjectCode = (try? c.decode(String.self, forKey: .subjectCode)) ?? ""
        score = (try? c.decode(Double.self, forKey: .score)) ?? 0
        fullScore = (try? c.decode(Double.self, forKey: .fullScore)) ?? 0
        examName = try? c.decodeIfPresent(String.self, forKey: .examName)
        examDate = try? c.decodeIfPresent(String.self, forKey: .examDate)
        source = try? c.decodeIfPresent(String.self, forKey: .source)
        createdAt = try? c.decodeIfPresent(String.self, forKey: .createdAt)
        updatedAt = try? c.decodeIfPresent(String.self, forKey: .updatedAt)
        hasImage = try? c.decodeIfPresent(Bool.self, forKey: .hasImage)
        imageUpdatedAt = try? c.decodeIfPresent(String.self, forKey: .imageUpdatedAt)
    }
}

struct PlacementFetchResponse: Decodable {
    let ok: Bool
    let records: [PlacementRemoteRecord]
    let updatedAt: String?
    let error: String?

    enum CodingKeys: String, CodingKey { case ok, records, updatedAt, error }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        ok = (try? c.decode(Bool.self, forKey: .ok)) ?? false
        records = (try? c.decode([PlacementRemoteRecord].self, forKey: .records)) ?? []
        updatedAt = try? c.decodeIfPresent(String.self, forKey: .updatedAt)
        error = try? c.decodeIfPresent(String.self, forKey: .error)
    }
}

struct PlacementSaveResponse: Decodable {
    let ok: Bool
    let error: String?
    let updatedAt: String?
    let recordId: String?
    let stale: Bool?

    enum CodingKeys: String, CodingKey { case ok, error, updatedAt, recordId, stale }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        ok = (try? c.decode(Bool.self, forKey: .ok)) ?? false
        error = try? c.decodeIfPresent(String.self, forKey: .error)
        updatedAt = try? c.decodeIfPresent(String.self, forKey: .updatedAt)
        recordId = try? c.decodeIfPresent(String.self, forKey: .recordId)
        stale = try? c.decodeIfPresent(Bool.self, forKey: .stale)
    }
}

struct PlacementAPI {
    let baseURL: URL
    let user: String
    let token: String

    func fetch() async throws -> PlacementFetchResponse {
        guard var components = URLComponents(url: url("api/exam/placement"),
                                             resolvingAgainstBaseURL: false) else {
            throw PlacementAPIError.badURL
        }
        components.queryItems = [
            URLQueryItem(name: "user", value: user),
            URLQueryItem(name: "token", value: token)
        ]
        guard let final = components.url else { throw PlacementAPIError.badURL }
        let data = try await send(request(for: final))
        return try JSONDecoder().decode(PlacementFetchResponse.self, from: data)
    }

    func save(record: PlacementRecord) async throws -> PlacementSaveResponse {
        var row: [String: Any] = [
            "id": record.id,
            "subject": record.subject,
            "subjectCode": record.subjectCode,
            "score": record.score,
            "fullScore": record.fullScore,
            "examName": record.examName,
            "examDate": record.examDate,
            "source": record.source,
            "createdAt": record.createdAt,
            "updatedAt": record.updatedAt
        ]
        row["syncState"] = record.syncState
        row["imageRemoved"] = record.imageRemoved ?? false
        let body: [String: Any] = [
            "u": user,
            "token": token,
            "record": row
        ]
        return try await post(path: "api/exam/placement/save", body: body)
    }

    /// 卷子原图单独走文件接口，请求体就是原始字节，不做 base64、不设小图上限。
    func uploadImage(id: String, data: Data, mime: String) async throws -> PlacementSaveResponse {
        guard var components = URLComponents(url: url("api/exam/placement/image"),
                                             resolvingAgainstBaseURL: false) else {
            throw PlacementAPIError.badURL
        }
        components.queryItems = [
            URLQueryItem(name: "user", value: user),
            URLQueryItem(name: "token", value: token),
            URLQueryItem(name: "id", value: id)
        ]
        guard let final = components.url else { throw PlacementAPIError.badURL }
        var req = request(for: final)
        req.httpMethod = "POST"
        req.timeoutInterval = 300
        req.setValue(mime, forHTTPHeaderField: "Content-Type")
        req.httpBody = data
        let resp = try await send(req)
        return try JSONDecoder().decode(PlacementSaveResponse.self, from: resp)
    }

    func delete(id: String) async throws -> PlacementSaveResponse {
        try await post(path: "api/exam/placement/delete",
                       body: ["u": user, "token": token, "id": id])
    }

    func image(id: String) async throws -> Data {
        guard var components = URLComponents(url: url("api/exam/placement/image"),
                                             resolvingAgainstBaseURL: false) else {
            throw PlacementAPIError.badURL
        }
        components.queryItems = [
            URLQueryItem(name: "user", value: user),
            URLQueryItem(name: "token", value: token),
            URLQueryItem(name: "id", value: id)
        ]
        guard let final = components.url else { throw PlacementAPIError.badURL }
        var req = request(for: final)
        req.timeoutInterval = 120
        return try await send(req)
    }

    // MARK: 内部

    private func post(path: String, body: [String: Any]) async throws -> PlacementSaveResponse {
        var req = request(for: url(path))
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try JSONSerialization.data(withJSONObject: body)
        let data = try await send(req)
        return try JSONDecoder().decode(PlacementSaveResponse.self, from: data)
    }

    private func url(_ path: String) -> URL {
        let base = baseURL.absoluteString.hasSuffix("/")
            ? String(baseURL.absoluteString.dropLast())
            : baseURL.absoluteString
        let clean = path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        return URL(string: base + "/" + clean) ?? baseURL
    }

    private func request(for url: URL) -> URLRequest {
        var req = URLRequest(url: url)
        req.timeoutInterval = 30
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        req.setValue("ios/1.0.0", forHTTPHeaderField: "X-Fxly-Client")
        if !token.isEmpty {
            req.setValue(token, forHTTPHeaderField: "X-Fxly-Token")
        }
        return req
    }

    private func send(_ req: URLRequest) async throws -> Data {
        let (data, response) = try await URLSession.shared.data(for: req)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            throw PlacementAPIError.badResponse
        }
        return data
    }
}

enum PlacementAPIError: LocalizedError {
    case badURL
    case badResponse

    var errorDescription: String? {
        switch self {
        case .badURL: return "成绩档案地址不合法"
        case .badResponse: return "成绩档案服务返回异常"
        }
    }
}
