import SwiftUI
import AVKit
import AVFoundation
import Combine

// MARK: - B 站视频离线缓存下载管理器

struct BiliCachedVideoItem: Identifiable, Codable, Equatable {
    var id: String { bvid }
    let bvid: String
    let title: String
    let author: String
    let fileName: String
    let fileSize: Int64
    let cachedAt: Date
}

@MainActor
final class BiliOfflineCacheStore: ObservableObject {
    static let shared = BiliOfflineCacheStore()
    @Published private(set) var items: [BiliCachedVideoItem] = []
    @Published private(set) var downloadingBvid: String? = nil
    @Published private(set) var downloadProgress: Double = 0
    @Published var lastError: String? = nil

    private let metaKey = "todayos.bili.offline.v1"

    private var cacheDir: URL {
        let dir = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("BiliOfflineVideos", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    private init() {
        if let d = UserDefaults.standard.data(forKey: metaKey),
           let arr = try? JSONDecoder().decode([BiliCachedVideoItem].self, from: d) {
            items = arr.filter { FileManager.default.fileExists(atPath: cacheDir.appendingPathComponent($0.fileName).path) }
        }
    }

    private func save() {
        if let d = try? JSONEncoder().encode(items) {
            UserDefaults.standard.set(d, forKey: metaKey)
        }
    }

    func localFileURL(for bvid: String) -> URL? {
        guard let it = items.first(where: { $0.bvid == bvid }) else { return nil }
        let url = cacheDir.appendingPathComponent(it.fileName)
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }

    func isCached(_ bvid: String) -> Bool {
        localFileURL(for: bvid) != nil
    }

    func download(bvid: String, title: String, author: String, streamURL: URL, headers: [String: String]) async {
        guard downloadingBvid == nil else { return }
        downloadingBvid = bvid
        downloadProgress = 0.05
        lastError = nil
        defer { downloadingBvid = nil }

        var req = URLRequest(url: streamURL)
        for (k, v) in headers { req.setValue(v, forHTTPHeaderField: k) }
        do {
            let (tmpURL, resp) = try await URLSession.shared.download(for: req)
            if let http = resp as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
                lastError = "下载失败（HTTP \(http.statusCode)）"
                return
            }
            let fn = "\(bvid).mp4"
            let dst = cacheDir.appendingPathComponent(fn)
            try? FileManager.default.removeItem(at: dst)
            try FileManager.default.moveItem(at: tmpURL, to: dst)
            let attrs = try? FileManager.default.attributesOfItem(atPath: dst.path)
            let size = (attrs?[.size] as? Int64) ?? 0
            let entry = BiliCachedVideoItem(bvid: bvid, title: title, author: author, fileName: fn, fileSize: size, cachedAt: Date())
            items.removeAll { $0.bvid == bvid }
            items.insert(entry, at: 0)
            save()
            downloadProgress = 1.0
            DSHaptics.success()
        } catch {
            lastError = "缓存失败：\(error.localizedDescription)"
        }
    }

    func delete(bvid: String) {
        if let it = items.first(where: { $0.bvid == bvid }) {
            try? FileManager.default.removeItem(at: cacheDir.appendingPathComponent(it.fileName))
        }
        items.removeAll { $0.bvid == bvid }
        save()
    }
}

// MARK: - B 站使用时长统计与双端 E2EE 加密同步

struct BiliUsageSyncRecord: E2EESyncable, Equatable {
    let id: String          // yyyy-MM-dd
    var seconds: Int
    var updatedAt: String
}

@MainActor
final class BiliUsageTracker: ObservableObject {
    static let shared = BiliUsageTracker()
    @Published private(set) var dailySeconds: [String: Int] = [:]
    @Published private(set) var studyDailySeconds: [String: Int] = [:]
    @Published private(set) var leisureDailySeconds: [String: Int] = [:]
    private var sessionStart: Date? = nil
    private var sessionIsStudy: Bool = false
    private let key = "todayos.bili.usage.v1"
    private let studyKey = "todayos.bili.usage.study.v1"
    private let leisureKey = "todayos.bili.usage.leisure.v1"

    private static let studyKeywords = [
        "数学", "物理", "化学", "生物", "语文", "英语", "地理", "历史", "政治",
        "高考", "一轮", "二轮", "复习", "真题", "押题", "压轴", "导数", "圆锥曲线",
        "电磁", "力学", "有机", "古诗", "作文", "听力", "单词", "网课", "讲解",
        "知识", "科普", "纪录片", "教程", "公开课", "提分", "高中"
    ]

    private init() {
        if let d = UserDefaults.standard.data(forKey: key),
           let map = try? JSONDecoder().decode([String: Int].self, from: d) {
            dailySeconds = map
        }
        if let d = UserDefaults.standard.data(forKey: studyKey),
           let map = try? JSONDecoder().decode([String: Int].self, from: d) {
            studyDailySeconds = map
        }
        if let d = UserDefaults.standard.data(forKey: leisureKey),
           let map = try? JSONDecoder().decode([String: Int].self, from: d) {
            leisureDailySeconds = map
        }
    }

    var todayKey: String {
        let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd"
        return f.string(from: Date())
    }

    var todayMinutes: Int { (dailySeconds[todayKey] ?? 0) / 60 }
    var todayStudyMinutes: Int { (studyDailySeconds[todayKey] ?? 0) / 60 }
    var todayLeisureMinutes: Int { (leisureDailySeconds[todayKey] ?? 0) / 60 }

    var weekMinutes: Int {
        let cal = Calendar.current
        let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd"
        var total = 0
        for offset in 0..<7 {
            if let d = cal.date(byAdding: .day, value: -offset, to: Date()) {
                total += dailySeconds[f.string(from: d)] ?? 0
            }
        }
        return total / 60
    }

    var weekStudyMinutes: Int {
        let cal = Calendar.current
        let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd"
        var total = 0
        for offset in 0..<7 {
            if let d = cal.date(byAdding: .day, value: -offset, to: Date()) {
                total += studyDailySeconds[f.string(from: d)] ?? 0
            }
        }
        return total / 60
    }

    static func isStudyContent(title: String, tag: String = "") -> Bool {
        let hay = (title + " " + tag).lowercased()
        return studyKeywords.contains { hay.contains($0.lowercased()) }
    }

    func beginSession(isStudy: Bool = false) {
        if sessionStart == nil {
            sessionStart = Date()
            sessionIsStudy = isStudy
        }
    }

    func recordVideoClassification(title: String, tag: String = "") {
        sessionIsStudy = Self.isStudyContent(title: title, tag: tag)
    }

    func endSession(sync: SyncEngine? = nil) {
        guard let st = sessionStart else { return }
        sessionStart = nil
        let delta = max(1, Int(Date().timeIntervalSince(st)))
        dailySeconds[todayKey, default: 0] += delta
        if sessionIsStudy {
            studyDailySeconds[todayKey, default: 0] += delta
        } else {
            leisureDailySeconds[todayKey, default: 0] += delta
        }
        sessionIsStudy = false
        persist()
        if let sync {
            Task { await syncWithCloud(sync: sync) }
        }
    }

    private func persist() {
        if let d = try? JSONEncoder().encode(dailySeconds) { UserDefaults.standard.set(d, forKey: key) }
        if let d = try? JSONEncoder().encode(studyDailySeconds) { UserDefaults.standard.set(d, forKey: studyKey) }
        if let d = try? JSONEncoder().encode(leisureDailySeconds) { UserDefaults.standard.set(d, forKey: leisureKey) }
    }

    func syncWithCloud(sync: SyncEngine) async {
        guard let client = await sync.activeClient() else { return }
        let pass = E2EEKeychain.load(user: client.user)
        guard !pass.isEmpty else { return }
        let iso = ISO8601DateFormatter().string(from: Date())
        let local = dailySeconds.map { BiliUsageSyncRecord(id: $0.key, seconds: $0.value, updatedAt: iso) }
        if let merged = try? await E2EEVaultClient.syncNamespace("bili_usage", localItems: local, client: client, passphrase: pass) {
            for rec in merged {
                dailySeconds[rec.id] = max(dailySeconds[rec.id] ?? 0, rec.seconds)
            }
            persist()
        }
    }
}

// MARK: - 本地自编译 B 站个人主页

struct BiliProfilePage: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var store: LocalStore
    @ObservedObject private var auth = BiliAuthStore.shared
    @ObservedObject private var usage = BiliUsageTracker.shared
    @ObservedObject private var feedStore = BiliNativeStore.shared

    @State private var activeTab: Int = 0
    @State private var myVideos: [BiliFeedVideo] = []
    @State private var playingVideo: BiliFeedVideo? = nil
    @State private var showQRLogin = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: DS.Spacing.md) {
                    DSCard {
                        HStack(spacing: DS.Spacing.md) {
                            AsyncImage(url: URL(string: auth.credentials?.faceURL ?? "")) { phase in
                                if case .success(let img) = phase {
                                    img.resizable().scaledToFill()
                                } else {
                                    Image(systemName: "person.crop.circle.fill")
                                        .resizable().foregroundStyle(DS.Palette.text3)
                                }
                            }
                            .frame(width: 58, height: 58)
                            .clipShape(Circle())
                            .overlay(Circle().stroke(DS.Palette.brass, lineWidth: 1.5))

                            VStack(alignment: .leading, spacing: DS.Spacing.xs) {
                                HStack(spacing: DS.Spacing.tight) {
                                    Text(auth.username)
                                        .font(DS.Typography.reading.weight(.bold))
                                        .foregroundStyle(DS.Palette.text1)
                                    Text("Lv\(auth.level)")
                                        .font(DS.Typography.micro.monospaced().weight(.bold))
                                        .foregroundStyle(.white)
                                        .padding(.horizontal, DS.Spacing.tight).padding(.vertical, DS.Spacing.xxs)
                                        .background(DS.Palette.accent)
                                        .clipShape(RoundedRectangle(cornerRadius: DS.Layout.marker))
                                }
                                HStack(spacing: DS.Spacing.md) {
                                    Label(String(format: "硬币 %.1f", auth.coinCount), systemImage: "bitcoinsign.circle.fill")
                                        .font(DS.Typography.small.monospaced().weight(.semibold))
                                        .foregroundStyle(DS.Palette.brass)
                                    Text("UID \(auth.credentials?.dedeUserID ?? "--")")
                                        .font(DS.Typography.micro.monospaced())
                                        .foregroundStyle(DS.Palette.text4)
                                }
                            }
                            Spacer()
                        }
                    }

                    DSCard(padding: DS.Spacing.md) {
                        HStack {
                            VStack(alignment: .leading, spacing: DS.Spacing.xxs) {
                                Text("B 站使用时长（已开启 E2EE 双端同步）")
                                    .font(DS.Typography.small)
                                    .foregroundStyle(DS.Palette.text4)
                                Text("今日 \(usage.todayMinutes) 分钟 · 近 7 天 \(usage.weekMinutes) 分钟")
                                    .font(DS.Typography.caption.monospaced().weight(.bold))
                                    .foregroundStyle(DS.Palette.text1)
                            }
                            Spacer()
                            Image(systemName: "clock.badge.checkmark")
                                .foregroundStyle(DS.Palette.success)
                        }
                    }

                    DSCard(padding: DS.Spacing.md) {
                        VStack(alignment: .leading, spacing: DS.Spacing.sm) {
                            HStack {
                                Text("账号管理与多账号切换")
                                    .font(DS.Typography.small.weight(.bold))
                                    .foregroundStyle(DS.Palette.text2)
                                Spacer()
                                Button("+ 扫码添加/切换") { showQRLogin = true }
                                    .font(DS.Typography.small.weight(.bold))
                                    .foregroundStyle(DS.Palette.accent)
                            }
                            if !auth.savedAccounts.isEmpty {
                                ScrollView(.horizontal, showsIndicators: false) {
                                    HStack(spacing: DS.Spacing.sm) {
                                        ForEach(auth.savedAccounts, id: \.dedeUserID) { acc in
                                            let isCur = acc.dedeUserID == auth.credentials?.dedeUserID
                                            Button {
                                                DSHaptics.tap()
                                                auth.switchAccount(to: acc)
                                            } label: {
                                                Text(acc.username.isEmpty ? acc.dedeUserID : acc.username)
                                                    .font(.system(size: 11.5, weight: isCur ? .bold : .medium))
                                                    .foregroundStyle(isCur ? .white : DS.Palette.text2)
                                                    .padding(.horizontal, DS.Spacing.control).padding(.vertical, DS.Spacing.tight)
                                                    .background(isCur ? DS.Palette.accent : DS.Palette.card3)
                                                    .clipShape(Capsule())
                                            }
                                            .buttonStyle(.plain)
                                        }
                                    }
                                }
                            }
                            if auth.isLoggedIn {
                                Button("退出当前 B 站账号", role: .destructive) {
                                    auth.logout()
                                }
                                .font(DS.Typography.small)
                            }
                        }
                    }

                    Picker("栏目", selection: $activeTab) {
                        Text("观看历史").tag(0)
                        Text("稍后再看").tag(1)
                        Text("个人投稿").tag(2)
                        Text("离线缓存").tag(3)
                    }
                    .pickerStyle(.segmented)

                    let list: [BiliFeedVideo] = {
                        switch activeTab {
                        case 0: return feedStore.feeds[.history] ?? []
                        case 1: return feedStore.feeds[.watchLater] ?? []
                        case 2: return myVideos
                        default:
                            return BiliOfflineCacheStore.shared.items.map {
                                BiliFeedVideo(bvid: $0.bvid, title: $0.title, coverURL: nil, author: $0.author, durationSec: 0, views: 0, likes: 0, tag: ByteCountFormatter.string(fromByteCount: $0.fileSize, countStyle: .file))
                            }
                        }
                    }()

                    if list.isEmpty {
                        IndustrialEmptyStateView(
                            code: "BILI PROFILE / EMPTY",
                            icon: "film.stack",
                            title: activeTab == 2 ? "暂无个人投稿记录" : "暂无该栏目记录",
                            guidance: "登录后会自动同步你的观看历史、稍后再看与个人投稿；下拉或切换栏目可刷新。"
                        )
                    } else {
                        VStack(spacing: DS.Spacing.sm) {
                            ForEach(list) { v in
                                Button {
                                    playingVideo = v
                                } label: {
                                    HStack(spacing: DS.Spacing.control) {
                                        AsyncImage(url: v.coverURL) { ph in
                                            if case .success(let im) = ph { im.resizable().scaledToFill() }
                                            else { DS.Palette.card3 }
                                        }
                                        .frame(width: 96, height: 60)
                                        .clipShape(RoundedRectangle(cornerRadius: DS.Layout.control))
                                        VStack(alignment: .leading, spacing: DS.Spacing.xs) {
                                            Text(v.title)
                                                .font(DS.Typography.caption.weight(.semibold))
                                                .foregroundStyle(DS.Palette.text1)
                                                .lineLimit(2)
                                            Text("\(v.author) · \(v.durationText)")
                                                .font(DS.Typography.micro)
                                                .foregroundStyle(DS.Palette.text4)
                                        }
                                        Spacer()
                                    }
                                    .padding(DS.Spacing.sm)
                                    .background(DS.Palette.card)
                                    .clipShape(RoundedRectangle(cornerRadius: DS.Layout.control))
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }
                .padding(DS.Layout.gutter)
            }
            .background(DS.Palette.canvas.ignoresSafeArea())
            .navigationTitle("我的 B 站主页")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("关闭") { dismiss() }
                }
            }
        }
        .task {
            await auth.refreshNavMeta()
            await feedStore.refresh(.history)
            await feedStore.refresh(.watchLater)
            if let uid = auth.credentials?.dedeUserID, !uid.isEmpty {
                myVideos = await BiliExtraAPI.fetchUserVideos(mid: uid, cookie: auth.cookieHeader)
            }
        }
        .sheet(isPresented: $showQRLogin) {
            BiliQRLoginSheet().studyToneColorScheme()
        }
        .fullScreenCover(item: $playingVideo) { v in
            BiliLocalPlayerView(bvid: v.bvid, fallbackTitle: v.title, fallbackAuthor: v.author)
                .environmentObject(store)
                .studyToneColorScheme()
        }
    }
}

// MARK: - 他人主页

struct BiliUserSpacePage: View {
    let authorName: String
    var mid: String = ""
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var store: LocalStore
    @State private var videos: [BiliFeedVideo] = []
    @State private var loading = true
    @State private var playingVideo: BiliFeedVideo? = nil

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: DS.Spacing.md) {
                    DSCard {
                        HStack(spacing: DS.Spacing.md) {
                            Image(systemName: "person.crop.circle.badge.checkmark")
                                .font(.system(size: 36))
                                .foregroundStyle(DS.Palette.brass)
                            VStack(alignment: .leading, spacing: DS.Spacing.xxs) {
                                Text(authorName)
                                    .font(DS.Typography.reading.weight(.bold))
                                    .foregroundStyle(DS.Palette.text1)
                                Text(mid.isEmpty ? "UP 主投稿检索" : "UID: \(mid)")
                                    .font(DS.Typography.small)
                                    .foregroundStyle(DS.Palette.text4)
                            }
                            Spacer()
                        }
                    }

                    if loading {
                        ProgressView("正在加载 UP 主投稿...").frame(maxWidth: .infinity).padding(.top, 30)
                    } else if videos.isEmpty {
                        IndustrialEmptyStateView(
                            code: "SPACE / EMPTY",
                            icon: "video.slash",
                            title: "暂未拉取到该 UP 主投稿",
                            guidance: "可能是网络波动或风控限制，可登录后重试。"
                        )
                    } else {
                        ForEach(videos) { v in
                            Button { playingVideo = v } label: {
                                HStack(spacing: DS.Spacing.control) {
                                    AsyncImage(url: v.coverURL) { ph in
                                        if case .success(let im) = ph { im.resizable().scaledToFill() }
                                        else { DS.Palette.card3 }
                                    }
                                    .frame(width: 104, height: 64)
                                    .clipShape(RoundedRectangle(cornerRadius: DS.Layout.control))
                                    VStack(alignment: .leading, spacing: DS.Spacing.xs) {
                                        Text(v.title).font(DS.Typography.caption.weight(.semibold)).foregroundStyle(DS.Palette.text1).lineLimit(2)
                                        Text("\(v.viewsText) 播放 · \(v.durationText)").font(DS.Typography.micro).foregroundStyle(DS.Palette.text4)
                                    }
                                    Spacer()
                                }
                                .padding(DS.Spacing.sm)
                                .background(DS.Palette.card)
                                .clipShape(RoundedRectangle(cornerRadius: DS.Layout.control))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .padding(DS.Layout.gutter)
            }
            .background(DS.Palette.canvas.ignoresSafeArea())
            .navigationTitle("UP 主主页")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("关闭") { dismiss() } }
            }
        }
        .task {
            loading = true
            let cookie = BiliAuthStore.shared.cookieHeader
            if !mid.isEmpty {
                videos = await BiliExtraAPI.fetchUserVideos(mid: mid, cookie: cookie)
            }
            if videos.isEmpty {
                videos = await BiliExtraAPI.searchVideosByAuthor(author: authorName, cookie: cookie)
            }
            loading = false
        }
        .fullScreenCover(item: $playingVideo) { v in
            BiliLocalPlayerView(bvid: v.bvid, fallbackTitle: v.title, fallbackAuthor: v.author)
                .environmentObject(store)
                .studyToneColorScheme()
        }
    }
}

// MARK: - 动态 / 直播 / 私信 / 竖屏短视频 一体化扩展页

enum BiliExtraSection: String, Identifiable {
    case dynamic = "动态"
    case live    = "直播"
    case dm      = "私信"
    case shorts  = "竖屏短视频"
    var id: String { rawValue }
}

struct BiliDynamicItem: Identifiable {
    let id: String
    let author: String
    let text: String
    let videoBvid: String?
    let videoTitle: String?
    let coverURL: URL?
}

struct BiliLiveRoom: Identifiable {
    let id: String
    let title: String
    let uname: String
    let online: Int
    let coverURL: URL?
    let roomURL: URL
}

struct BiliDMSession: Identifiable {
    let id: String
    let talkerID: Int64
    let preview: String
    let detectedBvid: String?
}

struct BiliExtraModuleSheet: View {
    let section: BiliExtraSection
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @EnvironmentObject private var store: LocalStore
    @ObservedObject private var auth = BiliAuthStore.shared
    @ObservedObject private var feedStore = BiliNativeStore.shared

    @State private var dynamics: [BiliDynamicItem] = []
    @State private var lives: [BiliLiveRoom] = []
    @State private var dms: [BiliDMSession] = []
    @State private var loading = true
    @State private var playingVideo: BiliFeedVideo? = nil
    @State private var openingLiveURL: URL? = nil
    @State private var selectedAuthor: String? = nil
    @State private var activeShortID: String? = nil
    @State private var shortReload = 0

    var body: some View {
        NavigationStack {
            Group {
                if section == .shorts {
                    shortsBody
                } else {
                    ScrollView {
                        VStack(spacing: DS.Spacing.md) {
                            if loading {
                                ProgressView("正在加载 \(section.rawValue)...").padding(.top, 40)
                            } else {
                                switch section {
                                case .dynamic: dynamicListBody
                                case .live:    liveListBody
                                case .dm:      dmListBody
                                case .shorts:  EmptyView()
                                }
                            }
                        }
                        .padding(DS.Layout.gutter)
                    }
                    .background(DS.Palette.canvas.ignoresSafeArea())
                }
            }
            .navigationTitle("B 站 · \(section.rawValue)")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("关闭") { dismiss() } }
            }
        }
        .task(id: shortReload) {
            loading = true
            switch section {
            case .dynamic:
                dynamics = await BiliExtraAPI.fetchDynamics(cookie: auth.cookieHeader)
            case .live:
                lives = await BiliExtraAPI.fetchHotLives()
            case .dm:
                dms = await BiliExtraAPI.fetchDMSessions(cookie: auth.cookieHeader)
            case .shorts:
                if shortReload > 0 || (feedStore.feeds[.recommended] ?? []).isEmpty {
                    await feedStore.refresh(.recommended)
                }
            }
            loading = false
        }
        .fullScreenCover(item: $playingVideo) { v in
            BiliLocalPlayerView(bvid: v.bvid, fallbackTitle: v.title, fallbackAuthor: v.author)
                .environmentObject(store)
                .studyToneColorScheme()
        }
        .fullScreenCover(item: Binding(
            get: { openingLiveURL.map { BiliLiveTarget(url: $0) } },
            set: { if $0 == nil { openingLiveURL = nil } }
        )) { target in
            BiliPlayer(space: store.spaceID, start: target.url)
                .environmentObject(store)
                .studyToneColorScheme()
        }
        .sheet(item: Binding(
            get: { selectedAuthor.map { BiliAuthorTarget(name: $0) } },
            set: { if $0 == nil { selectedAuthor = nil } }
        )) { target in
            BiliUserSpacePage(authorName: target.name)
                .environmentObject(store)
                .studyToneColorScheme()
        }
    }

    @ViewBuilder private var dynamicListBody: some View {
        if dynamics.isEmpty {
            IndustrialEmptyStateView(
                code: "BILI DYNAMIC",
                icon: "sparkles.rectangle.stack",
                title: auth.isLoggedIn ? "暂无最新关注动态" : "请先登录 B 站查看动态",
                guidance: "在 B 站主界面右上角登录账号后，即可原生态刷关注 UP 主的视频与图文动态。"
            )
        } else {
            ForEach(dynamics) { d in
                DSCard(padding: DS.Spacing.md) {
                    VStack(alignment: .leading, spacing: DS.Spacing.sm) {
                        Button {
                            selectedAuthor = d.author
                        } label: {
                            HStack(spacing: DS.Spacing.tight) {
                                Image(systemName: "person.circle.fill").foregroundStyle(DS.Palette.brass)
                                Text(d.author).font(DS.Typography.caption.weight(.bold)).foregroundStyle(DS.Palette.text1)
                                Spacer()
                                Text("TA的主页 ›").font(DS.Typography.micro).foregroundStyle(DS.Palette.text4)
                            }
                        }
                        .buttonStyle(.plain)

                        if !d.text.isEmpty {
                            Text(d.text).font(DS.Typography.body).foregroundStyle(DS.Palette.text2).lineLimit(4)
                        }
                        if let bvid = d.videoBvid {
                            Button {
                                playingVideo = BiliFeedVideo(bvid: bvid, title: d.videoTitle ?? bvid, coverURL: d.coverURL, author: d.author, durationSec: 0, views: 0, likes: 0, tag: "动态")
                            } label: {
                                HStack(spacing: DS.Spacing.control) {
                                    AsyncImage(url: d.coverURL) { ph in
                                        if case .success(let im) = ph { im.resizable().scaledToFill() }
                                        else { DS.Palette.card3 }
                                    }
                                    .frame(width: 96, height: 60).clipShape(RoundedRectangle(cornerRadius: DS.Layout.control))
                                    VStack(alignment: .leading, spacing: DS.Spacing.xxs) {
                                        Text(d.videoTitle ?? bvid).font(DS.Typography.small.weight(.bold)).foregroundStyle(DS.Palette.text1).lineLimit(2)
                                        Label("点击直接本地播放", systemImage: "play.fill").font(DS.Typography.micro).foregroundStyle(DS.Palette.accent)
                                    }
                                    Spacer()
                                }
                                .padding(DS.Spacing.sm).background(DS.Palette.card3).clipShape(RoundedRectangle(cornerRadius: DS.Layout.control))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
        }
    }

    @ViewBuilder private var liveListBody: some View {
        if lives.isEmpty {
            IndustrialEmptyStateView(code: "BILI LIVE", icon: "dot.radiowaves.left.and.right", title: "暂无热门直播数据", guidance: "请检查网络后稍后重试。")
        } else {
            LazyVGrid(columns: [GridItem(.flexible(), spacing: DS.Spacing.control), GridItem(.flexible(), spacing: DS.Spacing.control)], spacing: DS.Spacing.control) {
                ForEach(lives) { room in
                    Button {
                        openingLiveURL = room.roomURL
                    } label: {
                        VStack(alignment: .leading, spacing: DS.Spacing.tight) {
                            AsyncImage(url: room.coverURL) { ph in
                                if case .success(let im) = ph { im.resizable().scaledToFill() }
                                else { DS.Palette.card3 }
                            }
                            .frame(height: 98).clipped().clipShape(RoundedRectangle(cornerRadius: DS.Layout.control))
                            Text(room.title).font(DS.Typography.small.weight(.bold)).foregroundStyle(DS.Palette.text1).lineLimit(1)
                            HStack {
                                Text(room.uname).font(DS.Typography.micro).foregroundStyle(DS.Palette.text4).lineLimit(1)
                                Spacer()
                                Text("LIVE").font(DS.Typography.micro.monospaced().weight(.bold)).foregroundStyle(DS.Palette.danger)
                            }
                        }
                        .padding(DS.Spacing.sm).background(DS.Palette.card).clipShape(RoundedRectangle(cornerRadius: DS.Layout.control))
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    @ViewBuilder private var dmListBody: some View {
        if dms.isEmpty {
            IndustrialEmptyStateView(
                code: "BILI DM",
                icon: "envelope.fill",
                title: auth.isLoggedIn ? "暂无近期私信会话" : "请先登录 B 站查看私信",
                guidance: "登录后可查看近期私信；若消息中包含 BV 号或分享的视频卡片，点击即可直接唤起本地播放器播放。"
            )
        } else {
            ForEach(dms) { s in
                DSCard(padding: DS.Spacing.md) {
                    VStack(alignment: .leading, spacing: DS.Spacing.tight) {
                        HStack {
                            Text("会话 UID \(s.talkerID)")
                                .font(DS.Typography.caption.monospaced().weight(.bold))
                                .foregroundStyle(DS.Palette.text1)
                            Spacer()
                            if let bv = s.detectedBvid {
                                Button {
                                    playingVideo = BiliFeedVideo(bvid: bv, title: "私信分享视频 \(bv)", coverURL: nil, author: "私信分享", durationSec: 0, views: 0, likes: 0, tag: "私信")
                                } label: {
                                    Label("播 \(bv)", systemImage: "play.circle.fill")
                                        .font(DS.Typography.micro.weight(.bold))
                                        .foregroundStyle(.white)
                                        .padding(.horizontal, DS.Spacing.sm).padding(.vertical, DS.Spacing.xs)
                                        .background(DS.Palette.accent)
                                        .clipShape(Capsule())
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        Text(s.preview)
                            .font(DS.Typography.caption)
                            .foregroundStyle(DS.Palette.text3)
                            .lineLimit(3)
                    }
                }
            }
        }
    }

    private var shortsBody: some View {
        let recommended = feedStore.feeds[.recommended] ?? []
        let rawItems = recommended.isEmpty ? (feedStore.feeds[.popular] ?? []) : recommended
        var seen = Set<String>()
        let items = rawItems.filter { seen.insert($0.bvid).inserted }
        let selected = items.first(where: { $0.bvid == activeShortID })?.bvid ?? items.first?.bvid
        return Group {
            if items.isEmpty {
                VStack(spacing: DS.Spacing.md) {
                    IndustrialEmptyStateView(code: "BILI SHORTS", icon: "play.rectangle.on.rectangle",
                        title: loading ? "正在加载竖屏短视频流" : "暂时没有可播放的视频",
                        guidance: loading ? "正在拉取推荐视频。" : "推荐列表可能暂时不可用，可以重试。")
                    if !loading { Button("重新加载") { shortReload += 1 }.buttonStyle(.borderedProminent) }
                }
                .padding(DS.Spacing.airy)
            } else {
                ScrollView(.vertical) {
                    LazyVStack(spacing: 0) {
                        ForEach(items) { v in
                            BiliShortVideoCard(
                                video: v,
                                isActive: selected == v.bvid && scenePhase == .active && playingVideo == nil && selectedAuthor == nil,
                                onOpenAuthor: { selectedAuthor = v.author },
                                onOpenFullPlayer: { playingVideo = v }
                            )
                            .containerRelativeFrame(.vertical)
                            .id(v.bvid)
                        }
                    }
                    .scrollTargetLayout()
                }
                .scrollPosition(id: $activeShortID)
                .scrollTargetBehavior(.paging)
                .scrollIndicators(.hidden)
                .background(Color.black.ignoresSafeArea())
                .onChange(of: items.map(\.bvid), initial: true) { _, ids in
                    if let activeShortID, ids.contains(activeShortID) { return }
                    activeShortID = ids.first
                }
            }
        }
    }
}

/// 真正的竖屏自动播放短视频卡片（滑到即自动解析播放，划走自动暂停不串音，支持单击暂停/点赞/下载/进UP主主页）
@MainActor
private struct BiliShortVideoCard: View {
    let video: BiliFeedVideo
    let isActive: Bool
    let onOpenAuthor: () -> Void
    let onOpenFullPlayer: () -> Void

    @State private var player = AVPlayer()
    @State private var isPlaying = false
    @State private var isLoading = false
    @State private var failed = false
    @State private var wantsPlayback = true
    @State private var ended = false
    @State private var generation = UUID()
    @State private var retry = 0
    @State private var liked = false
    @State private var streamURL: URL? = nil
    @State private var streamHeaders: [String: String] = [:]
    @ObservedObject private var offlineCache = BiliOfflineCacheStore.shared

    private struct LoadKey: Equatable { let active: Bool; let wantsPlayback: Bool; let retry: Int }

    var body: some View {
        ZStack(alignment: .bottomLeading) {
            Color.black.ignoresSafeArea()

            // 封面兜底 + 真正 AVPlayer 视频层
            if let cover = video.coverURL {
                AsyncImage(url: cover) { ph in
                    if case .success(let im) = ph { im.resizable().scaledToFill() }
                    else { Color.black }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .clipped()
                .opacity(isPlaying ? 0.0 : 0.85)
            }

            VideoPlayer(player: player)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .disabled(true)
                .opacity(isPlaying ? 1.0 : 0.01)

            // 点击手势层：单击暂停/继续，双击点赞
            Color.clear
                .contentShape(Rectangle())
                .onTapGesture(count: 2) {
                    DSHaptics.success()
                    liked = true
                    Task { _ = await BiliAuthStore.shared.likeVideo(bvid: video.bvid) }
                }
                .onTapGesture(count: 1, perform: togglePlayback)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("短视频播放控制")
                .accessibilityValue(transportLabel)
                .accessibilityAddTraits(.isButton)
                .accessibilityAction { togglePlayback() }

            LinearGradient(colors: [.clear, .clear, .black.opacity(0.84)], startPoint: .top, endPoint: .bottom)
                .allowsHitTesting(false)

            if isActive && failed {
                Button("播放失败，点此重试") { wantsPlayback = true; retry += 1 }
                    .buttonStyle(.borderedProminent)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if isActive && !wantsPlayback {
                Label(transportLabel, systemImage: ended ? "arrow.counterclockwise.circle.fill" : "play.circle.fill")
                    .font(.headline)
                    .padding(DS.Spacing.md)
                    .foregroundStyle(.white)
                    .background(.black.opacity(0.72), in: Capsule())
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            } else if isActive && isLoading {
                ProgressView("正在缓冲")
                    .tint(.white)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .allowsHitTesting(false)
            }

            // 底部信息 + 右侧互动栏
            HStack(alignment: .bottom, spacing: DS.Spacing.md) {
                VStack(alignment: .leading, spacing: DS.Spacing.sm) {
                    Button(action: onOpenAuthor) {
                        Label("@\(video.author)", systemImage: "person.circle.fill")
                            .font(DS.Typography.caption.weight(.bold))
                            .foregroundStyle(DS.Palette.brass)
                    }
                    .buttonStyle(.plain)

                    Text(video.title)
                        .font(DS.Typography.body.weight(.bold))
                        .foregroundStyle(.white)
                        .lineLimit(3)

                    Text("\(video.viewsText) 播放 · \(video.durationText) · 上下滑切换")
                        .font(DS.Typography.small.monospaced())
                        .foregroundStyle(.white.opacity(0.75))
                }

                Spacer(minLength: 8)

                VStack(spacing: DS.Layout.gutter) {
                    Button {
                        DSHaptics.tap()
                        liked.toggle()
                        Task { _ = await BiliAuthStore.shared.likeVideo(bvid: video.bvid) }
                    } label: {
                        VStack(spacing: DS.Spacing.xxs) {
                            Image(systemName: liked ? "heart.fill" : "heart")
                                .font(DS.Typography.display)
                                .foregroundStyle(liked ? DS.Palette.danger : .white)
                            Text("点赞").font(DS.Typography.micro).foregroundStyle(.white)
                        }
                    }
                    .buttonStyle(.plain)

                    Button {
                        DSHaptics.tap()
                        if let u = streamURL {
                            Task {
                                await offlineCache.download(bvid: video.bvid, title: video.title, author: video.author, streamURL: u, headers: streamHeaders)
                            }
                        }
                    } label: {
                        VStack(spacing: DS.Spacing.xxs) {
                            Image(systemName: offlineCache.isCached(video.bvid) ? "checkmark.circle.fill" : "arrow.down.circle.fill")
                                .font(DS.Typography.display)
                                .foregroundStyle(offlineCache.isCached(video.bvid) ? DS.Palette.success : .white)
                            Text(offlineCache.isCached(video.bvid) ? "已缓存" : "下载").font(DS.Typography.micro).foregroundStyle(.white)
                        }
                    }
                    .buttonStyle(.plain)

                    Button {
                        player.pause()
                        onOpenFullPlayer()
                    } label: {
                        VStack(spacing: DS.Spacing.xxs) {
                            Image(systemName: "arrow.up.left.and.arrow.down.right")
                                .font(DS.Typography.title)
                                .foregroundStyle(DS.Palette.brass)
                            Text("详情/弹幕").font(DS.Typography.micro).foregroundStyle(.white)
                        }
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, DS.Layout.gutter)
            .padding(.bottom, 28)
        }
        .onChange(of: isActive) { _, active in
            if !active { suspendPlayback() }
        }
        .onReceive(player.publisher(for: \.timeControlStatus).receive(on: RunLoop.main)) { status in
            guard isActive, wantsPlayback, !failed else { return }
            if status == .playing {
                isPlaying = true
                isLoading = false
            } else if status == .waitingToPlayAtSpecifiedRate {
                isLoading = true
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: AVPlayerItem.didPlayToEndTimeNotification).receive(on: RunLoop.main)) { notification in
            guard isActive, let item = notification.object as? AVPlayerItem, item === player.currentItem else { return }
            ended = true
            wantsPlayback = false
            suspendPlayback(keepFrame: true)
        }
        .task(id: LoadKey(active: isActive, wantsPlayback: wantsPlayback, retry: retry)) {
            guard isActive && wantsPlayback else { return }
            await startAutoPlay()
        }
        .onDisappear {
            suspendPlayback()
            player.replaceCurrentItem(with: nil)
            ended = false
        }
    }

    private var transportLabel: String {
        if ended { return "点按重播" }
        return wantsPlayback ? "点按暂停" : "点按继续播放"
    }

    private func togglePlayback() {
        guard isActive, !failed else { return }
        if wantsPlayback {
            wantsPlayback = false
            suspendPlayback(keepFrame: true)
        } else {
            // Use the same lifecycle-bound start path for pause, resume and replay.
            wantsPlayback = true
        }
    }

    private func suspendPlayback(keepFrame: Bool = false) {
        generation = UUID()
        player.currentItem?.cancelPendingSeeks()
        player.pause()
        if !keepFrame { isPlaying = false }
        isLoading = false
    }

    private func startAutoPlay() async {
        let ticket = UUID()
        generation = ticket
        failed = false
        isLoading = wantsPlayback
        do {
            // Do not dispatch two resolver requests for cards swiped past before paging settles.
            try await Task.sleep(for: .milliseconds(180))
        } catch { return }
        guard !Task.isCancelled, generation == ticket else { return }

        if player.currentItem == nil {
            if let localURL = offlineCache.localFileURL(for: video.bvid) {
                player.replaceCurrentItem(with: AVPlayerItem(url: localURL))
            } else {
                let cookie = BiliAuthStore.shared.cookieHeader
                let detail = await BiliNativeStreamClient.fetchVideoDetail(bvid: video.bvid)
                guard !Task.isCancelled, generation == ticket else { return }
                guard let cid = detail?.pages.first?.cid else { failPlayback(); return }
                let stream = await BiliNativeStreamClient.fetchPlayStream(bvid: video.bvid, cid: cid, qn: 64, cookie: cookie)
                guard !Task.isCancelled, generation == ticket else { return }
                guard let stream else { failPlayback(); return }
                var headers = [
                    "Referer": "https://www.bilibili.com/video/\(video.bvid)",
                    "User-Agent": BiliNativeStreamClient.safariUA
                ]
                if !cookie.isEmpty { headers["Cookie"] = cookie }
                streamURL = stream.url
                streamHeaders = headers
                let asset = AVURLAsset(url: stream.url, options: ["AVURLAssetHTTPHeaderFieldsKey": headers])
                player.replaceCurrentItem(with: AVPlayerItem(asset: asset))
            }
        }
        guard !Task.isCancelled, generation == ticket, wantsPlayback else { return }
        if ended {
            _ = await player.seek(to: .zero, toleranceBefore: .zero, toleranceAfter: .zero)
            guard !Task.isCancelled, generation == ticket, wantsPlayback else { return }
            ended = false
        }
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback)
        try? AVAudioSession.sharedInstance().setActive(true)
        BiliUsageTracker.shared.recordVideoClassification(title: video.title, tag: video.tag)
        player.play()

        for _ in 0..<24 {
            do { try await Task.sleep(for: .milliseconds(500)) } catch { return }
            guard !Task.isCancelled, generation == ticket, wantsPlayback else { return }
            if player.currentItem?.status == .failed { failPlayback(); return }
            if player.timeControlStatus == .playing { return }
        }
        if generation == ticket, !Task.isCancelled, wantsPlayback, player.timeControlStatus != .playing {
            failPlayback()
        }
    }

    private func failPlayback() {
        player.pause()
        player.replaceCurrentItem(with: nil)
        isLoading = false
        isPlaying = false
        failed = true
    }
}

private struct BiliLiveTarget: Identifiable { let id = UUID(); let url: URL }
private struct BiliAuthorTarget: Identifiable { let id = UUID(); let name: String }

// MARK: - B 站扩展接口客户端

enum BiliExtraAPI {
    private static let ua = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Safari/605.1.15"

    private static func request(_ urlString: String, cookie: String = "") async -> [String: Any]? {
        guard let url = URL(string: urlString) else { return nil }
        var req = URLRequest(url: url)
        req.setValue(ua, forHTTPHeaderField: "User-Agent")
        req.setValue("https://www.bilibili.com/", forHTTPHeaderField: "Referer")
        if !cookie.isEmpty { req.setValue(cookie, forHTTPHeaderField: "Cookie") }
        do {
            let (data, _) = try await URLSession.shared.data(for: req)
            return try JSONSerialization.jsonObject(with: data) as? [String: Any]
        } catch { return nil }
    }

    static func fetchDynamics(cookie: String) async -> [BiliDynamicItem] {
        guard !cookie.isEmpty,
              let root = await request("https://api.bilibili.com/x/polymer/web-dynamic/v1/feed/all?type=all", cookie: cookie),
              let data = root["data"] as? [String: Any],
              let items = data["items"] as? [[String: Any]] else { return [] }
        return items.prefix(20).compactMap { it in
            let id = (it["id_str"] as? String) ?? UUID().uuidString
            let mods = it["modules"] as? [String: Any]
            let author = ((mods?["module_author"] as? [String: Any])?["name"] as? String) ?? "UP主"
            let dyn = mods?["module_dynamic"] as? [String: Any]
            let desc = ((dyn?["desc"] as? [String: Any])?["text"] as? String) ?? ""
            let major = dyn?["major"] as? [String: Any]
            let archive = major?["archive"] as? [String: Any]
            let bvid = archive?["bvid"] as? String
            let title = archive?["title"] as? String
            let cover = (archive?["cover"] as? String)?.replacingOccurrences(of: "http://", with: "https://")
            return BiliDynamicItem(id: id, author: author, text: desc, videoBvid: bvid, videoTitle: title, coverURL: cover.flatMap(URL.init))
        }
    }

    static func fetchHotLives() async -> [BiliLiveRoom] {
        await fetchLiveArea(parentAreaID: 2, areaID: 0)
    }

    /// 专门拉取 B 站 CS2 正在开播的官方赛事台与热门解说间（免 VPN 免登录稳定 HTTP 200）
    static func fetchCS2LiveRooms() async -> [BiliLiveRoom] {
        guard let root = await request("https://api.bilibili.com/x/web-interface/search/type?search_type=live_room&keyword=CS2"),
              let data = root["data"] as? [String: Any],
              let list = data["result"] as? [[String: Any]] else {
            return await fetchLiveArea(parentAreaID: 2, areaID: 0)
        }
        return list.prefix(16).compactMap { r in
            guard let roomid = r["roomid"] as? Int else { return nil }
            let rawTitle = (r["title"] as? String) ?? "CS2 直播间"
            let title = rawTitle.replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
            let uname = (r["uname"] as? String) ?? "解说"
            let online = (r["online"] as? Int) ?? 0
            var cover = (r["uface"] as? String) ?? (r["cover"] as? String) ?? ""
            if cover.hasPrefix("//") { cover = "https:" + cover }
            cover = cover.replacingOccurrences(of: "http://", with: "https://")
            let url = URL(string: "https://live.bilibili.com/\(roomid)") ?? BiliLink.home
            return BiliLiveRoom(id: "\(roomid)", title: title, uname: uname, online: online, coverURL: URL(string: cover), roomURL: url)
        }
    }

    private static func fetchLiveArea(parentAreaID: Int, areaID: Int) async -> [BiliLiveRoom] {
        let q = areaID > 0 ? "platform=web&parent_area_id=\(parentAreaID)&area_id=\(areaID)&page=1" : "platform=web&parent_area_id=\(parentAreaID)&page=1"
        guard let root = await request("https://api.live.bilibili.com/xlive/web-interface/v1/second/getList?\(q)"),
              let data = root["data"] as? [String: Any],
              let list = data["list"] as? [[String: Any]] else { return [] }
        return list.prefix(16).compactMap { r in
            guard let roomid = r["roomid"] as? Int else { return nil }
            let title = (r["title"] as? String) ?? "B 站直播间"
            let uname = (r["uname"] as? String) ?? "主播"
            let online = (r["online"] as? Int) ?? 0
            let cover = ((r["cover"] as? String) ?? (r["user_cover"] as? String) ?? "").replacingOccurrences(of: "http://", with: "https://")
            let url = URL(string: "https://live.bilibili.com/\(roomid)") ?? BiliLink.home
            return BiliLiveRoom(id: "\(roomid)", title: title, uname: uname, online: online, coverURL: URL(string: cover), roomURL: url)
        }
    }

    static func fetchDMSessions(cookie: String) async -> [BiliDMSession] {
        guard !cookie.isEmpty,
              let root = await request("https://api.vc.bilibili.com/session_svr/v1/session_svr/get_sessions?session_type=1&group_fold=1&unfollow_fold=0&sort_rule=2", cookie: cookie),
              let data = root["data"] as? [String: Any],
              let list = data["session_list"] as? [[String: Any]] else { return [] }
        return list.prefix(20).compactMap { s in
            let tid = (s["talker_id"] as? Int64) ?? Int64(s["talker_id"] as? Int ?? 0)
            let lastMsg = s["last_msg"] as? [String: Any]
            let content = (lastMsg?["content"] as? String) ?? "（暂无文本预览）"
            let bvid = extractBV(from: content)
            return BiliDMSession(id: "\(tid)", talkerID: tid, preview: content, detectedBvid: bvid)
        }
    }

    static func fetchUserVideos(mid: String, cookie: String) async -> [BiliFeedVideo] {
        guard let root = await request("https://api.bilibili.com/x/space/arc/search?mid=\(mid)&ps=12&pn=1", cookie: cookie),
              let data = root["data"] as? [String: Any],
              let list = (data["list"] as? [String: Any])?["vlist"] as? [[String: Any]] else { return [] }
        return list.compactMap { v in
            guard let bvid = v["bvid"] as? String else { return nil }
            let pic = ((v["pic"] as? String) ?? "").replacingOccurrences(of: "http://", with: "https://")
            return BiliFeedVideo(
                bvid: bvid,
                title: (v["title"] as? String) ?? bvid,
                coverURL: URL(string: pic),
                author: (v["author"] as? String) ?? "UP主",
                durationSec: 0,
                views: (v["play"] as? Int) ?? 0,
                likes: 0,
                tag: "投稿"
            )
        }
    }

    static func searchVideosByAuthor(author: String, cookie: String) async -> [BiliFeedVideo] {
        guard let enc = author.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed),
              let root = await request("https://api.bilibili.com/x/web-interface/search/type?search_type=video&keyword=\(enc)", cookie: cookie),
              let data = root["data"] as? [String: Any],
              let list = data["result"] as? [[String: Any]] else { return [] }
        return list.prefix(12).compactMap { v in
            guard let bvid = v["bvid"] as? String else { return nil }
            var pic = (v["pic"] as? String) ?? ""
            if pic.hasPrefix("//") { pic = "https:" + pic }
            let rawTitle = (v["title"] as? String) ?? bvid
            let cleanTitle = rawTitle.replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
            return BiliFeedVideo(
                bvid: bvid,
                title: cleanTitle,
                coverURL: URL(string: pic),
                author: (v["author"] as? String) ?? author,
                durationSec: 0,
                views: (v["play"] as? Int) ?? 0,
                likes: (v["like"] as? Int) ?? 0,
                tag: "投稿"
            )
        }
    }

    static func extractBV(from text: String) -> String? {
        guard let range = text.range(of: "BV[0-9A-Za-z]{10}", options: .regularExpression) else { return nil }
        return String(text[range])
    }
}
