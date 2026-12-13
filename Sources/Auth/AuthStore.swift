import Foundation
import Combine
import Security
import UIKit

/// 账号会话与头像云端状态的唯一入口。
///
/// 设计约束（与 Windows 端一致）：
/// - 登录签发的 token 与「手填 token」走同一套校验，服务端不区分来源；
/// - 未登录时仍可使用手填 token（老客户端/网页版兼容），只是不显示账号态；
/// - 会话存 Keychain，不写 UserDefaults、不落日志；
/// - 本机存档按账号分区：登录/退出即切换 LocalStore 的空间，匿名空间保留给未登录。
@MainActor
final class AuthStore: ObservableObject {
    struct Session: Codable, Equatable {
        var user: String
        var token: String
    }

    /// 当前登录会话；nil = 未登录。
    @Published private(set) var session: Session?
    /// 设置页手填的 token（兼容老流程），未登录时生效。
    @Published var manualToken: String = "" {
        didSet {
            guard !isLoading else { return }
            tokenStore.save(manualToken)
        }
    }
    /// 云端头像版本；变化时头像按钮重新读本地缓存。
    @Published private(set) var avatarVersion: Int = 0
    /// 服务端判定的管理员身份。仅用于控制入口显隐，真正的权限校验始终在服务端。
    @Published private(set) var isAdmin = false
    @Published private(set) var busy = false
    @Published var lastError: String?
    @Published private(set) var avatarMessage: String?

    private let store: LocalStore
    private weak var sync: SyncEngine?
    private let tokenStore = TokenStore()
    private let defaults = UserDefaults.standard
    private var isLoading = true

    private enum Keys {
        static let avatarVersion = "fx.avatar.version."
        static let currentUser = "fx.currentUser"
    }

    init(store: LocalStore) {
        self.store = store
        manualToken = tokenStore.ensure()
        if let data = KeychainSession.read(),
           let saved = try? JSONDecoder().decode(Session.self, from: data),
           !saved.user.isEmpty, !saved.token.isEmpty {
            session = saved
            avatarVersion = defaults.integer(forKey: Keys.avatarVersion + saved.user)
            // 冷启动直接进入该账号的存档空间；不认领匿名数据，避免覆盖老存档。
            store.activateSpace(LocalStore.accountSpace(saved.user))
            FocusSessionEngine.shared.activateSpace(store.spaceID)
        }
        isLoading = false
    }

    func attach(sync: SyncEngine) {
        self.sync = sync
    }

    // MARK: - 对外状态

    var isSignedIn: Bool { session != nil }
    var accountName: String { session?.user ?? store.user }

    /// 同步用的 user：登录后跟账号，未登录保持老行为（Fxerly）。
    var effectiveUser: String { session?.user ?? store.user }

    /// 同步用的 token：登录后用手机会话 token，否则用设置里手填的 token。
    var effectiveToken: String? {
        if let session { return session.token }
        let trimmed = manualToken.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    // MARK: - 登录 / 注册 / 退出

    func login(username: String, password: String) async {
        await authenticate(registering: false, username: username, password: password, inviteCode: "")
    }

    /// 注册必须带邀请码（服务端强制），缺失/无效会返回 INVITE_*。
    func register(username: String, password: String, inviteCode: String) async {
        await authenticate(registering: true, username: username, password: password, inviteCode: inviteCode)
    }

    private func authenticate(registering: Bool, username: String, password: String, inviteCode: String) async {
        guard !busy else { return }
        let name = username.trimmingCharacters(in: .whitespacesAndNewlines)
        if name.lowercased() != session?.user.lowercased() && store.allTasks().contains(where: { store.timer(for:$0.id).isRunning }) {
            lastError = "请先暂停当前任务再切换账号。"; return
        }
        let invite = inviteCode.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        guard !name.isEmpty, !password.isEmpty else {
            lastError = "用户名和密码都要填。"
            return
        }
        if registering && invite.isEmpty {
            lastError = "注册需要邀请码，请向管理员索取。"
            return
        }
        guard let client = await sync?.authClient() else {
            lastError = "连不上电脑端的服务。先到 设置 → 同步地址 确认电脑在线、地址可达。"
            return
        }
        busy = true
        lastError = nil
        defer { busy = false }
        do {
            let result = registering
                ? try await client.register(username: name, password: password, inviteCode: invite)
                : try await client.login(username: name, password: password)
            guard result.ok, let user = result.user, let token = result.token else {
                lastError = Self.message(for: result)
                return
            }
            apply(session: Session(user: user, token: token))
            let defaults = UserDefaults.standard
            let recent = defaults.stringArray(forKey:"study.login.recent") ?? []
            defaults.set([user] + Array(recent.filter { $0.lowercased() != user.lowercased() }.prefix(3)), forKey:"study.login.recent")
            await refreshAdminStatus()
            await sync?.syncNow(reason: registering ? "register" : "login")
            await refreshAvatar(force: true)
        } catch APIError.unauthorized {
            lastError = registering ? "注册失败，请稍后再试。" : "用户名或密码错误"
        } catch {
            lastError = error.localizedDescription
        }
    }

    /// 退出登录：只清本机会话，不轮换服务端 token，避免把电脑/网页一起踢下线。
    /// 需要全部设备下线时，服务端支持 `/api/auth/logout` 传 `all=true`。
    func logout() {
        guard session != nil else { return }
        session = nil
        KeychainSession.clear()
        avatarVersion = 0
        avatarMessage = nil
        lastError = nil
        isAdmin = false
        activateSpace(forAccount: nil, claiming: false)
        Task { await sync?.syncNow(reason: "logout") }
    }

    /// 冷启动校验登录态：只有服务端明确 401 才清掉，网络不通时保留本地登录态。
    func restoreAndVerify() async {
        guard let session else { return }
        guard let client = await sync?.authClient() else { return }
        do {
            let me = try await client.me()
            if me.code == "UNAUTHORIZED" || (me.ok == false && me.code != nil) {
                clearExpired(session)
            } else {
                await refreshAdminStatus()
            }
        } catch APIError.unauthorized {
            clearExpired(session)
        } catch {
            // 网络抖动不影响本地登录态。
        }
    }

    /// 向服务端确认管理员身份。失败一律按非管理员处理：
    /// 入口隐藏只是体验，真正的权限校验在服务端逐项执行。
    func refreshAdminStatus() async {
        guard let client = await sync?.activeClient() else {
            isAdmin = false
            return
        }
        do {
            let status = try await client.adminStatus()
            isAdmin = status.ok && (status.admin ?? false)
        } catch {
            isAdmin = false
        }
    }

    private func clearExpired(_ expired: Session) {
        guard session == expired else { return }
        session = nil
        KeychainSession.clear()
        avatarVersion = 0
        isAdmin = false
        lastError = "登录态已失效，请重新登录。"
        activateSpace(forAccount: nil, claiming: false)
    }

    private func apply(session newSession: Session) {
        session = newSession
        KeychainSession.save(try? JSONEncoder().encode(newSession))
        avatarVersion = defaults.integer(forKey: Keys.avatarVersion + newSession.user)
        avatarMessage = nil
        lastError = nil
        defaults.set(newSession.user, forKey: Keys.currentUser)
        // 首次登录把当前匿名数据归到该账号名下；已有存档的账号直接装载自己的。
        activateSpace(forAccount: newSession.user, claiming: true)
    }

    /// 切换本地存档分区，并同步收拾上一个空间的残留：
    /// 冲突、专注会话、任务提醒都属于具体账号，不能跟着带到下一个账号。
    private func activateSpace(forAccount account: String?, claiming: Bool) {
        let space = account.map(LocalStore.accountSpace) ?? LocalStore.anonymousSpace
        let outcome = store.activateSpace(space, claimingCurrentData: claiming)
        guard outcome.switched else { return }
        FocusSessionEngine.shared.activateSpace(store.spaceID)
        sync?.resetAfterSpaceSwitch()
        Task {
            await ReminderScheduler.shared.reschedule(store: store)
            ScheduledTaskActivity.shared.reschedule(store: store)
        }
    }

    // MARK: - 头像

    /// 拉取云端头像到本地缓存。force = true 时忽略版本号强制刷新。
    func refreshAvatar(force: Bool = false) async {
        let user = effectiveUser
        guard let client = await sync?.activeClient() else { return }
        do {
            let info = try await client.avatarInfo()
            guard info.ok, info.hasAvatar == true, let version = info.version else { return }
            if !force, version == avatarVersion { return }
            let data = try await client.fetchAvatar()
            guard let image = UIImage(data: data) else { return }
            guard let jpeg = AvatarStore.jpegUnderLimit(image) ?? image.jpegData(compressionQuality: 0.9) else { return }
            AvatarStore.save(jpeg, store: store)
            avatarVersion = version
            defaults.set(version, forKey: Keys.avatarVersion + user)
        } catch {
            // 头像拉取失败不影响浏览与同步。
        }
    }

    /// 本地裁剪完的头像上传到云端。返回 nil 表示成功，否则是人话失败原因。
    func uploadAvatar(_ jpeg: Data) async -> String? {
        let user = effectiveUser
        guard let client = await sync?.activeClient() else {
            return "连不上服务，头像已保存在本机。"
        }
        do {
            let info = try await client.uploadAvatar(jpeg)
            guard info.ok, let version = info.version else {
                return info.error ?? "头像上传失败，已保存在本机。"
            }
            avatarVersion = version
            defaults.set(version, forKey: Keys.avatarVersion + user)
            avatarMessage = "头像已同步到云端"
            return nil
        } catch APIError.unauthorized {
            return "登录态无效：头像已保存在本机，登录或填对 token 后会自动换成云端头像。"
        } catch {
            return "上传失败：\(error.localizedDescription)。头像已保存在本机。"
        }
    }

    func deleteRemoteAvatar() async {
        guard let client = await sync?.activeClient() else { return }
        _ = try? await client.deleteAvatar()
        avatarVersion = 0
        defaults.set(0, forKey: Keys.avatarVersion + effectiveUser)
    }

    func clearAvatarMessage() { avatarMessage = nil }

    private static func message(for result: AuthResult) -> String {
        switch result.code {
        case "INVALID_CREDENTIALS": return "用户名或密码错误"
        case "USER_EXISTS": return "这个名字已经被注册了"
        case "INVITE_REQUIRED": return "注册需要邀请码，请向管理员索取"
        case "INVITE_INVALID": return "邀请码无效，请检查后重试"
        case "INVITE_REVOKED": return "这个邀请码已被管理员吊销"
        case "INVITE_EXPIRED": return "这个邀请码已过期"
        case "INVITE_USED": return "这个邀请码的使用次数已用完"
        case "INVALID_USERNAME": return "用户名 2-20 位，只能用字母、数字、下划线或中文"
        case "WEAK_PASSWORD": return result.error ?? "密码至少 4 位"
        case "BAD_REQUEST": return result.error ?? "请填写用户名和密码"
        case "UNAUTHORIZED": return "登录态已失效，请重新登录"
        default: return result.error ?? result.message ?? "操作失败，请稍后重试"
        }
    }
}

/// 会话的 Keychain 存储（独立于手填 token，互不影响）。
private enum KeychainSession {
    static let service = "asia.fxerly.studyhelper"
    static let account = "auth-session"

    static func read() -> Data? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var item: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess else { return nil }
        return item as? Data
    }

    static func save(_ data: Data?) {
        guard let data else { clear(); return }
        let key: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
        SecItemDelete(key as CFDictionary)
        var add = key
        add[kSecValueData as String] = data
        add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
        SecItemAdd(add as CFDictionary, nil)
    }

    static func clear() {
        let key: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
        SecItemDelete(key as CFDictionary)
    }
}
