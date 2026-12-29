import Foundation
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
    let namespaces: [String: Int]?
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
        case .wrongPassphrase: return "当前密钥未通过校验。请确认两端登录同一账号，并重新输入电脑上正在用的密钥。"
        case .serverUnavailable: return "未连接到同步服务，请联网后重试。"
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

    static func saveVerified(_ passphrase: String, user: String) throws {
        let acct = user.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !acct.isEmpty, !passphrase.isEmpty else { throw E2EEError.missingPassphrase }
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: acct
        ]
        // 首次写入才 Add。更新失败时保留上一次已经验证的值。
        let updates: [String: Any] = [kSecValueData as String: Data(passphrase.utf8)]
        var status = SecItemUpdate(query as CFDictionary, updates as CFDictionary)
        if status == errSecItemNotFound {
            var attrs = query.merging(updates) { _, value in value }
            attrs[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
            status = SecItemAdd(attrs as CFDictionary, nil)
        }
        guard status == errSecSuccess else {
            throw E2EEError.serverMessage("云端已验证，但本机保存失败。请解锁设备后重试。")
        }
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
        guard env.v == 1, env.alg == "AES-256-GCM",
              let ivData = Data(base64Encoded: env.iv), ivData.count == 12,
              let ctAll = Data(base64Encoded: env.ct),
              ctAll.count >= 16 else {
            throw E2EEError.serverMessage("加密记录格式异常，请检查服务端备份。")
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
    func mergingRemote(_ remote: Self) -> Self
}

extension E2EESyncable {
    func mergingRemote(_ remote: Self) -> Self {
        updatedAt > remote.updatedAt ? self : remote
    }
}

enum E2EEVaultClient {
    private static func check(_ envelope: E2EEEnvelope, key: SymmetricKey, aad: String) throws {
        do {
            let data = try E2EECrypto.decrypt(envelope, key: key, aad: aad)
            guard data == Data(E2EECrypto.canaryPlain.utf8) else {
                throw E2EEError.serverMessage("校验记录格式不兼容，请检查同步服务的版本。")
            }
        } catch CryptoKitError.authenticationFailure {
            throw E2EEError.wrongPassphrase
        }
    }

    static func verifyOrInitCanary(client: APIClient, passphrase: String, allowInitialization: Bool = true) async throws -> SymmetricKey {
        let u = client.user.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !u.isEmpty, !passphrase.isEmpty else { throw E2EEError.missingPassphrase }
        let key = try E2EECrypto.deriveKey(passphrase: passphrase, username: u)
        let aad = u.lowercased() + "|meta|canary"
        let data = try await client.getData(path: "api/e2ee/meta", query: [])
        let meta = try JSONDecoder().decode(E2EEMetaResponse.self, from: data)
        guard meta.ok else { throw E2EEError.serverMessage("读取云端校验记录失败，请检查登录状态和网络。") }
        guard meta.salt == nil || meta.salt == "todayos-e2ee-v1:" + u.lowercased(),
              meta.iterations == nil || meta.iterations == 100_000 else {
            throw E2EEError.serverMessage("账号或加密参数不一致，请核对同步服务。")
        }
        if meta.hasCanary == true, let existing = meta.canary {
            try check(existing, key: key, aad: aad)
            return key
        }
        // 接口缺字段、旧库有数据或校验项损坏时均禁止初始化。
        guard meta.hasCanary == false, meta.canary == nil,
              let counts = meta.namespaces, counts.values.allSatisfy({ $0 == 0 }) else {
            throw E2EEError.serverMessage("云端校验记录不完整，已停止写入。请检查服务或备份。")
        }
        guard allowInitialization else {
            throw E2EEError.serverMessage("云端尚无校验记录，请先在同步设置中验证密钥。")
        }
        try Task.checkCancellation()
        let env = try E2EECrypto.encrypt(Data(E2EECrypto.canaryPlain.utf8), key: key, aad: aad)
        let body: [String: Any] = [
            "u": u, "token": client.token ?? "",
            "canary": ["v": env.v, "alg": env.alg, "iv": env.iv, "ct": env.ct]
        ]
        let response = try await client.postData(path: "api/e2ee/meta", body: body, timeout: 15)
        let saved = try JSONDecoder().decode(E2EEMetaResponse.self, from: response)
        guard (saved.ok || saved.code == "CANARY_EXISTS"), let actual = saved.canary else {
            throw E2EEError.serverMessage("云端校验记录尚未确认，请重试。")
        }
        try check(actual, key: key, aad: aad)
        return key
    }

    private static func ledgerRows(_ response: E2EEPullResponse) throws -> [E2EEPushItem] {
        guard response.ok, response.ns == "ledger", let items = response.items,
              response.count == items.count, items.count <= 500,
              Set(items.map(\.id)).count == items.count, items.allSatisfy({ !$0.id.isEmpty && ($0.deleted || $0.env != nil) }) else {
            throw E2EEError.serverMessage("云端账本不完整，已停止同步。请检查连接后重试。")
        }
        return items
    }

    private static func checkedEntry<T: E2EESyncable>(_ row: E2EEPushItem, key: SymmetricKey,
                                                      account: String, type: T.Type) throws -> T {
        guard let env = row.env,
              let plain = try? E2EECrypto.decrypt(env, key: key, aad: "\(account)|ledger|\(row.id)"),
              let value = try? JSONDecoder().decode(T.self, from: plain),
              value.id == row.id, !value.updatedAt.isEmpty else {
            throw E2EEError.serverMessage("密钥校验已通过，但部分云端账目不可读。请检查两端版本与备份。")
        }
        return value
    }

    private static func momentRows<T: E2EESyncable>(
        _ response: E2EEPullResponse, key: SymmetricKey, account: String, type: T.Type
    ) throws -> (rows: [String: T], deleted: Set<String>) {
        guard response.ok, response.ns == "moments", let items = response.items,
              response.count == items.count, items.count <= 500,
              Set(items.map(\.id)).count == items.count else {
            throw E2EEError.serverMessage("动态列表不完整，已停止同步。请检查连接后重试。")
        }
        var rows: [String: T] = [:]
        var deleted = Set<String>()
        let decoder = JSONDecoder()
        for row in items {
            guard !row.id.isEmpty else { throw E2EEError.serverMessage("动态缺少标识。") }
            if row.deleted { deleted.insert(row.id); continue }
            guard let env = row.env,
                  let body = try? E2EECrypto.decrypt(env, key: key, aad: "\(account)|moments|\(row.id)"),
                  let item = try? decoder.decode(T.self, from: body),
                  item.id == row.id, !item.updatedAt.isEmpty else {
                throw E2EEError.serverMessage("有动态或评论无法读取。请核对两端版本后重试。")
            }
            rows[item.id] = item
        }
        return (rows, deleted)
    }

    static func syncNamespace<T: E2EESyncable>(
        _ ns: String,
        localItems: [T],
        client: APIClient,
        passphrase: String,
        stillCurrent: @escaping @MainActor () -> Bool = { true }
    ) async throws -> [T] {
        guard await stillCurrent() else { throw CancellationError() }
        let key = try await verifyOrInitCanary(client: client, passphrase: passphrase, allowInitialization: false)
        let uLower = client.user.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()

        var toSend = localItems
        var expected = Set<String>()
        if ns == "moments" {
            // 星标更新了整帖时间戳。先读同帖的远端追评，防止离线修改把新评论盖掉。
            let before = try await client.getData(path: "api/e2ee/pull", query: [URLQueryItem(name: "ns", value: ns)])
            let remote = try momentRows(JSONDecoder().decode(E2EEPullResponse.self, from: before),
                                        key: key, account: uLower, type: T.self)
            let localIDs = Set(localItems.map(\.id))
            expected = localIDs.union(remote.rows.keys).union(remote.deleted)
            guard localIDs.count == localItems.count, expected.count <= 500 else {
                throw E2EEError.serverMessage("动态重复或合并后超过 500 条。本机内容已保留。")
            }
            toSend = localItems.compactMap { item in
                if remote.deleted.contains(item.id) { return nil }
                guard let other = remote.rows[item.id] else { return item }
                let combined = item.mergingRemote(other)
                return combined.updatedAt == other.updatedAt ? nil : combined
            }
            try Task.checkCancellation()
            guard await stillCurrent() else { throw CancellationError() }
        }

        // 1. 加密推送本地条目
        var pushArr: [[String: Any]] = []
        let encoder = JSONEncoder()
        for item in toSend {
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
            let rows = try ledgerRows(remote)
            let localIDs = Set(localItems.map(\.id))
            expected = localIDs.union(rows.map(\.id))
            guard localIDs.count == localItems.count, expected.count <= 500 else {
                throw E2EEError.serverMessage("账目重复或合并后超过 500 条，已停止同步并保留本机账本")
            }
            // 先逐条确认旧库可读，再允许上传。换密钥后，旧请求不能覆盖新记录。
            for row in rows where !row.deleted {
                _ = try checkedEntry(row, key: key, account: uLower, type: T.self)
            }
            try Task.checkCancellation()
            guard await stillCurrent() else { throw CancellationError() }
        }
        if ns == "moments" || ns == "handoff_v2" {
            try Task.checkCancellation()
            guard await stillCurrent() else { throw CancellationError() }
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

        if ns == "ledger" {
            let received = try ledgerRows(pullRes)
            guard expected.isSubset(of: Set(received.map(\.id))) else {
                throw E2EEError.serverMessage("云端尚未确认全部账目，稍后请重新同步。")
            }
            guard await stillCurrent() else { throw CancellationError() }
        }
        if ns == "moments" {
            let remote = try momentRows(pullRes, key: key, account: uLower, type: T.self)
            guard expected.isSubset(of: Set(remote.rows.keys).union(remote.deleted)) else {
                throw E2EEError.serverMessage("云端尚未确认全部动态，请重新同步。")
            }
            try Task.checkCancellation()
            guard await stillCurrent() else { throw CancellationError() }
            var result = remote.rows
            for item in toSend {
                if let other = remote.rows[item.id] { result[item.id] = item.mergingRemote(other) }
            }
            return result.values.sorted { $0.updatedAt > $1.updatedAt }
        }
        if ns == "handoff_v2" {
            guard await stillCurrent() else { throw CancellationError() }
            guard pullRes.ns == ns, let remote = pullRes.items, pullRes.count == remote.count,
                  remote.count <= 500, Set(remote.map(\.id)).count == remote.count,
                  !remote.contains(where: { $0.id.hasPrefix("memo.") && !$0.deleted && $0.env == nil })
            else { throw E2EEError.serverMessage("接力数据不完整，请核对服务版本。") }
            for item in toSend where item.id.hasPrefix("notice.") || item.id.hasPrefix("memo.") {
                guard remote.contains(where: { $0.id == item.id && !$0.deleted && $0.env != nil && $0.updatedAt == item.updatedAt })
                else { throw E2EEError.serverMessage("云端尚未确认写入，请刷新。") }
            }
        }
        var merged: [String: T] = [:]
        for item in localItems { merged[item.id] = item }
        let decoder = JSONDecoder()
        for r in (pullRes.items ?? []) {
            if r.deleted {
                merged.removeValue(forKey: r.id)
                continue
            }
            if ns == "ledger" {
                let entry = try checkedEntry(r, key: key, account: uLower, type: T.self)
                if let original = merged[entry.id], original.updatedAt > entry.updatedAt {
                    throw E2EEError.serverMessage("云端仍是旧版本，请稍后重新同步。")
                }
                merged[entry.id] = entry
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
            } else if ns == "handoff_v2", r.id.hasPrefix("notice.") || r.id.hasPrefix("memo.") {
                throw E2EEError.serverMessage("双端消息或备忘录无法读取，请核对同步设置。")
            } else if ns == "handoff_v2", r.id.hasPrefix("habits.") {
                throw E2EEError.serverMessage("习惯库未能解密，请核对同步密钥。")
            }
        }
        return merged.values.sorted { $0.updatedAt > $1.updatedAt }
    }
}
