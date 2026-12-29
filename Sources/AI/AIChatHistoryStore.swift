import Combine
import CryptoKit
import Foundation
import SwiftUI

// =========================================================
// 问 AI 历史对话：本机保存、可回看、可接着旧对话继续问
// 只落盘纯文本，不存图片；按账号独立存放，旧的共享历史不自动上传。
// =========================================================

struct AIChatStoredMessage: Codable, Equatable {
    var role: String      // "user" / "assistant"
    var text: String
}

struct AIChatConversation: Codable, Identifiable, Equatable {
    var id: String
    var title: String
    var createdAt: Date
    var updatedAt: Date
    var messages: [AIChatStoredMessage]
    /// 云端会话代号（服务端 /api/ask/session），首次上传时生成。
    var code: String? = nil
    /// 上次与云端对齐时服务端的 updatedAt（yyyy-MM-dd HH:mm），用于判断谁更新。
    var remoteUpdatedAt: String? = nil
}

@MainActor
final class AIChatHistoryStore: ObservableObject {
    @Published private(set) var conversations: [AIChatConversation] = []

    /// 上次打开过哪段对话：重新进入问 AI 页时自动接上。
    private(set) var lastOpenedID: String?

    private let lastOpenedKey: String
    private var loaded = false
    @Published private(set) var historyReadFailed = false
    private let fileURL: URL

    // 云端同步（复用网页端已有的 /api/ask/session 会话接口，按账号隔离）
    private var syncBaseURL: URL?
    private var syncUser = ""
    private var syncToken = ""
    private var syncConfigured = false

    private static let stampFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "zh_CN")
        f.dateFormat = "yyyy-MM-dd HH:mm"
        return f
    }()

    init(space: String) {
        let scope = SHA256.hash(data: Data(space.utf8)).map { String(format: "%02x", $0) }.joined()
        lastOpenedKey = "ios.ai.chat.lastConversation." + scope
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let dir = base.appendingPathComponent("StudyHelper", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        fileURL = dir.appendingPathComponent("ai-chat-history-" + scope + ".json")
        lastOpenedID = UserDefaults.standard.string(forKey: lastOpenedKey)
    }

    func load() {
        guard !loaded else { return }
        loaded = true
        guard FileManager.default.fileExists(atPath: fileURL.path) else { return }
        guard let data = try? Data(contentsOf: fileURL) else { historyReadFailed = true; return }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        if let rows = try? decoder.decode([AIChatConversation].self, from: data) {
            conversations = rows.sorted { $0.updatedAt > $1.updatedAt }
        } else { historyReadFailed = true }
    }

    var hasLegacyHistory: Bool {
        FileManager.default.fileExists(atPath: legacyFile.path)
    }
    private var legacyFile: URL {
        fileURL.deletingLastPathComponent().appendingPathComponent("ai-chat-history.json")
    }

    func legacyHistory() throws -> [AIChatConversation] {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try decoder.decode([AIChatConversation].self, from: Data(contentsOf: legacyFile))
    }

    func conversation(id: String) -> AIChatConversation? {
        conversations.first { $0.id == id }
    }

    /// 保存/更新一段对话。返回该对话 id；没有可存的内容时返回 nil。
    @discardableResult
    func upsert(id: String?, messages: [AIChatMessage]) -> String? {
        load()
        guard !historyReadFailed else { return nil }
        let stored = messages.compactMap { message -> AIChatStoredMessage? in
            let text = message.text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty else { return nil }
            return AIChatStoredMessage(role: message.role == .user ? "user" : "assistant", text: text)
        }
        guard !stored.isEmpty else { return id }

        let now = Date()
        if let id, let index = conversations.firstIndex(where: { $0.id == id }) {
            conversations[index].messages = stored
            conversations[index].updatedAt = now
            sortAndPersist()
            scheduleUpload(id: id)
            return id
        }
        let conversation = AIChatConversation(id: UUID().uuidString,
                                              title: Self.title(from: stored),
                                              createdAt: now,
                                              updatedAt: now,
                                              messages: stored,
                                              code: Self.newCode())
        conversations.insert(conversation, at: 0)
        sortAndPersist()
        scheduleUpload(id: conversation.id)
        return conversation.id
    }

    func delete(_ id: String) {
        let code = conversations.first { $0.id == id }?.code
        conversations.removeAll { $0.id == id }
        if lastOpenedID == id { markOpened(nil) }
        persist()
        if let code, !code.isEmpty, syncConfigured {
            Task { await self.deleteRemote(code: code) }
        }
    }

    func markOpened(_ id: String?) {
        lastOpenedID = id
        UserDefaults.standard.set(id, forKey: lastOpenedKey)
    }

    // MARK: - 云端同步

    /// 由问 AI 页在拿到当前账号通道后调用；未登录（user 为空）时保持纯本机模式。
    func configure(baseURL: URL, user: String, token: String) {
        let name = user.trimmingCharacters(in: .whitespacesAndNewlines)
        syncBaseURL = baseURL
        syncUser = name
        syncToken = token
        syncConfigured = !name.isEmpty
    }

    /// 拉云端会话列表与内容，合并到本机；本机独有且未同步过的会话会补传。
    /// 全程静默失败：断网时仍可正常使用本机历史。
    func syncFromCloud() async {
        guard syncConfigured else { return }
        load()
        guard !historyReadFailed else { return }

        // 早期只存本机的对话补一个云端代号，稍后统一上传。
        var pendingPersist = false
        for index in conversations.indices where (conversations[index].code ?? "").isEmpty {
            conversations[index].code = Self.newCode()
            pendingPersist = true
        }
        if pendingPersist { persist() }

        let rows = await fetchSessionList()
        for row in rows {
            guard let rawCode = row.code, !rawCode.isEmpty else { continue }
            let code = rawCode.uppercased()
            let remoteStamp = row.updatedAt ?? ""
            if let index = conversations.firstIndex(where: { ($0.code ?? "").uppercased() == code }) {
                let localStamp = conversations[index].remoteUpdatedAt ?? ""
                if remoteStamp > localStamp {
                    if let detail = await fetchSession(code: code) {
                        conversations[index].messages = detail.messages
                        if let title = detail.title, !title.isEmpty {
                            conversations[index].title = title
                        }
                        conversations[index].updatedAt = Self.parseStamp(remoteStamp) ?? Date()
                        conversations[index].remoteUpdatedAt = remoteStamp
                    }
                } else if remoteStamp < localStamp {
                    await uploadConversation(id: conversations[index].id)
                } else {
                    // 同一分钟内又改过：以本机为准补传。
                    let base = Self.parseStamp(localStamp) ?? .distantPast
                    if conversations[index].updatedAt.timeIntervalSince(base) > 60 {
                        await uploadConversation(id: conversations[index].id)
                    }
                }
            } else if let detail = await fetchSession(code: code) {
                let created = Self.parseStamp(detail.createdAt ?? row.createdAt ?? "") ?? Date()
                let updated = Self.parseStamp(detail.updatedAt ?? remoteStamp) ?? created
                let title = (detail.title?.isEmpty == false ? detail.title : nil) ?? row.title ?? "历史对话"
                let conversation = AIChatConversation(id: UUID().uuidString,
                                                      title: title,
                                                      createdAt: created,
                                                      updatedAt: updated,
                                                      messages: detail.messages,
                                                      code: code,
                                                      remoteUpdatedAt: remoteStamp)
                conversations.append(conversation)
            }
        }
        sortAndPersist()

        // 本机有、云端没有（或从未成功同步）的会话补传，覆盖换机前只存本机的历史。
        for id in conversations.filter({ $0.remoteUpdatedAt == nil }).map({ $0.id }) {
            await uploadConversation(id: id)
        }
    }

    private func scheduleUpload(id: String) {
        guard syncConfigured else { return }
        Task { await self.uploadConversation(id: id) }
    }

    private func uploadConversation(id: String) async {
        guard syncConfigured,
              let conversation = conversation(id: id),
              let code = conversation.code, !code.isEmpty,
              let url = apiURL("api/ask/session") else { return }
        // 与网页端共用同一份 msgs 结构：role=me/ai，text 为正文。
        let msgs: [[String: Any]] = conversation.messages.map { message in
            ["role": message.role == "user" ? "me" : "ai",
             "text": message.text,
             "t": Int(Date().timeIntervalSince1970 * 1000)]
        }
        let body: [String: Any] = [
            "user": syncUser,
            "token": syncToken,
            "code": code,
            "title": conversation.title,
            "createdAt": Self.stampFormatter.string(from: conversation.createdAt),
            "msgs": msgs
        ]
        guard let payload = try? JSONSerialization.data(withJSONObject: body) else { return }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = 30
        request.setValue("application/json; charset=utf-8", forHTTPHeaderField: "Content-Type")
        request.httpBody = payload
        guard let (data, _) = try? await URLSession.shared.data(for: request),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              (object["ok"] as? Bool) == true else { return }
        if let index = conversations.firstIndex(where: { $0.id == id }) {
            conversations[index].remoteUpdatedAt = Self.stampFormatter.string(from: Date())
            persist()
        }
    }

    private func deleteRemote(code: String) async {
        guard let url = apiURL("api/ask/session/delete") else { return }
        let body: [String: Any] = ["user": syncUser, "token": syncToken, "code": code]
        guard let payload = try? JSONSerialization.data(withJSONObject: body) else { return }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = 30
        request.setValue("application/json; charset=utf-8", forHTTPHeaderField: "Content-Type")
        request.httpBody = payload
        _ = try? await URLSession.shared.data(for: request)
    }

    private func fetchSessionList() async -> [RemoteSessionRow] {
        guard let url = apiURL("api/ask/sessions", query: [URLQueryItem(name: "user", value: syncUser),
                                                            URLQueryItem(name: "token", value: syncToken)]) else { return [] }
        guard let (data, _) = try? await URLSession.shared.data(from: url),
              let response = try? JSONDecoder().decode(RemoteListResponse.self, from: data),
              response.ok else { return [] }
        return response.rows ?? []
    }

    private func fetchSession(code: String) async -> RemoteSessionDetail? {
        guard let url = apiURL("api/ask/session",
                               query: [URLQueryItem(name: "user", value: syncUser),
                                       URLQueryItem(name: "token", value: syncToken),
                                       URLQueryItem(name: "code", value: code)]) else { return nil }
        guard let (data, _) = try? await URLSession.shared.data(from: url),
              let response = try? JSONDecoder().decode(RemoteSessionResponse.self, from: data),
              response.ok else { return nil }
        let messages = (response.msgs ?? []).compactMap { message -> AIChatStoredMessage? in
            let text = (message.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty else { return nil }
            return AIChatStoredMessage(role: message.role == "me" ? "user" : "assistant", text: text)
        }
        return RemoteSessionDetail(title: response.title,
                                   createdAt: response.createdAt,
                                   updatedAt: response.updatedAt,
                                   messages: messages)
    }

    private func apiURL(_ path: String, query: [URLQueryItem] = []) -> URL? {
        guard let base = syncBaseURL else { return nil }
        var raw = base.absoluteString
        if raw.hasSuffix("/") { raw.removeLast() }
        guard var components = URLComponents(string: raw + "/" + path) else { return nil }
        if !query.isEmpty { components.queryItems = query }
        return components.url
    }

    private static func newCode() -> String {
        UUID().uuidString.replacingOccurrences(of: "-", with: "").prefix(8).uppercased()
    }

    private static func parseStamp(_ raw: String) -> Date? {
        guard !raw.isEmpty else { return nil }
        return stampFormatter.date(from: raw)
    }

    private func sortAndPersist() {
        conversations.sort { $0.updatedAt > $1.updatedAt }
        persist()
    }

    private func persist() {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        guard let data = try? encoder.encode(conversations) else { return }
        guard !historyReadFailed else { return }
        do { try data.write(to: fileURL, options: [.atomic, .completeFileProtection]) }
        catch { historyReadFailed = true }
    }

    private static func title(from messages: [AIChatStoredMessage]) -> String {
        let first = messages.first { $0.role == "user" }?.text ?? messages[0].text
        let flat = first
            .replacingOccurrences(of: "\n", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if flat.isEmpty { return "新对话" }
        return String(flat.prefix(24))
    }
}

// MARK: - 云端会话接口的数据结构（web 端同一套 /api/ask/*）

private struct RemoteSessionRow: Decodable {
    let code: String?
    let createdAt: String?
    let updatedAt: String?
    let title: String?
    let count: Int?
}

private struct RemoteListResponse: Decodable {
    let ok: Bool
    let rows: [RemoteSessionRow]?
}

private struct RemoteMessage: Decodable {
    let role: String?
    let text: String?
}

private struct RemoteSessionResponse: Decodable {
    let ok: Bool
    let title: String?
    let createdAt: String?
    let updatedAt: String?
    let msgs: [RemoteMessage]?
}

private struct RemoteSessionDetail {
    let title: String?
    let createdAt: String?
    let updatedAt: String?
    let messages: [AIChatStoredMessage]
}

// MARK: - 历史对话列表

struct AIChatHistorySheet: View {
    @ObservedObject var store: AIChatHistoryStore
    @State private var oldHistory = [AIChatConversation]()
    @State private var oldFailure = false
    @State private var importItem: AIChatConversation?
    let currentID: String?
    let onPick: (AIChatConversation) -> Void
    let onNew: () -> Void

    @Environment(\.dismiss) private var dismiss

    private static let stamp: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "MM-dd HH:mm"
        return f
    }()

    var body: some View {
        NavigationStack {
            ZStack {
                DS.Palette.canvas.ignoresSafeArea()
                if store.conversations.isEmpty {
                    Text("还没有历史对话，问过一次就会自动保存在这里。")
                        .font(DS.Typography.small)
                        .foregroundStyle(DS.Palette.text4)
                        .padding(DS.Layout.section)
                } else {
                    ScrollView {
                        LazyVStack(spacing: DS.Spacing.tight) {
                            ForEach(store.conversations) { conversation in
                                row(conversation)
                            }
                        }
                        .padding(DS.Spacing.md)
                    }
                }
            }
            .navigationTitle("问 AI 历史")
            .safeAreaInset(edge: .bottom) {
                if store.hasLegacyHistory {
                    NavigationLink("查看本机旧对话") {
                        PrivacyGate {
                            List {
                                if oldFailure { Text("暂时无法读取，请解锁设备后重试。") }
                                ForEach(oldHistory) { item in
                                    Button(item.title) { importItem = item }
                                }
                            }
                            .navigationTitle("本机旧对话")
                            .task {
                                do { oldHistory = try store.legacyHistory() }
                                catch { oldFailure = true }
                            }
                            .alert("复制到当前账号？", isPresented: Binding(get: { importItem != nil },
                                set: { if !$0 { importItem = nil } }), presenting: importItem) { old in
                                Button("取消", role: .cancel) {}
                                Button("复制并继续") {
                                    let copy = old.messages.map { AIChatMessage(role: $0.role == "user" ? .user : .assistant, text: $0.text) }
                                    if let id = store.upsert(id: nil, messages: copy), let saved = store.conversation(id: id) {
                                        onPick(saved)
                                        dismiss()
                                    }
                                }
                            } message: { _ in
                                Text("副本沿用当前账号的历史同步设置。原文件保持不变。")
                            }
                        }
                    }
                    .font(.footnote).padding(DS.Spacing.control)
                }
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("关闭") { dismiss() }
                        .font(DS.Typography.label)
                        .foregroundStyle(DS.Palette.text3)
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("新对话") {
                        onNew()
                        dismiss()
                    }
                    .font(DS.Typography.label)
                    .foregroundStyle(DS.Palette.accent)
                }
            }
        }
    }

    private func row(_ conversation: AIChatConversation) -> some View {
        Button {
            onPick(conversation)
            dismiss()
        } label: {
            VStack(alignment: .leading, spacing: DS.Spacing.xs) {
                HStack(spacing: DS.Spacing.tight) {
                    Text(conversation.title)
                        .font(DS.Typography.bodyStrong)
                        .foregroundStyle(DS.Palette.text1)
                        .lineLimit(1)
                    if conversation.id == currentID {
                        Text("当前")
                            .font(DS.Typography.tag)
                            .foregroundStyle(DS.Palette.accentBright)
                    }
                    Spacer(minLength: 0)
                    Text(Self.stamp.string(from: conversation.updatedAt))
                        .font(DS.Typography.label)
                        .foregroundStyle(DS.Palette.text5)
                }
                HStack(spacing: DS.Spacing.tight) {
                    Text("\(conversation.messages.count) 条")
                        .font(DS.Typography.label)
                        .foregroundStyle(DS.Palette.text4)
                    Text(lastLine(conversation))
                        .font(DS.Typography.small)
                        .foregroundStyle(DS.Palette.text3)
                        .lineLimit(1)
                    Spacer(minLength: 0)
                }
            }
            .padding(DS.Spacing.control)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(DS.Palette.card)
            .overlay { Rectangle().stroke(DS.Palette.separator, lineWidth: 1) }
        }
        .buttonStyle(.plain)
        .contextMenu {
            Button(role: .destructive) { store.delete(conversation.id) } label: {
                Label("删除这段对话", systemImage: "trash")
            }
        }
    }

    private func lastLine(_ conversation: AIChatConversation) -> String {
        guard let last = conversation.messages.last else { return "" }
        let flat = last.text
            .replacingOccurrences(of: "\n", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return String(flat.prefix(40))
    }
}
