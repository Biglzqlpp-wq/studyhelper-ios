import Foundation
import Security

/// 同步 token 的 Keychain 存储。
/// - 64 位 hex（32 字节随机数），只在 App 与 Windows 端配置之间共享；
/// - `AfterFirstUnlock`：设备重启后第一次解锁前不读，之后可后台补发；
/// - 不写 UserDefaults、不进日志、不导出。
struct TokenStore {
    private let service = "asia.fxerly.studyhelper"
    private let account = "api-token"

    func read() -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var item: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess,
              let data = item as? Data,
              let token = String(data: data, encoding: .utf8),
              !token.isEmpty else { return nil }
        return token
    }

    func save(_ token: String) {
        let key: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
        SecItemDelete(key as CFDictionary)
        guard !token.isEmpty, let data = token.data(using: .utf8) else { return }
        var add = key
        add[kSecValueData as String] = data
        add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
        SecItemAdd(add as CFDictionary, nil)
    }

    /// 首次启动生成；已存在则原样返回。
    func ensure() -> String {
        if let existing = read() { return existing }
        let token = Self.randomHex(byteCount: 32)
        save(token)
        return token
    }

    static func randomHex(byteCount: Int) -> String {
        var bytes = [UInt8](repeating: 0, count: byteCount)
        if SecRandomCopyBytes(kSecRandomDefault, byteCount, &bytes) != errSecSuccess {
            bytes = (0..<byteCount).map { _ in UInt8.random(in: 0...255) }
        }
        return bytes.map { String(format: "%02x", $0) }.joined()
    }
}
