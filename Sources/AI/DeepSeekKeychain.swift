import Foundation
import Security
import CryptoKit
import SwiftUI

/// 每个学习空间单独存储。旧版的设备级 Key 没有归属，不能自动交给第一个登录的账号。
@MainActor
enum DeepSeekKeychain {
    private static let service = "studyhelper.deepseek.v2"
    private static let legacy = "fx.ios.deepseek_key.v1"
    private static let pending = "unassigned-v1"

    enum Problem: LocalizedError {
        case locked, invalid, mismatch, cleanup

        var errorDescription: String? {
            switch self {
            case .locked: return "无法访问钥匙串，请解锁设备后重试。"
            case .invalid: return "请粘贴完整的 API Key，检查是否带有空格。"
            case .mismatch: return "末 8 位不匹配，旧 Key 仍未分配。"
            case .cleanup: return "已写入当前账号。旧 Key 清理失败，请解锁后重新保存。"
            }
        }
    }

    private static func account(_ space: String) throws -> String {
        let name = space.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !name.isEmpty else { throw Problem.locked }
        return "space-" + Data(SHA256.hash(data: Data(name.utf8))).base64EncodedString()
    }

    private static func query(_ name: String) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: service,
         kSecAttrAccount as String: name,
         kSecAttrSynchronizable as String: false]
    }

    private static func read(_ name: String) throws -> String? {
        var request = query(name)
        request[kSecReturnData as String] = true
        request[kSecMatchLimit as String] = kSecMatchLimitOne
        var item: CFTypeRef?
        let status = SecItemCopyMatching(request as CFDictionary, &item)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess, let data = item as? Data,
              let secret = String(data: data, encoding: .utf8), !secret.isEmpty else { throw Problem.locked }
        return secret
    }

    private static func put(_ value: String, name: String) throws {
        let match = query(name)
        let attrs: [String: Any] = [
            kSecValueData as String: Data(value.utf8),
            kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        ]
        var status = SecItemUpdate(match as CFDictionary, attrs as CFDictionary)
        if status == errSecItemNotFound {
            let item = match.merging(attrs) { _, new in new }
            status = SecItemAdd(item as CFDictionary, nil)
        }
        guard status == errSecSuccess, try read(name) == value else { throw Problem.locked }
    }

    private static func remove(_ name: String) throws {
        let status = SecItemDelete(query(name) as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else { throw Problem.locked }
    }

    static func key(for space: String) throws -> String? {
        try read(account(space))
    }

    // 验证可读后才移除历史明文。写失败、设备锁定或旧版本回写了不同的 Key 时保留原值。
    static func migrateLegacy() throws {
        let defaults = UserDefaults.standard
        guard let raw = defaults.string(forKey: legacy) else { return }
        let value = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if !value.isEmpty {
            if let existing = try read(pending) {
                guard existing == value else { throw Problem.locked }
            } else {
                try put(value, name: pending)
            }
        }
        if defaults.string(forKey: legacy) == raw { defaults.removeObject(forKey: legacy) }
    }

    static func hasLegacy() throws -> Bool {
        try migrateLegacy()
        return try read(pending) != nil
    }

    static func save(_ input: String, for space: String, claiming: Bool) throws {
        let text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        let secret: String
        if claiming {
            guard text.count == 8, let old = try read(pending), old.count > 8, old.hasSuffix(text),
                  try key(for: space) == nil else { throw Problem.mismatch }
            secret = old
        } else {
            guard text.count > 8, !text.contains(where: { $0.isWhitespace || $0.isNewline }) else { throw Problem.invalid }
            secret = text
        }
        try put(secret, name: account(space))
        if try read(pending) == secret {
            do { try remove(pending) } catch { throw Problem.cleanup }
        }
    }

    static func clear(for space: String) throws {
        try remove(account(space))
    }
}

@MainActor
struct DeepSeekKeySettings: View {
    let space: String
    @State private var draft = ""
    @State private var configured = false
    @State private var legacy = false
    @State private var claiming = false
    @State private var status = ""
    @State private var confirmRemoval = false

    var body: some View {
        VStack(alignment: .leading, spacing: DS.Spacing.control) {
            Text(configured ? "DeepSeek · 已配置本机直连" : "DeepSeek · 手机直连").font(.headline)
            Text(space == LocalStore.anonymousSpace ? "当前为未登录空间。共用设备请先登录自己的账号。" : "仅当前账号可用，保存在本机钥匙串。")
                .font(.footnote).foregroundStyle(DS.Palette.text2)
            if legacy && !configured {
                Toggle("转入这台设备的旧 Key", isOn: $claiming)
                    .font(.subheadline)
                    .onChange(of: claiming) { _, _ in draft = "" }
            }
            SecureField(claiming ? "输入旧 Key 的末 8 位" : (configured ? "输入新 Key 替换" : "粘贴 DeepSeek API Key"), text: $draft)
                .textInputAutocapitalization(.never).autocorrectionDisabled()
                .padding(DS.Spacing.control).background(DS.Palette.card).overlay(Rectangle().stroke(DS.Palette.separator))
            HStack(spacing: DS.Spacing.lg) {
                Button(claiming ? "转入当前账号" : "保存 Key") {
                    do {
                        try DeepSeekKeychain.save(draft, for: space, claiming: claiming)
                        claiming = false
                        draft = ""
                        PocketAdvisor.shared.clear()
                        refresh()
                        status = "已存入本机钥匙串。"
                    } catch { status = error.localizedDescription }
                }.disabled(claiming ? draft.count != 8 : draft.isEmpty)
                if configured {
                    Button("清除 Key", role: .destructive) { confirmRemoval = true }
                }
            }
            .font(.subheadline.weight(.medium))
            .buttonStyle(.borderless)
            .confirmationDialog("清除这个学习空间的 Key？", isPresented: $confirmRemoval, titleVisibility: .visible) {
                Button("清除本机 Key", role: .destructive) {
                    do {
                        try DeepSeekKeychain.clear(for: space)
                        PocketAdvisor.shared.clear()
                        draft = ""
                        claiming = false
                        refresh()
                        status = "已清除当前空间的 Key。"
                    } catch { status = error.localizedDescription }
                }
            }
            if !status.isEmpty { Text(status).font(.footnote).foregroundStyle(DS.Palette.text2) }
        }
        .onAppear { refresh() }
        .onDisappear { draft = "" }
    }

    private func refresh() {
        do {
            configured = try DeepSeekKeychain.key(for: space) != nil
            legacy = try DeepSeekKeychain.hasLegacy()
        } catch { status = error.localizedDescription }
    }
}
