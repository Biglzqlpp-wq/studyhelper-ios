import SwiftUI
import Security
import CoreImage.CIFilterBuiltins

// MARK: - B 站原生账号登录与 Keychain 会话管理（官方二维码扫码登录，解锁 1080P+ / 个性化推荐 / 原生点赞）

struct BiliSessionCredentials: Codable, Sendable {
    let sessdata: String
    let biliJct: String
    let dedeUserID: String
    var username: String
    var faceURL: String
    var isVIP: Bool

    var cookieHeader: String {
        var parts: [String] = []
        if !sessdata.isEmpty { parts.append("SESSDATA=\(sessdata)") }
        if !biliJct.isEmpty { parts.append("bili_jct=\(biliJct)") }
        if !dedeUserID.isEmpty { parts.append("DedeUserID=\(dedeUserID)") }
        return parts.joined(separator: "; ")
    }
}

@MainActor
final class BiliAuthStore: ObservableObject {
    static let shared = BiliAuthStore()

    @Published private(set) var credentials: BiliSessionCredentials?
    @Published private(set) var coinCount: Double = 0
    @Published private(set) var level: Int = 0
    @Published private(set) var savedAccounts: [BiliSessionCredentials] = []
    @Published var qrImage: UIImage?
    @Published var qrStatusText: String = "点击生成 B 站登录二维码"
    @Published var qrURLString: String = ""
    @Published var isPolling: Bool = false

    private var activeSpace: String = "default"
    private var pollTask: Task<Void, Never>?

    private static let serviceName = "asia.fxerly.studyhelper.bili.auth.v1"
    private static let ua = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Safari/605.1.15"

    private static let session: URLSession = {
        let cfg = URLSessionConfiguration.ephemeral
        cfg.httpCookieStorage = nil
        cfg.urlCache = nil
        cfg.timeoutIntervalForRequest = 12
        return URLSession(configuration: cfg)
    }()

    var isLoggedIn: Bool { !(credentials?.sessdata.isEmpty ?? true) }
    var username: String { credentials?.username.isEmpty == false ? (credentials?.username ?? "B 站用户") : "未登录" }
    var cookieHeader: String { credentials?.cookieHeader ?? "" }

    private init() {
        load(spaceID: "default")
    }

    func activate(spaceID: String) {
        let key = spaceID.isEmpty ? "default" : spaceID
        if key != activeSpace {
            activeSpace = key
            load(spaceID: key)
        }
        loadAccountPool()
        Task { await refreshNavMeta() }
    }

    func switchAccount(to target: BiliSessionCredentials) {
        credentials = target
        saveKeychain(target, account: activeSpace)
        Task { await refreshNavMeta() }
    }

    func refreshNavMeta() async {
        guard isLoggedIn else { return }
        if let meta = await Self.fetchNavMeta(cookie: cookieHeader) {
            coinCount = meta.coins
            level = meta.level
            if var c = credentials {
                c.username = meta.name
                c.faceURL = meta.face
                c.isVIP = meta.vip
                credentials = c
                saveKeychain(c, account: activeSpace)
                upsertAccountPool(c)
            }
        }
    }

    private func loadAccountPool() {
        if let d = UserDefaults.standard.data(forKey: "todayos.bili.accountPool.v1"),
           let arr = try? JSONDecoder().decode([BiliSessionCredentials].self, from: d) {
            savedAccounts = arr
        }
    }

    private func upsertAccountPool(_ c: BiliSessionCredentials) {
        guard !c.dedeUserID.isEmpty else { return }
        savedAccounts.removeAll { $0.dedeUserID == c.dedeUserID }
        savedAccounts.insert(c, at: 0)
        if savedAccounts.count > 5 { savedAccounts = Array(savedAccounts.prefix(5)) }
        if let d = try? JSONEncoder().encode(savedAccounts) {
            UserDefaults.standard.set(d, forKey: "todayos.bili.accountPool.v1")
        }
    }

    func logout() {
        stopQRLogin()
        credentials = nil
        deleteKeychain(account: activeSpace)
    }

    func stopQRLogin() {
        pollTask?.cancel()
        pollTask = nil
        isPolling = false
    }

    /// 启动官方二维码登录流程
    func startQRLogin() {
        stopQRLogin()
        qrImage = nil
        qrStatusText = "正在向 B 站申请安全登录二维码…"
        isPolling = true

        pollTask = Task {
            guard let url = URL(string: "https://passport.bilibili.com/x/passport-login/web/qrcode/generate") else { return }
            var req = URLRequest(url: url)
            req.setValue(Self.ua, forHTTPHeaderField: "User-Agent")
            do {
                let (data, _) = try await Self.session.data(for: req)
                guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                      let d = root["data"] as? [String: Any],
                      let qrURL = d["url"] as? String,
                      let qrKey = d["qrcode_key"] as? String else {
                    qrStatusText = "二维码生成失败，请检查网络后重试"
                    isPolling = false
                    return
                }
                qrURLString = qrURL
                qrImage = Self.makeQRCode(from: qrURL)
                qrStatusText = "请用 B 站 App 扫一扫（或截屏后打开 B 站相册识别）"

                // 轮询登录状态（最长 180 秒）
                for _ in 0..<90 {
                    if Task.isCancelled { return }
                    try await Task.sleep(for: .seconds(2))
                    guard let pollURL = URL(string: "https://passport.bilibili.com/x/passport-login/web/qrcode/poll?qrcode_key=\(qrKey)") else { break }
                    var preq = URLRequest(url: pollURL)
                    preq.setValue(Self.ua, forHTTPHeaderField: "User-Agent")
                    let (pdata, presp) = try await Self.session.data(for: preq)
                    guard let proot = try? JSONSerialization.jsonObject(with: pdata) as? [String: Any],
                          let pd = proot["data"] as? [String: Any],
                          let code = pd["code"] as? Int else { continue }

                    switch code {
                    case 0:
                        // 登录成功，解析 Cookie / URL 参数
                        let cbURL = (pd["url"] as? String) ?? ""
                        var sess = Self.extractQueryParam("SESSDATA", from: cbURL) ?? ""
                        var jct = Self.extractQueryParam("bili_jct", from: cbURL) ?? ""
                        var uid = Self.extractQueryParam("DedeUserID", from: cbURL) ?? ""

                        if let http = presp as? HTTPURLResponse,
                           let setCookie = http.value(forHTTPHeaderField: "Set-Cookie") {
                            if sess.isEmpty { sess = Self.extractCookie("SESSDATA", from: setCookie) ?? "" }
                            if jct.isEmpty { jct = Self.extractCookie("bili_jct", from: setCookie) ?? "" }
                            if uid.isEmpty { uid = Self.extractCookie("DedeUserID", from: setCookie) ?? "" }
                        }

                        var creds = BiliSessionCredentials(
                            sessdata: sess, biliJct: jct, dedeUserID: uid,
                            username: "B 站用户", faceURL: "", isVIP: false
                        )
                        if let profile = await Self.fetchNavProfile(cookie: creds.cookieHeader) {
                            creds.username = profile.name
                            creds.faceURL = profile.face
                            creds.isVIP = profile.vip
                        }
                        self.credentials = creds
                        self.saveKeychain(creds, account: self.activeSpace)
                        self.qrStatusText = "登录成功：\(creds.username)"
                        self.isPolling = false
                        return
                    case 86090:
                        qrStatusText = "已扫码，请在 B 站 App 点击「确认登录」"
                    case 86038:
                        qrStatusText = "二维码已过期，请点击刷新"
                        isPolling = false
                        return
                    default:
                        break
                    }
                }
                qrStatusText = "扫码超时，请点击重新生成"
                isPolling = false
            } catch {
                if !Task.isCancelled {
                    qrStatusText = "网络波动：\(error.localizedDescription)"
                    isPolling = false
                }
            }
        }
    }

    /// 登录后原生一键点赞
    func likeVideo(bvid: String) async -> Bool {
        guard let creds = credentials, !creds.sessdata.isEmpty, !creds.biliJct.isEmpty,
              let url = URL(string: "https://api.bilibili.com/x/web-interface/archive/like") else { return false }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue(Self.ua, forHTTPHeaderField: "User-Agent")
        req.setValue("https://www.bilibili.com/", forHTTPHeaderField: "Referer")
        req.setValue(creds.cookieHeader, forHTTPHeaderField: "Cookie")
        req.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        req.httpBody = "bvid=\(bvid)&like=1&csrf=\(creds.biliJct)".data(using: .utf8)
        do {
            let (data, _) = try await Self.session.data(for: req)
            if let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               let code = root["code"] as? Int {
                return code == 0 || code == 65006
            }
        } catch {}
        return false
    }

    /// 登录后原生投币（默认投 1 枚）
    func coinVideo(bvid: String) async -> Bool {
        guard let creds = credentials, !creds.sessdata.isEmpty, !creds.biliJct.isEmpty,
              let url = URL(string: "https://api.bilibili.com/x/web-interface/coin/add") else { return false }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue(Self.ua, forHTTPHeaderField: "User-Agent")
        req.setValue("https://www.bilibili.com/", forHTTPHeaderField: "Referer")
        req.setValue(creds.cookieHeader, forHTTPHeaderField: "Cookie")
        req.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        req.httpBody = "bvid=\(bvid)&multiply=1&select_like=1&csrf=\(creds.biliJct)".data(using: .utf8)
        do {
            let (data, _) = try await Self.session.data(for: req)
            if let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               let code = root["code"] as? Int {
                return code == 0 || code == 34005
            }
        } catch {}
        return false
    }

    /// 登录后原生加入稍后再看（收藏夹快捷同步）
    func addToWatchLater(bvid: String) async -> Bool {
        guard let creds = credentials, !creds.sessdata.isEmpty, !creds.biliJct.isEmpty,
              let url = URL(string: "https://api.bilibili.com/x/v2/history/toview/add") else { return false }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue(Self.ua, forHTTPHeaderField: "User-Agent")
        req.setValue("https://www.bilibili.com/", forHTTPHeaderField: "Referer")
        req.setValue(creds.cookieHeader, forHTTPHeaderField: "Cookie")
        req.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        req.httpBody = "bvid=\(bvid)&csrf=\(creds.biliJct)".data(using: .utf8)
        do {
            let (data, _) = try await Self.session.data(for: req)
            if let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               let code = root["code"] as? Int {
                return code == 0
            }
        } catch {}
        return false
    }

    /// 登录后原生发表视频评论
    func postComment(aid: Int64, message: String) async -> Bool {
        let clean = message.trimmingCharacters(in: .whitespacesAndNewlines)
        guard aid > 0, !clean.isEmpty,
              let creds = credentials, !creds.sessdata.isEmpty, !creds.biliJct.isEmpty,
              let url = URL(string: "https://api.bilibili.com/x/v2/reply/add"),
              let encoded = clean.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) else { return false }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue(Self.ua, forHTTPHeaderField: "User-Agent")
        req.setValue("https://www.bilibili.com/", forHTTPHeaderField: "Referer")
        req.setValue(creds.cookieHeader, forHTTPHeaderField: "Cookie")
        req.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        req.httpBody = "type=1&oid=\(aid)&message=\(encoded)&plat=1&csrf=\(creds.biliJct)".data(using: .utf8)
        do {
            let (data, _) = try await Self.session.data(for: req)
            if let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               let code = root["code"] as? Int {
                return code == 0
            }
        } catch {}
        return false
    }

    private static func fetchNavProfile(cookie: String) async -> (name: String, face: String, vip: Bool)? {
        guard let meta = await fetchNavMeta(cookie: cookie) else { return nil }
        return (meta.name, meta.face, meta.vip)
    }

    private static func fetchNavMeta(cookie: String) async -> (name: String, face: String, vip: Bool, coins: Double, level: Int)? {
        guard let url = URL(string: "https://api.bilibili.com/x/web-interface/nav") else { return nil }
        var req = URLRequest(url: url)
        req.setValue(ua, forHTTPHeaderField: "User-Agent")
        req.setValue("https://www.bilibili.com/", forHTTPHeaderField: "Referer")
        req.setValue(cookie, forHTTPHeaderField: "Cookie")
        do {
            let (data, _) = try await session.data(for: req)
            guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let d = root["data"] as? [String: Any] else { return nil }
            let uname = (d["uname"] as? String) ?? "B 站用户"
            let face = ((d["face"] as? String) ?? "").replacingOccurrences(of: "http://", with: "https://")
            let vipStatus = (d["vipStatus"] as? Int ?? 0) == 1
            let coins = (d["money"] as? Double) ?? Double(d["money"] as? Int ?? 0)
            let lvInfo = d["level_info"] as? [String: Any]
            let lv = (lvInfo?["current_level"] as? Int) ?? 0
            return (uname, face, vipStatus, coins, lv)
        } catch {
            return nil
        }
    }

    private static func extractQueryParam(_ name: String, from urlString: String) -> String? {
        guard let comps = URLComponents(string: urlString) else { return nil }
        return comps.queryItems?.first(where: { $0.name == name })?.value
    }

    private static func extractCookie(_ name: String, from header: String) -> String? {
        let pattern = "(?:^|[,;\\s])\(name)=([^;\\s,]+)"
        guard let re = try? NSRegularExpression(pattern: pattern),
              let m = re.firstMatch(in: header, range: NSRange(location: 0, length: (header as NSString).length)),
              m.range(at: 1).location != NSNotFound else { return nil }
        return (header as NSString).substring(with: m.range(at: 1))
    }

    private static func makeQRCode(from string: String) -> UIImage? {
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(string.utf8)
        filter.correctionLevel = "M"
        guard let output = filter.outputImage else { return nil }
        let scaled = output.transformed(by: CGAffineTransform(scaleX: 8, y: 8))
        let ctx = CIContext()
        guard let cg = ctx.createCGImage(scaled, from: scaled.extent) else { return nil }
        return UIImage(cgImage: cg)
    }

    // MARK: - Keychain 持久化（按账号隔离，绝不落明文文件）

    private func load(spaceID: String) {
        let q: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: Self.serviceName,
            kSecAttrAccount as String: spaceID,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var item: CFTypeRef?
        let status = SecItemCopyMatching(q as CFDictionary, &item)
        if status == errSecSuccess, let data = item as? Data,
           let decoded = try? JSONDecoder().decode(BiliSessionCredentials.self, from: data) {
            credentials = decoded
        } else {
            credentials = nil
        }
    }

    private func saveKeychain(_ creds: BiliSessionCredentials, account: String) {
        guard let data = try? JSONEncoder().encode(creds) else { return }
        deleteKeychain(account: account)
        let q: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: Self.serviceName,
            kSecAttrAccount as String: account,
            kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        ]
        SecItemAdd(q as CFDictionary, nil)
    }

    private func deleteKeychain(account: String) {
        let q: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: Self.serviceName,
            kSecAttrAccount as String: account
        ]
        SecItemDelete(q as CFDictionary)
    }
}

// MARK: - B 站官方扫码登录弹窗

struct BiliQRLoginSheet: View {
    @ObservedObject private var auth = BiliAuthStore.shared
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            VStack(spacing: DS.Spacing.lg) {
                if auth.isLoggedIn {
                    VStack(spacing: DS.Spacing.control) {
                        Image(systemName: "checkmark.seal.fill")
                            .font(.system(size: 46))
                            .foregroundStyle(DS.Palette.success)
                        Text("已登录 B 站：\(auth.username)")
                            .font(.headline)
                            .foregroundStyle(DS.Palette.text1)
                        Text("原生播放器已自动解锁 1080P+ 高码率、个性化推荐与一键点赞。")
                            .font(.caption)
                            .foregroundStyle(DS.Palette.text3)
                            .multilineTextAlignment(.center)

                        Button(role: .destructive) {
                            auth.logout()
                        } label: {
                            Text("退出当前 B 站账号")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(LSButtonStyle(kind: .danger))
                        .padding(.top, DS.Spacing.sm)
                    }
                    .padding(DS.Layout.section)
                } else {
                    Text("B 站官方安全扫码登录")
                        .font(.headline)
                        .foregroundStyle(DS.Palette.text1)

                    if let qr = auth.qrImage {
                        Image(uiImage: qr)
                            .interpolation(.none)
                            .resizable()
                            .scaledToFit()
                            .frame(width: 210, height: 210)
                            .padding(DS.Spacing.md)
                            .background(Color.white)
                            .overlay(Rectangle().stroke(DS.Palette.brass, lineWidth: 1.5))
                    } else {
                        ZStack {
                            DS.Palette.card3
                            ProgressView().tint(DS.Palette.brass)
                        }
                        .frame(width: 210, height: 210)
                    }

                    Text(auth.qrStatusText)
                        .font(.caption.weight(.medium))
                        .foregroundStyle(DS.Palette.brass)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, DS.Spacing.airy)

                    HStack(spacing: DS.Spacing.control) {
                        Button {
                            auth.startQRLogin()
                        } label: {
                            Label("刷新二维码", systemImage: "arrow.clockwise")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(LSButtonStyle(kind: .ghost))

                        if let appURL = URL(string: "bilibili://") {
                            Link(destination: appURL) {
                                Label("打开 B 站 App", systemImage: "arrow.up.right.square")
                                    .font(.caption.weight(.bold))
                                    .foregroundStyle(.black)
                                    .frame(maxWidth: .infinity, minHeight: 42)
                                    .background(DS.Palette.brass)
                            }
                        }
                    }
                    .padding(.horizontal, DS.Spacing.airy)
                }
                Spacer()
            }
            .padding(.top, 28)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(DS.Palette.canvas.ignoresSafeArea())
            .navigationTitle("B 站账号登录")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("完成") {
                        auth.stopQRLogin()
                        dismiss()
                    }
                }
            }
            .onAppear {
                if !auth.isLoggedIn { auth.startQRLogin() }
            }
            .onDisappear {
                auth.stopQRLogin()
            }
        }
    }
}
