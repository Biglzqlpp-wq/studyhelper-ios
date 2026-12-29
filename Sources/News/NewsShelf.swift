import SwiftUI

enum NewsHubTab: String, CaseIterable, Identifiable {
    case news = "快讯"
    case cs2 = "CS2 赛程"
    case bilibili = "B 站"
    var id: String { rawValue }
}

@MainActor
final class NewsStore: ObservableObject {
    static let shared = NewsStore()
    static let front: [NewsSource] = [.hltv, .world, .tech, .dev]
    @Published private(set) var batches: [NewsSource: NewsBatch] = [:]
    @Published private(set) var loading: Set<NewsSource> = []
    @Published private(set) var failed: Set<NewsSource> = []
    private var attempts: [NewsSource: Date] = [:]
    private let cache = URL.cachesDirectory.appendingPathComponent("study-news-v1.json")

    private init() {
        if let data = try? Data(contentsOf: cache),
           let saved = try? JSONDecoder().decode([NewsSource: NewsBatch].self, from: data) {
            batches = saved
        }
    }

    func articles(_ sources: [NewsSource], now: Date) -> [NewsArticle] {
        NewsArticle.ordered(sources.flatMap { batches[$0]?.articles ?? [] }, now: now)
    }

    func isCached(_ source: NewsSource, at now: Date) -> Bool {
        guard let batch = batches[source] else { return false }
        return failed.contains(source) || now.timeIntervalSince(batch.checked) > 900
    }

    func refresh(_ sources: [NewsSource], manual: Bool = false) async {
        let now = Date()
        let due = sources.filter { source in
            if loading.contains(source) { return false }
            if let last = attempts[source], now >= last,
               now.timeIntervalSince(last) < (manual ? 10 : 180) { return false }
            if manual || failed.contains(source) { return true }
            guard let last = batches[source]?.checked else { return true }
            return last > now || now.timeIntervalSince(last) >= 600
        }
        guard !due.isEmpty else { return }
        for source in due { loading.insert(source); attempts[source] = now }
        await withTaskGroup(of: (NewsSource, NewsBatch?).self) { group in
            for source in due {
                let previous = batches[source]
                group.addTask {
                    (source, try? await NewsClient.load(source, previous: previous))
                }
            }
            for await (source, batch) in group {
                loading.remove(source)
                if let batch {
                    batches[source] = batch
                    failed.remove(source)
                } else if Task.isCancelled {
                    attempts.removeValue(forKey: source)
                } else {
                    failed.insert(source)
                }
            }
        }
        if let data = try? JSONEncoder().encode(batches) {
            try? data.write(to: cache, options: .atomic)
        }
    }
}

private struct Headline: View {
    let article: NewsArticle
    let cached: Bool
    let compact: Bool
    let now: Date
    private var publishedTime: String {
        let minutes = Int(now.timeIntervalSince(article.published) / 60)
        if minutes < 1 { return "刚刚" }
        if minutes < 60 { return "\(minutes) 分钟前" }
        if minutes < 1440 { return "\(minutes / 60) 小时前" }
        return article.published.formatted(.dateTime.month().day().hour().minute())
    }
    var body: some View {
        HStack(alignment: .top, spacing: DS.Spacing.control) {
            VStack(alignment: .leading, spacing: DS.Spacing.xs) {
                HStack(spacing: DS.Spacing.tight) {
                    Text(compact ? article.source.title : article.source.publisher)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(article.source == .hltv ? DS.Palette.brass : DS.Palette.text2)
                    if cached { Text("缓存").font(.caption2).foregroundStyle(DS.Palette.text3) }
                    Spacer(minLength: 4)
                    Text(publishedTime)
                        .font(.caption).foregroundStyle(DS.Palette.text3)
                }
                Text(article.title)
                    .font(.subheadline.weight(.medium)).foregroundStyle(DS.Palette.text1)
                    .multilineTextAlignment(.leading).lineLimit(compact ? 2 : 3)
            }
            if !compact, let cover = article.coverURL {
                AsyncImage(url: cover) { phase in
                    if case .success(let img) = phase {
                        img.resizable().scaledToFill()
                    } else {
                        DS.Palette.card3
                    }
                }
                .frame(width: 72, height: 52)
                .clipped()
                .overlay(Rectangle().stroke(DS.Palette.separator, lineWidth: 1))
            }
        }
        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
        .contentShape(Rectangle())
    }
}

// MARK: - 首页首屏三合一快讯 / CS2 赛程 / B 站卡片

struct NewsShelf: View {
    @ObservedObject private var news = NewsStore.shared
    @ObservedObject private var cs2 = CS2MatchStore.shared
    @Environment(\.scenePhase) private var phase
    @EnvironmentObject private var store: LocalStore

    @State private var previewTab: NewsHubTab = .news
    @State private var reader: NewsArticle?
    @State private var hubOpen = false
    @State private var hubTab: NewsHubTab = .news
    @State private var biliStartURL: URL = BiliLink.home

    var body: some View {
        VStack(spacing: DS.Spacing.sm) {
            // 顶部并排：快讯 | CS2 赛程 | B 站 + 展开全屏
            HStack(spacing: DS.Spacing.tight) {
                shelfTabButton(.news, icon: "newspaper")
                shelfTabButton(.cs2, icon: "trophy.fill")
                shelfTabButton(.bilibili, icon: "play.rectangle.fill")
                Spacer(minLength: 0)
                if !news.loading.isEmpty || cs2.loading {
                    ProgressView().controlSize(.small)
                }
                Button {
                    DSHaptics.tap()
                    hubTab = previewTab
                    hubOpen = true
                } label: {
                    Image(systemName: "arrow.up.left.and.arrow.down.right")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(DS.Palette.text2)
                        .frame(width: 34, height: 34)
                        .background(DS.Palette.card3)
                }
                .accessibilityLabel("展开快讯、CS2 赛程与 B 站全屏")
            }
            .padding(.top, DS.Spacing.tight)

            if previewTab == .news {
                newsPreviewBody
            } else {
                cs2PreviewBody
            }
        }
        .buttonStyle(.plain)
        .padding(.horizontal, DS.Layout.gutter).padding(.top, DS.Spacing.xxs).padding(.bottom, DS.Spacing.md)
        .background(DS.Palette.card)
        .overlay(Rectangle().stroke(DS.Palette.cold.opacity(0.24), lineWidth: 1))
        .overlay(alignment: .leading) {
            VStack(spacing: 0) {
                Rectangle().fill(DS.Palette.accent).frame(width: 3, height: 26)
                Rectangle().fill(DS.Palette.cold.opacity(0.65)).frame(width: 3)
            }
        }
        .shadow(color: Color.black.opacity(0.14), radius: 9, x: 0, y: 4)
        .animation(.spring(response: 0.28, dampingFraction: 0.84), value: previewTab)
        .sheet(item: $reader) { article in
            NewsArticleReaderView(article: article, onOpenBiliURL: { url in
                biliStartURL = url
                hubTab = .bilibili
                hubOpen = true
            })
        }
        .fullScreenCover(isPresented: $hubOpen) {
            NewsHubSheet(initialTab: hubTab, initialBiliURL: biliStartURL)
                .environmentObject(store)
                .studyToneColorScheme()
        }
        .onChange(of: store.spaceID) { _, _ in hubOpen = false }
        .task(id: phase) {
            guard phase == .active else { return }
            async let n: Void = news.refresh(NewsStore.front)
            async let c: Void = cs2.refresh()
            _ = await (n, c)
            while !Task.isCancelled {
                do { try await Task.sleep(for: .seconds(60)) } catch { return }
                await news.refresh(NewsStore.front)
            }
        }
    }

    private func shelfTabButton(_ tab: NewsHubTab, icon: String) -> some View {
        let active = previewTab == tab && tab != .bilibili
        return Button {
            DSHaptics.tap()
            if tab == .bilibili {
                biliStartURL = BiliLink.home
                hubTab = .bilibili
                hubOpen = true
            } else if previewTab == tab {
                hubTab = tab
                hubOpen = true
            } else {
                previewTab = tab
                if tab == .cs2 { Task { await cs2.refresh() } }
            }
        } label: {
            HStack(spacing: DS.Spacing.xs) {
                Image(systemName: icon).font(.caption)
                Text(tab.rawValue).font(.subheadline.weight(.bold))
            }
            .padding(.horizontal, DS.Spacing.control).padding(.vertical, DS.Spacing.tight)
            .background(active || tab == .bilibili ? DS.Palette.brass.opacity(active ? 0.20 : 0.12) : DS.Palette.card3)
            .foregroundStyle(active || tab == .bilibili ? DS.Palette.brass : DS.Palette.text2)
            .overlay(Rectangle().stroke(active ? DS.Palette.brass : DS.Palette.separator, lineWidth: 1))
        }
    }

    private var newsPreviewBody: some View {
        TimelineView(.periodic(from: .now, by: 60)) { tick in
            let cs = news.articles([.hltv], now: tick.date).first
            let other = news.articles([.world, .tech, .dev], now: tick.date).first
            if let cs {
                headline(cs, tick.date)
            } else if news.failed.contains(.hltv) {
                Button("HLTV 暂未更新，点此展开全部快讯") { hubTab = .news; hubOpen = true }
                    .font(.subheadline).foregroundStyle(DS.Palette.text2)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            if let other {
                if cs != nil { Divider() }
                headline(other, tick.date)
            } else if cs == nil && !news.failed.contains(.hltv) {
                Button(news.loading.isEmpty ? "查看最近快讯" : "正在读取快讯…") { hubTab = .news; hubOpen = true }
                    .font(.subheadline).foregroundStyle(DS.Palette.text2)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    private var cs2PreviewBody: some View {
        TimelineView(.periodic(from: .now, by: 30)) { tick in
            let now = tick.date
            let topTwo = Array(cs2.matches.sorted { a, b in
                let sa = a.status(at: now), sb = b.status(at: now)
                let ord: [CS2MatchStatus: Int] = [.live: 0, .upcoming: 1, .finished: 2]
                if sa != sb { return (ord[sa] ?? 9) < (ord[sb] ?? 9) }
                return sa == .finished ? a.timestamp > b.timestamp : a.timestamp < b.timestamp
            }.prefix(2))

            if topTwo.isEmpty {
                Button(cs2.loading ? "正在读取 CS2 实时赛程…" : "打开 CS2 赛程数据中心") {
                    hubTab = .cs2; hubOpen = true
                }
                .font(.subheadline).foregroundStyle(DS.Palette.text2)
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            } else {
                VStack(spacing: DS.Spacing.sm) {
                    if let updated = cs2.lastUpdated {
                        Text("赛况快照 · \(updated.formatted(date: .abbreviated, time: .shortened))")
                            .font(.caption2).foregroundStyle(DS.Palette.text3).frame(maxWidth:.infinity,alignment:.leading)
                    }
                    ForEach(topTwo) { m in
                        Button {
                            hubTab = .cs2
                            hubOpen = true
                        } label: {
                            HStack(spacing: DS.Spacing.sm) {
                                Text(m.status(at: now) == .live ? "LIVE" : m.format)
                                    .font(DS.Typography.micro.monospaced().weight(.bold))
                                    .foregroundStyle(m.status(at: now) == .live ? .white : DS.Palette.brass)
                                    .padding(.horizontal, DS.Spacing.xs).padding(.vertical, DS.Spacing.xxs)
                                    .background(m.status(at: now) == .live ? DS.Palette.accent : DS.Palette.brass.opacity(0.14))
                                Text("\(m.left.shortName) vs \(m.right.shortName)")
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(DS.Palette.text1)
                                    .lineLimit(1)
                                Spacer(minLength: 4)
                                if !m.left.score.isEmpty || !m.right.score.isEmpty {
                                    Text("\(m.left.score.isEmpty ? "—" : m.left.score):\(m.right.score.isEmpty ? "—" : m.right.score)")
                                        .font(.caption.bold().monospacedDigit())
                                        .foregroundStyle(DS.Palette.brass)
                                } else {
                                    Text(CS2ChinaTime.shortLabel(for: m.timestamp))
                                        .font(.system(size: 10, design: .monospaced).monospacedDigit())
                                        .foregroundStyle(DS.Palette.text3)
                                }
                            }
                            .frame(maxWidth: .infinity, minHeight: 36)
                        }
                        if m.id != topTwo.last?.id { Divider() }
                    }
                }
            }
        }
    }

    private func headline(_ article: NewsArticle, _ now: Date) -> some View {
        Button { reader = article } label: {
            Headline(article: article, cached: news.isCached(article.source, at: now), compact: true, now: now)
        }
    }
}

// MARK: - 全屏三合一中心：快讯 | CS2 赛程 | B 站（无缝并排切换）

struct NewsHubSheet: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var store: LocalStore

    @State private var tab: NewsHubTab
    @State private var biliURL: URL

    init(initialTab: NewsHubTab = .news, initialBiliURL: URL = BiliLink.home) {
        _tab = State(initialValue: initialTab)
        _biliURL = State(initialValue: initialBiliURL)
    }

    var body: some View {
        VStack(spacing: 0) {
            // 顶部并排 3 Tab 栏（快讯 · CS2 赛程 · B 站）
            HStack(spacing: DS.Spacing.tight) {
                ForEach(NewsHubTab.allCases) { item in
                    Button {
                        DSHaptics.tap()
                        tab = item
                    } label: {
                        Text(item.rawValue)
                            .font(.subheadline.weight(.bold))
                            .frame(maxWidth: .infinity, minHeight: 38)
                            .background(tab == item ? DS.Palette.brass.opacity(0.20) : DS.Palette.card3)
                            .foregroundStyle(tab == item ? DS.Palette.brass : DS.Palette.text2)
                            .overlay(Rectangle().stroke(tab == item ? DS.Palette.brass : DS.Palette.separator, lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                }
                Button {
                    dismiss()
                } label: {
                    Image(systemName: "xmark")
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(DS.Palette.text1)
                        .frame(width: 38, height: 38)
                        .studyPanel(DS.Palette.card3)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("关闭资讯中心")
            }
            .padding(.horizontal, DS.Spacing.md)
            .padding(.vertical, DS.Spacing.sm)
            .background(DS.Palette.card)
            .overlay(alignment: .bottom) { Rectangle().fill(DS.Palette.separator).frame(height: 1) }

            // 内容区：快讯 / CS2 赛程 / B 站
            Group {
                switch tab {
                case .news:
                    NewsListContent(
                        onOpenCS2: { tab = .cs2 },
                        onOpenBiliURL: { url in
                            biliURL = url
                            tab = .bilibili
                        }
                    )
                case .cs2:
                    CS2MatchCenterView(onOpenBiliSearch: { kw in
                        if let u = BiliLink.destination(for: kw) {
                            biliURL = u
                        }
                        tab = .bilibili
                    })
                case .bilibili:
                    BiliNativePage(initialURL: biliURL, showCloseButton: false)
                        .id(biliURL)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .background(DS.Palette.canvas.ignoresSafeArea())
    }
}

private struct NewsListContent: View {
    var onOpenCS2: () -> Void
    var onOpenBiliURL: (URL) -> Void

    @Environment(\.scenePhase) private var phase
    @ObservedObject private var news = NewsStore.shared
    @State private var channel: NewsSource?
    @State private var reader: NewsArticle?
    @State private var aiOnly = false

    private var sources: [NewsSource] {
        aiOnly ? [.tech, .dev, .world] : (channel.map { [$0] } ?? NewsSource.allCases)
    }

    private func articles(at now: Date) -> [NewsArticle] {
        let recent = news.articles(sources, now: now)
        guard aiOnly else { return recent }
        return recent.filter { item in
            item.title.range(of: #"(?i)(?<![a-z])AI(?![a-z])|人工智能|大模型|智能体|机器学习|生成式|深度学习|神经网络|算力|OpenAI|ChatGPT|GPT-|DeepSeek|Claude|Gemini|Codex|通义千问|豆包|文心一言|多模态"#,
                             options: .regularExpression) != nil
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: DS.Spacing.tight) {
                    tabChip(nil)
                    tabChip(.hltv)
                    tabChip(nil, ai: true)
                    ForEach(NewsSource.allCases.filter { $0 != .hltv }) { source in tabChip(source) }
                }.padding(.horizontal, DS.Layout.gutter)
            }
            .padding(.vertical, DS.Spacing.tight)

            TimelineView(.periodic(from: .now, by: 60)) { tick in
                let rows = articles(at: tick.date)
                let errors = sources.filter { news.failed.contains($0) }
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: DS.Spacing.md) {
                        if channel == .hltv {
                            Button {
                                onOpenCS2()
                            } label: {
                                HStack {
                                    Label("查看 CS2 实时赛程与比分数据", systemImage: "trophy.fill")
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundStyle(DS.Palette.brass)
                                    Spacer()
                                    Image(systemName: "chevron.right").font(.caption).foregroundStyle(DS.Palette.brass)
                                }
                                .padding(DS.Spacing.md)
                                .background(DS.Palette.card)
                                .overlay(Rectangle().stroke(DS.Palette.brass.opacity(0.45), lineWidth: 1))
                            }
                            .buttonStyle(.plain)
                        }
                        if !errors.isEmpty {
                            HStack {
                                Text("\(errors.map(\.title).joined(separator: "、")) 暂未更新")
                                    .font(.caption).foregroundStyle(DS.Palette.text2)
                                Spacer()
                                Button("重试") { Task { await news.refresh(errors, manual: true) } }
                                    .font(.caption.weight(.semibold)).foregroundStyle(DS.Palette.brass)
                            }
                        }
                        ForEach(rows) { article in
                            Button { reader = article } label: {
                                Headline(article: article, cached: news.isCached(article.source, at: tick.date),
                                         compact: false, now: tick.date)
                            }
                            .buttonStyle(.plain)
                            Divider()
                        }
                        if rows.isEmpty {
                            Text(news.loading.isEmpty ? "最近 7 天暂无可展示条目。" : "正在读取快讯…")
                                .font(.subheadline).foregroundStyle(DS.Palette.text2)
                                .padding(.vertical, DS.Layout.section)
                        }
                    }.padding(DS.Layout.gutter)
                }
                .refreshable { await news.refresh(sources, manual: true) }
            }
        }
        .background(DS.Palette.canvas.ignoresSafeArea())
        .sheet(item: $reader) { article in
            NewsArticleReaderView(article: article, onOpenBiliURL: onOpenBiliURL)
        }
        .task(id: "\(channel?.rawValue ?? "all")-\(aiOnly)-\(phase)") {
            guard phase == .active else { return }
            await news.refresh(sources)
        }
    }

    private func tabChip(_ source: NewsSource?, ai: Bool = false) -> some View {
        let active = ai ? aiOnly : (!aiOnly && channel == source)
        let title = ai ? "AI" : (source?.title ?? "全部")
        return Button {
            aiOnly = ai
            channel = source
        } label: {
            Text(title)
                .font(.subheadline.weight(active ? .semibold : .regular))
                .foregroundStyle(active ? DS.Palette.brass : DS.Palette.text2)
                .padding(.horizontal, DS.Spacing.control).frame(minHeight: 38)
                .overlay(alignment: .bottom) {
                    if active { Rectangle().fill(DS.Palette.brass).frame(height: 2) }
                }
        }.buttonStyle(.plain)
    }
}
