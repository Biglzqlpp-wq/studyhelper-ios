import Foundation
import UIKit

/// 归一化框选（左上角原点，0...1）。服务端按矫正后的整页尺寸换算。
struct ScanEraseRect: Identifiable, Equatable {
    let id = UUID()
    var x: Double
    var y: Double
    var w: Double
    var h: Double

    init(x: Double, y: Double, w: Double, h: Double) {
        self.x = x
        self.y = y
        self.w = w
        self.h = h
    }

    var payload: [String: Double] {
        ["x": x, "y": y, "w": w, "h": h]
    }
}

struct RemoteScanResult {
    let text: String
    let cleanedText: String
    let originalText: String
    let enhancedText: String
    let printedText: String
    let selectedPass: String
    let protectedTokenRecall: Double?
    let keyTokenRecall: Double?
    let meanConfidence: Double?
    let warnings: [String]
    let stage: String
    let imageURLs: [String: URL]

    func imageURL(_ kind: String) -> URL? { imageURLs[kind] }
}

enum RemoteScanError: LocalizedError {
    case noConnection
    case tooLarge
    case server(String)
    case badPayload
    case timedOut

    var errorDescription: String? {
        switch self {
        case .noConnection:
            return "没有连上电脑端服务；可改选「本机增强」，或到「我的 → 设置」检查同步地址"
        case .tooLarge:
            return "单张扫描图超过 25MB，请减少页数或重新扫描"
        case .server(let message): return message
        case .badPayload: return "扫描服务返回格式不兼容"
        case .timedOut: return "扫描处理超时；可改选「本机增强」先识别"
        }
    }
}

/// 连接电脑端 `/api/scan` 的经典清理链路：
/// 几何矫正 + 保守保边增强 + 颜色去墨 + 人工框选修复 + 本机 OCR。
/// 不调用视觉大模型，也不生成题目内容。
struct RemoteScanService {
    let baseURL: URL
    let user: String
    let token: String
    var session: URLSession = .shared

    func recognize(image: UIImage,
                   originalData: Data?,
                   cleanInk: Bool,
                   removeColorInk: Bool,
                   eraseRects: [ScanEraseRect] = [],
                   onStage: ((String) -> Void)? = nil) async throws -> RemoteScanResult {
        guard let url = endpointURL("api/scan") else { throw RemoteScanError.noConnection }
        let imageData = try transferData(image: image, originalData: originalData)
        guard imageData.count <= 25 * 1024 * 1024 else { throw RemoteScanError.tooLarge }
        let mime: String
        if imageData.starts(with: [0x89, 0x50, 0x4E, 0x47]) {
            mime = "image/png"
        } else if imageData.count >= 12, Array(imageData[8..<12]).elementsEqual(Array("WEBP".utf8)) {
            mime = "image/webp"
        } else {
            mime = "image/jpeg"
        }
        let body: [String: Any] = [
            "image": "data:\(mime);base64," + imageData.base64EncodedString(),
            "geometry": true,
            "cleanInk": cleanInk,
            "removeColorInk": removeColorInk,
            "eraseRects": Array(eraseRects.prefix(16)).map(\.payload),
            "outputImages": true,
            "u": user,
            "token": token
        ]
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = 90
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(token, forHTTPHeaderField: "X-Fxly-Token")
        request.setValue("ios/scan", forHTTPHeaderField: "X-Fxly-Client")
        request.httpBody = try JSONSerialization.data(withJSONObject: body)

        let (data, response) = try await session.data(for: request)
        try checkHTTP(response)
        guard let object = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw RemoteScanError.server("扫描任务创建失败：响应格式不兼容")
        }
        guard object["ok"] as? Bool == true, let id = object["id"] as? String else {
            throw RemoteScanError.server(object["error"] as? String ?? "扫描任务创建失败")
        }

        // 服务端作业 240 秒硬超时，客户端留出读取最终结果的余量。
        let deadline = Date().addingTimeInterval(270)
        while Date() < deadline {
            try Task.checkCancellation()
            guard let pollURL = endpointURL("api/scan/result",
                                            query: [URLQueryItem(name: "id", value: id)]) else {
                throw RemoteScanError.badPayload
            }
            var poll = URLRequest(url: pollURL)
            poll.timeoutInterval = 20
            poll.setValue(token, forHTTPHeaderField: "X-Fxly-Token")
            let (pollData, pollResponse) = try await session.data(for: poll)
            try checkHTTP(pollResponse)
            guard let payload = try JSONSerialization.jsonObject(with: pollData) as? [String: Any] else {
                throw RemoteScanError.badPayload
            }
            let state = payload["state"] as? String ?? ""
            if let stage = payload["stage"] as? String { onStage?(stage) }
            if state == "done" || state == "completed" {
                if payload["ok"] as? Bool == false {
                    throw RemoteScanError.server(payload["error"] as? String ?? "扫描失败")
                }
                return parseResult(payload)
            }
            if state == "failed" || state == "error" || payload["ok"] as? Bool == false {
                throw RemoteScanError.server(payload["error"] as? String ?? "扫描失败")
            }
            try await Task.sleep(nanoseconds: 1_200_000_000)
        }
        throw RemoteScanError.timedOut
    }

    /// 预览图地址已经带上登录 token，供 `URLSession` / AsyncImage 直接读取。
    private func parseResult(_ payload: [String: Any]) -> RemoteScanResult {
        let text = string(payload["text"])
        let selected = string(payload["selectedText"])
        let cleaned = string(payload["cleanedText"])
        let enhanced = string(payload["enhancedText"])
        let original = string(payload["originalText"])
        let printed = string(payload["printedText"])
        let finalText = [text, selected, cleaned, enhanced, original]
            .first(where: { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }) ?? ""

        var images: [String: URL] = [:]
        if let raw = payload["imageUrls"] as? [String: String] {
            for (kind, path) in raw {
                if let url = imageURL(path) { images[kind] = url }
            }
        }

        return RemoteScanResult(
            text: finalText,
            cleanedText: cleaned,
            originalText: original,
            enhancedText: enhanced,
            printedText: printed,
            selectedPass: string(payload["selectedPass"]),
            protectedTokenRecall: double(payload["protectedTokenRecall"]),
            keyTokenRecall: double(payload["keyTokenRecall"]),
            meanConfidence: double(payload["meanConfidence"]),
            warnings: stringArray(payload["warnings"]),
            stage: "done",
            imageURLs: images
        )
    }

    private func endpointURL(_ path: String, query: [URLQueryItem] = []) -> URL? {
        var base = baseURL.absoluteString
        while base.hasSuffix("/") { base.removeLast() }
        let clean = path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        guard var components = URLComponents(string: base + "/" + clean) else { return nil }
        if !query.isEmpty { components.queryItems = query }
        return components.url
    }

    /// 服务端返回的是站内绝对路径，例如 `/api/scan/image?id=...&kind=cleaned`。
    private func imageURL(_ raw: String) -> URL? {
        let absolute: String
        if raw.hasPrefix("http://") || raw.hasPrefix("https://") {
            absolute = raw
        } else {
            var base = baseURL.absoluteString
            while base.hasSuffix("/") { base.removeLast() }
            absolute = base + (raw.hasPrefix("/") ? raw : "/" + raw)
        }
        guard var components = URLComponents(string: absolute) else { return nil }
        var items = components.queryItems ?? []
        if !token.isEmpty, !items.contains(where: { $0.name == "token" }) {
            items.append(URLQueryItem(name: "token", value: token))
        }
        components.queryItems = items
        return components.url
    }

    private func checkHTTP(_ response: URLResponse) throws {
        guard let http = response as? HTTPURLResponse else { throw RemoteScanError.badPayload }
        guard (200..<300).contains(http.statusCode) else {
            throw RemoteScanError.server("扫描服务返回 HTTP \(http.statusCode)")
        }
    }

    private func string(_ value: Any?) -> String {
        if let text = value as? String { return text }
        if let object = value as? [String: Any] {
            return object["text"] as? String ?? object["content"] as? String ?? ""
        }
        return ""
    }

    private func double(_ value: Any?) -> Double? {
        if let number = value as? NSNumber { return number.doubleValue }
        if let text = value as? String { return Double(text) }
        return nil
    }

    private func stringArray(_ value: Any?) -> [String] {
        if let list = value as? [Any] {
            return list.compactMap { item in
                if let text = item as? String { return text }
                if let object = item as? [String: Any] {
                    return object["text"] as? String ?? object["message"] as? String
                }
                return nil
            }.filter { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        }
        if let text = value as? String, !text.isEmpty { return [text] }
        return []
    }

    private func transferData(image: UIImage, originalData: Data?) throws -> Data {
        if let originalData, originalData.count <= 25 * 1024 * 1024,
           ExamUploadImage.sniff(originalData) != nil {
            // 保留相册/文档扫描的原始编码，不重绘白底；HEIC 等转成高质量 JPEG。
            return originalData
        }
        let format = UIGraphicsImageRendererFormat.default()
        format.scale = 1
        let pixelSize = image.cgImage.map { CGSize(width: $0.width, height: $0.height) } ?? image.size
        let longest = max(pixelSize.width, pixelSize.height)
        let scale = min(1, 3200 / max(1, longest))
        let size = CGSize(width: max(1, (pixelSize.width * scale).rounded(.up)),
                          height: max(1, (pixelSize.height * scale).rounded(.up)))
        let resized = UIGraphicsImageRenderer(size: size, format: format).image { _ in
            image.draw(in: CGRect(origin: .zero, size: size))
        }
        guard let data = resized.jpegData(compressionQuality: 0.96) else {
            throw RemoteScanError.badPayload
        }
        return data
    }
}