import Combine
import Foundation
import SwiftUI

// =========================================================
// 问 AI 历史对话：本机保存、可回看、可接着旧对话继续问
// 只落盘纯文本，不存图片；同一台设备共用一份历史。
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
}

@MainActor
final class AIChatHistoryStore: ObservableObject {
    @Published private(set) var conversations: [AIChatConversation] = []

    /// 上次打开过哪段对话：重新进入问 AI 页时自动接上。
    private(set) var lastOpenedID: String?

    private static let lastOpenedKey = "ios.ai.chat.lastConversation"
    private var loaded = false
    private let fileURL: URL

    init() {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let dir = base.appendingPathComponent("StudyHelper", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        fileURL = dir.appendingPathComponent("ai-chat-history.json")
        lastOpenedID = UserDefaults.standard.string(forKey: Self.lastOpenedKey)
    }

    func load() {
        guard !loaded else { return }
        loaded = true
        guard let data = try? Data(contentsOf: fileURL) else { return }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        if let rows = try? decoder.decode([AIChatConversation].self, from: data) {
            conversations = rows.sorted { $0.updatedAt > $1.updatedAt }
        }
    }

    func conversation(id: String) -> AIChatConversation? {
        conversations.first { $0.id == id }
    }

    /// 保存/更新一段对话。返回该对话 id；没有可存的内容时返回 nil。
    @discardableResult
    func upsert(id: String?, messages: [AIChatMessage]) -> String? {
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
            return id
        }
        let conversation = AIChatConversation(id: UUID().uuidString,
                                              title: Self.title(from: stored),
                                              createdAt: now,
                                              updatedAt: now,
                                              messages: stored)
        conversations.insert(conversation, at: 0)
        sortAndPersist()
        return conversation.id
    }

    func delete(_ id: String) {
        conversations.removeAll { $0.id == id }
        if lastOpenedID == id { markOpened(nil) }
        persist()
    }

    func markOpened(_ id: String?) {
        lastOpenedID = id
        UserDefaults.standard.set(id, forKey: Self.lastOpenedKey)
    }

    private func sortAndPersist() {
        conversations.sort { $0.updatedAt > $1.updatedAt }
        persist()
    }

    private func persist() {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        guard let data = try? encoder.encode(conversations) else { return }
        try? data.write(to: fileURL, options: .atomic)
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

// MARK: - 历史对话列表

struct AIChatHistorySheet: View {
    @ObservedObject var store: AIChatHistoryStore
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
                        .padding(24)
                } else {
                    ScrollView {
                        LazyVStack(spacing: 6) {
                            ForEach(store.conversations) { conversation in
                                row(conversation)
                            }
                        }
                        .padding(14)
                    }
                }
            }
            .navigationTitle("问 AI 历史")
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
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 6) {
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
                HStack(spacing: 6) {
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
            .padding(11)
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
