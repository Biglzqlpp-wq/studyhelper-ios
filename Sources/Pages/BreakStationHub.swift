import SwiftUI

/// 休息区（Tab 3 · BREAK）：合并原休整护航站与课间驿站，顶部栏真实切换各模块，零冗余重复入口。
struct BreakStationHub: View {
    @Environment(\.colorScheme) private var colorScheme
    @EnvironmentObject private var store: LocalStore
    @ObservedObject private var news = NewsStore.shared
    @ObservedObject private var cs2 = CS2MatchStore.shared
    @ObservedObject private var biliUsage = BiliUsageTracker.shared

    @State private var segment: Segment = .bili
    @State private var showStandaloneBili = false
    @State private var biliURL: URL = BiliLink.home
    @State private var showFullNews = false
    @State private var readingArticle: NewsArticle? = nil
    @State private var rechargeActive = false
    @State private var rechargeRemainSec = 900
    private let rechargeTicker = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    enum Segment: String, CaseIterable, Identifiable {
        case bili     = "B 站"
        case cs2      = "CS2 赛程"
        case news     = "快讯"
        case recovery = "休息充电"
        var id: String { rawValue }
    }

    private var breakSummary: String {
        let now = Date()
        if let game = cs2.matches.first(where: { $0.isMarkedLive || $0.timestamp > now }) {
            let lead = game.isMarkedLive ? "赛况快照" : CS2ChinaTime.shortLabel(for: game.timestamp)
            let versus = game.left.score.isEmpty || game.right.score.isEmpty ? "VS" : "\(game.left.score) : \(game.right.score)"
            return "\(lead)  \(game.left.name)  \(versus)  \(game.right.name)"
        }
        return cs2.loading ? "正在更新赛程" : "休息几分钟，回到上次的学习进度"
    }
    var body: some View {
        LSPage(no: "03", en: "BREAK STATION", title: "课间",
               subtitle: "已休闲观看 \(biliUsage.todayLeisureMinutes) 分钟",
               sideTop: segment.rawValue,
               sideBottom: "RELAX", back: false) {

            // 紧凑视觉头卡（压薄高度让首屏立刻露出主内容）
            let isDay = (colorScheme == .light)
            HStack(alignment: .center, spacing: 10) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("课间 · \(segment.rawValue)")
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(isDay ? Color(hex: 0x101926) : .white)
                    Text(breakSummary)
                        .font(.system(size: 11))
                        .foregroundStyle(isDay ? Color(hex: 0x3B5066) : Color.white.opacity(0.76))
                        .lineLimit(1)
                }
                Spacer(minLength: 4)
            }
            .padding(.horizontal, 13).padding(.vertical, 10)
            .frame(maxWidth: .infinity, minHeight: 58, alignment: .leading)
            .background {
                Color.clear
                    .overlay {
                        Image(isDay ? "StarWolfBreakBannerDay" : "StarWolfBreakBanner")
                            .resizable()
                            .scaledToFill()
                    }
                    .clipped()
                    .overlay {
                        LinearGradient(
                            colors: isDay
                                ? [Color.white.opacity(0.92), Color.white.opacity(0.62), Color.white.opacity(0.10)]
                                : [Color(hex: 0x0B121E, opacity: 0.90), Color(hex: 0x0B121E, opacity: 0.56), Color(hex: 0x0B121E, opacity: 0.14)],
                            startPoint: .leading, endPoint: .trailing
                        )
                    }
                    .allowsHitTesting(false)
            }
            .clipShape(CutCornerShape(cut: 6))
            .contentShape(CutCornerShape(cut: 6))
            .overlay { CutCornerShape(cut: 6).stroke(DS.Palette.brass.opacity(0.35), lineWidth: 1).allowsHitTesting(false) }

            // 顶部可横向拖动导航栏（真正切换下方主内容，外弹项带 ↗ 标识）
            SectionTopBar(
                scopeKey: "break_station_top",
                items: [
                    SectionTopBarItem(id: Segment.bili.rawValue, title: "B 站", icon: "play.tv.fill"),
                    SectionTopBarItem(id: Segment.cs2.rawValue, title: "CS2 赛程", icon: "scope"),
                    SectionTopBarItem(id: Segment.news.rawValue, title: "快讯", icon: "newspaper.fill"),
                    SectionTopBarItem(id: Segment.recovery.rawValue, title: "休息充电", icon: "leaf.fill"),
                    SectionTopBarItem(id: "bookshelf", title: "电子书/漫画", icon: "books.vertical.fill", isExternal: true),
                    SectionTopBarItem(id: "dosports", title: "运动", icon: "figure.run", isExternal: true)
                ],
                selectedID: Binding(
                    get: { segment.rawValue },
                    set: { val in
                        if val == "bookshelf" {
                            IndustrialNavState.shared.sidebarRoute = .bookshelf
                        } else if val == "dosports" {
                            IndustrialNavState.shared.sidebarRoute = .doSports
                        } else if let s = Segment(rawValue: val) {
                            withAnimation(.easeInOut(duration: 0.18)) {
                                segment = s
                            }
                        }
                    }
                )
            )

            // B 站纯娱乐超时柔性分流条（学习视频免计）
            if biliUsage.todayLeisureMinutes >= TodayDeepIntelligenceEngine.shared.biliLeisureLimitMin {
                DSCard(padding: 12) {
                    VStack(alignment: .leading, spacing: 8) {
                        Label("今日 B 站娱乐已用 \(biliUsage.todayLeisureMinutes) 分钟（学习视频 \(biliUsage.todayStudyMinutes) 分钟不计入）", systemImage: "sparkles")
                            .font(.system(size: 11.5, weight: .bold))
                            .foregroundStyle(DS.Palette.brass)
                        HStack(spacing: 8) {
                            Button("回首页学习") {
                                DSHaptics.tap()
                                AppFlowCoordinator.shared.selectedTab = 0
                            }
                            .font(.system(size: 11.5, weight: .bold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 10).padding(.vertical, 6)
                            .background(DS.Palette.accent)
                            .clipShape(CutCornerShape(cut: 6))

                            Button("拉伸 5 分钟") {
                                DSHaptics.tap()
                                IndustrialNavState.shared.sidebarRoute = .doSports
                            }
                            .font(.system(size: 11.5, weight: .bold))
                            .foregroundStyle(DS.Palette.success)
                            .padding(.horizontal, 10).padding(.vertical, 6)
                            .background(DS.Palette.success.opacity(0.15))
                            .clipShape(CutCornerShape(cut: 6))

                            Button("看电子书") {
                                DSHaptics.tap()
                                IndustrialNavState.shared.sidebarRoute = .bookshelf
                            }
                            .font(.system(size: 11.5, weight: .bold))
                            .foregroundStyle(DS.Palette.cold)
                            .padding(.horizontal, 10).padding(.vertical, 6)
                            .background(DS.Palette.card3)
                            .clipShape(CutCornerShape(cut: 6))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            // 根据顶部栏真实切换主内容（零重复入口、全站唯一 CS2 数据源）
            switch segment {
            case .bili:
                biliSectionBody
            case .cs2:
                CS2MatchCenterView(onOpenBiliSearch: { kw in
                    if let u = BiliLink.destination(for: kw) { biliURL = u }
                    showStandaloneBili = true
                })
            case .news:
                newsSectionBody
            case .recovery:
                recoverySectionBody
            }
        }
        .fullScreenCover(isPresented: $showStandaloneBili) {
            BiliNativePage(initialURL: biliURL, showCloseButton: true)
                .environmentObject(store)
                .studyToneColorScheme()
        }
        .sheet(isPresented: $showFullNews) {
            NewsHubSheet()
                .environmentObject(store)
                .studyToneColorScheme()
        }
        .sheet(item: $readingArticle) { art in
            NewsArticleReaderView(article: art)
                .studyToneColorScheme()
        }
        .onReceive(rechargeTicker) { _ in
            guard rechargeActive else { return }
            if rechargeRemainSec > 0 { rechargeRemainSec -= 1 }
            else {
                rechargeActive = false
                DSHaptics.success()
            }
        }
        .task {
            await cs2.refresh(manual: false)
        }
        .task {
            await news.refresh(NewsStore.front, manual: false)
        }
    }

    // MARK: - 1. B 站板块（保持原 B 站独立页风格不动）

    private var biliSectionBody: some View {
        VStack(spacing: 12) {
            Button {
                DSHaptics.tap()
                biliURL = BiliLink.home
                showStandaloneBili = true
            } label: {
                DSCard(padding: 15) {
                    HStack(spacing: 12) {
                        Image(systemName: "play.rectangle.fill")
                            .font(.system(size: 26, weight: .bold))
                            .foregroundStyle(DS.Palette.accent)
                            .frame(width: 48, height: 48)
                            .background(DS.Palette.accentSoft)
                            .clipShape(CutCornerShape(cut: 6))
                        VStack(alignment: .leading, spacing: 4) {
                            Text("打开 B 站本地客户端")
                                .font(.system(size: 16, weight: .bold))
                                .foregroundStyle(DS.Palette.text1)
                            Text(BiliAuthStore.shared.isLoggedIn
                                 ? "\(BiliAuthStore.shared.username) · Lv\(BiliAuthStore.shared.level) · 硬币 \(Int(BiliAuthStore.shared.coinCount))"
                                 : "支持扫码登录 · 横屏 120Hz 弹幕 · 动态/直播/私信/短视频")
                                .font(DS.Typography.caption)
                                .foregroundStyle(DS.Palette.text3)
                                .lineLimit(2)
                        }
                        Spacer()
                        Image(systemName: "chevron.right")
                            .foregroundStyle(DS.Palette.text4)
                    }
                }
            }
            .buttonStyle(.plain)

            DSCard(padding: 13) {
                HStack {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("今日双轨时长统计")
                            .font(DS.Typography.small)
                            .foregroundStyle(DS.Palette.text4)
                        Text("学习视频 \(biliUsage.todayStudyMinutes) 分钟 · 娱乐放松 \(biliUsage.todayLeisureMinutes) 分钟")
                            .font(.system(size: 13.5, weight: .bold, design: .monospaced))
                            .foregroundStyle(DS.Palette.text1)
                    }
                    Spacer()
                    Image(systemName: "clock.badge.checkmark")
                        .foregroundStyle(DS.Palette.success)
                }
            }
        }
    }

    // MARK: - 2. 快讯板块

    private var newsSectionBody: some View {
        let list = news.articles(NewsStore.front, now: Date())
        return VStack(spacing: 10) {
            HStack {
                Text("最新全球 & 电竞快讯")
                    .font(DS.Typography.sectionTitle)
                    .foregroundStyle(DS.Palette.text2)
                Spacer()
                Button("全部快讯与翻译 ›") {
                    DSHaptics.tap()
                    showFullNews = true
                }
                .font(.system(size: 12, weight: .bold))
                .foregroundStyle(DS.Palette.accent)
            }

            if list.isEmpty {
                IndustrialEmptyStateView(
                    code: "NEWS / LOADING",
                    icon: "newspaper",
                    title: "暂无快讯缓存",
                    guidance: "点击下方刷新按钮即可拉取 HLTV、科技与全球最新快讯，支持去广告原生阅读与全文翻译。",
                    actionTitle: "立即刷新快讯",
                    action: { Task { await news.refresh(NewsStore.front, manual: true) } }
                )
            } else {
                ForEach(list.prefix(8)) { art in
                    Button {
                        DSHaptics.tap()
                        readingArticle = art
                    } label: {
                        DSCard(padding: 12) {
                            VStack(alignment: .leading, spacing: 5) {
                                HStack {
                                    Text(art.source.title)
                                        .font(.system(size: 10.5, weight: .bold))
                                        .foregroundStyle(art.source == .hltv ? DS.Palette.brass : DS.Palette.accent)
                                    Spacer()
                                    Text(art.published.formatted(.dateTime.month().day().hour().minute()))
                                        .font(.system(size: 10.5, design: .monospaced))
                                        .foregroundStyle(DS.Palette.text4)
                                }
                                Text(art.title)
                                    .font(.system(size: 14, weight: .semibold))
                                    .foregroundStyle(DS.Palette.text1)
                                    .multilineTextAlignment(.leading)
                                    .lineLimit(2)
                            }
                        }
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    // MARK: - 3. 休息充电（原休整护航站合并）

    private var recoverySectionBody: some View {
        VStack(spacing: 12) {
            DSCard(padding: 15) {
                HStack(spacing: 12) {
                    Image(systemName: "leaf.fill")
                        .font(.system(size: 22))
                        .foregroundStyle(DS.Palette.success)
                        .frame(width: 44, height: 44)
                        .background(DS.Palette.success.opacity(0.14))
                        .clipShape(CutCornerShape(cut: 6))
                    VStack(alignment: .leading, spacing: 4) {
                        Text("15 分钟休息充电闹钟")
                            .font(.system(size: 15, weight: .bold))
                            .foregroundStyle(DS.Palette.text1)
                        Text(rechargeActive
                             ? String(format: "剩余 %02d:%02d · 闭眼放空或听首轻音乐", rechargeRemainSec / 60, rechargeRemainSec % 60)
                             : "到点轻震提醒收心，安心小憩不超时")
                            .font(DS.Typography.caption)
                            .foregroundStyle(DS.Palette.text3)
                    }
                    Spacer()
                    Button {
                        DSHaptics.tap()
                        if rechargeActive { rechargeActive = false }
                        else { rechargeRemainSec = 900; rechargeActive = true }
                    } label: {
                        Text(rechargeActive ? "停止" : "开始 15m")
                            .font(.system(size: 12, weight: .bold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 12).padding(.vertical, 8)
                            .background(rechargeActive ? DS.Palette.warning : DS.Palette.success)
                            .clipShape(CutCornerShape(cut: 6))
                    }
                    .buttonStyle(.plain)
                }
            }

            HStack(spacing: 10) {
                Button {
                    DSHaptics.tap()
                    IndustrialNavState.shared.sidebarRoute = .doSports
                } label: {
                    DSCard(padding: 13) {
                        VStack(alignment: .leading, spacing: 5) {
                            Image(systemName: "figure.cooldown").font(.title3).foregroundStyle(DS.Palette.success)
                            Text("课间 5 分钟拉伸").font(.system(size: 13.5, weight: .bold)).foregroundStyle(DS.Palette.text1)
                            Text("活动肩颈快速恢复精力").font(DS.Typography.small).foregroundStyle(DS.Palette.text4)
                        }
                    }
                }
                .buttonStyle(.plain)

                Button {
                    DSHaptics.tap()
                    IndustrialNavState.shared.sidebarRoute = .bookshelf
                } label: {
                    DSCard(padding: 13) {
                        VStack(alignment: .leading, spacing: 5) {
                            Image(systemName: "books.vertical.fill").font(.title3).foregroundStyle(DS.Palette.brass)
                            Text("电子书与漫画").font(.system(size: 13.5, weight: .bold)).foregroundStyle(DS.Palette.text1)
                            Text("看一话漫画或读几页书").font(DS.Typography.small).foregroundStyle(DS.Palette.text4)
                        }
                    }
                }
                .buttonStyle(.plain)
            }
        }
    }
}
