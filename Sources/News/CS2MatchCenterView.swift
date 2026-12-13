import SwiftUI

// MARK: - CS2 赛程数据模型（直连 Liquipedia 官方 MediaWiki API）

enum CS2MatchStatus: String, Codable, CaseIterable, Sendable {
    case live = "LIVE"
    case upcoming = "未开始"
    case finished = "已结束"
}

struct CS2TeamSide: Codable, Sendable, Hashable {
    let name: String
    let shortName: String
    let logoURL: URL?
    let score: String
    let isWinner: Bool
}

struct CS2MatchItem: Identifiable, Codable, Sendable, Hashable {
    let id: String
    let timestamp: Date
    let format: String          // BO1 / BO3 / BO5
    let stage: String           // Group D / Playoffs / ...
    let tournament: String
    let isHighlighted: Bool     // S/A-Tier 焦点大赛
    let left: CS2TeamSide
    let right: CS2TeamSide
    let isMarkedFinished: Bool

    func status(at now: Date) -> CS2MatchStatus {
        if isMarkedFinished || left.isWinner || right.isWinner { return .finished }
        if now >= timestamp { return .live }
        return .upcoming
    }

    var biliSearchKeyword: String {
        let a = left.shortName.isEmpty ? left.name : left.shortName
        let b = right.shortName.isEmpty ? right.name : right.shortName
        return "\(a) \(b) CS2"
    }
}

// MARK: - Liquipedia CS2 实时赛程解析与状态仓库

@MainActor
final class CS2MatchStore: ObservableObject {
    static let shared = CS2MatchStore()
    @Published private(set) var matches: [CS2MatchItem] = []
    @Published private(set) var loading = false
    @Published private(set) var lastUpdated: Date?
    @Published private(set) var errorMessage: String?

    private let cacheURL = URL.cachesDirectory.appendingPathComponent("study-cs2-matches-v1.json")
    private var lastAttempt: Date?

    private static let apiURL = URL(string: "https://liquipedia.net/counterstrike/api.php?action=parse&page=Liquipedia:Matches&prop=text&format=json")!

    private static let session: URLSession = {
        let cfg = URLSessionConfiguration.ephemeral
        cfg.httpCookieStorage = nil
        cfg.urlCache = nil
        cfg.timeoutIntervalForRequest = 14
        cfg.timeoutIntervalForResource = 22
        return URLSession(configuration: cfg)
    }()

    private init() {
        if let data = try? Data(contentsOf: cacheURL),
           let saved = try? JSONDecoder().decode(CachedMatches.self, from: data) {
            matches = saved.matches
            lastUpdated = saved.updated
        }
    }

    private struct CachedMatches: Codable {
        let matches: [CS2MatchItem]
        let updated: Date
    }

    func refresh(manual: Bool = false) async {
        guard !loading else { return }
        let now = Date()
        if !manual, let last = lastAttempt, now.timeIntervalSince(last) < 180, !matches.isEmpty {
            return
        }
        if manual, let last = lastAttempt, now.timeIntervalSince(last) < 8 {
            return
        }
        loading = true
        lastAttempt = now
        errorMessage = nil
        defer { loading = false }

        var req = URLRequest(url: Self.apiURL)
        req.setValue("StudyHelperCS2Viewer/1.2 (iOS; +https://fxerly.asia)", forHTTPHeaderField: "User-Agent")
        req.setValue("application/json", forHTTPHeaderField: "Accept")

        do {
            let (data, resp) = try await Self.session.data(for: req)
            guard let http = resp as? HTTPURLResponse, http.statusCode == 200 else {
                errorMessage = "CS2 赛程源暂不可用"
                return
            }
            guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let parse = obj["parse"] as? [String: Any],
                  let textObj = parse["text"] as? [String: Any],
                  let html = textObj["*"] as? String else {
                errorMessage = "赛程数据格式变化"
                return
            }
            let parsed = CS2LiquipediaParser.parse(html: html)
            if !parsed.isEmpty {
                matches = parsed
                lastUpdated = Date()
                if let enc = try? JSONEncoder().encode(CachedMatches(matches: parsed, updated: Date())) {
                    try? enc.write(to: cacheURL, options: .atomic)
                }
            } else {
                errorMessage = "当前暂无可解析的赛程"
            }
        } catch {
            errorMessage = "网络波动，当前展示本地缓存"
        }
    }
}

enum CS2LiquipediaParser {
    static func parse(html: String) -> [CS2MatchItem] {
        // 拆分每张 match-ticker-card
        let cardPattern = #"<div[^>]*class="[^"]*match-ticker-card"[^>]*data-match-timestamp="(\d+)"[^>]*>([\s\S]*?)(?=<div[^>]*class="[^"]*match-ticker-card"|$)"#
        guard let re = try? NSRegularExpression(pattern: cardPattern) else { return [] }
        let ns = html as NSString
        let hits = re.matches(in: html, range: NSRange(location: 0, length: ns.length))
        var result: [CS2MatchItem] = []
        var seen = Set<String>()

        for m in hits {
            guard m.range(at: 1).location != NSNotFound,
                  m.range(at: 2).location != NSNotFound,
                  let ts = TimeInterval(ns.substring(with: m.range(at: 1))) else { continue }
            let body = ns.substring(with: m.range(at: 2))
            let isFinished = body.contains("data-finished=\"finished\"")
            let isHighlighted = body.contains("tournament-highlighted-bg")

            // 解析轮次与 BO 赛制
            let headerInfo = firstGroup(#"(?is)match-ticker-card(?:__|&#95;&#95;)header[\s\S]*?<div>([^<]+)</div>"#, in: body) ?? "Bo3"
            let cleanHeader = cleanText(headerInfo)
            let format = firstGroup(#"(?i)(Bo[135])"#, in: cleanHeader)?.uppercased() ?? "BO3"
            let stage = cleanHeader
                .replacingOccurrences(of: #"(?i)\s*-?\s*Bo[135]"#, with: "", options: .regularExpression)
                .trimmingCharacters(in: .whitespacesAndNewlines)

            // 解析赛事名称
            let tournamentRaw = firstGroup(#"(?is)match-ticker-card-tournament-name[\s\S]*?<a[^>]*>([^<]+)</a>"#, in: body)
                ?? firstGroup(#"(?is)match-ticker-card-tournament-name[^>]*>([^<]+)<"#, in: body)
                ?? "CS2 职业赛事"
            let tournament = cleanText(tournamentRaw)

            // 解析双方战队
            let sides = parseOpponents(in: body)
            guard sides.count >= 2 else { continue }
            let left = sides[0]
            let right = sides[1]

            let id = "\(Int(ts))-\(left.name)-\(right.name)"
            guard seen.insert(id).inserted else { continue }
            result.append(CS2MatchItem(
                id: id,
                timestamp: Date(timeIntervalSince1970: ts),
                format: format,
                stage: stage.isEmpty ? "正赛" : stage,
                tournament: tournament,
                isHighlighted: isHighlighted,
                left: left,
                right: right,
                isMarkedFinished: isFinished
            ))
        }
        return result
    }

    private static func parseOpponents(in card: String) -> [CS2TeamSide] {
        let oppPattern = #"(?is)<div class="match-ticker-card(?:__|&#95;&#95;)opponent([^"]*)">([\s\S]*?)<div class="match-ticker-card(?:__|&#95;&#95;)opponent-score">([\s\S]*?)</div>"#
        guard let re = try? NSRegularExpression(pattern: oppPattern) else { return [] }
        let ns = card as NSString
        let matches = re.matches(in: card, range: NSRange(location: 0, length: ns.length))
        var out: [CS2TeamSide] = []

        for m in matches {
            let cls = ns.substring(with: m.range(at: 1))
            let block = ns.substring(with: m.range(at: 2))
            let scoreRaw = ns.substring(with: m.range(at: 3))
            let isWinner = cls.contains("winner")

            let fullName = cleanText(
                firstGroup(#"(?is)<div class="team-name">([\s\S]*?)</div>"#, in: block)
                ?? firstGroup(#"(?is)<a[^>]*title="([^"]+)"#, in: block)
                ?? "TBD"
            )
            let shortName = cleanText(
                firstGroup(#"(?is)<div class="team-shortname">([\s\S]*?)</div>"#, in: block)
                ?? fullName
            )
            let imgPath = firstGroup(#"(?is)<img[^>]*src="([^"]+)"#, in: block)
            let logoURL: URL?
            if let imgPath, !imgPath.isEmpty {
                let abs = imgPath.hasPrefix("http") ? imgPath : ("https://liquipedia.net" + imgPath)
                logoURL = URL(string: abs)
            } else {
                logoURL = nil
            }
            let score = cleanText(scoreRaw)
            out.append(CS2TeamSide(
                name: fullName.isEmpty ? "TBD" : fullName,
                shortName: shortName.isEmpty ? fullName : shortName,
                logoURL: logoURL,
                score: score,
                isWinner: isWinner
            ))
        }
        return out
    }

    private static func firstGroup(_ pattern: String, in text: String) -> String? {
        guard let re = try? NSRegularExpression(pattern: pattern),
              let m = re.firstMatch(in: text, range: NSRange(location: 0, length: (text as NSString).length)),
              m.numberOfRanges > 1, m.range(at: 1).location != NSNotFound else { return nil }
        return (text as NSString).substring(with: m.range(at: 1))
    }

    private static func cleanText(_ raw: String) -> String {
        raw.replacingOccurrences(of: #"(?is)<[^>]+>"#, with: "", options: .regularExpression)
            .replacingOccurrences(of: "&amp;", with: "&")
            .replacingOccurrences(of: "&quot;", with: "\"")
            .replacingOccurrences(of: "&#39;", with: "'")
            .replacingOccurrences(of: "&nbsp;", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

// MARK: - 仿 5E / 完美世界电竞风格 CS2 赛程数据页

struct CS2MatchCenterView: View {
    var onOpenBiliSearch: ((String) -> Void)? = nil

    @ObservedObject private var store = CS2MatchStore.shared
    @State private var filter: MatchFilter = .all
    @State private var majorOnly = false
    @State private var selectedMatch: CS2MatchItem?

    enum MatchFilter: String, CaseIterable, Identifiable {
        case all = "全部"
        case live = "进行中"
        case upcoming = "未开始"
        case finished = "已结束"
        var id: String { rawValue }
    }

    var body: some View {
        TimelineView(.periodic(from: .now, by: 30)) { tick in
            let now = tick.date
            let all = store.matches
            let liveCount = all.filter { $0.status(at: now) == .live }.count
            let upcomingCount = all.filter { $0.status(at: now) == .upcoming }.count
            let finishedCount = all.filter { $0.status(at: now) == .finished }.count

            let filtered = all.filter { m in
                if majorOnly && !m.isHighlighted { return false }
                switch filter {
                case .all: return true
                case .live: return m.status(at: now) == .live
                case .upcoming: return m.status(at: now) == .upcoming
                case .finished: return m.status(at: now) == .finished
                }
            }.sorted { a, b in
                let sa = a.status(at: now), sb = b.status(at: now)
                if sa != sb {
                    let order: [CS2MatchStatus: Int] = [.live: 0, .upcoming: 1, .finished: 2]
                    return (order[sa] ?? 9) < (order[sb] ?? 9)
                }
                return sa == .finished ? (a.timestamp > b.timestamp) : (a.timestamp < b.timestamp)
            }

            ScrollView {
                LazyVStack(alignment: .leading, spacing: 12) {
                    // 仿 5E / 完美 顶部战情数据概览条
                    kpiStrip(live: liveCount, upcoming: upcomingCount, finished: finishedCount)

                    // 筛选与焦点大赛切换
                    HStack(spacing: 8) {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 6) {
                                ForEach(MatchFilter.allCases) { item in
                                    Button {
                                        DSHaptics.tap()
                                        filter = item
                                    } label: {
                                        Text(item.rawValue)
                                            .font(.caption.weight(.semibold))
                                            .padding(.horizontal, 12).padding(.vertical, 7)
                                            .background(filter == item ? DS.Palette.brass.opacity(0.18) : DS.Palette.card)
                                            .foregroundStyle(filter == item ? DS.Palette.brass : DS.Palette.text2)
                                            .overlay(Rectangle().stroke(filter == item ? DS.Palette.brass : DS.Palette.separator, lineWidth: 1))
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }

                        Button {
                            DSHaptics.tap()
                            majorOnly.toggle()
                        } label: {
                            Text("焦点大赛")
                                .font(.caption.weight(.semibold))
                                .padding(.horizontal, 10).padding(.vertical, 7)
                                .background(majorOnly ? DS.Palette.accent.opacity(0.16) : DS.Palette.card)
                                .foregroundStyle(majorOnly ? DS.Palette.accentBright : DS.Palette.text3)
                                .overlay(Rectangle().stroke(majorOnly ? DS.Palette.accent : DS.Palette.separator, lineWidth: 1))
                        }
                        .buttonStyle(.plain)
                    }

                    if let err = store.errorMessage {
                        Text(err)
                            .font(.caption)
                            .foregroundStyle(DS.Palette.warning)
                    }

                    if store.loading && all.isEmpty {
                        VStack(spacing: 10) {
                            ProgressView("正在同步全球 CS2 实时赛程…")
                                .font(.subheadline)
                                .foregroundStyle(DS.Palette.text2)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 44)
                    } else if filtered.isEmpty {
                        VStack(spacing: 8) {
                            Image(systemName: "trophy")
                                .font(.title2)
                                .foregroundStyle(DS.Palette.text3)
                            Text("当前筛选条件下暂无比赛")
                                .font(.subheadline)
                                .foregroundStyle(DS.Palette.text2)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 40)
                    } else {
                        ForEach(filtered) { match in
                            Button {
                                DSHaptics.tap()
                                selectedMatch = match
                            } label: {
                                matchCard(match, now: now)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
            }
            .refreshable {
                await store.refresh(manual: true)
            }
        }
        .background(DS.Palette.canvas.ignoresSafeArea())
        .task {
            await store.refresh()
        }
        .sheet(item: $selectedMatch) { match in
            CS2MatchDetailSheet(match: match, onOpenBiliSearch: { kw in
                selectedMatch = nil
                onOpenBiliSearch?(kw)
            })
            .studyToneColorScheme()
        }
    }

    private func kpiStrip(live: Int, upcoming: Int, finished: Int) -> some View {
        ZStack {
            Image("StarWolfHeroBanner")
                .resizable()
                .scaledToFill()
                .opacity(0.16)
                .clipped()
            HStack(spacing: 8) {
                statCell(label: "LIVE 进行中", value: "\(live)", accent: live > 0 ? DS.Palette.accentBright : DS.Palette.text3)
                statCell(label: "即将开赛", value: "\(upcoming)", accent: DS.Palette.brass)
                statCell(label: "近期赛果", value: "\(finished)", accent: DS.Palette.text2)
            }
            .padding(6)
        }
        .clipShape(CutCornerShape(cut: 10))
        .overlay { CutCornerShape(cut: 10).stroke(DS.Palette.cold.opacity(0.24), lineWidth: 1) }
    }

    private func statCell(label: String, value: String, accent: Color) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(label)
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(DS.Palette.text3)
            Text(value)
                .font(.system(size: 20, weight: .bold, design: .monospaced).monospacedDigit())
                .foregroundStyle(accent)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 11).padding(.vertical, 9)
        .background(DS.Palette.card)
        .overlay(Rectangle().stroke(DS.Palette.separator, lineWidth: 1))
        .overlay(alignment: .topLeading) { Rectangle().fill(accent).frame(width: 24, height: 2) }
    }

    private func matchCard(_ m: CS2MatchItem, now: Date) -> some View {
        let st = m.status(at: now)
        return VStack(spacing: 10) {
            // 顶行：赛事名称 + BO 赛制 + 状态角标
            HStack(spacing: 6) {
                if m.isHighlighted {
                    Text("MAJOR/S")
                        .font(.system(size: 9, weight: .bold, design: .monospaced))
                        .foregroundStyle(Color.black)
                        .padding(.horizontal, 5).padding(.vertical, 2)
                        .background(DS.Palette.brass)
                }
                Text(m.tournament)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(m.isHighlighted ? DS.Palette.brass : DS.Palette.text2)
                    .lineLimit(1)
                Spacer(minLength: 4)
                Text(m.format)
                    .font(.system(size: 10, weight: .bold, design: .monospaced))
                    .foregroundStyle(DS.Palette.text2)
                    .padding(.horizontal, 6).padding(.vertical, 2)
                    .background(DS.Palette.card3)
                statusBadge(st, date: m.timestamp, now: now)
            }

            // 中部：5E / 完美 经典左右战队对阵 + 居中大比分
            HStack(spacing: 8) {
                teamColumn(m.left, alignRight: true)
                scoreCenter(m, status: st, now: now)
                teamColumn(m.right, alignRight: false)
            }

            // 底行：阶段 + 开赛时间 + 详情入口
            HStack {
                Text(m.stage)
                    .font(.caption2)
                    .foregroundStyle(DS.Palette.text3)
                Spacer()
                Text(m.timestamp.formatted(.dateTime.month().day().hour().minute()))
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(DS.Palette.text3)
                Image(systemName: "chevron.right")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(DS.Palette.text4)
            }
        }
        .padding(12)
        .background(DS.Palette.card)
        .overlay(Rectangle().stroke(st == .live ? DS.Palette.accent.opacity(0.65) : DS.Palette.separator, lineWidth: 1))
        .overlay(alignment: .leading) {
            Rectangle()
                .fill(st == .live ? DS.Palette.accent : (m.isHighlighted ? DS.Palette.brass : DS.Palette.separator))
                .frame(width: 3)
        }
    }

    private func teamColumn(_ side: CS2TeamSide, alignRight: Bool) -> some View {
        HStack(spacing: 7) {
            if !alignRight { teamLogo(side) }
            VStack(alignment: alignRight ? .trailing : .leading, spacing: 2) {
                Text(side.shortName)
                    .font(.subheadline.weight(side.isWinner ? .bold : .semibold))
                    .foregroundStyle(side.isWinner ? DS.Palette.brass : DS.Palette.text1)
                    .lineLimit(1)
                if side.name != side.shortName {
                    Text(side.name)
                        .font(.system(size: 10))
                        .foregroundStyle(DS.Palette.text3)
                        .lineLimit(1)
                }
            }
            .frame(maxWidth: .infinity, alignment: alignRight ? .trailing : .leading)
            if alignRight { teamLogo(side) }
        }
        .frame(maxWidth: .infinity)
    }

    private func teamLogo(_ side: CS2TeamSide) -> some View {
        Group {
            if let url = side.logoURL {
                AsyncImage(url: url) { phase in
                    switch phase {
                    case .success(let img):
                        img.resizable().scaledToFit()
                    default:
                        fallbackShield(side.shortName)
                    }
                }
            } else {
                fallbackShield(side.shortName)
            }
        }
        .frame(width: 30, height: 30)
        .padding(3)
        .background(DS.Palette.card3)
        .overlay(Rectangle().stroke(DS.Palette.separator, lineWidth: 1))
    }

    private func fallbackShield(_ name: String) -> some View {
        Text(String(name.prefix(2)).uppercased())
            .font(.system(size: 10, weight: .bold, design: .monospaced))
            .foregroundStyle(DS.Palette.brass)
    }

    private func scoreCenter(_ m: CS2MatchItem, status: CS2MatchStatus, now: Date) -> some View {
        VStack(spacing: 2) {
            if !m.left.score.isEmpty || !m.right.score.isEmpty {
                HStack(spacing: 5) {
                    Text(m.left.score.isEmpty ? "0" : m.left.score)
                        .foregroundStyle(m.left.isWinner ? DS.Palette.brass : DS.Palette.text1)
                    Text(":")
                        .foregroundStyle(DS.Palette.text3)
                    Text(m.right.score.isEmpty ? "0" : m.right.score)
                        .foregroundStyle(m.right.isWinner ? DS.Palette.brass : DS.Palette.text1)
                }
                .font(.system(size: 19, weight: .bold, design: .monospaced).monospacedDigit())
            } else {
                Text("VS")
                    .font(.system(size: 14, weight: .bold, design: .monospaced))
                    .foregroundStyle(status == .live ? DS.Palette.accentBright : DS.Palette.text3)
            }
        }
        .frame(width: 58)
    }

    private func statusBadge(_ st: CS2MatchStatus, date: Date, now: Date) -> some View {
        let text: String
        let fg: Color
        let bg: Color
        switch st {
        case .live:
            text = "● LIVE"
            fg = .white
            bg = DS.Palette.accent
        case .upcoming:
            let diff = Int(date.timeIntervalSince(now) / 60)
            if diff < 60 { text = "\(max(1, diff))m 后" }
            else if diff < 1440 { text = "\(diff / 60)h 后" }
            else { text = "\(diff / 1440)d 后" }
            fg = DS.Palette.brass
            bg = DS.Palette.brass.opacity(0.14)
        case .finished:
            text = "已完赛"
            fg = DS.Palette.text3
            bg = DS.Palette.card3
        }
        return Text(text)
            .font(.system(size: 10, weight: .bold, design: .monospaced))
            .foregroundStyle(fg)
            .padding(.horizontal, 6).padding(.vertical, 2)
            .background(bg)
    }
}

// MARK: - 比赛对阵详情页（支持一键去 B 站看直播/录像）

private struct CS2MatchDetailSheet: View {
    let match: CS2MatchItem
    let onOpenBiliSearch: (String) -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    VStack(spacing: 12) {
                        Text(match.tournament)
                            .font(.caption.weight(.bold))
                            .foregroundStyle(DS.Palette.brass)
                        Text("\(match.stage) · \(match.format)")
                            .font(.caption2)
                            .foregroundStyle(DS.Palette.text3)

                        HStack(spacing: 14) {
                            detailTeam(match.left)
                            VStack(spacing: 4) {
                                if !match.left.score.isEmpty || !match.right.score.isEmpty {
                                    Text("\(match.left.score.isEmpty ? "0" : match.left.score) : \(match.right.score.isEmpty ? "0" : match.right.score)")
                                        .font(.system(size: 26, weight: .bold, design: .monospaced).monospacedDigit())
                                        .foregroundStyle(DS.Palette.text1)
                                } else {
                                    Text("VS")
                                        .font(.system(size: 20, weight: .bold, design: .monospaced))
                                        .foregroundStyle(DS.Palette.brass)
                                }
                                Text(match.timestamp.formatted(.dateTime.month().day().hour().minute()))
                                    .font(.caption2.monospacedDigit())
                                    .foregroundStyle(DS.Palette.text3)
                            }
                            detailTeam(match.right)
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .padding(18)
                    .background(DS.Palette.card)
                    .overlay(Rectangle().stroke(DS.Palette.separator, lineWidth: 1))

                    VStack(alignment: .leading, spacing: 10) {
                        Text("快捷观赛与复盘")
                            .font(.subheadline.weight(.bold))
                            .foregroundStyle(DS.Palette.text1)
                        Button {
                            onOpenBiliSearch(match.biliSearchKeyword)
                        } label: {
                            Label("在内置 B 站搜索本场直播 / 集锦", systemImage: "play.rectangle.fill")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(Color.black)
                                .frame(maxWidth: .infinity, minHeight: 46)
                                .background(DS.Palette.brass, in: CutCornerShape(cut: 7))
                        }
                        .buttonStyle(.plain)

                        Link(destination: URL(string: "https://www.hltv.org/matches")!) {
                            Label("前往 HLTV 查看详细经济与选手 Rating", systemImage: "chart.bar.xaxis")
                                .font(.subheadline.weight(.medium))
                                .foregroundStyle(DS.Palette.text1)
                                .frame(maxWidth: .infinity, minHeight: 44)
                                .background(DS.Palette.card)
                                .overlay(Rectangle().stroke(DS.Palette.separator, lineWidth: 1))
                        }
                    }
                }
                .padding(18)
            }
            .background(DS.Palette.canvas.ignoresSafeArea())
            .navigationTitle("对阵数据")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("关闭") { dismiss() }
                }
            }
        }
    }

    private func detailTeam(_ side: CS2TeamSide) -> some View {
        VStack(spacing: 6) {
            if let url = side.logoURL {
                AsyncImage(url: url) { phase in
                    if case .success(let img) = phase {
                        img.resizable().scaledToFit()
                    } else {
                        Text(String(side.shortName.prefix(2)).uppercased())
                            .font(.headline.monospaced())
                            .foregroundStyle(DS.Palette.brass)
                    }
                }
                .frame(width: 48, height: 48)
            } else {
                Text(String(side.shortName.prefix(2)).uppercased())
                    .font(.headline.monospaced())
                    .foregroundStyle(DS.Palette.brass)
                    .frame(width: 48, height: 48)
            }
            Text(side.name)
                .font(.caption.weight(.semibold))
                .foregroundStyle(side.isWinner ? DS.Palette.brass : DS.Palette.text1)
                .multilineTextAlignment(.center)
                .lineLimit(2)
        }
        .frame(maxWidth: .infinity)
    }
}
