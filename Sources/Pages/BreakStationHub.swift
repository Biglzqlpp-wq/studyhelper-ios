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
    @Environment(\.isStudyTabActive) private var front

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
            let versus = !game.isMarkedLive || game.left.score.isEmpty || game.right.score.isEmpty ? "VS" : "\(game.left.score) : \(game.right.score)"
            return "\(lead)  \(game.left.name)  \(versus)  \(game.right.name)"
        }
        return cs2.loading ? "正在更新赛程" : "休息几分钟，回到上次的学习进度"
    }
    var body: some View {
        LSPage(no: "03", en: "BREAK", title: "课间",
               subtitle: "先定好休息时间，结束后回到今天的任务。", back: false) {
            StudyRestLandscape()
            if segment != .cs2 {
                Button { segment = .cs2 } label: {
                    DSCard {
                        VStack(alignment:.leading,spacing:DS.Spacing.sm) {
                            Label("CS2 · 赛程",systemImage:"scope")
                                .font(.caption.bold()).foregroundStyle(DS.Palette.accent)
                            Text(breakSummary).font(.headline).multilineTextAlignment(.leading)
                                .fixedSize(horizontal:false,vertical:true)
                        }
                    }
                }.buttonStyle(.plain)
            }
            Picker("课间内容",selection:$segment) {
                ForEach(Segment.allCases) { s in
                    Text(s == .cs2 ? "赛程" : s == .recovery ? "活动" : s.rawValue).tag(s)
                }
            }
            .pickerStyle(.segmented)
            if segment == .bili && biliUsage.todayLeisureMinutes >= TodayDeepIntelligenceEngine.shared.biliLeisureLimitMin {
                Label("今日已观看 \(biliUsage.todayLeisureMinutes) 分钟，学习视频未计入。",systemImage:"clock")
                    .font(.footnote).foregroundStyle(DS.Palette.text2)
            }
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
                RestSiteCollection()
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
        .task(id: front) {
            guard front else { return }
            await cs2.refresh(manual: false)
        }
        .task(id: front && segment == .news) {
            guard front, segment == .news else { return }
            await news.refresh(NewsStore.front, manual: false)
        }
    }

    private var biliSectionBody: some View {
        VStack(spacing: DS.Spacing.md) {
            Button {
                DSHaptics.tap()
                biliURL = BiliLink.home
                showStandaloneBili = true
            } label: {
                DSCard(padding: DS.Layout.gutter) {
                    HStack(spacing: DS.Spacing.md) {
                        Image(systemName: "play.rectangle.fill")
                            .font(DS.Typography.display.weight(.bold))
                            .foregroundStyle(DS.Palette.accent)
                            .frame(width: 48, height: 48)
                            .background(DS.Palette.accentSoft)
                            .clipShape(CutCornerShape(cut: 6))
                        VStack(alignment: .leading, spacing: DS.Spacing.xs) {
                            Text("看哔哩哔哩")
                                .font(DS.Typography.reading.weight(.bold))
                                .foregroundStyle(DS.Palette.text1)
                            Text(BiliAuthStore.shared.isLoggedIn
                                 ? "\(BiliAuthStore.shared.username) · Lv\(BiliAuthStore.shared.level) · 硬币 \(Int(BiliAuthStore.shared.coinCount))"
                                 : "扫码登录，继续看收藏的视频")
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

            DSCard(padding: DS.Layout.gutter) {
                HStack {
                    VStack(alignment: .leading, spacing: DS.Spacing.xxs) {
                        Text("今日双轨时长统计")
                            .font(DS.Typography.small)
                            .foregroundStyle(DS.Palette.text4)
                        Text("学习视频 \(biliUsage.todayStudyMinutes) 分钟 · 娱乐放松 \(biliUsage.todayLeisureMinutes) 分钟")
                            .font(DS.Typography.caption.monospaced().weight(.bold))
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
        return VStack(spacing: DS.Spacing.control) {
            HStack {
                Text("最新全球 & 电竞快讯")
                    .font(DS.Typography.sectionTitle)
                    .foregroundStyle(DS.Palette.text2)
                Spacer()
                Button("全部快讯与翻译 ›") {
                    DSHaptics.tap()
                    showFullNews = true
                }
                .font(DS.Typography.small.weight(.bold))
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
                        DSCard(padding: DS.Spacing.md) {
                            VStack(alignment: .leading, spacing: DS.Spacing.xs) {
                                HStack {
                                    Text(art.source.title)
                                        .font(DS.Typography.micro.weight(.bold))
                                        .foregroundStyle(art.source == .hltv ? DS.Palette.brass : DS.Palette.accent)
                                    Spacer()
                                    Text(art.published.formatted(.dateTime.month().day().hour().minute()))
                                        .font(DS.Typography.micro.monospaced())
                                        .foregroundStyle(DS.Palette.text4)
                                }
                                Text(art.title)
                                    .font(DS.Typography.caption.weight(.semibold))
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
        VStack(alignment:.leading,spacing:DS.Layout.gutter) {
            Text("让眼睛离开屏幕，起身活动一会儿。").font(.subheadline)
            HStack(spacing:DS.Layout.inset) {
                Button {
                    DSHaptics.tap()
                    IndustrialNavState.shared.sidebarRoute = .doSports
                } label: {
                    DSCard(padding: DS.Layout.gutter) {
                        VStack(alignment: .leading, spacing: DS.Spacing.xs) {
                            Image(systemName: "figure.cooldown").font(.title3).foregroundStyle(DS.Palette.success)
                            Text("课间 5 分钟拉伸").font(DS.Typography.caption.weight(.bold)).foregroundStyle(DS.Palette.text1)
                            Text("活动肩颈快速恢复精力").font(DS.Typography.small).foregroundStyle(DS.Palette.text4)
                        }
                    }
                }
                .buttonStyle(.plain)

                Button {
                    DSHaptics.tap()
                    IndustrialNavState.shared.sidebarRoute = .bookshelf
                } label: {
                    DSCard(padding: DS.Layout.gutter) {
                        VStack(alignment: .leading, spacing: DS.Spacing.xs) {
                            Image(systemName: "books.vertical.fill").font(.title3).foregroundStyle(DS.Palette.brass)
                            Text("电子书与漫画").font(DS.Typography.caption.weight(.bold)).foregroundStyle(DS.Palette.text1)
                            Text("看一话漫画或读几页书").font(DS.Typography.small).foregroundStyle(DS.Palette.text4)
                        }
                    }
                }
                .buttonStyle(.plain)
            }
        }
    }
}

// The rest timer is owned by StudyRestLandscape. Site editing lives only in the Break tab.
private struct RestSiteCollection: View {
    @EnvironmentObject private var store: LocalStore
    @ObservedObject private var relaxStore = RelaxSanctuaryStore.shared
    @State private var activeRelaxSite: RelaxSiteItem? = nil
    @State private var relaxCategory: RelaxSiteCategory? = nil
    @State private var showAddRelaxBox: Bool = false
    @State private var newRelaxCategory: RelaxSiteCategory = .anime
    @State private var newRelaxName: String = ""
    @State private var newRelaxUrl: String = ""
    @State private var newRelaxDesc: String = ""

    var body:some View {
        let filteredSites=relaxStore.sites.filter { relaxCategory == nil || $0.category == relaxCategory }
        VStack(alignment:.leading,spacing:DS.Layout.gutter) {
            HStack {
                Text("收藏的站点").font(.headline)
                Spacer()
                Button { showAddRelaxBox.toggle() } label: {
                    Label(showAddRelaxBox ? "收起" : "添加",systemImage:showAddRelaxBox ? "minus" : "plus")
                }
            }
            if showAddRelaxBox {
                DSCard(padding: DS.Layout.gutter) {
                    VStack(alignment: .leading, spacing: DS.Spacing.sm) {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: DS.Spacing.tight) {
                                ForEach(RelaxSiteCategory.allCases) { cat in
                                    let active = newRelaxCategory == cat
                                    Button {
                                        DSHaptics.tap()
                                        newRelaxCategory = cat
                                    } label: {
                                        Text(cat.label)
                                            .font(.system(size: 11.5, weight: active ? .bold : .medium))
                                            .foregroundStyle(active ? Color.black : DS.Palette.text2)
                                            .padding(.horizontal, DS.Spacing.sm)
                                            .frame(height: 28)
                                            .background(active ? DS.Palette.success : DS.Palette.canvas)
                                            .overlay(Rectangle().stroke(active ? DS.Palette.success : DS.Palette.separator, lineWidth: 1))
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                        TextField("名称（如：我常看的番剧站 / QQ音乐歌单）", text: $newRelaxName)
                            .font(DS.Typography.caption)
                            .foregroundStyle(DS.Palette.text1)
                            .padding(DS.Spacing.sm)
                            .background(DS.Palette.canvas)
                            .clipShape(RoundedRectangle(cornerRadius: DS.Layout.tile, style:.continuous))
                        TextField("网址（如：https://...）", text: $newRelaxUrl)
                            .font(DS.Typography.caption)
                            .foregroundStyle(DS.Palette.text1)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .padding(DS.Spacing.sm)
                            .background(DS.Palette.canvas)
                            .clipShape(RoundedRectangle(cornerRadius: DS.Layout.tile, style:.continuous))
                        TextField("备注（可选）", text: $newRelaxDesc)
                            .font(DS.Typography.caption)
                            .foregroundStyle(DS.Palette.text1)
                            .padding(DS.Spacing.sm)
                            .background(DS.Palette.canvas)
                            .clipShape(RoundedRectangle(cornerRadius: DS.Layout.tile, style:.continuous))

                        HStack(spacing: DS.Spacing.sm) {
                            Button("保存并启用内置去广告") {
                                guard !newRelaxName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                                      !newRelaxUrl.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
                                DSHaptics.success()
                                relaxStore.add(category: newRelaxCategory, name: newRelaxName, url: newRelaxUrl, desc: newRelaxDesc)
                                newRelaxName = ""
                                newRelaxUrl = ""
                                newRelaxDesc = ""
                                showAddRelaxBox = false
                            }
                            .frame(maxWidth: .infinity, minHeight: 38)
                            .buttonStyle(LSButtonStyle(kind: .primary))

                            Button("取消") { showAddRelaxBox = false }
                                .frame(minHeight: 38)
                                .buttonStyle(LSButtonStyle(kind: .ghost))
                        }
                    }
                }
            }

            // 分类筛选胶囊
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: DS.Spacing.tight) {
                    relaxCategoryPill(title: "全部 (\(relaxStore.sites.count))", active: relaxCategory == nil) {
                        relaxCategory = nil
                    }
                    ForEach(RelaxSiteCategory.allCases) { cat in
                        relaxCategoryPill(title: cat.label, active: relaxCategory == cat) {
                            relaxCategory = cat
                        }
                    }
                }
            }

            // 2 列高质感充电站卡片网格（点击直接进内置三层去广告护航观影仓）
            LazyVGrid(columns: [GridItem(.flexible(), spacing: DS.Spacing.control), GridItem(.flexible(), spacing: DS.Spacing.control)], spacing: DS.Spacing.control) {
                ForEach(filteredSites) { site in
                    Button {
                        DSHaptics.tap()
                        activeRelaxSite = site
                    } label: {
                        VStack(alignment: .leading, spacing: DS.Spacing.tight) {
                            HStack {
                                Text(site.category.badgeText)
                                    .font(DS.Typography.micro.monospaced().weight(.bold))
                                    .foregroundStyle(DS.Palette.success)
                                Spacer()
                                Image(systemName: relaxStore.adBlockEnabled ? "shield.checkered" : "arrow.up.right")
                                    .font(DS.Typography.micro)
                                    .foregroundStyle(DS.Palette.success.opacity(0.85))
                            }
                            Text(site.name)
                                .font(DS.Typography.bodyStrong)
                                .foregroundStyle(DS.Palette.text1)
                                .lineLimit(1)
                            Text(site.desc)
                                .font(DS.Typography.micro)
                                .foregroundStyle(DS.Palette.text3)
                                .lineLimit(2)
                        }
                        .padding(DS.Spacing.md)
                        .frame(maxWidth: .infinity, minHeight: 92, alignment: .topLeading)
                        .background(DS.Palette.card)
                        .clipShape(RoundedRectangle(cornerRadius: DS.Layout.tile, style:.continuous))
                    }
                    .buttonStyle(.plain)
                    .contextMenu {
                        Button(role: .destructive) {
                            relaxStore.remove(id: site.id)
                        } label: {
                            Label("删除该站点", systemImage: "trash")
                        }
                    }
                }
            }

        }
        .fullScreenCover(item: $activeRelaxSite) { site in
            if let url = URL(string: site.url), BiliLink.allows(url) {
                BiliPlayer(space: store.spaceID, start: url).studyToneColorScheme()
            } else {
                RelaxAdBlockBrowserSheet(site: site)
            }
        }
        .onChange(of:store.spaceID) { _,_ in
            activeRelaxSite=nil
            newRelaxUrl=""
            newRelaxDesc=""
            newRelaxName=""
            showAddRelaxBox=false
        }
    }
    private func relaxCategoryPill(title: String, active: Bool, action: @escaping () -> Void) -> some View {
        Button {
            DSHaptics.tap()
            action()
        } label: {
            Text(title)
                .font(.system(size: 11.5, weight: active ? .bold : .medium))
                .foregroundStyle(active ? Color.black : DS.Palette.text2)
                .padding(.horizontal, DS.Spacing.control)
                .frame(minHeight: 44)
                .background(active ? DS.Palette.success : DS.Palette.card)
                .overlay(Rectangle().stroke(active ? DS.Palette.success : DS.Palette.separator, lineWidth: 1))
        }
        .buttonStyle(.plain)
    }
}
