import SwiftUI

// MARK: - 原生排版 B 站数据模型与公开接口客户端

struct BiliFeedVideo: Identifiable, Codable, Sendable, Hashable {
    let bvid: String
    let title: String
    let coverURL: URL?
    let author: String
    let durationSec: Int
    let views: Int
    let likes: Int
    let tag: String

    var id: String { bvid }

    var videoURL: URL {
        URL(string: "https://m.bilibili.com/video/\(bvid)") ?? BiliLink.home
    }

    var durationText: String {
        let m = durationSec / 60
        let s = durationSec % 60
        if m >= 60 {
            return String(format: "%d:%02d:%02d", m / 60, m % 60, s)
        }
        return String(format: "%02d:%02d", m, s)
    }

    var viewsText: String {
        if views >= 10000 {
            return String(format: "%.1f万", Double(views) / 10000.0)
        }
        return "\(views)"
    }

    var likesText: String {
        if likes >= 10000 {
            return String(format: "%.1f万", Double(likes) / 10000.0)
        }
        return "\(likes)"
    }
}

enum BiliFeedChannel: String, CaseIterable, Identifiable {
    case recommended = "个性推荐"
    case popular = "热门精选"
    case ranking = "全站排行"
    case watchLater = "稍后再看"
    case history = "观看历史"
    case study = "知识精选"
    case official = "动态/官网"
    var id: String { rawValue }
}

@MainActor
final class BiliNativeStore: ObservableObject {
    static let shared = BiliNativeStore()
    @Published private(set) var feeds: [BiliFeedChannel: [BiliFeedVideo]] = [:]
    @Published private(set) var loading: Set<BiliFeedChannel> = []
    @Published private(set) var errorMessage: String?

    private let cacheURL = URL.cachesDirectory.appendingPathComponent("study-bili-native-v1.json")
    private var lastFetch: [BiliFeedChannel: Date] = [:]
    private var freshIdx: Int = 1

    private static let safariUA = "Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Mobile/15E148 Safari/604.1"

    private static let session: URLSession = {
        let cfg = URLSessionConfiguration.ephemeral
        cfg.httpCookieStorage = nil
        cfg.urlCache = nil
        cfg.timeoutIntervalForRequest = 12
        cfg.timeoutIntervalForResource = 20
        return URLSession(configuration: cfg)
    }()

    private init() {
        if let data = try? Data(contentsOf: cacheURL),
           let saved = try? JSONDecoder().decode([String: [BiliFeedVideo]].self, from: data) {
            for (k, v) in saved {
                if let ch = BiliFeedChannel(rawValue: k) {
                    feeds[ch] = v
                }
            }
        }
    }

    func refresh(_ channel: BiliFeedChannel, manual: Bool = false) async {
        guard channel != .official else { return }
        guard !loading.contains(channel) else { return }
        let now = Date()
        if !manual, let last = lastFetch[channel], now.timeIntervalSince(last) < 180,
           !(feeds[channel]?.isEmpty ?? true) {
            return
        }
        loading.insert(channel)
        lastFetch[channel] = now
        errorMessage = nil
        defer { loading.remove(channel) }

        let urlStr: String
        switch channel {
        case .recommended:
            if manual { freshIdx += 1 }
            urlStr = "https://api.bilibili.com/x/web-interface/index/top/feed/rcmd?ps=20&fresh_idx=\(freshIdx)&fresh_type=4"
        case .popular:
            urlStr = "https://api.bilibili.com/x/web-interface/popular?ps=24&pn=1"
        case .ranking:
            urlStr = "https://api.bilibili.com/x/web-interface/ranking/v2?rid=0&type=all"
        case .watchLater:
            guard BiliAuthStore.shared.isLoggedIn else {
                errorMessage = "请先点击右上角「登录」扫码登录 B 站，即可查看你的稍后再看列表"
                return
            }
            urlStr = "https://api.bilibili.com/x/v2/history/toview/web"
        case .history:
            guard BiliAuthStore.shared.isLoggedIn else {
                errorMessage = "请先点击右上角「登录」扫码登录 B 站，即可同步你的观看历史"
                return
            }
            urlStr = "https://api.bilibili.com/x/web-interface/history/cursor?ps=24&type=archive"
        case .study:
            urlStr = "https://api.bilibili.com/x/web-interface/ranking/v2?rid=36&type=all"
        case .official:
            return
        }
        guard let url = URL(string: urlStr) else { return }

        var req = URLRequest(url: url)
        req.setValue(Self.safariUA, forHTTPHeaderField: "User-Agent")
        req.setValue("https://www.bilibili.com/", forHTTPHeaderField: "Referer")
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        let cookie = BiliAuthStore.shared.cookieHeader
        if !cookie.isEmpty {
            req.setValue(cookie, forHTTPHeaderField: "Cookie")
        }

        do {
            let (data, resp) = try await Self.session.data(for: req)
            guard let http = resp as? HTTPURLResponse, http.statusCode == 200 else {
                errorMessage = "B 站接口限流或暂不可用，可切到「登录·动态」直接浏览"
                return
            }
            let parsed = parseFeed(data: data)
            if !parsed.isEmpty {
                feeds[channel] = parsed
                persist()
            } else {
                errorMessage = "暂无可解析视频，请下拉重试"
            }
        } catch {
            errorMessage = "网络波动，当前显示缓存列表"
        }
    }

    private func persist() {
        var dict: [String: [BiliFeedVideo]] = [:]
        for (k, v) in feeds { dict[k.rawValue] = v }
        if let data = try? JSONEncoder().encode(dict) {
            try? data.write(to: cacheURL, options: .atomic)
        }
    }

    private func parseFeed(data: Data) -> [BiliFeedVideo] {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let dataObj = root["data"] as? [String: Any] else { return [] }
        let list = (dataObj["item"] as? [[String: Any]]) ?? (dataObj["list"] as? [[String: Any]]) ?? []
        guard !list.isEmpty else { return [] }

        var out: [BiliFeedVideo] = []
        var seen = Set<String>()

        for row in list {
            let histObj = row["history"] as? [String: Any]
            let bvid = (row["bvid"] as? String) ?? (histObj?["bvid"] as? String) ?? ""
            guard !bvid.isEmpty, seen.insert(bvid).inserted else { continue }
            let title = (row["title"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            guard !title.isEmpty else { continue }

            var picStr = ((row["pic"] as? String) ?? (row["cover"] as? String) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            if picStr.hasPrefix("//") { picStr = "https:" + picStr }
            else if picStr.hasPrefix("http://") { picStr = "https://" + picStr.dropFirst(7) }
            let cover = URL(string: picStr)

            let owner = row["owner"] as? [String: Any]
            let author = (owner?["name"] as? String) ?? (row["author_name"] as? String) ?? "UP 主"
            let stat = row["stat"] as? [String: Any]
            let views = stat?["view"] as? Int ?? 0
            let likes = stat?["like"] as? Int ?? 0
            let dur = row["duration"] as? Int ?? 0
            let tname = (row["tname"] as? String) ?? (row["tag_name"] as? String) ?? ""

            out.append(BiliFeedVideo(
                bvid: bvid,
                title: title,
                coverURL: cover,
                author: author,
                durationSec: dur,
                views: views,
                likes: likes,
                tag: tname
            ))
        }
        return out
    }
}

// MARK: - 独立原生排版 B 站视图

private struct BiliPlayTarget: Identifiable {
    let id = UUID()
    let url: URL
}

struct BiliNativePage: View {
    @EnvironmentObject private var store: LocalStore
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme
    @ObservedObject private var feedStore = BiliNativeStore.shared
    @ObservedObject private var biliAuth = BiliAuthStore.shared

    var initialURL: URL = BiliLink.home
    var showCloseButton: Bool = false

    @State private var channel: BiliFeedChannel
    @State private var query: String = ""
    @State private var playingTarget: BiliPlayTarget? = nil
    @State private var nativePlayingVideo: BiliFeedVideo? = nil
    @State private var showQRLogin: Bool = false
    @State private var showProfilePage: Bool = false
    @State private var extraSection: BiliExtraSection? = nil
    @State private var officialStartURL: URL

    init(initialURL: URL = BiliLink.home, showCloseButton: Bool = false) {
        self.initialURL = initialURL
        self.showCloseButton = showCloseButton
        let isCustomTarget = (initialURL != BiliLink.home)
        _channel = State(initialValue: isCustomTarget ? .official : .recommended)
        _officialStartURL = State(initialValue: initialURL)
    }

    var body: some View {
        VStack(spacing: 0) {
            // 顶部原生搜索与品牌条
            topSearchBar

            // 4 栏分段切换
            channelStrip

            if channel == .official {
                BiliPlayer(space: store.spaceID, start: officialStartURL)
                    .id(officialStartURL)
            } else {
                nativeFeedBody
            }
        }
        .background(DS.Palette.canvas.ignoresSafeArea())
        .fullScreenCover(item: $nativePlayingVideo) { video in
            BiliLocalPlayerView(bvid: video.bvid, fallbackTitle: video.title, fallbackAuthor: video.author)
                .environmentObject(store)
                .studyToneColorScheme()
                .onAppear {
                    BiliUsageTracker.shared.recordVideoClassification(title: video.title, tag: video.tag)
                }
        }
        .fullScreenCover(item: $playingTarget) { target in
            BiliPlayer(space: store.spaceID, start: target.url)
                .environmentObject(store)
                .studyToneColorScheme()
        }
        .sheet(isPresented: $showQRLogin) {
            BiliQRLoginSheet()
                .studyToneColorScheme()
        }
        .sheet(isPresented: $showProfilePage) {
            BiliProfilePage()
                .environmentObject(store)
                .studyToneColorScheme()
        }
        .sheet(item: $extraSection) { sec in
            BiliExtraModuleSheet(section: sec)
                .environmentObject(store)
                .studyToneColorScheme()
        }
        .onAppear {
            biliAuth.activate(spaceID: store.spaceID)
            BiliUsageTracker.shared.beginSession()
        }
        .onDisappear {
            BiliUsageTracker.shared.endSession()
        }
        .task(id: channel) {
            await feedStore.refresh(channel)
        }
    }

    private var topSearchBar: some View {
        HStack(spacing: DS.Spacing.sm) {
            if showCloseButton {
                Button {
                    dismiss()
                } label: {
                    Image(systemName: "chevron.backward")
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(DS.Palette.text1)
                        .frame(width: 36, height: 36)
                        .studyPanel(DS.Palette.card3)
                }
                .buttonStyle(.plain)
            }

            HStack(spacing: DS.Spacing.tight) {
                Image(systemName: "play.rectangle.fill")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(DS.Palette.accent)
                TextField("搜索 B 站视频 / 粘贴 BV 号", text: $query)
                    .font(.subheadline)
                    .foregroundStyle(DS.Palette.text1)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .submitLabel(.search)
                    .onSubmit { submitSearch() }
                if !query.isEmpty {
                    Button { query = "" } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(DS.Palette.text3)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, DS.Spacing.control)
            .frame(height: 36)
            .studyPanel(DS.Palette.card,radius:DS.Layout.tile)

            Button {
                submitSearch()
            } label: {
                Text("搜索")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(Color.black)
                    .padding(.horizontal, DS.Spacing.control)
                    .frame(height: 36)
                    .background(DS.Palette.brass)
            }
            .buttonStyle(.plain)

            Button {
                DSHaptics.tap()
                if biliAuth.isLoggedIn {
                    showProfilePage = true
                } else {
                    showQRLogin = true
                }
            } label: {
                HStack(spacing: DS.Spacing.xs) {
                    if biliAuth.isLoggedIn, let face = biliAuth.credentials?.faceURL, let url = URL(string: face) {
                        AsyncImage(url: url) { ph in
                            if case .success(let im) = ph { im.resizable().scaledToFill() }
                            else { Circle().fill(DS.Palette.success) }
                        }
                        .frame(width: 20, height: 20)
                        .clipShape(Circle())
                        VStack(alignment: .leading, spacing: 0) {
                            Text("Lv\(biliAuth.level)")
                                .font(DS.Typography.micro.monospaced().weight(.bold))
                                .foregroundStyle(DS.Palette.accent)
                            Text(String(format: "🪙%.0f", biliAuth.coinCount))
                                .font(.system(size: 8.5, weight: .semibold, design: .monospaced))
                                .foregroundStyle(DS.Palette.brass)
                        }
                    } else {
                        Circle()
                            .fill(DS.Palette.text4)
                            .frame(width: 6, height: 6)
                        Text("登录")
                            .font(DS.Typography.micro.weight(.bold))
                            .foregroundStyle(DS.Palette.text1)
                    }
                }
                .padding(.horizontal, DS.Spacing.sm)
                .frame(height: 36)
                .background(DS.Palette.card3)
                .overlay(Rectangle().stroke(biliAuth.isLoggedIn ? DS.Palette.brass.opacity(0.55) : DS.Palette.separator, lineWidth: 1))
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, DS.Spacing.page)
        .padding(.vertical, DS.Spacing.control)
        .background(DS.Palette.card)
        .overlay(alignment: .bottom) { Rectangle().fill(DS.Palette.separator).frame(height: 1) }
    }

    private var channelStrip: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: DS.Spacing.tight) {
                ForEach(BiliFeedChannel.allCases) { item in
                    let active = (channel == item)
                    Button {
                        DSHaptics.tap()
                        channel = item
                    } label: {
                        Text(item.rawValue)
                            .font(.caption.weight(active ? .bold : .semibold))
                            .foregroundStyle(active ? DS.Palette.brass : DS.Palette.text2)
                            .padding(.horizontal, DS.Spacing.md).padding(.vertical, DS.Spacing.tight)
                            .background(active ? DS.Palette.brass.opacity(0.16) : DS.Palette.card)
                            .overlay(Rectangle().stroke(active ? DS.Palette.brass : DS.Palette.separator, lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                }
                ForEach([BiliExtraSection.dynamic, .live, .dm, .shorts]) { sec in
                    Button {
                        DSHaptics.tap()
                        extraSection = sec
                    } label: {
                        Text(sec.rawValue)
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(DS.Palette.cold)
                            .padding(.horizontal, DS.Spacing.control).padding(.vertical, DS.Spacing.tight)
                            .studyPanel(DS.Palette.card,radius:DS.Layout.tile)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, DS.Spacing.page)
            .padding(.vertical, DS.Spacing.sm)
        }
    }

    private var nativeFeedBody: some View {
        let items = feedStore.feeds[channel] ?? []
        let isLoading = feedStore.loading.contains(channel)

        return ScrollView {
            LazyVStack(alignment: .leading, spacing: DS.Spacing.md) {
                // 快捷学习/放松主题胶囊
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: DS.Spacing.tight) {
                        quickTag("高考数学压轴", kw: "高考数学压轴题")
                        quickTag("CS2 集锦", kw: "CS2 职业比赛 集锦")
                        quickTag("英语听力精讲", kw: "高考英语听力")
                        quickTag("物理模型", kw: "高中物理模型")
                        quickTag("白噪音自习", kw: "雨声白噪音 学习")
                    }
                }

                if let err = feedStore.errorMessage {
                    HStack {
                        Text(err).font(.caption).foregroundStyle(DS.Palette.warning)
                        Spacer()
                        Button("重试") {
                            Task { await feedStore.refresh(channel, manual: true) }
                        }
                        .font(.caption.weight(.bold))
                        .foregroundStyle(DS.Palette.brass)
                    }
                    .padding(DS.Spacing.control)
                    .studyPanel(DS.Palette.card,radius:DS.Layout.tile)
                }

                if isLoading && items.isEmpty {
                    VStack(spacing: DS.Spacing.control) {
                        ProgressView("正在拉取 B 站原生推荐流…")
                            .font(.subheadline)
                            .foregroundStyle(DS.Palette.text2)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 48)
                } else if items.isEmpty {
                    VStack(spacing: DS.Spacing.control) {
                        Text("当前频道暂无视频")
                            .font(.subheadline)
                            .foregroundStyle(DS.Palette.text2)
                        Button("刷新频道") {
                            Task { await feedStore.refresh(channel, manual: true) }
                        }
                        .font(.caption.weight(.bold))
                        .foregroundStyle(DS.Palette.brass)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 44)
                } else {
                    ForEach(items) { video in
                        Button {
                            DSHaptics.tap()
                            nativePlayingVideo = video
                        } label: {
                            videoCard(video)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .padding(.horizontal, DS.Spacing.page)
            .padding(.bottom, DS.Layout.section)
        }
        .refreshable {
            await feedStore.refresh(channel, manual: true)
        }
    }

    private func quickTag(_ label: String, kw: String) -> some View {
        Button {
            DSHaptics.tap()
            if let u = BiliLink.destination(for: kw) {
                playingTarget = BiliPlayTarget(url: u)
            }
        } label: {
            Text("# \(label)")
                .font(DS.Typography.micro.weight(.medium))
                .foregroundStyle(DS.Palette.text2)
                .padding(.horizontal, DS.Spacing.sm).padding(.vertical, DS.Spacing.xs)
                .studyPanel(DS.Palette.card,radius:DS.Layout.tile)
        }
        .buttonStyle(.plain)
    }

    private func videoCard(_ v: BiliFeedVideo) -> some View {
        HStack(alignment: .top, spacing: DS.Spacing.control) {
            ZStack(alignment: .bottomTrailing) {
                Group {
                    if let url = v.coverURL {
                        AsyncImage(url: url) { phase in
                            switch phase {
                            case .success(let img):
                                img.resizable().scaledToFill()
                            default:
                                ZStack {
                                    DS.Palette.card3
                                    Image(systemName: "play.rectangle")
                                        .foregroundStyle(DS.Palette.text3)
                                }
                            }
                        }
                    } else {
                        DS.Palette.card3
                    }
                }
                .frame(width: 132, height: 84)
                .clipped()

                Text(v.durationText)
                    .font(.system(size: 9, weight: .bold, design: .monospaced).monospacedDigit())
                    .foregroundStyle(.white)
                    .padding(.horizontal, DS.Spacing.xs).padding(.vertical, DS.Spacing.xxs)
                    .background(Color.black.opacity(0.75))
                    .padding(DS.Spacing.xs)
            }
            .overlay(Rectangle().stroke(DS.Palette.separator, lineWidth: 1))

            VStack(alignment: .leading, spacing: DS.Spacing.tight) {
                Text(v.title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(DS.Palette.text1)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)

                HStack(spacing: DS.Spacing.tight) {
                    if !v.tag.isEmpty {
                        Text(v.tag)
                            .font(DS.Typography.micro.weight(.bold))
                            .foregroundStyle(DS.Palette.brass)
                            .padding(.horizontal, DS.Spacing.xs).padding(.vertical, 1.5)
                            .background(DS.Palette.brass.opacity(0.14))
                    }
                    Text(v.author)
                        .font(.caption)
                        .foregroundStyle(DS.Palette.text2)
                        .lineLimit(1)
                }

                Spacer(minLength: 0)

                HStack(spacing: DS.Spacing.control) {
                    Label(v.viewsText, systemImage: "play.circle")
                    Label(v.likesText, systemImage: "hand.thumbsup")
                    Spacer()
                    Image(systemName: "chevron.right")
                        .font(DS.Typography.micro.weight(.bold))
                }
                .font(.system(size: 10, design: .monospaced).monospacedDigit())
                .foregroundStyle(DS.Palette.text3)
            }
            .frame(maxWidth: .infinity, minHeight: 84, alignment: .leading)
        }
        .padding(DS.Spacing.control)
        .studyPanel(DS.Palette.card,radius:DS.Layout.tile)
        .overlay(alignment: .leading) {
            Rectangle().fill(DS.Palette.accent.opacity(0.78)).frame(width: 2.5)
        }
    }

    private func submitSearch() {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        if let bvRange = trimmed.range(of: #"BV[0-9A-Za-z]{10}"#, options: .regularExpression) {
            let bv = String(trimmed[bvRange])
            nativePlayingVideo = BiliFeedVideo(bvid: bv, title: bv, coverURL: nil, author: "B 站视频", durationSec: 0, views: 0, likes: 0, tag: "")
            return
        }
        guard let dest = BiliLink.destination(for: trimmed) else { return }
        playingTarget = BiliPlayTarget(url: dest)
    }
}
