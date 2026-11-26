import Foundation

/// 学习文档接口的薄客户端。鉴权与云盘一致：
/// 普通请求 user 放查询串、token 放请求头；
/// PDFKit / QuickLook 之前先下载到本地，避免播放器或预览器拿不到自定义请求头。
struct DocsService {
    let baseURL: URL
    let user: String
    let token: String?

    var session: URLSession = .shared

    func list() async throws -> [DocsItem] {
        let data = try await send(try makeRequest(path: "api/docs/list"))
        let envelope = try decode(DocsListEnvelope.self, from: data)
        guard envelope.ok else {
            throw APIError.server(envelope.error ?? "文档列表加载失败")
        }
        return envelope.docs
    }

    /// 提交生成任务，立即拿到 jobId；真正的生成在服务端后台进程里跑。
    func create(title: String, prompt: String, subject: String, format: String) async throws -> String {
        let payload = try JSONSerialization.data(withJSONObject: [
            "title": title,
            "prompt": prompt,
            "subject": subject,
            "format": format
        ])
        let data = try await send(try makeRequest(path: "api/docs/generate",
                                                  method: "POST",
                                                  body: payload,
                                                  contentType: "application/json; charset=utf-8",
                                                  timeout: 30))
        let envelope = try decode(DocsCreateEnvelope.self, from: data)
        guard envelope.ok, let jobId = envelope.jobId, !jobId.isEmpty else {
            throw APIError.server(envelope.error ?? "提交生成任务失败")
        }
        return jobId
    }

    func job(id: String) async throws -> DocsJob {
        let data = try await send(try makeRequest(path: "api/docs/job",
                                                  query: [URLQueryItem(name: "id", value: id)],
                                                  timeout: 20))
        return try decode(DocsJob.self, from: data)
    }

    func fileURL(id: String, format: String, download: Bool = false) -> URL? {
        var query = [
            URLQueryItem(name: "id", value: id),
            URLQueryItem(name: "format", value: format),
            URLQueryItem(name: "user", value: user),
            URLQueryItem(name: "token", value: token ?? "")
        ]
        if download {
            query.append(URLQueryItem(name: "download", value: "1"))
        }
        return url(path: "api/docs/file", query: query)
    }

    /// 下载到临时目录，返回本地地址，交给 PDFKit / QuickLook / 分享面板。
    func download(id: String, format: String, name: String) async throws -> URL {
        guard let target = fileURL(id: id, format: format, download: true) else {
            throw APIError.badURL
        }
        let (tempURL, response) = try await session.download(from: target)
        guard let http = response as? HTTPURLResponse else { throw APIError.badPayload }
        switch http.statusCode {
        case 200..<300:
            break
        case 401:
            throw APIError.unauthorized
        case 403:
            throw APIError.forbidden
        default:
            throw APIError.http(http.statusCode)
        }

        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("DocsDownloads", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let destination = directory.appendingPathComponent(Self.safeFileName(name))
        if FileManager.default.fileExists(atPath: destination.path) {
            try FileManager.default.removeItem(at: destination)
        }
        try FileManager.default.moveItem(at: tempURL, to: destination)
        return destination
    }

    // MARK: - 传输

    private var baseText: String {
        let text = baseURL.absoluteString
        return text.hasSuffix("/") ? String(text.dropLast()) : text
    }

    private func url(path: String, query: [URLQueryItem] = []) -> URL? {
        let clean = path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        guard var components = URLComponents(string: baseText + "/" + clean) else { return nil }
        components.queryItems = [URLQueryItem(name: "user", value: user)] + query.filter { $0.name != "user" }
        return components.url
    }

    private func makeRequest(path: String,
                             method: String = "GET",
                             query: [URLQueryItem] = [],
                             body: Data? = nil,
                             contentType: String? = nil,
                             timeout: TimeInterval = 30) throws -> URLRequest {
        guard let target = url(path: path, query: query) else { throw APIError.badURL }
        var request = URLRequest(url: target)
        request.httpMethod = method
        request.timeoutInterval = timeout
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("ios/1.0.0", forHTTPHeaderField: "X-Fxly-Client")
        if let token, !token.isEmpty {
            request.setValue(token, forHTTPHeaderField: "X-Study-Token")
            request.setValue(token, forHTTPHeaderField: "X-Fxly-Token")
        }
        if let body {
            request.httpBody = body
            request.setValue(contentType ?? "application/json; charset=utf-8",
                             forHTTPHeaderField: "Content-Type")
        }
        return request
    }

    private struct ErrorEnvelope: Decodable {
        let ok: Bool?
        let code: String?
        let error: String?
    }

    private func send(_ request: URLRequest) async throws -> Data {
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw APIError.badPayload }

        if !(200..<300).contains(http.statusCode) {
            if http.statusCode == 401 { throw APIError.unauthorized }
            if http.statusCode == 403 { throw APIError.forbidden }
            if let envelope = try? JSONDecoder().decode(ErrorEnvelope.self, from: data),
               let message = envelope.error, !message.isEmpty {
                throw APIError.server(message)
            }
            throw APIError.http(http.statusCode)
        }

        if data.first == 0x7B,
           let envelope = try? JSONDecoder().decode(ErrorEnvelope.self, from: data),
           envelope.ok == false {
            if envelope.code == "UNAUTHORIZED" { throw APIError.unauthorized }
            throw APIError.server(envelope.error ?? "文档请求失败")
        }
        return data
    }

    private func decode<T: Decodable>(_ type: T.Type, from data: Data) throws -> T {
        do {
            return try JSONDecoder().decode(type, from: data)
        } catch {
            throw APIError.badPayload
        }
    }

    private static func safeFileName(_ name: String) -> String {
        let invalid = CharacterSet(charactersIn: "/\\:?%*|\"<>")
        let cleaned = name.components(separatedBy: invalid).joined(separator: "_")
        let trimmed = cleaned.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? "study-doc" : trimmed
    }
}