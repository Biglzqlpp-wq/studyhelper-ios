import Foundation
import SwiftUI
import CryptoKit
import Security

/// Today OS 端到端加密（E2EE）跨端同步引擎（AES-256-GCM + PBKDF2-HMAC-SHA256）
/// 与 Windows FocusLock WebCrypto 100% 字节级互通：
/// - salt = "todayos-e2ee-v1:" + username.lowercased(), iterations = 100_000, keyLen = 32B
/// - iv = Base64(12B nonce), ct = Base64(ciphertext || 16B tag), AAD = UTF8(aad)
struct E2EEEnvelope: Codable, Equatable {
    var v: Int = 1
    var alg: String = "AES-256-GCM"
    let iv: String
    let ct: String
}

struct E2EEPushItem: Codable {
    let id: String
    let updatedAt: String
    let deleted: Bool
    let env: E2EEEnvelope?
}

struct E2EEMetaResponse: Codable {
    let ok: Bool
    let code: String?
    let error: String?
    let hasCanary: Bool?
    let canary: E2EEEnvelope?
    let salt: String?
    let iterations: Int?
}

struct E2EEPullResponse: Codable {
    let ok: Bool
    let code: String?
    let error: String?
    let ns: String?
    let count: Int?
    let items: [E2EEPushItem]?
}

struct E2EEPushResponse: Codable {
    let ok: Bool
    let code: String?
    let error: String?
    let accepted: Int?
    let skipped: Int?
}

enum E2EEError: LocalizedError {
    case missingPassphrase
    case invalidKeyDerivation
    case wrongPassphrase
    case serverUnavailable
    case serverMessage(String)

    var errorDescription: String? {
        switch self {
        case .missingPassphrase: return "请先在「我的 → 同步密钥」设置账号端到端加密密钥。"
        case .invalidKeyDerivation: return "密钥派生失败。"
        case .wrongPassphrase: return "同步密钥不正确，无法解密云端校验哨兵（已阻止覆盖数据）。"
        case .serverUnavailable: return "当前未连接到家里电脑服务端，已先保存在本机。"
        case .serverMessage(let m): return m
        }
    }
}

enum E2EEKeychain {
    private static let service = "asia.fxerly.todayos.e2ee"

    static func load(user: String) -> String {
        let acct = user.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !acct.isEmpty else { return "" }
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: acct,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var out: AnyObject?
        guard SecItemCopyMatching(query as CFDictionary, &out) == errSecSuccess,
              let data = out as? Data,
              let str = String(data: data, encoding: .utf8) else { return "" }
        return str
    }

    static func save(_ passphrase: String, user: String) {
        let acct = user.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !acct.isEmpty else { return }
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: acct
        ]
        SecItemDelete(query as CFDictionary)
        guard !passphrase.isEmpty, let data = passphrase.data(using: .utf8) else { return }
        var attrs = query
        attrs[kSecValueData as String] = data
        attrs[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        SecItemAdd(attrs as CFDictionary, nil)
    }

    static func generateRecoveryPassphrase() -> String {
        let alphabet = Array("ABCDEFGHJKLMNPQRSTUVWXYZ23456789")
        var bytes = [UInt8](repeating: 0, count: 20)
        _ = SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes)
        var out = ""
        for (i, b) in bytes.enumerated() {
            if i > 0 && i % 4 == 0 { out.append("-") }
            out.append(alphabet[Int(b) % alphabet.count])
        }
        return out
    }
}

enum E2EECrypto {
    static let canaryPlain = "TODAYOS_E2EE_OK"

    static func deriveKey(passphrase: String, username: String) throws -> SymmetricKey {
        let saltStr = "todayos-e2ee-v1:" + username.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard let passData = passphrase.data(using: .utf8),
              let saltData = saltStr.data(using: .utf8) else {
            throw E2EEError.invalidKeyDerivation
        }
        // Pure CryptoKit RFC 2898 PBKDF2-HMAC-SHA256 (dkLen = 32 bytes = 1 SHA-256 block)
        let prfKey = SymmetricKey(data: passData)
        var saltBlock = saltData
        saltBlock.append(contentsOf: [0, 0, 0, 1]) // big-endian block index 1

        var u = Array(HMAC<SHA256>.authenticationCode(for: saltBlock, using: prfKey))
        var result = u
        for _ in 1..<100_000 {
            u = Array(HMAC<SHA256>.authenticationCode(for: u, using: prfKey))
            for i in 0..<32 {
                result[i] ^= u[i]
            }
        }
        return SymmetricKey(data: Data(result))
    }

    static func encrypt(_ data: Data, key: SymmetricKey, aad: String) throws -> E2EEEnvelope {
        let nonce = AES.GCM.Nonce()
        let aadData = Data(aad.utf8)
        let sealed = try AES.GCM.seal(data, using: key, nonce: nonce, authenticating: aadData)
        var combinedCT = Data(sealed.ciphertext)
        combinedCT.append(sealed.tag)
        return E2EEEnvelope(
            v: 1,
            alg: "AES-256-GCM",
            iv: Data(nonce).base64EncodedString(),
            ct: combinedCT.base64EncodedString()
        )
    }

    static func decrypt(_ env: E2EEEnvelope, key: SymmetricKey, aad: String) throws -> Data {
        guard let ivData = Data(base64Encoded: env.iv),
              let ctAll = Data(base64Encoded: env.ct),
              ctAll.count >= 16 else {
            throw E2EEError.wrongPassphrase
        }
        let nonce = try AES.GCM.Nonce(data: ivData)
        let cipher = ctAll.prefix(ctAll.count - 16)
        let tag = ctAll.suffix(16)
        let box = try AES.GCM.SealedBox(nonce: nonce, ciphertext: cipher, tag: tag)
        return try AES.GCM.open(box, using: key, authenticating: Data(aad.utf8))
    }
}

protocol E2EESyncable: Codable, Identifiable {
    var id: String { get }
    var updatedAt: String { get }
}

enum E2EEVaultClient {
    static func verifyOrInitCanary(client: APIClient, passphrase: String) async throws -> SymmetricKey {
        let u = client.user.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !passphrase.isEmpty else { throw E2EEError.missingPassphrase }
        let key = try E2EECrypto.deriveKey(passphrase: passphrase, username: u)
        let aad = u.lowercased() + "|meta|canary"

        let metaData = try await client.getData(path: "api/e2ee/meta", query: [])
        let meta = try JSONDecoder().decode(E2EEMetaResponse.self, from: metaData)
        guard meta.ok else { throw E2EEError.serverMessage(meta.error ?? "获取密钥元数据失败") }

        if meta.hasCanary == true, let canary = meta.canary {
            guard let plain = try? E2EECrypto.decrypt(canary, key: key, aad: aad),
                  String(data: plain, encoding: .utf8) == E2EECrypto.canaryPlain else {
                throw E2EEError.wrongPassphrase
            }
            return key
        } else {
            let env = try E2EECrypto.encrypt(Data(E2EECrypto.canaryPlain.utf8), key: key, aad: aad)
            let body: [String: Any] = [
                "u": u,
                "token": client.token ?? "",
                "canary": ["v": env.v, "alg": env.alg, "iv": env.iv, "ct": env.ct]
            ]
            let respData = try await client.postData(path: "api/e2ee/meta", body: body, timeout: 15)
            let res = try JSONDecoder().decode(E2EEMetaResponse.self, from: respData)
            guard res.ok else { throw E2EEError.serverMessage(res.error ?? "写入密钥哨兵失败") }
            return key
        }
    }

    static func syncNamespace<T: E2EESyncable>(
        _ ns: String,
        localItems: [T],
        client: APIClient,
        passphrase: String
    ) async throws -> [T] {
        let key = try await verifyOrInitCanary(client: client, passphrase: passphrase)
        let uLower = client.user.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()

        // 1. 加密推送本地条目
        var pushArr: [[String: Any]] = []
        let encoder = JSONEncoder()
        for item in localItems {
            let aad = "\(uLower)|\(ns)|\(item.id)"
            let raw = try encoder.encode(item)
            let env = try E2EECrypto.encrypt(raw, key: key, aad: aad)
            pushArr.append([
                "id": item.id,
                "updatedAt": item.updatedAt,
                "deleted": false,
                "env": ["v": env.v, "alg": env.alg, "iv": env.iv, "ct": env.ct]
            ])
        }
        if ns == "ledger" {
            let before = try await client.getData(path: "api/e2ee/pull", query: [URLQueryItem(name: "ns", value: ns)])
            let remote = try JSONDecoder().decode(E2EEPullResponse.self, from: before)
            guard remote.ok else { throw E2EEError.serverMessage(remote.error ?? "读取云端账本失败") }
            let allIDs = Set(localItems.map { $0.id }).union((remote.items ?? []).map { $0.id })
            guard allIDs.count <= 500 else { throw E2EEError.serverMessage("合并后超过 500 条，已停止同步并保留本机账本") }
        }
        if !pushArr.isEmpty {
            let body: [String: Any] = [
                "u": client.user,
                "token": client.token ?? "",
                "ns": ns,
                "items": pushArr
            ]
            let pData = try await client.postData(path: "api/e2ee/push", body: body, timeout: 25)
            let pRes = try JSONDecoder().decode(E2EEPushResponse.self, from: pData)
            guard pRes.ok else { throw E2EEError.serverMessage(pRes.error ?? "加密推送失败") }
        }

        // 2. 拉取并解密合并（LWW）
        let pullData = try await client.getData(path: "api/e2ee/pull", query: [
            URLQueryItem(name: "ns", value: ns)
        ])
        let pullRes = try JSONDecoder().decode(E2EEPullResponse.self, from: pullData)
        guard pullRes.ok else { throw E2EEError.serverMessage(pullRes.error ?? "加密拉取失败") }

        var merged: [String: T] = [:]
        for item in localItems { merged[item.id] = item }
        let decoder = JSONDecoder()
        for r in (pullRes.items ?? []) {
            if r.deleted {
                merged.removeValue(forKey: r.id)
                continue
            }
            guard let env = r.env else { continue }
            let aad = "\(uLower)|\(ns)|\(r.id)"
            if let plain = try? E2EECrypto.decrypt(env, key: key, aad: aad),
               let obj = try? decoder.decode(T.self, from: plain) {
                guard obj.id == r.id else { throw E2EEError.serverMessage("同步标识不匹配，请再试。") }
                if let existing = merged[obj.id], existing.updatedAt > obj.updatedAt {
                    continue
                }
                merged[obj.id] = obj
            } else if ns == "handoff_v2", r.id.hasPrefix("habits.") {
                throw E2EEError.serverMessage("习惯库未能解密，请核对同步密钥。")
            } else if ns == "ledger" {
                throw E2EEError.serverMessage("无法解密云端流水，已保留本地账本")
            }
        }
        return merged.values.sorted { $0.updatedAt > $1.updatedAt }
    }
}

/// 端到端加密同步密钥管理页（挂在「我的」与「体验与生活」页）
struct E2EEKeySettingsPage: View {
    @EnvironmentObject private var auth: AuthStore
    @EnvironmentObject private var sync: SyncEngine

    @State private var passphrase = ""
    @State private var showPlain = false
    @State private var busy = false
    @State private var statusText: String?

    var body: some View {
        LSPage(no: "KEY", en: "E2EE VAULT", title: "端到端同步密钥",
               subtitle: "同一账号在 iPhone 与 Windows 端输入同一密钥，内容先加密再上传，服务端永远不可读。",
               sideTop: "AES-256", sideBottom: "GCM") {
            DSCard(padding: 14) {
                VStack(alignment: .leading, spacing: 12) {
                    LSCardHeader(kicker: "PASSPHRASE · 账号专属密钥", tag: auth.effectiveUser)
                    HStack(spacing: 8) {
                        Group {
                            if showPlain {
                                TextField("输入或生成同步密钥", text: $passphrase)
                            } else {
                                SecureField("输入或生成同步密钥", text: $passphrase)
                            }
                        }
                        .font(DS.Typography.body)
                        .foregroundStyle(DS.Palette.text1)
                        .padding(10)
                        .background(DS.Palette.card3)
                        .overlay(Rectangle().stroke(DS.Palette.separator, lineWidth: 1))

                        Button {
                            showPlain.toggle()
                        } label: {
                            Image(systemName: showPlain ? "eye.slash" : "eye")
                                .foregroundStyle(DS.Palette.text2)
                                .padding(10)
                                .background(DS.Palette.card3)
                                .overlay(Rectangle().stroke(DS.Palette.separator, lineWidth: 1))
                        }
                        .buttonStyle(.plain)
                    }

                    HStack(spacing: 8) {
                        Button {
                            passphrase = E2EEKeychain.generateRecoveryPassphrase()
                            showPlain = true
                            statusText = "已生成 20 位高强度恢复密钥，请抄录并在 Windows 端输入同一密钥。"
                        } label: {
                            Text("一键生成密钥").frame(maxWidth: .infinity)
                        }
                        .buttonStyle(LSButtonStyle(kind: .ghost, compact: true))

                        Button {
                            UIPasteboard.general.string = passphrase
                            statusText = "已复制同步密钥到剪贴板。"
                        } label: {
                            Text("复制密钥").frame(maxWidth: .infinity)
                        }
                        .buttonStyle(LSButtonStyle(kind: .ghost, compact: true))
                        .disabled(passphrase.isEmpty)
                    }

                    Button {
                        Task { await saveAndVerify() }
                    } label: {
                        Text(busy ? "正在校验云端哨兵…" : "保存并验证同步密钥")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(LSButtonStyle())
                    .disabled(busy || passphrase.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)

                    if let statusText {
                        Text(statusText)
                            .font(DS.Typography.small)
                            .foregroundStyle(DS.Palette.brass)
                            .lineSpacing(3)
                    }
                }
            }

            DSCard(padding: 12) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("安全边界").font(DS.Typography.label).foregroundStyle(DS.Palette.brass)
                    Text("1. 同步密钥仅存本机 Keychain，绝不发往服务端。\n2. 覆盖范围：体验与生活朋友圈、多科考试成绩、个人头像与作文记录。\n3. 换设备时输入同一密钥即可自动解密同步；输错密钥会被云端哨兵拦截，绝不覆盖旧数据。")
                        .font(DS.Typography.small)
                        .foregroundStyle(DS.Palette.text3)
                        .lineSpacing(4)
                }
            }
        }
        .onAppear {
            passphrase = E2EEKeychain.load(user: auth.effectiveUser)
        }
    }

    private func saveAndVerify() async {
        let trimmed = passphrase.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        busy = true
        defer { busy = false }
        E2EEKeychain.save(trimmed, user: auth.effectiveUser)
        guard let client = await sync.activeClient() else {
            statusText = "已保存到本机 Keychain（当前未连电脑服务端，连网后自动校验）。"
            return
        }
        do {
            _ = try await E2EEVaultClient.verifyOrInitCanary(client: client, passphrase: trimmed)
            statusText = "密钥校验通过！iPhone 与 Windows 端现在可以端到端加密互通。"
        } catch {
            statusText = "校验未通过：\(error.localizedDescription)"
        }
    }
}
