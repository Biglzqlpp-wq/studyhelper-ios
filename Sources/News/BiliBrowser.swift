import SwiftUI
import WebKit
import CryptoKit

enum BiliLink {
    static let home = URL(string: "https://m.bilibili.com/")!
    static let feed = URL(string: "https://t.bilibili.com/")!
    static let profile = URL(string: "https://m.bilibili.com/space")!
    static let login = URL(string: "https://passport.bilibili.com/login")!
    static let watchLater = URL(string: "https://www.bilibili.com/watchlater/list")!
    static let history = URL(string: "https://www.bilibili.com/account/history")!

    static func allows(_ url: URL) -> Bool {
        guard url.scheme?.lowercased() == "https", url.user == nil, url.password == nil,
              url.port == nil || url.port == 443, let host = url.host?.lowercased() else { return false }
        return host == "bilibili.com" || host.hasSuffix(".bilibili.com") || host == "b23.tv"
    }

    static func video(_ bv: String, page: Int = 1) -> URL {
        let url = home.appendingPathComponent("video").appendingPathComponent(bv)
        return page == 1 ? url : url.appending(queryItems: [URLQueryItem(name: "p", value: String(page))])
    }

    static func player(_ bv: String, page: Int = 1) -> URL {
        URL(string: "https://player.bilibili.com/player.html")!.appending(queryItems: [
            URLQueryItem(name: "bvid", value: bv), URLQueryItem(name: "p", value: String(page)),
            URLQueryItem(name: "autoplay", value: "0")
        ])
    }

    static func destination(for text: String) -> URL? {
        let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty, value.utf8.count <= 4096 else { return nil }
        // 不把粘贴的外站 URL、分享参数或登录凭据当成搜索词。
        if let range = value.range(of: #"(?i)https?://[^\s，。！？、【】「」<>"]+"#, options: .regularExpression) {
            guard let url = URL(string: String(value[range])), allows(url) else { return nil }
            if let clip = BiliClip(url, title: nil) { return clip.player }
            if url.host == "b23.tv", url.path.split(separator: "/").count == 1 {
                return URL(string: "https://b23.tv/")!.appendingPathComponent(url.lastPathComponent)
            }
            guard ["www.bilibili.com", "m.bilibili.com"].contains(url.host ?? ""),
                  url.path.hasPrefix("/bangumi/play/") || url.path.hasPrefix("/video/") else { return nil }
            return home.appendingPathComponent(url.path)
        }
        guard !value.contains("://"), !value.contains("="), value.count <= 128 else { return nil }
        if let bv = KnowledgeBV.normalize(value) { return player(bv) }
        return home.appendingPathComponent("search").appending(queryItems: [URLQueryItem(name: "keyword", value: value)])
    }
}

struct BiliClip: Identifiable, Codable {
    let bv: String
    let page: Int
    let title: String
    var id: String { "\(bv)-\(page)" }
    var url: URL { BiliLink.video(bv, page: page) }
    var player: URL { BiliLink.player(bv, page: page) }

    init?(_ url: URL?, title: String?) {
        guard let url, BiliLink.allows(url) else { return nil }
        let query = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        let parts = url.path.split(separator: "/")
        let raw: String
        if url.host == "player.bilibili.com", url.path == "/player.html" {
            raw = query.first { $0.name == "bvid" }?.value ?? ""
        } else if ["m.bilibili.com", "www.bilibili.com"].contains(url.host ?? ""),
                  parts.count == 2, parts[0] == "video" {
            raw = String(parts[1])
        } else { return nil }
        guard let code = KnowledgeBV.normalize(raw), code == raw else { return nil }
        bv = code
        let part = query.first { $0.name == "p" }?.value
        page = max(1, Int(part ?? "") ?? 1)
        let name = (title ?? "").replacingOccurrences(of: "_哔哩哔哩_bilibili", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        self.title = name.isEmpty || name.contains("External Player") ? code : String(name.prefix(96))
    }
}

@MainActor
final class BiliBrowser: NSObject, ObservableObject, WKNavigationDelegate, WKUIDelegate {
    let space: String
    let web: WKWebView
    let start: URL
    @Published private(set) var saved: [BiliClip] = []
    @Published private(set) var problem: String?
    @Published private(set) var clearing = false
    @Published private(set) var desktop = false
    private let listKey: String?
    var isTemporary: Bool { listKey == nil }
    private var retryURL: URL
    private var closed = false

    init(space: String, start: URL) {
        self.space = space
        self.start = BiliLink.allows(start) ? start : BiliLink.home
        retryURL = self.start
        let config = WKWebViewConfiguration()
        config.allowsInlineMediaPlayback = true
        config.allowsPictureInPictureMediaPlayback = true
        config.allowsAirPlayForMediaPlayback = true
        // Cookie 全由 WebKit 管理。学习账号只决定使用哪个本机网站数据分区。
        if space == LocalStore.anonymousSpace || space.isEmpty {
            config.websiteDataStore = .nonPersistent()
            listKey = nil
        } else {
            let token = SHA256.hash(data: Data(("todayos.bili.v1." + space).utf8))
                .map { String(format: "%02x", $0) }.joined()
            let key = "todayos.bili.profile." + token
            let identifier = UserDefaults.standard.string(forKey: key).flatMap(UUID.init(uuidString:)) ?? UUID()
            UserDefaults.standard.set(identifier.uuidString, forKey: key)
            config.websiteDataStore = WKWebsiteDataStore(forIdentifier: identifier)
            listKey = "todayos.bili.saved." + token
        }
        web = WKWebView(frame: .zero, configuration: config)
        super.init()
        if let listKey, let data = UserDefaults.standard.data(forKey: listKey),
           let clips = try? JSONDecoder().decode([BiliClip].self, from: data) { saved = clips }
        web.allowsBackForwardNavigationGestures = true
        web.navigationDelegate = self
        web.uiDelegate = self
    }

    func toggle(_ clip: BiliClip) {
        if saved.contains(where: { $0.id == clip.id }) { saved.removeAll { $0.id == clip.id } }
        else { saved.insert(clip, at: 0) }
        if let listKey, let data = try? JSONEncoder().encode(saved) {
            UserDefaults.standard.set(data, forKey: listKey)
        }
    }

    func open(_ url: URL) {
        guard !closed, !clearing, BiliLink.allows(url) else { return }
        problem = nil
        retryURL = url
        web.load(URLRequest(url: url))
    }

    func refresh() {
        if problem != nil || web.url == nil { open(retryURL) }
        else { web.reload() }
    }

    func switchMode() {
        desktop.toggle()
        guard let url = web.url, BiliLink.allows(url),
              var parts = URLComponents(url: url, resolvingAgainstBaseURL: false) else { refresh(); return }
        if let host = parts.host, ["m.bilibili.com", "www.bilibili.com"].contains(host),
           parts.path.hasPrefix("/video/") || ["", "/"].contains(parts.path) {
            parts.host = desktop ? "www.bilibili.com" : "m.bilibili.com"
        }
        open(parts.url ?? url)
    }

    func close() {
        closed = true
        web.pauseAllMediaPlayback(completionHandler: nil)
        web.stopLoading()
        web.navigationDelegate = nil
        web.uiDelegate = nil
    }

    func clearLogin(onCleared: @escaping () -> Void) {
        guard !clearing else { return }
        clearing = true
        web.pauseAllMediaPlayback(completionHandler: nil)
        web.stopLoading()
        web.configuration.websiteDataStore.removeData(ofTypes: WKWebsiteDataStore.allWebsiteDataTypes(),
                                                        modifiedSince: .distantPast) { [weak self] in
            guard let self else { return }
            self.clearing = false
            onCleared()
        }
    }

    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction, preferences: WKWebpagePreferences,
                 decisionHandler: @escaping @MainActor @Sendable (WKNavigationActionPolicy, WKWebpagePreferences) -> Void) {
        let main = action.targetFrame?.isMainFrame != false
        guard !closed, !clearing, let url = action.request.url,
              main ? BiliLink.allows(url) : ["https", "about", "blob", "data"].contains(url.scheme ?? "") else {
            decisionHandler(.cancel, preferences)
            return
        }
        if main {
            // 用户点击站内 BV 卡片时在当前视图进入播放器，网页详情仍可从顶栏访问。
            if action.navigationType == .linkActivated, url.host != "player.bilibili.com",
               let clip = BiliClip(url, title: nil) {
                decisionHandler(.cancel, preferences)
                open(clip.player)
                return
            }
            preferences.preferredContentMode = desktop ? .desktop : .mobile
            if action.request.httpMethod == "GET" { retryURL = url }
        }
        decisionHandler(.allow, preferences)
    }

    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
                 for action: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        if action.targetFrame == nil, let url = action.request.url, BiliLink.allows(url) {
            webView.load(action.request)
        }
        return nil
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) { problem = nil }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) { failed(error) }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        failed(error)
    }

    private func failed(_ error: Error) {
        let e = error as NSError
        guard !closed, !clearing, !(e.domain == NSURLErrorDomain && e.code == NSURLErrorCancelled),
              !(e.domain == "WebKitErrorDomain" && e.code == 102) else { return }
        problem = "页面未载入，请检查网络后重试。"
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) { problem = "播放页已中断，请重新加载。" }
}
