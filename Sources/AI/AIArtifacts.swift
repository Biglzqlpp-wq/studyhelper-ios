import Foundation
import SwiftUI
import UIKit

// =========================================================
// 问 AI 回答产物：存到云盘 / 下载
// 云盘复用服务端已有的存储、索引与分享；客户端只发一次请求，不自己拼文件再上传。
// =========================================================

struct AIDriveSavedResult {
    let fileId: String
    let name: String
    let shareUrl: String?
    let downloadUrl: String?
}

struct AIDriveClient {
    let baseURL: URL
    let user: String
    let token: String

    /// 让服务端把正文直接写成云盘文件，返回文件 id 与分享/下载地址。
    func save(title: String, text: String, format: String) async throws -> AIDriveSavedResult {
        var base = baseURL.absoluteString
        if base.hasSuffix("/") { base.removeLast() }
        guard let url = URL(string: base + "/api/ai/save-to-drive") else {
            throw AIChatError.server("服务地址格式不对")
        }
        let body: [String: Any] = [
            "user": user,
            "token": token,
            "title": title,
            "text": text,
            "format": format,
            "share": true
        ]
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = 60
        request.setValue("application/json; charset=utf-8", forHTTPHeaderField: "Content-Type")
        if !token.isEmpty { request.setValue(token, forHTTPHeaderField: "X-Fxly-Token") }
        request.httpBody = try JSONSerialization.data(withJSONObject: body)

        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw AIChatError.server("响应格式不兼容")
        }
        if http.statusCode == 401 { throw AIChatError.unauthorized }
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw AIChatError.http(http.statusCode)
        }
        guard (object["ok"] as? Bool) == true, let file = object["file"] as? [String: Any] else {
            throw AIChatError.server(object["error"] as? String ?? "存到云盘失败（HTTP \(http.statusCode)）")
        }
        return AIDriveSavedResult(fileId: file["id"] as? String ?? "",
                                  name: file["name"] as? String ?? "",
                                  shareUrl: object["shareUrl"] as? String,
                                  downloadUrl: object["downloadUrl"] as? String)
    }

    /// 拉一份文件到临时目录，交给系统分享/存到文件。
    func download(fileId: String, fileName: String) async throws -> URL {
        var base = baseURL.absoluteString
        if base.hasSuffix("/") { base.removeLast() }
        var allowed = CharacterSet.urlQueryAllowed
        allowed.remove(charactersIn: "&=?+/")
        let u = user.addingPercentEncoding(withAllowedCharacters: allowed) ?? user
        let t = token.addingPercentEncoding(withAllowedCharacters: allowed) ?? token
        let id = fileId.addingPercentEncoding(withAllowedCharacters: allowed) ?? fileId
        guard let url = URL(string: base + "/api/drive/file?user=" + u + "&token=" + t + "&id=" + id + "&download=1") else {
            throw AIChatError.server("下载地址格式不对")
        }
        var request = URLRequest(url: url)
        request.timeoutInterval = 60
        if !token.isEmpty { request.setValue(token, forHTTPHeaderField: "X-Fxly-Token") }
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            throw AIChatError.server("下载失败")
        }
        let safeName = fileName.isEmpty ? "问AI回答.txt" : fileName
        let target = FileManager.default.temporaryDirectory.appendingPathComponent(safeName)
        try data.write(to: target, options: .atomic)
        return target
    }
}

/// 系统分享面板：把临时文件交给「存储到文件 / 隔空投送」等。
struct ShareSheet: UIViewControllerRepresentable {
    let items: [Any]

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }

    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}

struct ShareItem: Identifiable {
    let id = UUID()
    let url: URL
}
