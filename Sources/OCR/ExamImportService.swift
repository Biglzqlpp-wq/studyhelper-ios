import Foundation
import UIKit

/// 网页端空考点（`empty-points.js` 里 `full` 的一项）。
/// 只列当前题库未挂任何题的考点，拍照补题只能落到这些考点上。
struct ExamEmptyPoint: Identifiable, Hashable, Decodable {
    let id: String
    let subject: String
    let chapter: String?
    let name: String

    var display: String {
        let ch = (chapter ?? "").trimmingCharacters(in: .whitespaces)
        return ch.isEmpty ? name : "\(ch) / \(name)"
    }
}

/// 待上传的图片。`raw` 模式直接送原始字节；OCR 模式送压缩后的 JPEG。
struct ExamUploadImage {
    let data: Data
    let name: String

    /// 原版直传：JPEG / PNG / WebP 原字节不动；HEIC 等网页显示不了的格式转 JPEG（不缩放）。
    static func original(data: Data, name: String) -> ExamUploadImage {
        if let kind = sniff(data) {
            return ExamUploadImage(data: data, name: "img.\(kind)")
        }
        if let image = UIImage(data: data),
           let jpeg = image.jpegData(compressionQuality: 0.95) {
            return ExamUploadImage(data: jpeg, name: "img.jpg")
        }
        return ExamUploadImage(data: data, name: name)
    }

    static func mimeType(for data: Data) -> String {
        switch sniff(data) {
        case "png": return "image/png"
        case "webp": return "image/webp"
        default: return "image/jpeg"
        }
    }

    static func sniff(_ data: Data) -> String? {
        let bytes = [UInt8](data.prefix(12))
        if bytes.count >= 3, bytes[0] == 0xFF, bytes[1] == 0xD8, bytes[2] == 0xFF {
            return "jpg"
        }
        if bytes.count >= 8,
           bytes[0..<8].elementsEqual([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]) {
            return "png"
        }
        if bytes.count >= 12,
           Array(bytes[8..<12]).elementsEqual(Array("WEBP".utf8)) {
            return "webp"
        }
        return nil
    }
}

/// 提交成功后的回执，字段与网页端 `POST /api/exam/import/photo` 一致。
struct ExamImportReceipt {
    let id: String
    let pointId: String
    let image: String?
    let images: [String]
    let rawImage: Bool
}

enum ExamImportError: LocalizedError {
    case noConnection
    case badEmptyPoints
    case server(String)
    case http(Int)
    case network(String)
    case tooManyImages
    case tooLarge(String)

    var errorDescription: String? {
        switch self {
        case .noConnection:
            return "没有连上服务：到「我的 → 设置」确认同步地址可达、电脑端服务已启动"
        case .badEmptyPoints:
            return "空考点清单解析失败，稍后重试或到网页端 import.html 补题"
        case .server(let message):
            return message
        case .http(let code):
            return "服务端返回 HTTP \(code)"
        case .network(let message):
            return "网络错误：\(message)"
        case .tooManyImages:
            return "一次最多上传 6 张图片"
        case .tooLarge(let detail):
            return detail
        }
    }
}

/// 识图 → 题库补题的接口封装。
/// 契约沿用网页端 `exam-api.ps1` 的 `/api/exam/import/photo`：
/// 条目落成「用户导入 · 待核」+ `status=pending`，人工在 review.html 通过后才进题库。
/// 原版直传走新增的 `rawImage` / `imagesBase64` 字段，旧请求不受影响。
struct ExamImportService {
    let baseURL: URL
    let user: String
    let token: String
    var session: URLSession = .shared

    // MARK: - 空考点

    /// 拉取静态 `empty-points.js` 并解析出空考点清单。
    /// 该文件是 JS 赋值语句（可能带注释、结尾分号），这里只截取花括号内的 JSON。
    func fetchEmptyPoints() async throws -> [ExamEmptyPoint] {
        guard let url = endpoint("empty-points.js?v=\(Int(Date().timeIntervalSince1970))") else {
            throw ExamImportError.noConnection
        }
        var request = URLRequest(url: url)
        request.timeoutInterval = 15
        request.cachePolicy = .reloadIgnoringLocalCacheData
        request.setValue("application/javascript", forHTTPHeaderField: "Accept")
        do {
            let (data, response) = try await session.data(for: request)
            try Self.checkHTTP(response)
            return try Self.parseEmptyPoints(data)
        } catch let error as ExamImportError {
            throw error
        } catch {
            throw ExamImportError.network(error.localizedDescription)
        }
    }

    // MARK: - 提交补题

    /// 字段与网页端 import.html 一致，并新增原版直传：
    /// - OCR 模式：`imageBase64` / `imageName`（单张，压缩后）；
    /// - 原版模式：`rawImage=true` + `imagesBase64[]` / `imageNames[]`（可多张，原字节）。
    func submit(pointId: String,
                type: String,
                stem: String,
                options: [String],
                answer: String,
                analysis: String,
                images: [ExamUploadImage] = [],
                rawImage: Bool = false,
                onAttempt: ((Int, Int) -> Void)? = nil) async throws -> ExamImportReceipt {
        guard let url = endpoint("api/exam/import/photo") else {
            throw ExamImportError.noConnection
        }
        try Self.validate(images, rawImage: rawImage)

        var body: [String: Any] = [
            "u": user,
            "token": token,
            "pointId": pointId,
            "type": type,
            "stem": stem,
            "options": options,
            "answer": answer,
            "analysis": analysis
        ]
        if !images.isEmpty {
            if rawImage {
                body["rawImage"] = true
                body["imagesBase64"] = images.map { "data:\(ExamUploadImage.mimeType(for: $0.data));base64," + $0.data.base64EncodedString() }
                body["imageNames"] = images.map(\.name)
            } else if let first = images.first {
                body["imageBase64"] = "data:\(ExamUploadImage.mimeType(for: first.data));base64," + first.data.base64EncodedString()
                body["imageName"] = first.name
            }
        }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = 60
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue(token, forHTTPHeaderField: "X-Fxly-Token")
        request.setValue("ios/1.0.0", forHTTPHeaderField: "X-Fxly-Client")
        do {
            request.httpBody = try JSONSerialization.data(withJSONObject: body)
        } catch {
            throw ExamImportError.server("请求体编码失败")
        }

        let data = try await sendWithRetry(request, onAttempt: onAttempt)
        guard let object = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw ExamImportError.server("提交响应格式不兼容")
        }
        guard (object["ok"] as? Bool) == true else {
            throw ExamImportError.server(object["error"] as? String ?? "提交失败，服务端未返回原因")
        }
        let imageList = (object["images"] as? [String]) ?? []
        return ExamImportReceipt(id: object["id"] as? String ?? "",
                                 pointId: object["pointId"] as? String ?? pointId,
                                 image: object["image"] as? String,
                                 images: imageList,
                                 rawImage: (object["rawImage"] as? Bool) ?? rawImage)
    }

    // MARK: - 上传限制与重试

    private static let maxImages = 6
    private static let maxImageBytes = 5 * 1024 * 1024
    private static let maxTotalBytes = 20 * 1024 * 1024

    private static func validate(_ images: [ExamUploadImage], rawImage: Bool) throws {
        if images.count > maxImages { throw ExamImportError.tooManyImages }
        var total = 0
        for image in images {
            if image.data.count > maxImageBytes {
                throw ExamImportError.tooLarge("单张图片超过 5MB：\(image.name)。原版上传请减少张数，或改用「识别文字」模式。")
            }
            total += image.data.count
        }
        if total > maxTotalBytes {
            throw ExamImportError.tooLarge("图片合计超过 20MB，请减少张数后再传。")
        }
        if rawImage && images.isEmpty {
            throw ExamImportError.tooLarge("原版上传至少要有一张图片。")
        }
    }

    /// 传输层失败最多重试 3 次（1s / 2s 退避），业务失败不重试。
    private func sendWithRetry(_ request: URLRequest,
                               maxAttempts: Int = 3,
                               onAttempt: ((Int, Int) -> Void)? = nil) async throws -> Data {
        var attempt = 1
        while true {
            onAttempt?(attempt, maxAttempts)
            do {
                let (data, response) = try await session.data(for: request)
                if let http = response as? HTTPURLResponse,
                   (500...599).contains(http.statusCode),
                   attempt < maxAttempts {
                    try await Task.sleep(nanoseconds: UInt64(attempt) * 700_000_000)
                    attempt += 1
                    continue
                }
                try Self.checkHTTP(response)
                return data
            } catch let error as ExamImportError {
                throw error
            } catch {
                if attempt < maxAttempts, Self.isRetryable(error) {
                    try await Task.sleep(nanoseconds: UInt64(attempt) * 700_000_000)
                    attempt += 1
                    continue
                }
                throw ExamImportError.network(error.localizedDescription)
            }
        }
    }

    private static func isRetryable(_ error: Error) -> Bool {
        let ns = error as NSError
        guard ns.domain == NSURLErrorDomain else { return false }
        switch ns.code {
        case NSURLErrorTimedOut,
             NSURLErrorNetworkConnectionLost,
             NSURLErrorCannotConnectToHost,
             NSURLErrorCannotFindHost,
             NSURLErrorDNSLookupFailed,
             NSURLErrorNotConnectedToInternet:
            return true
        default:
            return false
        }
    }

    // MARK: - 解析

    private struct EmptyPointsFile: Decodable {
        let total: Int?
        let full: [String: ExamEmptyPoint]
    }

    private static let subjectOrder = ["数学", "物理", "化学", "语文", "英语", "生物", "地理"]

    static func parseEmptyPoints(_ data: Data) throws -> [ExamEmptyPoint] {
        guard let text = String(data: data, encoding: .utf8),
              let anchor = text.range(of: "MM_EMPTY_POINTS") else {
            throw ExamImportError.badEmptyPoints
        }
        let tail = text[anchor.upperBound...]
        guard let start = tail.firstIndex(of: "{"),
              let end = tail.lastIndex(of: "}"),
              start < end else {
            throw ExamImportError.badEmptyPoints
        }
        let json = Data(tail[start...end].utf8)
        do {
            let file = try JSONDecoder().decode(EmptyPointsFile.self, from: json)
            return file.full.values.sorted(by: sortPoints)
        } catch {
            throw ExamImportError.badEmptyPoints
        }
    }

    private static func sortPoints(_ a: ExamEmptyPoint, _ b: ExamEmptyPoint) -> Bool {
        let ia = subjectOrder.firstIndex(of: a.subject) ?? subjectOrder.count
        let ib = subjectOrder.firstIndex(of: b.subject) ?? subjectOrder.count
        if ia != ib { return ia < ib }
        if a.subject != b.subject { return a.subject < b.subject }
        let ca = a.chapter ?? ""
        let cb = b.chapter ?? ""
        if ca != cb { return ca < cb }
        return a.name < b.name
    }

    // MARK: - 传输辅助

    private func endpoint(_ path: String) -> URL? {
        let base = baseURL.absoluteString.hasSuffix("/")
            ? String(baseURL.absoluteString.dropLast())
            : baseURL.absoluteString
        return URL(string: base + "/" + path)
    }

    private static func checkHTTP(_ response: URLResponse) throws {
        guard let http = response as? HTTPURLResponse else {
            throw ExamImportError.server("响应不是 HTTP")
        }
        switch http.statusCode {
        case 200..<300:
            return
        case 401, 403:
            throw ExamImportError.server("凭据不一致：把本机 token 填到电脑端配置，或重新生成后两端同步")
        default:
            throw ExamImportError.http(http.statusCode)
        }
    }

    /// OCR 模式附件：保留细字所需分辨率，最高 JPEG 0.95；仅在超过服务端限制时降档。
    static func compressedJPEG(_ image: UIImage,
                               maxSide: CGFloat = 3000,
                               quality: CGFloat = 0.95) -> Data? {
        let pixelSize = image.cgImage.map { CGSize(width: $0.width, height: $0.height) } ?? image.size
        guard pixelSize.width > 0, pixelSize.height > 0 else { return nil }
        let format = UIGraphicsImageRendererFormat.default()
        format.scale = 1

        func render(_ side: CGFloat) -> UIImage {
            let scale = min(1, side / max(pixelSize.width, pixelSize.height))
            let target = CGSize(width: max(1, (pixelSize.width * scale).rounded()),
                                height: max(1, (pixelSize.height * scale).rounded()))
            return UIGraphicsImageRenderer(size: target, format: format).image { _ in
                image.draw(in: CGRect(origin: .zero, size: target))
            }
        }

        let maxBytes = 5 * 1024 * 1024
        if let data = render(maxSide).jpegData(compressionQuality: quality), data.count <= maxBytes {
            return data
        }
        if let data = render(maxSide).jpegData(compressionQuality: 0.90), data.count <= maxBytes {
            return data
        }
        return render(2200).jpegData(compressionQuality: 0.90)
    }
}
