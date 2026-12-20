import Foundation
import Combine

/// 上传分片顺序异常（服务端 409 + CHUNK_ORDER）。
enum DriveUploadError: LocalizedError {
    case chunkOrder(nextIndex: Int)

    var errorDescription: String? {
        switch self {
        case .chunkOrder(let nextIndex):
            return "分片顺序错乱（服务端期待第 \(nextIndex + 1) 片），已中止本次上传。"
        }
    }
}

/// 云盘接口的薄客户端。鉴权沿用 user + token：
/// 普通请求把 user 放查询串、token 放请求头；
/// 只有 AVPlayer 使用流式地址，预览、下载和书架导入统一用请求头认证。
struct DriveService {
    let baseURL: URL
    let user: String
    let token: String?
    var session: URLSession = .shared

    // MARK: - 列表与文件操作

    /// folder 传 "root" 表示根目录、传文件夹 id 表示子目录、传 nil 表示老式平铺列表。
    func list(folder: String? = nil) async throws -> DriveListResponse {
        var query: [URLQueryItem] = []
        if let folder, !folder.isEmpty {
            query.append(URLQueryItem(name: "folder", value: folder))
        }
        let data = try await get(path: "api/drive/list", query: query)
        let response = try decode(DriveListResponse.self, from: data)
        guard response.ok else {
            throw APIError.server(response.error ?? "云盘列表加载失败")
        }
        return response
    }

    // MARK: - 文件夹整理

    func allFolders() async throws -> [DriveFolder] {
        let data = try await get(path: "api/drive/folders")
        let response = try decode(DriveFoldersResponse.self, from: data)
        guard response.ok else {
            throw APIError.server(response.error ?? "文件夹读取失败")
        }
        return response.folders
    }

    @discardableResult
    func createFolder(name: String, parent: String) async throws -> DriveFolder? {
        let data = try await post(path: "api/drive/folder/create",
                                  body: ["name": name, "parent": parent])
        let response = try decode(DriveFolderResponse.self, from: data)
        guard response.ok else {
            throw APIError.server(response.error ?? "新建文件夹失败")
        }
        return response.folder
    }

    func renameFolder(id: String, name: String) async throws {
        let data = try await post(path: "api/drive/folder/rename",
                                  body: ["id": id, "name": name])
        let response = try decode(DriveSimpleResponse.self, from: data)
        guard response.ok else {
            throw APIError.server(response.error ?? "重命名文件夹失败")
        }
    }

    /// force=true 时连同里面的文件、子文件夹一起删除（UI 已二次确认）。
    func deleteFolder(id: String, force: Bool) async throws {
        let data = try await post(path: "api/drive/folder/delete",
                                  body: ["id": id, "force": force])
        let response = try decode(DriveSimpleResponse.self, from: data)
        guard response.ok else {
            throw APIError.server(response.error ?? "删除文件夹失败")
        }
    }

    /// 移动文件到目标文件夹；folder 为空字符串表示根目录。分享绑定 fileId，移动后链接仍有效。
    func move(id: String, folder: String) async throws {
        let data = try await post(path: "api/drive/move",
                                  body: ["id": id, "folder": folder])
        let response = try decode(DriveSimpleResponse.self, from: data)
        guard response.ok else {
            throw APIError.server(response.error ?? "移动文件失败")
        }
    }

    func textContent(id: String) async throws -> DriveTextContent {
        let data = try await get(path: "api/drive/text",
                                 query: [URLQueryItem(name: "id", value: id)])
        let response = try decode(DriveTextContent.self, from: data)
        guard response.ok else {
            throw APIError.server(response.error ?? "文本读取失败")
        }
        return response
    }

    func rename(id: String, name: String) async throws -> String {
        let data = try await post(path: "api/drive/rename",
                                  body: ["id": id, "name": name])
        let response = try decode(DriveSimpleResponse.self, from: data)
        guard response.ok else {
            throw APIError.server(response.error ?? "重命名失败")
        }
        return response.name ?? name
    }

    func delete(id: String) async throws {
        let data = try await post(path: "api/drive/delete", body: ["id": id])
        let response = try decode(DriveSimpleResponse.self, from: data)
        guard response.ok else {
            throw APIError.server(response.error ?? "删除失败")
        }
    }

    func share(id: String, days: Int) async throws -> DriveShareResponse {
        let data = try await post(path: "api/drive/share",
                                  body: ["id": id, "days": days])
        let response = try decode(DriveShareResponse.self, from: data)
        guard response.ok else {
            throw APIError.server(response.error ?? "生成分享链接失败")
        }
        return response
    }

    func revokeShare(id: String) async throws {
        let data = try await post(path: "api/drive/share/revoke", body: ["id": id])
        let response = try decode(DriveSimpleResponse.self, from: data)
        guard response.ok else {
            throw APIError.server(response.error ?? "撤销分享失败")
        }
    }

    // MARK: - 分片上传

    func uploadInit(name: String, size: Int64, mime: String, folder: String) async throws -> DriveUploadInit {
        let data = try await post(path: "api/drive/upload/init",
                                  body: ["name": name, "size": size, "mime": mime, "folder": folder],
                                  timeout: 60)
        let response = try decode(DriveUploadInit.self, from: data)
        guard response.ok else {
            throw APIError.server(response.error ?? "初始化上传失败")
        }
        return response
    }

    func uploadChunk(uploadId: String, index: Int, data: Data) async throws -> DriveChunkResult {
        let request = try makeRequest(
            path: "api/drive/upload/chunk",
            method: "POST",
            query: [URLQueryItem(name: "uploadId", value: uploadId),
                    URLQueryItem(name: "index", value: String(index))],
            body: data,
            contentType: "application/octet-stream",
            timeout: 120
        )
        let payload = try await send(request)
        let result = try decode(DriveChunkResult.self, from: payload)
        guard result.ok else { throw APIError.server(result.error ?? "服务端未接收此分片") }
        return result
    }

    func uploadFinish(uploadId: String) async throws -> DriveFinishResult {
        let data = try await post(path: "api/drive/upload/finish",
                                  body: ["uploadId": uploadId],
                                  timeout: 120)
        let response = try decode(DriveFinishResult.self, from: data)
        guard response.ok else {
            throw APIError.server(response.error ?? "上传收尾失败")
        }
        return response
    }

    func uploadAbort(uploadId: String) async throws {
        _ = try await post(path: "api/drive/upload/abort",
                           body: ["uploadId": uploadId],
                           timeout: 30)
    }

    // MARK: - 下载 / 流式地址

    /// AVPlayer 需要可直接加载的地址；其他调用都用 fileRequest。
    func streamURL(id: String) -> URL? {
        guard !id.isEmpty, let token, !token.isEmpty else { return nil }
        return url(path: "api/drive/file", query: [
            URLQueryItem(name: "user", value: user),
            URLQueryItem(name: "id", value: id),
            URLQueryItem(name: "token", value: token)
        ])
    }

    func fileRequest(id: String, download: Bool) throws -> URLRequest {
        guard !id.isEmpty else { throw APIError.badURL }
        guard let token, !token.isEmpty else { throw APIError.unauthorized }
        var query = [URLQueryItem(name: "id", value: id)]
        if download { query.append(URLQueryItem(name: "download", value: "1")) }
        var request = try makeRequest(path: "api/drive/file", query: query, timeout: 120)
        request.setValue("*/*", forHTTPHeaderField: "Accept")
        request.cachePolicy = .reloadIgnoringLocalCacheData
        request.httpShouldHandleCookies = false
        return request
    }

    static func verifyFile(_ response: URLResponse, bytes: Int64, expected: Int64) throws {
        guard let http = response as? HTTPURLResponse else { throw APIError.badPayload }
        switch http.statusCode {
        case 200: break
        case 401: throw APIError.unauthorized
        case 403: throw APIError.forbidden
        case 404: throw APIError.server("文件已移动或删除，请刷新云盘再选一次。")
        default: throw APIError.http(http.statusCode)
        }
        guard bytes > 0, bytes == expected else {
            throw APIError.server("文件未传完整，请检查连接后重新下载。")
        }
    }

    func previewData(_ file: DriveFile) async throws -> Data {
        let request = try fileRequest(id: file.id, download: false)
        let (data, response) = try await session.data(for: request, delegate: NoRedirect())
        try Self.verifyFile(response, bytes: Int64(data.count), expected: file.size)
        return data
    }

    private final class NoRedirect: NSObject, URLSessionTaskDelegate {
        func urlSession(_ session: URLSession, task: URLSessionTask,
                        willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest,
                        completionHandler: @escaping (URLRequest?) -> Void) {
            completionHandler(nil)
        }
    }

    func fileBytes(_ file: DriveFile, limit: Int) async throws -> Data {
        guard file.size > 0, file.size <= Int64(limit) else { throw APIError.badPayload }
        let request = try fileRequest(id: file.id, download: true)
        let client = URLSession(configuration: .ephemeral)
        defer { client.invalidateAndCancel() }
        let (bytes, response) = try await client.bytes(for: request, delegate: NoRedirect())
        guard response.expectedContentLength <= Int64(limit) else { throw APIError.badPayload }
        var data = Data(capacity: Int(file.size))
        for try await byte in bytes {
            guard data.count < limit else { throw APIError.badPayload }
            data.append(byte)
        }
        try Self.verifyFile(response, bytes: Int64(data.count), expected: file.size)
        return data
    }

    func readingInput(_ file: DriveFile) async throws -> StudyReaderInput {
        let data = try await fileBytes(file, limit: 12 * 1024 * 1024)
        return StudyReaderInput(name: file.name, content: data.base64EncodedString())
    }

    /// 每次下载独立存放。两份同名资料不能在导入、分享时互相替换。
    func download(_ file: DriveFile) async throws -> URL {
        let request = try fileRequest(id: file.id, download: true)
        let (tempURL, response) = try await session.download(for: request, delegate: NoRedirect())
        let size = try tempURL.resourceValues(forKeys: [.fileSizeKey]).fileSize
        try Self.verifyFile(response, bytes: Int64(size ?? -1), expected: file.size)
        try Task.checkCancellation()
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("DriveDownloads", isDirectory: true)
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let destination = directory.appendingPathComponent(Self.safeFileName(file.name))
        try FileManager.default.moveItem(at: tempURL, to: destination)
        return destination
    }

    /// 服务端返回的分享地址可能是 `/s/<id>` 相对路径，这里补成完整 URL。
    func absoluteURL(_ raw: String) -> URL? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        if trimmed.hasPrefix("http://") || trimmed.hasPrefix("https://") {
            return URL(string: trimmed)
        }
        let path = trimmed.hasPrefix("/") ? trimmed : "/" + trimmed
        return URL(string: baseText + path)
    }

    // MARK: - 传输

    private var baseText: String {
        let text = baseURL.absoluteString
        return text.hasSuffix("/") ? String(text.dropLast()) : text
    }

    private func url(path: String, query: [URLQueryItem] = []) -> URL? {
        let clean = path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        guard var components = URLComponents(string: baseText + "/" + clean) else { return nil }
        components.queryItems = query
        return components.url
    }

    private func makeRequest(path: String,
                             method: String = "GET",
                             query: [URLQueryItem] = [],
                             body: Data? = nil,
                             contentType: String? = nil,
                             timeout: TimeInterval = 60) throws -> URLRequest {
        let fullQuery = [URLQueryItem(name: "user", value: user)] + query
        guard let target = url(path: path, query: fullQuery) else { throw APIError.badURL }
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

    private func get(path: String, query: [URLQueryItem] = []) async throws -> Data {
        try await send(try makeRequest(path: path, query: query))
    }

    private func post(path: String,
                      body: [String: Any],
                      timeout: TimeInterval = 60) async throws -> Data {
        let payload = try JSONSerialization.data(withJSONObject: body)
        return try await send(try makeRequest(path: path,
                                             method: "POST",
                                             body: payload,
                                             contentType: "application/json; charset=utf-8",
                                             timeout: timeout))
    }

    private struct ErrorEnvelope: Decodable {
        let ok: Bool?
        let code: String?
        let error: String?
        let nextIndex: Int?
    }

    private func send(_ request: URLRequest) async throws -> Data {
        let (data, response) = try await session.data(for: request, delegate: NoRedirect())
        guard let http = response as? HTTPURLResponse else { throw APIError.badPayload }

        if !(200..<300).contains(http.statusCode) {
            // 401 / 403 先统一成登录态问题，避免被服务端的业务文案盖住。
            if http.statusCode == 401 { throw APIError.unauthorized }
            if http.statusCode == 403 { throw APIError.forbidden }

            // 409 CHUNK_ORDER 需要把 nextIndex 带回上传器，其余错误翻成人话。
            if let envelope = try? JSONDecoder().decode(ErrorEnvelope.self, from: data),
               let code = envelope.code {
                if code == "CHUNK_ORDER" {
                    throw DriveUploadError.chunkOrder(nextIndex: envelope.nextIndex ?? 0)
                }
                throw APIError.server(envelope.error ?? "服务端返回 HTTP \(http.statusCode)")
            }
            throw APIError.http(http.statusCode)
        }

        // 服务端业务失败可能是 HTTP 200 + {ok:false}，不能当成功。
        if data.first == 0x7B,
           let envelope = try? JSONDecoder().decode(ErrorEnvelope.self, from: data),
           envelope.ok == false {
            if envelope.code == "UNAUTHORIZED" { throw APIError.unauthorized }
            throw APIError.server(envelope.error ?? "云盘请求失败")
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
        return trimmed.isEmpty || trimmed == "." || trimmed == ".." ? "drive-file" : trimmed
    }
}

// MARK: - 错误文案

enum DriveErrorText {
    static func describe(_ error: Error) -> String {
        if let api = error as? APIError { return api.localizedDescription }
        if let upload = error as? DriveUploadError { return upload.localizedDescription }
        let ns = error as NSError
        if ns.domain == NSURLErrorDomain || ns.domain == NSPOSIXErrorDomain {
            let failure = APIClient.classify(ns)
            return "\(failure.title)。\(failure.advice)"
        }
        return error.localizedDescription
    }
}

// MARK: - 串行上传队列

/// 多文件上传按队列串行执行：一次只跑一个文件、一个分片。
/// 取消当前上传时调用 abort，然后继续处理队列里的下一个文件。
@MainActor
final class DriveUploader: ObservableObject {
    struct Item: Identifiable {
        enum Status: Equatable {
            case waiting
            case uploading
            case done
            case cancelled
            case failed(String)
        }

        let id: UUID
        var name: String
        let size: Int64
        let mime: String
        /// 入队时所在的目录，上传完成后文件就落在这里。
        let folder: String
        let localURL: URL
        var status: Status
        var progress: Double

        var statusText: String {
            switch status {
            case .waiting: return "排队中"
            case .uploading: return "\(Int(progress * 100))%"
            case .done: return "已完成"
            case .cancelled: return "已取消"
            case .failed(let message): return "失败：\(message)"
            }
        }

        var isActive: Bool {
            switch status {
            case .waiting, .uploading: return true
            default: return false
            }
        }
    }

    @Published private(set) var items: [Item] = []
    @Published private(set) var running = false
    @Published private(set) var errorText: String?
    /// 每成功一个 +1，页面据此刷新列表。
    @Published private(set) var completedCount = 0

    private var cancelRequested = false
    private var retired = false

    func retire() {
        retired = true
        cancelRequested = true
        for item in items {
            if case .waiting = item.status { try? FileManager.default.removeItem(at: item.localURL) }
        }
        items = []
    }

    private struct Prepared {
        let name: String
        let size: Int64
        let mime: String
        let localURL: URL
    }

    var pendingBytes: Int64 {
        items.reduce(0) { partial, item in
            item.isActive ? partial + item.size : partial
        }
    }

    /// 选完文件后调用：先做安全作用域读取 + 复制到临时目录，再追加到队列。
    func enqueue(urls: [URL], service: DriveService, limits: DriveLimits, folder: String) async {
        errorText = nil
        let prepared = await Self.prepare(urls: urls, limits: limits)
        guard !retired, !Task.isCancelled else {
            for file in prepared.files { try? FileManager.default.removeItem(at: file.localURL) }
            return
        }
        let newItems = prepared.files.map { file in
            Item(id: UUID(),
                 name: file.name,
                 size: file.size,
                 mime: file.mime,
                 folder: folder,
                 localURL: file.localURL,
                 status: .waiting,
                 progress: 0)
        }
        items.append(contentsOf: newItems)
        if !prepared.errors.isEmpty {
            errorText = prepared.errors.joined(separator: "\n")
        }
        guard !newItems.isEmpty else { return }
        await runQueue(service: service)
    }

    func cancelCurrent() {
        guard running else { return }
        cancelRequested = true
    }

    func clearFinished() {
        items.removeAll { !$0.isActive }
    }

    // MARK: - 队列

    private func runQueue(service: DriveService) async {
        guard !running else { return }
        running = true
        defer { running = false }

        while let index = items.firstIndex(where: { item in
            if case .waiting = item.status { return true }
            return false
        }) {
            await upload(items[index].id, service: service)
        }
    }

    private func upload(_ itemID: UUID, service: DriveService) async {
        guard let index = items.firstIndex(where: { $0.id == itemID }) else { return }
        cancelRequested = false
        let snapshot = items[index]
        update(itemID) { item in
            item.status = .uploading
            item.progress = 0
        }

        var uploadId: String?
        do {
            let initResult = try await service.uploadInit(name: snapshot.name,
                                                          size: snapshot.size,
                                                          mime: snapshot.mime,
                                                          folder: snapshot.folder)
            guard let uid = initResult.uploadId, initResult.chunks > 0 else {
                throw APIError.server(initResult.error ?? "服务端没有返回上传会话")
            }
            uploadId = uid
            let chunkSize = initResult.chunkBytes
            guard chunkSize > 0, chunkSize <= 24 * 1024 * 1024, snapshot.size > 0,
                  Int64(initResult.chunks) == (snapshot.size - 1) / Int64(chunkSize) + 1 else {
                throw APIError.server("云盘分片参数不一致，请刷新后重传。")
            }
            let handle = try FileHandle(forReadingFrom: snapshot.localURL)
            defer { try? handle.close() }

            for chunk in 0..<initResult.chunks {
                if cancelRequested { throw CancellationError() }
                let data = try handle.read(upToCount: chunkSize) ?? Data()
                let offset = Int64(chunk) * Int64(chunkSize)
                guard Int64(data.count) == min(Int64(chunkSize), snapshot.size - offset) else {
                    throw APIError.server("未读完整，请先把文件下载到本机再上传。")
                }
                let ack = try await service.uploadChunk(uploadId: uid, index: chunk, data: data)
                guard ack.nextIndex == chunk + 1, Int64(ack.received) == offset + Int64(data.count) else {
                    throw APIError.server("分片未完整接收，请重新上传。")
                }
                update(itemID) { item in
                    item.progress = Double(chunk + 1) / Double(max(initResult.chunks, 1))
                }
            }
            if cancelRequested { throw CancellationError() }

            let finish = try await service.uploadFinish(uploadId: uid)
            guard finish.ok, finish.file?.size == snapshot.size else {
                throw APIError.server(finish.error ?? "上传收尾失败")
            }
            update(itemID) { item in
                item.status = .done
                item.progress = 1
                if let file = finish.file { item.name = file.name }
            }
            completedCount += 1
        } catch is CancellationError {
            if let uploadId { try? await service.uploadAbort(uploadId: uploadId) }
            update(itemID) { $0.status = .cancelled }
        } catch {
            if let uploadId { try? await service.uploadAbort(uploadId: uploadId) }
            let message = DriveErrorText.describe(error)
            update(itemID) { $0.status = .failed(message) }
            errorText = "\(snapshot.name) 上传失败：\(message)"
        }

        try? FileManager.default.removeItem(at: snapshot.localURL)
    }

    private func update(_ id: UUID, _ body: (inout Item) -> Void) {
        guard let index = items.firstIndex(where: { $0.id == id }) else { return }
        body(&items[index])
    }

    // MARK: - 预检与复制

    private static func prepare(urls: [URL], limits: DriveLimits) async -> (files: [Prepared], errors: [String]) {
        await Task.detached(priority: .userInitiated) { () -> ([Prepared], [String]) in
            var files: [Prepared] = []
            var errors: [String] = []
            let directory = FileManager.default.temporaryDirectory
                .appendingPathComponent("DriveUploads", isDirectory: true)
            try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)

            var pending = limits.pendingBytes
            for url in urls {
                let accessed = url.startAccessingSecurityScopedResource()
                defer { if accessed { url.stopAccessingSecurityScopedResource() } }

                let name = url.lastPathComponent.isEmpty ? "未命名文件" : url.lastPathComponent
                do {
                    let attributes = try FileManager.default.attributesOfItem(atPath: url.path)
                    let size = (attributes[.size] as? NSNumber)?.int64Value ?? 0
                    guard size > 0 else {
                        errors.append("\(name)：文件为空或读不到大小")
                        continue
                    }
                    if limits.maxUploadBytes > 0, size > limits.maxUploadBytes {
                        errors.append("\(name)：\(DriveFormat.bytes(size)) 超过单文件上限 \(DriveFormat.bytes(limits.maxUploadBytes))")
                        continue
                    }
                    if limits.quotaBytes > 0, limits.usedBytes + pending + size > limits.quotaBytes {
                        let remain = max(0, limits.quotaBytes - limits.usedBytes - pending)
                        errors.append("\(name)：云盘空间不足，剩余 \(DriveFormat.bytes(remain))，文件 \(DriveFormat.bytes(size))")
                        continue
                    }
                    let ext = url.pathExtension
                    let tempName = UUID().uuidString + (ext.isEmpty ? "" : "." + ext)
                    let destination = directory.appendingPathComponent(tempName)
                    if FileManager.default.fileExists(atPath: destination.path) {
                        try? FileManager.default.removeItem(at: destination)
                    }
                    try FileManager.default.copyItem(at: url, to: destination)
                    files.append(Prepared(name: name,
                                          size: size,
                                          mime: DriveMime.guess(name),
                                          localURL: destination))
                    pending += size
                } catch {
                    errors.append("\(name)：\(error.localizedDescription)")
                }
            }
            return (files, errors)
        }.value
    }
}
