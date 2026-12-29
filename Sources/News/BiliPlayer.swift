import SwiftUI
import WebKit
import Combine

private struct BiliWebSurface: UIViewRepresentable {
    let browser: BiliBrowser
    func makeUIView(context: Context) -> WKWebView {
        browser.open(browser.start)
        return browser.web
    }
    func updateUIView(_ view: WKWebView, context: Context) {}
}

struct BiliPlayer: View {
    @StateObject private var browser: BiliBrowser
    @EnvironmentObject private var store: LocalStore
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var phase
    @FocusState private var editing: Bool
    @State private var query = ""
    @State private var current: URL?
    @State private var loading = true
    @State private var canGoBack = false
    @State private var progress = 0.0
    @State private var showList = false
    @State private var clearLogin = false
    @State private var invalidQuery = false
    @State private var lastDetail: BiliClip?
    @State private var segment: Date?
    @State private var elapsed: TimeInterval = 0
    private let lessonBV: String?
    private let onLessonExit: ((TimeInterval) -> Void)?

    init(space: String, start: URL = BiliLink.home, lessonBV: String? = nil,
         onLessonExit: ((TimeInterval) -> Void)? = nil) {
        _browser = StateObject(wrappedValue: BiliBrowser(space: space, start: start))
        self.lessonBV = lessonBV
        self.onLessonExit = onLessonExit
    }

    private var isPlayer: Bool { current?.host == "player.bilibili.com" }
    private var clip: BiliClip? {
        guard let clip = BiliClip(current, title: isPlayer ? nil : browser.web.title) else { return nil }
        if isPlayer, let lastDetail, lastDetail.id == clip.id { return lastDetail }
        return browser.saved.first(where: { $0.id == clip.id }) ?? clip
    }
    private var timing: Bool {
        lessonBV != nil && clip?.bv == lessonBV && phase == .active && !loading
            && browser.problem == nil && !showList && !browser.clearing && store.spaceID == browser.space
    }

    var body: some View {
        VStack(spacing: 0) {
            if store.spaceID == browser.space {
                header
                ZStack(alignment: .top) {
                    BiliWebSurface(browser: browser)
                    if loading {
                        ProgressView(value: progress).progressViewStyle(.linear).tint(DS.Palette.brass)
                    }
                    if let problem = browser.problem {
                        HStack {
                            Text(problem).font(.footnote)
                            Spacer()
                            Button("重试") { browser.refresh() }
                        }.padding(DS.Spacing.md).background(DS.Palette.card)
                    }
                }
                Divider()
                if !editing { bottomBar }
            }
        }
        .background(DS.Palette.canvas)
        .foregroundStyle(DS.Palette.text1)
        .tint(DS.Palette.brass)
        .disabled(browser.clearing)
        .overlay { if browser.clearing { ProgressView("正在清除登录状态") } }
        .onReceive(browser.web.publisher(for: \.url)) { current = $0 }
        .onReceive(browser.web.publisher(for: \.isLoading)) { value in
            loading = value
            if !value, browser.web.url?.host != "player.bilibili.com",
               let detail = BiliClip(browser.web.url, title: browser.web.title) { lastDetail = detail }
        }
        .onReceive(browser.web.publisher(for: \.canGoBack)) { canGoBack = $0 }
        .onReceive(browser.web.publisher(for: \.estimatedProgress)) { progress = $0 }
        .sheet(isPresented: $showList) { savedVideos.studyToneColorScheme() }
        .alert("请输入关键词、BV 号或 B 站视频链接", isPresented: $invalidQuery) {
            Button("重新输入") { editing = true }
        }
        .confirmationDialog("清除此学习账号在本机的 B 站登录和网页缓存？本机片单保留。",
                            isPresented: $clearLogin, titleVisibility: .visible) {
            Button("清除并关闭", role: .destructive) { browser.clearLogin { dismiss() } }
            Button("取消", role: .cancel) {}
        }
        .onChange(of: store.spaceID) { _, space in
            guard space != browser.space else { return }
            showList = false
            browser.close()
            dismiss()
        }
        .onChange(of: timing, initial: true) { _, active in updateTiming(active) }
        .onDisappear {
            browser.close()
            updateTiming(false)
            if store.spaceID == browser.space, elapsed >= 2 { onLessonExit?(min(elapsed, 14400)) }
            elapsed = 0
        }
    }

    private func updateTiming(_ active: Bool) {
        let now = Date()
        if let segment { elapsed += max(0, now.timeIntervalSince(segment)) }
        segment = active ? now : nil
    }

    private var header: some View {
        HStack(spacing: 0) {
            Button { dismiss() } label: {
                Image(systemName: "xmark").frame(width: 44, height: 44)
            }.accessibilityLabel("关闭 B 站")
            HStack(spacing: DS.Spacing.tight) {
                Image(systemName: "magnifyingglass").foregroundStyle(DS.Palette.text3)
                TextField("搜 B 站 / 粘贴 BV", text: $query)
                    .font(.subheadline).focused($editing)
                    .textInputAutocapitalization(.never).autocorrectionDisabled()
                    .submitLabel(.search).onSubmit(submit)
                if !query.isEmpty {
                    Button { query = "" } label: { Image(systemName: "xmark.circle.fill") }
                        .accessibilityLabel("清空搜索")
                }
            }.padding(.horizontal, DS.Spacing.control).frame(minHeight: 36).background(DS.Palette.card)
            if editing {
                Button("取消") { editing = false; query = "" }.padding(.horizontal, DS.Spacing.sm)
            } else {
                if !loading, let clip {
                    Button { browser.open(isPlayer ? clip.url : clip.player) } label: {
                        Image(systemName: isPlayer ? "text.bubble" : "play.fill")
                            .frame(width: 40, height: 44)
                    }.accessibilityLabel(isPlayer ? "视频详情与评论" : "在这里播放")
                    let saved = browser.saved.contains { $0.id == clip.id }
                    Button { browser.toggle(clip) } label: {
                        Image(systemName: saved ? "bookmark.fill" : "bookmark")
                            .frame(width: 44, height: 44).foregroundStyle(DS.Palette.brass)
                    }.accessibilityLabel(saved ? "移出本机片单" : "加入本机片单")
                }
                Menu {
                    Button { browser.open(BiliLink.login) } label: { Label("登录 B 站", systemImage: "person.badge.key") }
                    Button { browser.open(BiliLink.watchLater) } label: { Label("B 站稍后再看", systemImage: "text.badge.checkmark") }
                    Button { browser.open(BiliLink.history) } label: { Label("B 站历史", systemImage: "clock") }
                    Button { browser.refresh() } label: { Label("刷新", systemImage: "arrow.clockwise") }
                    Button { browser.switchMode() } label: {
                        Label(browser.desktop ? "手机版" : "电脑版", systemImage: "display")
                    }
                    if let clip {
                        ShareLink(item: clip.url) { Label("分享视频", systemImage: "square.and.arrow.up") }
                        Link(destination: clip.url) { Label("用 B 站或浏览器打开", systemImage: "arrow.up.right.square") }
                    }
                    Divider()
                    Button(role: .destructive) { clearLogin = true } label: {
                        Label("清除 B 站登录", systemImage: "rectangle.portrait.and.arrow.right")
                    }
                } label: {
                    Image(systemName: "ellipsis").frame(width: 44, height: 44)
                }.accessibilityLabel("登录与更多操作")
            }
        }
        .font(.body.weight(.medium)).buttonStyle(.plain).padding(.vertical, DS.Spacing.xxs)
    }

    private func submit() {
        guard let url = BiliLink.destination(for: query) else { invalidQuery = true; return }
        query = ""
        editing = false
        browser.open(url)
    }

    private var bottomBar: some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                tab("返回", "chevron.backward") { browser.web.goBack() }
                    .disabled(!canGoBack).opacity(canGoBack ? 1 : 0.34)
                tab("推荐", "play.rectangle", active: current?.path == "/" && current?.host == "m.bilibili.com") {
                    browser.open(BiliLink.home)
                }
                tab("动态", "bolt.horizontal.circle", active: current?.host == "t.bilibili.com") {
                    browser.open(BiliLink.feed)
                }
                tab("片单", "bookmark", active: showList) {
                    browser.web.pauseAllMediaPlayback(completionHandler: nil)
                    showList = true
                }
                tab("我的", "person.crop.circle", active: current?.path == "/space" || current?.host == "passport.bilibili.com") {
                    browser.open(BiliLink.profile)
                }
            }
            if browser.isTemporary {
                Text("访客模式 · 关闭后清除登录和片单").font(.caption2).foregroundStyle(DS.Palette.text3)
            }
        }.padding(.bottom, DS.Spacing.xs)
    }

    private func tab(_ title: String, _ icon: String, active: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: DS.Spacing.xxs) {
                Image(systemName: icon).font(.body)
                Text(title).font(.caption2.weight(.medium))
            }
            .frame(maxWidth: .infinity, minHeight: 50)
            .contentShape(Rectangle())
            .foregroundStyle(active ? DS.Palette.brass : DS.Palette.text2)
        }.buttonStyle(.plain)
    }

    private var savedVideos: some View {
        NavigationStack {
            List {
                ForEach(browser.saved) { video in
                    Button {
                        showList = false
                        browser.open(video.player)
                    } label: {
                        HStack(spacing: DS.Spacing.md) {
                            Image(systemName: "play.rectangle.fill").foregroundStyle(DS.Palette.brass)
                            VStack(alignment: .leading, spacing: DS.Spacing.xxs) {
                                Text(video.title).lineLimit(2).foregroundStyle(DS.Palette.text1)
                                Text("\(video.bv) · P\(video.page)").font(.caption).foregroundStyle(DS.Palette.text3)
                            }
                        }.frame(minHeight: 44)
                    }.swipeActions {
                        Button("移除", role: .destructive) { browser.toggle(video) }
                    }
                }
            }
            .overlay {
                if browser.saved.isEmpty {
                    ContentUnavailableView("片单为空", systemImage: "bookmark",
                                           description: Text("在 BV 视频页点书签加入片单。"))
                }
            }
            .navigationTitle(browser.isTemporary ? "临时片单" : "本机片单")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("完成") { showList = false } } }
        }
    }
}
