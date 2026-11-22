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

/// 提交成功后的回执，字段与网页端 `POST /api/exam/import/photo` 一致。
struct ExamImportReceipt {
    let id: String
    let pointId: String
    let image: String?
}

enum ExamImportError: LocalizedError {
    case noConnection
    case badEmptyPoints
    case server(String)
    case http(Int)
    case network(String)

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
        }
    }
}

/// 识图 → 题库补题的接口封装。
/// 契约完全沿用网页端 `exam-api.ps1` 的 `/api/exam/import/photo`：
/// 条目落成「用户导入 · 待核」+ `status=pending`，人工在 review.html 通过后才进题库。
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

    /// 字段与网页端 import.html 完全一致：
    /// `u / token / pointId / type / stem / options / answer / analysis / imageBase64 / imageName`。
    func submit(pointId: String,
                type: String,
                stem: String,
                options: [String],
                answer: String,
                analysis: String,
                image: UIImage?) async throws -> ExamImportReceipt {
        guard let url = endpoint("api/exam/import/photo") else {
            throw ExamImportError.noConnection
        }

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
        if let image, let jpeg = Self.compressedJPEG(image) {
            body["imageBase64"] = "data:image/jpeg;base64," + jpeg.base64EncodedString()
            body["imageName"] = "ocr.jpg"
        }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = 30
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue(token, forHTTPHeaderField: "X-Fxly-Token")
        request.setValue("ios/1.0.0", forHTTPHeaderField: "X-Fxly-Client")
        do {
            request.httpBody = try JSONSerialization.data(withJSONObject: body)
        } catch {
            throw ExamImportError.server("请求体编码失败")
        }

        do {
            let (data, response) = try await session.data(for: request)
            try Self.checkHTTP(response)
            guard let object = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                throw ExamImportError.server("提交响应格式不兼容")
            }
            guard (object["ok"] as? Bool) == true else {
                throw ExamImportError.server(object["error"] as? String ?? "提交失败，服务端未返回原因")
            }
            return ExamImportReceipt(id: object["id"] as? String ?? "",
                                     pointId: object["pointId"] as? String ?? pointId,
                                     image: object["image"] as? String)
        } catch let error as ExamImportError {
            throw error
        } catch {
            throw ExamImportError.network(error.localizedDescription)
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

    /// 与网页端一致：最长边 1600、JPEG 0.82，控制在上传限制内。
    static func compressedJPEG(_ image: UIImage,
                               maxSide: CGFloat = 1600,
                               quality: CGFloat = 0.82) -> Data? {
        let size = image.size
        guard size.width > 0, size.height > 0 else { return nil }
        let scale = min(1, maxSide / max(size.width, size.height))
        let target = CGSize(width: (size.width * scale).rounded(),
                            height: (size.height * scale).rounded())
        let format = UIGraphicsImageRendererFormat.default()
        format.scale = 1
        let renderer = UIGraphicsImageRenderer(size: target, format: format)
        let resized = renderer.image { _ in
            image.draw(in: CGRect(origin: .zero, size: target))
        }
        return resized.jpegData(compressionQuality: quality)
    }
}
