import SwiftUI
import SafariServices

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

private struct NewsArticleBrowser: UIViewControllerRepresentable {
    let url: URL
    func makeUIViewController(context: Context) -> SFSafariViewController {
        SFSafariViewController(url: url)
    }
    func updateUIViewController(_ controller: SFSafariViewController, context: Context) {}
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
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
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
                .multilineTextAlignment(.leading).lineLimit(compact ? 2 : nil)
        }
        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
        .contentShape(Rectangle())
    }
}

struct NewsShelf: View {
    @ObservedObject private var news = NewsStore.shared
    @Environment(\.scenePhase) private var phase
    @EnvironmentObject private var store: LocalStore
    @State private var reader: NewsArticle?
    @State private var listOpen = false
    @State private var videoOpen = false

    var body: some View {
        VStack(spacing: 8) {
            HStack(spacing: 12) {
                Button { listOpen = true } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "newspaper")
                        Text("快讯").font(.headline)
                        Image(systemName: "chevron.right").font(.caption2.bold())
                    }.frame(minHeight: 44)
                }.foregroundStyle(DS.Palette.text1).accessibilityLabel("全部快讯与频道")
                Spacer(minLength: 0)
                if !news.loading.isEmpty { ProgressView().controlSize(.small) }
                Button { videoOpen = true } label: {
                    Label("B 站", systemImage: "play.rectangle.fill")
                        .font(.subheadline.bold())
                        .padding(.horizontal, 14).padding(.vertical, 7)
                        .background(DS.Palette.brass.opacity(0.14))
                        .foregroundStyle(DS.Palette.brass)
                        .frame(minHeight: 44)
                }.accessibilityLabel("打开 B 站，登录或播放视频")
            }
            TimelineView(.periodic(from: .now, by: 60)) { tick in
                let cs = news.articles([.hltv], now: tick.date).first
                let other = news.articles([.world, .tech, .dev], now: tick.date).first
                if let cs {
                    headline(cs, tick.date)
                } else if news.failed.contains(.hltv) {
                    Link("HLTV 暂未更新，查看官网", destination: URL(string: "https://www.hltv.org/news")!)
                        .font(.subheadline).frame(maxWidth: .infinity, alignment: .leading)
                }
                if let other {
                    if cs != nil { Divider() }
                    headline(other, tick.date)
                } else if cs == nil && !news.failed.contains(.hltv) {
                    Button(news.loading.isEmpty ? "查看最近快讯" : "正在读取快讯…") { listOpen = true }
                        .font(.subheadline).foregroundStyle(DS.Palette.text2)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 14).padding(.top, 2).padding(.bottom, 12)
        .background(DS.Palette.card)
        .overlay(alignment: .leading) { Rectangle().fill(DS.Palette.brass).frame(width: 2) }
        .sheet(item: $reader) { NewsArticleBrowser(url: $0.url).ignoresSafeArea() }
        .sheet(isPresented: $listOpen) { NewsList().studyToneColorScheme() }
        .fullScreenCover(isPresented: $videoOpen) {
            BiliPlayer(space: store.spaceID).studyToneColorScheme()
        }
        .onChange(of: store.spaceID) { _, _ in videoOpen = false }
        .task(id: phase) {
            guard phase == .active else { return }
            while !Task.isCancelled {
                await news.refresh(NewsStore.front)
                do { try await Task.sleep(for: .seconds(60)) } catch { return }
            }
        }
    }

    private func headline(_ article: NewsArticle, _ now: Date) -> some View {
        Button { reader = article } label: {
            Headline(article: article, cached: news.isCached(article.source, at: now), compact: true, now: now)
        }
    }
}

private struct NewsList: View {
    @Environment(\.dismiss) private var dismiss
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
        NavigationStack {
            VStack(spacing: 0) {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        tab(nil)
                        tab(.hltv)
                        tab(nil, ai: true)
                        ForEach(NewsSource.allCases.filter { $0 != .hltv }) { source in tab(source) }
                    }.padding(.horizontal, 16)
                }
                TimelineView(.periodic(from: .now, by: 60)) { tick in
                    let rows = articles(at: tick.date)
                    let errors = sources.filter { news.failed.contains($0) }
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 12) {
                            if channel == .hltv {
                                HStack(spacing: 18) {
                                    Link("HLTV 新闻", destination: URL(string: "https://www.hltv.org/news")!)
                                    Link("赛程 ↗", destination: URL(string: "https://www.hltv.org/matches")!)
                                    Link("赛果 ↗", destination: URL(string: "https://www.hltv.org/results")!)
                                }.font(.subheadline.weight(.semibold))
                            }
                            if !errors.isEmpty {
                                Text(errors.map(\.title).joined(separator: "、") + " 暂未更新，下拉重试。")
                                    .font(.footnote).foregroundStyle(DS.Palette.text2)
                            }
                            if rows.isEmpty {
                                if news.loading.isDisjoint(with: sources) {
                                    Text("近 7 天暂无可用内容").foregroundStyle(DS.Palette.text2)
                                } else { ProgressView() }
                            }
                            ForEach(rows) { article in
                                Button { reader = article } label: {
                                    Headline(article: article, cached: news.isCached(article.source, at: tick.date),
                                             compact: false, now: tick.date)
                                }.buttonStyle(.plain)
                                Divider()
                            }
                        }.padding(16)
                    }
                    .id(aiOnly ? "ai" : channel?.rawValue ?? "all")
                    .refreshable { await news.refresh(sources, manual: true) }
                }
            }
            .background(DS.Palette.canvas)
            .navigationTitle("快讯").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("完成") { dismiss() }
                }
                ToolbarItem(placement: .primaryAction) {
                    if !news.loading.isDisjoint(with: sources) { ProgressView() }
                    else {
                        Button { Task { await news.refresh(sources, manual: true) } } label: {
                            Label("刷新", systemImage: "arrow.clockwise")
                        }
                    }
                }
            }
            .sheet(item: $reader) { NewsArticleBrowser(url: $0.url).ignoresSafeArea() }
            .task(id: phase) {
                guard phase == .active else { return }
                while !Task.isCancelled {
                    await news.refresh(NewsSource.allCases)
                    do { try await Task.sleep(for: .seconds(60)) } catch { return }
                }
            }
        }
    }

    private func tab(_ source: NewsSource?, ai: Bool = false) -> some View {
        let active = aiOnly == ai && channel == source
        return Button { aiOnly = ai; channel = source } label: {
            Text(ai ? "AI" : (source?.title ?? "全部")).font(.subheadline.weight(.medium))
                .foregroundStyle(active ? DS.Palette.brass : DS.Palette.text2)
                .padding(.horizontal, 12).frame(minHeight: 44)
                .overlay(alignment: .bottom) {
                    if active { Rectangle().fill(DS.Palette.brass).frame(height: 2) }
                }
        }.buttonStyle(.plain).accessibilityAddTraits(active ? .isSelected : [])
    }
}
