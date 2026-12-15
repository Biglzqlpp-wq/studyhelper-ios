import SwiftUI

// MARK: - 东八区（北京时间）格式化工具

enum CS2ChinaTime {
    static let timeZone = TimeZone(identifier: "Asia/Shanghai") ?? TimeZone(secondsFromGMT: 8 * 3600)!

    private static let dateTimeFmt: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "zh_CN")
        f.timeZone = timeZone
        f.dateFormat = "M月d日 HH:mm"
        return f
    }()

    private static let timeOnlyFmt: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "zh_CN")
        f.timeZone = timeZone
        f.dateFormat = "HH:mm"
        return f
    }()

    private static let weekdayFmt: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "zh_CN")
        f.timeZone = timeZone
        f.dateFormat = "EEE"
        return f
    }()

    private static var calendar: Calendar {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = timeZone
        return cal
    }

    /// 例如：`12月14日(今天) 02:30 东八区` 或 `12月15日(周二) 19:00 东八区`
    static func fullLabel(for date: Date, now: Date = Date()) -> String {
        let cal = calendar
        let dayTag: String
        if cal.isDate(date, inSameDayAs: now) {
            dayTag = "今天"
        } else if let tomorrow = cal.date(byAdding: .day, value: 1, to: now), cal.isDate(date, inSameDayAs: tomorrow) {
            dayTag = "明天"
        } else if let yesterday = cal.date(byAdding: .day, value: -1, to: now), cal.isDate(date, inSameDayAs: yesterday) {
            dayTag = "昨天"
        } else {
            dayTag = weekdayFmt.string(from: date)
        }
        let comps = cal.dateComponents([.month, .day], from: date)
        let md = "\(comps.month ?? 1)月\(comps.day ?? 1)日"
        let hm = timeOnlyFmt.string(from: date)
        return "\(md)(\(dayTag)) \(hm) 东八区"
    }

    /// 紧凑展示：`12月14日 02:30 UTC+8`
    static func shortLabel(for date: Date) -> String {
        "\(dateTimeFmt.string(from: date)) UTC+8"
    }
}

// MARK: - CS2 赛程与完整选手战绩数据模型（主源：bo3.gg 公开 JSON API，兜底：Liquipedia）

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
    let rank: Int?

    init(name: String, shortName: String, logoURL: URL?, score: String, isWinner: Bool, rank: Int? = nil) {
        self.name = name
        self.shortName = shortName
        self.logoURL = logoURL
        self.score = score
        self.isWinner = isWinner
        self.rank = rank
    }
}

struct CS2GameSummary: Identifiable, Codable, Sendable, Hashable {
    let id: Int
    let number: Int
    let mapName: String
    let status: String
    let winnerName: String
    let winnerScore: Int
    let loserName: String
    let loserScore: Int

    var cleanMapName: String {
        let stripped = mapName.replacingOccurrences(of: "de_", with: "")
        guard !stripped.isEmpty else { return "Map \(number)" }
        return stripped.prefix(1).uppercased() + stripped.dropFirst()
    }
}

struct CS2PlayerStat: Identifiable, Codable, Sendable, Hashable {
    let id: String
    let nickname: String
    let clanName: String
    let countryCode: String
    let kills: Int
    let deaths: Int
    let assists: Int
    let headshots: Int
    let firstKills: Int
    let adr: Double
    let kast: Double        // 0...100 百分比
    let rating: Double      // bo3.gg 评分（10 分制，如 6.82）

    var kdDiff: Int { kills - deaths }
    var hsPercent: Int {
        guard kills > 0 else { return 0 }
        return Int((Double(headshots) / Double(kills) * 100.0).rounded())
    }
}

struct CS2MatchItem: Identifiable, Codable, Sendable, Hashable {
    let id: String
    let bo3MatchID: Int?
    let bo3Slug: String?
    let timestamp: Date
    let format: String          // BO1 / BO3 / BO5
    let stage: String           // Tier S / Group / Playoffs
    let tournament: String
    let isHighlighted: Bool     // S/A-Tier 焦点大赛
    let left: CS2TeamSide
    let right: CS2TeamSide
    let isMarkedFinished: Bool
    let isMarkedLive: Bool
    let games: [CS2GameSummary]
    let hasParsedStats: Bool
    let stars: Int
    let biliLiveRoomID: Int?

    init(
        id: String,
        bo3MatchID: Int? = nil,
        bo3Slug: String? = nil,
        timestamp: Date,
        format: String,
        stage: String,
        tournament: String,
        isHighlighted: Bool,
        left: CS2TeamSide,
        right: CS2TeamSide,
        isMarkedFinished: Bool,
        isMarkedLive: Bool = false,
        games: [CS2GameSummary] = [],
        hasParsedStats: Bool = false,
        stars: Int = 0,
        biliLiveRoomID: Int? = nil
    ) {
        self.id = id
        self.bo3MatchID = bo3MatchID
        self.bo3Slug = bo3Slug
        self.timestamp = timestamp
        self.format = format
        self.stage = stage
        self.tournament = tournament
        self.isHighlighted = isHighlighted
        self.left = left
        self.right = right
        self.isMarkedFinished = isMarkedFinished
        self.isMarkedLive = isMarkedLive
        self.games = games
        self.hasParsedStats = hasParsedStats
        self.stars = stars
        self.biliLiveRoomID = biliLiveRoomID
    }

    func status(at now: Date) -> CS2MatchStatus {
        if isMarkedFinished || left.isWinner || right.isWinner { return .finished }
        if isMarkedLive { return .live }
        if now >= timestamp { return .live }
        return .upcoming
    }

    var biliSearchKeyword: String {
        let a = left.shortName.isEmpty ? left.name : left.shortName
        let b = right.shortName.isEmpty ? right.name : right.shortName
        return "\(a) \(b) CS2"
    }
}

// MARK: - CS2 实时赛程与单图战绩仓库（主源 bo3.gg，兜底 Liquipedia）

@MainActor
final class CS2MatchStore: ObservableObject {
    static let shared = CS2MatchStore()
    @Published private(set) var matches: [CS2MatchItem] = []
    @Published private(set) var loading = false
    @Published private(set) var lastUpdated: Date?
    @Published private(set) var errorMessage: String?

    private let cacheURL = URL.cachesDirectory.appendingPathComponent("study-cs2-matches-v2.json")
    private var lastAttempt: Date?
    private var gameStatsCache: [Int: (stats: [CS2PlayerStat], fetchedAt: Date)] = [:]

    private static let bo3TopTierURL = URL(
        string: "https://api.bo3.gg/api/v1/matches?page[offset]=0&page[limit]=25&sort=-start_date&filter[matches.status][in]=current,upcoming,finished&filter[matches.tier][in]=s,a&with=teams,tournament,games"
    )!
    private static let bo3MatchesURL = URL(
        string: "https://api.bo3.gg/api/v1/matches?page[offset]=0&page[limit]=25&sort=-start_date&filter[matches.status][in]=current,upcoming,finished&filter[matches.tier][in]=b&with=teams,tournament,games"
    )!
    private static let bo3AllMatchesURL = URL(
        string: "https://api.bo3.gg/api/v1/matches?page[offset]=0&page[limit]=30&sort=-start_date&filter[matches.status][in]=current,upcoming,finished&with=teams,tournament,games"
    )!
    private static let liquipediaURL = URL(
        string: "https://liquipedia.net/counterstrike/api.php?action=parse&page=Liquipedia:Matches&prop=text&format=json"
    )!
    private static let safariUA = "Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Mobile/15E148 Safari/604.1"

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

        // 1. 并发拉取：5EPlay 官方实时 JSON 主源（国内免 VPN，全球完整赛程/赛果/单图地图）+ B站官方电竞（带官方直播间）+ bo3.gg（可选增强）
        async let fiveETask = fetchFrom5EPlay()
        async let biliTask = fetchFromBiliEsports()
        async let bo3Task = fetchFromBo3()
        let (fiveEMatches, biliMatches, bo3Matches) = await (fiveETask, biliTask, bo3Task)

        var merged: [CS2MatchItem] = []
        var seen = Set<String>()
        for m in fiveEMatches + (bo3Matches ?? []) + biliMatches {
            let sig = "\(m.left.name.lowercased())|\(m.right.name.lowercased())|\(Int(m.timestamp.timeIntervalSince1970 / 3600))"
            if seen.insert(sig).inserted {
                merged.append(m)
            }
        }
        if !merged.isEmpty {
            merged.sort { a, b in
                let sa = a.status(at: now), sb = b.status(at: now)
                if sa != sb {
                    if sa == .live { return true }
                    if sb == .live { return false }
                    if sa == .upcoming { return true }
                    if sb == .upcoming { return false }
                }
                if sa == .upcoming { return a.timestamp < b.timestamp }
                return a.timestamp > b.timestamp
            }
            matches = merged
            lastUpdated = Date()
            if let enc = try? JSONEncoder().encode(CachedMatches(matches: merged, updated: Date())) {
                try? enc.write(to: cacheURL, options: .atomic)
            }
            return
        }

        // 2. 回退 Liquipedia MediaWiki API
        if let parsed = await fetchFromLiquipedia(), !parsed.isEmpty {
            matches = parsed
            lastUpdated = Date()
            if let enc = try? JSONEncoder().encode(CachedMatches(matches: parsed, updated: Date())) {
                try? enc.write(to: cacheURL, options: .atomic)
            }
            return
        }

        errorMessage = matches.isEmpty ? "CS2 赛程源暂不可用，请下拉重试" : "网络波动，当前展示本地缓存"
    }

    /// 并发拉取单场比赛已开打/完赛地图的完整选手战绩（跳过未开打空图）
    func fetchPlayerStats(for match: CS2MatchItem) async -> [Int: [CS2PlayerStat]] {
        let validGames = match.games.filter {
            $0.id > 0 && ($0.status.lowercased() != "upcoming" || $0.winnerScore > 0 || $0.loserScore > 0)
        }
        let targets = validGames.isEmpty ? match.games.filter { $0.id > 0 } : validGames
        guard !targets.isEmpty else { return [:] }

        var result: [Int: [CS2PlayerStat]] = [:]
        var toFetch: [Int] = []
        let now = Date()

        for g in targets {
            if let cached = gameStatsCache[g.id], now.timeIntervalSince(cached.fetchedAt) < 300 {
                result[g.id] = cached.stats
            } else {
                toFetch.append(g.id)
            }
        }

        if !toFetch.isEmpty {
            await withTaskGroup(of: (Int, [CS2PlayerStat]).self) { group in
                for gid in toFetch {
                    group.addTask {
                        let stats = await Self.fetchSingleGameStats(gameID: gid)
                        return (gid, stats)
                    }
                }
                for await (gid, stats) in group {
                    if !stats.isEmpty {
                        gameStatsCache[gid] = (stats, Date())
                        result[gid] = stats
                    }
                }
            }
        }
        return result
    }

    /// 国内免 VPN 全球完整 CS2 赛程/赛果主源：5EPlay 官方赛事数据中心（含单图地图名、半场比分、战队高清队徽与赛事分级）
    private func fetchFrom5EPlay() async -> [CS2MatchItem] {
        let endpoints = [
            "https://app.5eplay.com/api/tournament/session_list?page=1&limit=35",
            "https://app.5eplay.com/api/tournament/session_result_list?page=1&limit=35"
        ]
        var all: [CS2MatchItem] = []
        for ep in endpoints {
            guard let url = URL(string: ep) else { continue }
            var req = URLRequest(url: url)
            req.setValue("Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36", forHTTPHeaderField: "User-Agent")
            req.setValue("https://event.5eplay.com/", forHTTPHeaderField: "Referer")
            req.setValue("https://event.5eplay.com", forHTTPHeaderField: "Origin")
            do {
                let (data, resp) = try await Self.session.data(for: req)
                guard let http = resp as? HTTPURLResponse, http.statusCode == 200,
                      let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                      let d = root["data"] as? [String: Any],
                      let list = d["matches"] as? [[String: Any]] else { continue }
                for item in list {
                    guard let mc = item["mc_info"] as? [String: Any],
                          let mid = mc["id"] as? String else { continue }
                    let tsStr = "\(mc["plan_ts"] ?? "0")"
                    let tsSec = Double(tsStr) ?? 0
                    guard tsSec > 0 else { continue }
                    let ts = Date(timeIntervalSince1970: tsSec)

                    let t1 = mc["t1_info"] as? [String: Any]
                    let t2 = mc["t2_info"] as? [String: Any]
                    let n1 = (t1?["disp_name"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "TBD"
                    let n2 = (t2?["disp_name"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "TBD"
                    let l1 = ((t1?["logo"] as? String) ?? "").replacingOccurrences(of: "http://", with: "https://")
                    let l2 = ((t2?["logo"] as? String) ?? "").replacingOccurrences(of: "http://", with: "https://")

                    let st = item["state"] as? [String: Any]
                    let stCode = "\(st?["status"] ?? "0")" // 0 未开始, 1 进行中, 2 已结束
                    let isLive = (stCode == "1") || ((st?["live_status"] as? Int) == 1)
                    let isFinished = (stCode == "2") || ep.contains("session_result_list")
                    let s1 = Int("\(st?["t1_score"] ?? "")")
                    let s2 = Int("\(st?["t2_score"] ?? "")")

                    let tt = item["tt_info"] as? [String: Any]
                    let tourName = (tt?["disp_name"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "5EPlay CS2 赛事"
                    let gradeLabel = (tt?["grade_label"] as? String) ?? ""
                    let stageDesc = (mc["tt_stage_desc"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? (mc["tt_stage"] as? String) ?? ""
                    let fmtNum = "\(mc["format"] ?? "3")"
                    let boFmt = "BO\(fmtNum.isEmpty ? "3" : fmtNum)"
                    let stars = Int("\(mc["star"] ?? "0")") ?? 0
                    let isHigh = gradeLabel.contains("S") || gradeLabel.contains("A") || stars >= 1

                    // 解析 5EPlay 单图地图与比分明细
                    var games: [CS2GameSummary] = []
                    if let bouts = st?["bout_states"] as? [[String: Any]] {
                        for (idx, b) in bouts.enumerated() {
                            let mName = (b["map_name"] as? String) ?? "Map \(idx + 1)"
                            let b1 = Int("\(b["t1_score"] ?? "0")") ?? 0
                            let b2 = Int("\(b["t2_score"] ?? "0")") ?? 0
                            let wScore = max(b1, b2)
                            let lScore = min(b1, b2)
                            let winName = b1 >= b2 ? n1 : n2
                            let loseName = b1 >= b2 ? n2 : n1
                            if !mName.isEmpty {
                                games.append(CS2GameSummary(
                                    id: abs(mid.hashValue) % 1_000_000 + idx,
                                    number: idx + 1,
                                    mapName: mName,
                                    status: "finished",
                                    winnerName: winName,
                                    winnerScore: wScore,
                                    loserName: loseName,
                                    loserScore: lScore
                                ))
                            }
                        }
                    }

                    let leftSide = CS2TeamSide(
                        name: n1.isEmpty ? "TBD" : n1,
                        shortName: n1.isEmpty ? "TBD" : n1,
                        logoURL: l1.contains("null.png") ? nil : URL(string: l1),
                        score: (isFinished || isLive) ? (s1.map(String.init) ?? "") : "",
                        isWinner: isFinished && (s1 ?? 0) > (s2 ?? 0)
                    )
                    let rightSide = CS2TeamSide(
                        name: n2.isEmpty ? "TBD" : n2,
                        shortName: n2.isEmpty ? "TBD" : n2,
                        logoURL: l2.contains("null.png") ? nil : URL(string: l2),
                        score: (isFinished || isLive) ? (s2.map(String.init) ?? "") : "",
                        isWinner: isFinished && (s2 ?? 0) > (s1 ?? 0)
                    )

                    all.append(CS2MatchItem(
                        id: "5e-\(mid)",
                        timestamp: ts,
                        format: boFmt,
                        stage: stageDesc.isEmpty ? gradeLabel : stageDesc,
                        tournament: tourName,
                        isHighlighted: isHigh,
                        left: leftSide,
                        right: rightSide,
                        isMarkedFinished: isFinished,
                        isMarkedLive: isLive,
                        games: games,
                        stars: max(stars, isHigh ? 2 : 0)
                    ))
                }
            } catch {
                continue
            }
        }
        return all
    }

    /// 国内免 VPN 完整 CS2 赛程源：B 站官方电竞中心（gid=7，自带战队队徽、实时比分与官方直播间 roomID）
    private func fetchFromBiliEsports() async -> [CS2MatchItem] {
        var all: [CS2MatchItem] = []
        for page in 1...2 {
            guard let url = URL(string: "https://api.bilibili.com/x/esports/matchs/list?pn=\(page)&ps=35&gid=7&sort=1") else { continue }
            var req = URLRequest(url: url)
            req.setValue(Self.safariUA, forHTTPHeaderField: "User-Agent")
            req.setValue("https://www.bilibili.com/", forHTTPHeaderField: "Referer")
            do {
                let (data, resp) = try await Self.session.data(for: req)
                guard let http = resp as? HTTPURLResponse, http.statusCode == 200,
                      let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                      let d = root["data"] as? [String: Any],
                      let list = d["list"] as? [[String: Any]] else { continue }
                for x in list {
                    let cid = (x["id"] as? Int) ?? 0
                    let stime = (x["stime"] as? Int) ?? 0
                    guard cid > 0, stime > 0 else { continue }
                    let ts = Date(timeIntervalSince1970: TimeInterval(stime))
                    let ht = x["home_team"] as? [String: Any]
                    let at = x["away_team"] as? [String: Any]
                    let hName = (ht?["title"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "待定"
                    let aName = (at?["title"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "待定"
                    let hLogo = ((ht?["logo"] as? String) ?? "").replacingOccurrences(of: "http://", with: "https://")
                    let aLogo = ((at?["logo"] as? String) ?? "").replacingOccurrences(of: "http://", with: "https://")
                    let hScore = x["home_score"] as? Int
                    let aScore = x["away_score"] as? Int
                    let cStatus = (x["contest_status"] as? Int) ?? 1 // 1 未开始, 2 进行中, 3 已结束
                    let season = (x["season"] as? [String: Any])?["title"] as? String ?? "CS2 官方赛事"
                    let stage = (x["game_stage"] as? String) ?? ""
                    let liveRoom = x["live_room"] as? Int
                    let isFinished = (cStatus == 3)
                    let isLive = (cStatus == 2)
                    let leftSide = CS2TeamSide(
                        name: hName.isEmpty ? "待定" : hName,
                        shortName: hName.isEmpty ? "TBD" : hName,
                        logoURL: URL(string: hLogo),
                        score: (isFinished || isLive) ? (hScore.map(String.init) ?? "") : "",
                        isWinner: isFinished && (hScore ?? 0) > (aScore ?? 0)
                    )
                    let rightSide = CS2TeamSide(
                        name: aName.isEmpty ? "待定" : aName,
                        shortName: aName.isEmpty ? "TBD" : aName,
                        logoURL: URL(string: aLogo),
                        score: (isFinished || isLive) ? (aScore.map(String.init) ?? "") : "",
                        isWinner: isFinished && (aScore ?? 0) > (hScore ?? 0)
                    )
                    all.append(CS2MatchItem(
                        id: "bili-esports-\(cid)",
                        timestamp: ts,
                        format: "BO3",
                        stage: stage.isEmpty ? "正赛" : stage,
                        tournament: season,
                        isHighlighted: true,
                        left: leftSide,
                        right: rightSide,
                        isMarkedFinished: isFinished,
                        isMarkedLive: isLive,
                        stars: 2,
                        biliLiveRoomID: (liveRoom ?? 0) > 0 ? liveRoom : nil
                    ))
                }
            } catch {
                continue
            }
        }
        return all
    }

    private func fetchFromBo3() async -> [CS2MatchItem]? {
        // 并发优先拉取 S/A 顶级大赛（完整战绩覆盖率极高）+ B 级赛程合并去重
        async let topList = fetchBo3URL(Self.bo3TopTierURL)
        async let midList = fetchBo3URL(Self.bo3MatchesURL)
        let combined = (await topList) + (await midList)
        var seen = Set<String>()
        let merged = combined.filter { seen.insert($0.id).inserted }
        if !merged.isEmpty { return merged }
        let fallback = await fetchBo3URL(Self.bo3AllMatchesURL)
        return fallback.isEmpty ? nil : fallback
    }

    private func fetchBo3URL(_ targetURL: URL) async -> [CS2MatchItem] {
        var req = URLRequest(url: targetURL)
        req.setValue(Self.safariUA, forHTTPHeaderField: "User-Agent")
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        req.setValue("gzip, deflate", forHTTPHeaderField: "Accept-Encoding")
        do {
            let (data, resp) = try await Self.session.data(for: req)
            guard let http = resp as? HTTPURLResponse, http.statusCode == 200 else { return [] }
            return CS2Bo3Parser.parseMatches(data: data)
        } catch {
            return []
        }
    }

    private func fetchFromLiquipedia() async -> [CS2MatchItem]? {
        var req = URLRequest(url: Self.liquipediaURL)
        req.setValue("StudyHelperCS2Viewer/1.4 (iOS; +https://fxerly.asia)", forHTTPHeaderField: "User-Agent")
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        req.setValue("gzip", forHTTPHeaderField: "Accept-Encoding")

        do {
            let (data, resp) = try await Self.session.data(for: req)
            guard let http = resp as? HTTPURLResponse, http.statusCode == 200,
                  let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let parse = obj["parse"] as? [String: Any],
                  let textObj = parse["text"] as? [String: Any],
                  let html = textObj["*"] as? String else { return nil }
            return CS2LiquipediaParser.parse(html: html)
        } catch {
            return nil
        }
    }

    private static func fetchSingleGameStats(gameID: Int) async -> [CS2PlayerStat] {
        guard let url = URL(string: "https://api.bo3.gg/api/v1/games/\(gameID)/players_stats") else { return [] }
        var req = URLRequest(url: url)
        req.setValue(safariUA, forHTTPHeaderField: "User-Agent")
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        do {
            let (data, resp) = try await session.data(for: req)
            guard let http = resp as? HTTPURLResponse, http.statusCode == 200 else { return [] }
            return CS2Bo3Parser.parsePlayerStats(data: data)
        } catch {
            return []
        }
    }
}

// MARK: - bo3.gg JSON 解析器

enum CS2Bo3Parser {
    private static let isoFormatter: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f
    }()
    private static let isoFallback: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime]
        return f
    }()

    static func parseMatches(data: Data) -> [CS2MatchItem] {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let list = root["results"] as? [[String: Any]] else { return [] }

        var items: [CS2MatchItem] = []
        var seen = Set<String>()

        for m in list {
            guard let mid = m["id"] as? Int else { continue }
            let statusStr = (m["status"] as? String ?? "").lowercased()
            let boType = m["bo_type"] as? Int ?? 3
            let format = "BO\(max(1, boType))"
            let startRaw = (m["start_date"] as? String) ?? (m["created_at"] as? String) ?? ""
            let timestamp = isoFormatter.date(from: startRaw) ?? isoFallback.date(from: startRaw) ?? Date()

            let t1 = m["team1"] as? [String: Any]
            let t2 = m["team2"] as? [String: Any]
            let t1Score = m["team1_score"] as? Int
            let t2Score = m["team2_score"] as? Int
            let isFinished = (statusStr == "finished")
            let isLive = (statusStr == "current" || statusStr == "live")

            let s1 = (isFinished || isLive || (t1Score ?? 0) > 0 || (t2Score ?? 0) > 0) ? "\(t1Score ?? 0)" : ""
            let s2 = (isFinished || isLive || (t1Score ?? 0) > 0 || (t2Score ?? 0) > 0) ? "\(t2Score ?? 0)" : ""
            let w1 = isFinished && (t1Score ?? 0) > (t2Score ?? 0)
            let w2 = isFinished && (t2Score ?? 0) > (t1Score ?? 0)

            let left = makeTeam(t1, score: s1, isWinner: w1)
            let right = makeTeam(t2, score: s2, isWinner: w2)

            let tourObj = m["tournament"] as? [String: Any]
            let tournament = (tourObj?["name"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "CS2 职业赛事"
            let tier = ((tourObj?["tier"] as? String) ?? (m["tier"] as? String) ?? "").lowercased()
            let isHighlighted = (tier == "s" || tier == "a")
            let stageLabel: String = {
                switch tier {
                case "s": return "S-Tier 顶级大赛"
                case "a": return "A-Tier 重点赛事"
                case "b": return "B-Tier 职业联赛"
                default: return "职业正赛"
                }
            }()

            var games: [CS2GameSummary] = []
            if let rawGames = m["games"] as? [[String: Any]] {
                for g in rawGames {
                    guard let gid = g["id"] as? Int else { continue }
                    let gNum = g["number"] as? Int ?? (games.count + 1)
                    let mapName = (g["map_name"] as? String) ?? "Map \(gNum)"
                    let gStatus = (g["status"] as? String) ?? ""
                    let wName = (g["winner_clan_name"] as? String) ?? ""
                    let wScore = g["winner_clan_score"] as? Int ?? 0
                    let lName = (g["loser_clan_name"] as? String) ?? ""
                    let lScore = g["loser_clan_score"] as? Int ?? 0
                    games.append(CS2GameSummary(
                        id: gid,
                        number: gNum,
                        mapName: mapName,
                        status: gStatus,
                        winnerName: wName,
                        winnerScore: wScore,
                        loserName: lName,
                        loserScore: lScore
                    ))
                }
                games.sort { $0.number < $1.number }
            }

            let parsedStatus = (m["parsed_status"] as? String ?? "").lowercased()
            let hasParsed = (parsedStatus == "done" || parsedStatus == "parsed")
            let stars = m["stars"] as? Int ?? (isHighlighted ? 2 : 0)

            let id = "bo3-\(mid)"
            guard seen.insert(id).inserted else { continue }
            items.append(CS2MatchItem(
                id: id,
                bo3MatchID: mid,
                bo3Slug: m["slug"] as? String,
                timestamp: timestamp,
                format: format,
                stage: stageLabel,
                tournament: tournament,
                isHighlighted: isHighlighted,
                left: left,
                right: right,
                isMarkedFinished: isFinished,
                isMarkedLive: isLive,
                games: games,
                hasParsedStats: hasParsed,
                stars: stars
            ))
        }
        return items
    }

    private static func makeTeam(_ dict: [String: Any]?, score: String, isWinner: Bool) -> CS2TeamSide {
        let name = (dict?["name"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
        let safeName = (name?.isEmpty == false) ? name! : "TBD"
        let acronym = (dict?["acronym"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
        let shortName = (acronym?.isEmpty == false) ? acronym! : safeName
        let img = (dict?["image_url"] as? String) ?? ""
        let logoURL = img.hasPrefix("http") ? URL(string: img) : nil
        let rank = dict?["rank"] as? Int
        return CS2TeamSide(
            name: safeName,
            shortName: shortName,
            logoURL: logoURL,
            score: score,
            isWinner: isWinner,
            rank: rank
        )
    }

    static func parsePlayerStats(data: Data) -> [CS2PlayerStat] {
        guard let arr = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] else { return [] }
        var out: [CS2PlayerStat] = []
        for row in arr {
            let clan = (row["clan_name"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let sp = row["steam_profile"] as? [String: Any]
            let playerObj = sp?["player"] as? [String: Any]
            let nickname = (playerObj?["nickname"] as? String)
                ?? (sp?["nickname"] as? String)
                ?? "Player"
            let country = ((playerObj?["country"] as? [String: Any])?["code"] as? String) ?? ""

            let kills = intVal(row["kills"])
            let deaths = intVal(row["death"])
            let assists = intVal(row["assists"])
            let headshots = intVal(row["headshots"])
            let firstKills = intVal(row["first_kills"])
            let adr = doubleVal(row["adr"])
            let rawKast = doubleVal(row["kast"])
            let kastPct = rawKast <= 1.01 ? rawKast * 100.0 : rawKast
            let rating = doubleVal(row["player_rating"])

            let pid = "\(clan)-\(nickname)"
            out.append(CS2PlayerStat(
                id: pid,
                nickname: nickname,
                clanName: clan,
                countryCode: country.uppercased(),
                kills: kills,
                deaths: deaths,
                assists: assists,
                headshots: headshots,
                firstKills: firstKills,
                adr: adr,
                kast: kastPct,
                rating: rating
            ))
        }
        return out
    }

    private static func intVal(_ any: Any?) -> Int {
        if let v = any as? Int { return v }
        if let v = any as? Double { return Int(v.rounded()) }
        if let s = any as? String, let v = Int(s) { return v }
        return 0
    }

    private static func doubleVal(_ any: Any?) -> Double {
        if let v = any as? Double { return v }
        if let v = any as? Int { return Double(v) }
        if let s = any as? String, let v = Double(s) { return v }
        return 0
    }
}

// MARK: - Liquipedia 兜底解析器

enum CS2LiquipediaParser {
    static func parse(html: String) -> [CS2MatchItem] {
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

            let headerInfo = firstGroup(#"(?is)match-ticker-card(?:__|&#95;&#95;)header[\s\S]*?<div>([^<]+)</div>"#, in: body) ?? "Bo3"
            let cleanHeader = cleanText(headerInfo)
            let format = firstGroup(#"(?i)(Bo[135])"#, in: cleanHeader)?.uppercased() ?? "BO3"
            let stage = cleanHeader
                .replacingOccurrences(of: #"(?i)\s*-?\s*Bo[135]"#, with: "", options: .regularExpression)
                .trimmingCharacters(in: .whitespacesAndNewlines)

            let tournamentRaw = firstGroup(#"(?is)match-ticker-card-tournament-name[\s\S]*?<a[^>]*>([^<]+)</a>"#, in: body)
                ?? firstGroup(#"(?is)match-ticker-card-tournament-name[^>]*>([^<]+)<"#, in: body)
                ?? "CS2 职业赛事"
            let tournament = cleanText(tournamentRaw)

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

    @Environment(\.colorScheme) private var colorScheme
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
                // 已完赛场次优先把“有完整选手战绩的 S/A 级大赛”排在最前面
                if sa == .finished && a.hasParsedStats != b.hasParsedStats {
                    return a.hasParsedStats
                }
                return sa == .finished ? (a.timestamp > b.timestamp) : (a.timestamp < b.timestamp)
            }

            ScrollView {
                LazyVStack(alignment: .leading, spacing: 12) {
                    kpiStrip(live: liveCount, upcoming: upcomingCount, finished: finishedCount)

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
                            Text("S/A 大赛")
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
                            ProgressView("正在同步全球 CS2 实时赛程与战绩…")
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
                .padding(.horizontal, DS.Spacing.page)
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
        HStack(spacing: 8) {
            statCell(label: "LIVE 进行中", value: "\(live)", accent: live > 0 ? DS.Palette.accentBright : DS.Palette.text3)
            statCell(label: "即将开赛", value: "\(upcoming)", accent: DS.Palette.brass)
            statCell(label: "近期完赛", value: "\(finished)", accent: DS.Palette.text2)
        }
        .padding(6)
        .frame(maxWidth: .infinity)
        .background {
            Color.clear
                .overlay {
                    Image(colorScheme == .light ? "StarWolfHeroBannerDay" : "StarWolfHeroBanner")
                        .resizable()
                        .scaledToFill()
                }
                .clipped()
                .opacity(colorScheme == .light ? 0.22 : 0.24)
                .allowsHitTesting(false)
        }
        .clipShape(CutCornerShape(cut: 10))
        .contentShape(CutCornerShape(cut: 10))
        .overlay { CutCornerShape(cut: 10).stroke(DS.Palette.cold.opacity(0.24), lineWidth: 1).allowsHitTesting(false) }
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
        .background(DS.Palette.card.opacity(0.92))
        .overlay(Rectangle().stroke(DS.Palette.separator, lineWidth: 1))
        .overlay(alignment: .topLeading) { Rectangle().fill(accent).frame(width: 24, height: 2) }
    }

    private func matchCard(_ m: CS2MatchItem, now: Date) -> some View {
        let st = m.status(at: now)
        return VStack(spacing: 10) {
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

            HStack(spacing: 8) {
                teamColumn(m.left, alignRight: true)
                scoreCenter(m, status: st, now: now)
                teamColumn(m.right, alignRight: false)
            }

            // 单图比分速览条（有完赛/进行地图时展示）
            let playedMaps = m.games.filter { $0.winnerScore > 0 || $0.loserScore > 0 }
            if !playedMaps.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(playedMaps) { g in
                            HStack(spacing: 4) {
                                Text(g.cleanMapName)
                                    .font(.system(size: 10, weight: .semibold))
                                    .foregroundStyle(DS.Palette.text2)
                                Text("\(g.winnerScore):\(g.loserScore)")
                                    .font(.system(size: 10, weight: .bold, design: .monospaced).monospacedDigit())
                                    .foregroundStyle(DS.Palette.brass)
                            }
                            .padding(.horizontal, 7).padding(.vertical, 3)
                            .background(DS.Palette.card3)
                            .overlay(Rectangle().stroke(DS.Palette.separator, lineWidth: 0.7))
                        }
                    }
                }
            }

            HStack {
                Text(m.stage)
                    .font(.caption2)
                    .foregroundStyle(DS.Palette.text3)
                    .lineLimit(1)
                if m.stars > 0 {
                    Text(String(repeating: "★", count: min(5, m.stars)))
                        .font(.system(size: 9))
                        .foregroundStyle(DS.Palette.brass)
                }
                if m.hasParsedStats {
                    Text("完整战绩")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(DS.Palette.success)
                        .padding(.horizontal, 4).padding(.vertical, 1)
                        .background(DS.Palette.success.opacity(0.14))
                }
                Spacer(minLength: 4)
                Text(CS2ChinaTime.fullLabel(for: m.timestamp, now: now))
                    .font(.system(size: 10, weight: .semibold, design: .monospaced).monospacedDigit())
                    .foregroundStyle(DS.Palette.text2)
                    .lineLimit(1)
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
                HStack(spacing: 4) {
                    if alignRight, let r = side.rank, r > 0 {
                        Text("#\(r)")
                            .font(.system(size: 9, weight: .bold, design: .monospaced))
                            .foregroundStyle(DS.Palette.text3)
                    }
                    Text(side.shortName)
                        .font(.subheadline.weight(side.isWinner ? .bold : .semibold))
                        .foregroundStyle(side.isWinner ? DS.Palette.brass : DS.Palette.text1)
                        .lineLimit(1)
                    if !alignRight, let r = side.rank, r > 0 {
                        Text("#\(r)")
                            .font(.system(size: 9, weight: .bold, design: .monospaced))
                            .foregroundStyle(DS.Palette.text3)
                    }
                }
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

// MARK: - 仿 5E / 完美世界 比赛完整战绩页（全场总计 + 单图切换 + 选手 Rating/KD/ADR/KAST/HS%）

// MARK: - CS2 预约看赛状态（联动首页倒计时与学习助手晚自习自动前移）

struct CS2WatchBooking: Codable, Equatable {
    let matchID: String
    let title: String
    let tournament: String
    let startTimeCST: String
    let startDate: Date?
    let biliKeyword: String
}

@MainActor
final class CS2WatchBookingStore: ObservableObject {
    static let shared = CS2WatchBookingStore()
    @Published private(set) var booking: CS2WatchBooking? = nil
    private let key = "todayos.cs2.watchBooking.v1"

    private init() {
        if let d = UserDefaults.standard.data(forKey: key),
           let b = try? JSONDecoder().decode(CS2WatchBooking.self, from: d) {
            booking = b
        }
    }

    func toggle(match: CS2MatchItem) {
        if booking?.matchID == match.id {
            booking = nil
            UserDefaults.standard.removeObject(forKey: key)
        } else {
            let fmt = DateFormatter()
            fmt.timeZone = TimeZone(identifier: "Asia/Shanghai")
            fmt.dateFormat = "MM月dd日 HH:mm"
            let b = CS2WatchBooking(
                matchID: match.id,
                title: "\(match.left.name) vs \(match.right.name)",
                tournament: match.tournament,
                startTimeCST: fmt.string(from: match.timestamp),
                startDate: match.timestamp,
                biliKeyword: match.biliSearchKeyword
            )
            booking = b
            if let d = try? JSONEncoder().encode(b) {
                UserDefaults.standard.set(d, forKey: key)
            }
        }
    }

    func isBooked(_ matchID: String) -> Bool {
        booking?.matchID == matchID
    }
}

private struct CS2LiveRoomTarget: Identifiable {
    let id = UUID()
    let url: URL
}

private struct CS2MatchDetailSheet: View {
    let match: CS2MatchItem
    let onOpenBiliSearch: (String) -> Void
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var store: LocalStore
    @ObservedObject private var watchBooking = CS2WatchBookingStore.shared

    @State private var gameStats: [Int: [CS2PlayerStat]] = [:]
    @State private var loadingStats = false
    @State private var cs2LiveRooms: [BiliLiveRoom] = []
    @State private var openingLiveTarget: CS2LiveRoomTarget? = nil
    /// nil 表示「全场总计」，否则为指定 game.id
    @State private var selectedGameID: Int? = nil

    private var playedGames: [CS2GameSummary] {
        match.games.filter { gameStats[$0.id]?.isEmpty == false || $0.winnerScore > 0 || $0.loserScore > 0 }
    }

    private var activeStats: [CS2PlayerStat] {
        if let gid = selectedGameID {
            return (gameStats[gid] ?? []).sorted { $0.rating > $1.rating }
        }
        return aggregateAllMaps()
    }

    private var mvpPlayerID: String? {
        activeStats.max(by: { $0.rating < $1.rating })?.id
    }

    private func aggregateAllMaps() -> [CS2PlayerStat] {
        var buckets: [String: [CS2PlayerStat]] = [:]
        for stats in gameStats.values {
            for s in stats {
                let key = "\(s.clanName.lowercased())|\(s.nickname.lowercased())"
                buckets[key, default: []].append(s)
            }
        }
        return buckets.values.compactMap { rows -> CS2PlayerStat? in
            guard let first = rows.first else { return nil }
            let n = Double(rows.count)
            let k = rows.reduce(0) { $0 + $1.kills }
            let d = rows.reduce(0) { $0 + $1.deaths }
            let a = rows.reduce(0) { $0 + $1.assists }
            let hs = rows.reduce(0) { $0 + $1.headshots }
            let fk = rows.reduce(0) { $0 + $1.firstKills }
            let adr = rows.reduce(0.0) { $0 + $1.adr } / n
            let kast = rows.reduce(0.0) { $0 + $1.kast } / n
            let rating = rows.reduce(0.0) { $0 + $1.rating } / n
            return CS2PlayerStat(
                id: first.id,
                nickname: first.nickname,
                clanName: first.clanName,
                countryCode: first.countryCode,
                kills: k,
                deaths: d,
                assists: a,
                headshots: hs,
                firstKills: fk,
                adr: adr,
                kast: kast,
                rating: rating
            )
        }.sorted { $0.rating > $1.rating }
    }

    private var groupedTeams: [(team: String, players: [CS2PlayerStat])] {
        let stats = activeStats
        guard !stats.isEmpty else { return [] }
        let grouped = Dictionary(grouping: stats) { $0.clanName.isEmpty ? "战队" : $0.clanName }
        let orderedKeys = grouped.keys.sorted { a, b in
            let la = match.left.name.lowercased()
            let sa = match.left.shortName.lowercased()
            let aIsLeft = a.lowercased().contains(sa) || la.contains(a.lowercased())
            let bIsLeft = b.lowercased().contains(sa) || la.contains(b.lowercased())
            if aIsLeft != bIsLeft { return aIsLeft }
            return a < b
        }
        return orderedKeys.map { key in
            (team: key, players: (grouped[key] ?? []).sorted { $0.rating > $1.rating })
        }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    scoreboardHeader

                    // HLTV 风格地图 BP & 选图进程卡片
                    if !match.games.isEmpty {
                        mapVetoAndPoolCard
                    }

                    if !playedGames.isEmpty {
                        mapSelectorBar
                    }

                    // 完整选手战绩表
                    if loadingStats && activeStats.isEmpty {
                        HStack(spacing: 10) {
                            ProgressView()
                            Text("正在加载选手 Rating / K-D / ADR / KAST 数据…")
                                .font(.caption)
                                .foregroundStyle(DS.Palette.text2)
                        }
                        .frame(maxWidth: .infinity, alignment: .center)
                        .padding(.vertical, 28)
                        .background(DS.Palette.card)
                        .overlay(Rectangle().stroke(DS.Palette.separator, lineWidth: 1))
                    } else if groupedTeams.isEmpty {
                        VStack(spacing: 8) {
                            Image(systemName: "chart.bar.doc.horizontal")
                                .font(.title3)
                                .foregroundStyle(DS.Palette.text3)
                            Text(match.status(at: Date()) == .upcoming
                                 ? "比赛尚未开打，开赛后将自动同步双方 5v5 实时选手数据"
                                 : "本场暂未收录详细选手战绩，可前往 B 站或数据站查看")
                                .font(.caption)
                                .foregroundStyle(DS.Palette.text2)
                                .multilineTextAlignment(.center)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(20)
                        .background(DS.Palette.card)
                        .overlay(Rectangle().stroke(DS.Palette.separator, lineWidth: 1))
                    } else {
                        ForEach(groupedTeams, id: \.team) { group in
                            teamStatsTable(teamName: group.team, players: group.players)
                        }
                        Text("注：Rating 为 BO3.GG 10 分制综合战绩评分（6.5+ 为高光表现），KAST 为击杀/助攻/存活/补枪回合占比。")
                            .font(.system(size: 10))
                            .foregroundStyle(DS.Palette.text3)
                    }

                    // 快捷观赛、B 站实时直播间与预约联动
                    VStack(alignment: .leading, spacing: 10) {
                        Text("客户端内观赛 · 预约联动与复盘")
                            .font(.subheadline.weight(.bold))
                            .foregroundStyle(DS.Palette.text1)

                        let booked = watchBooking.isBooked(match.id)
                        Button {
                            DSHaptics.tap()
                            watchBooking.toggle(match: match)
                            TodayDeepIntelligenceEngine.shared.recompute(store: store)
                        } label: {
                            HStack(spacing: 8) {
                                Image(systemName: booked ? "bell.badge.fill" : "calendar.badge.clock")
                                Text(booked ? "已预约看赛 · 学习助手已自动前移晚自习（点此取消）" : "预约看这场 · 自动通知学习助手前移今晚计划")
                                    .font(.system(size: 12.5, weight: .bold))
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.85)
                            }
                            .foregroundStyle(booked ? .white : DS.Palette.accent)
                            .frame(maxWidth: .infinity, minHeight: 42)
                            .padding(.horizontal, 10)
                            .background(booked ? DS.Palette.accent : DS.Palette.accentSoft)
                            .overlay(RoundedRectangle(cornerRadius: 7).stroke(DS.Palette.accent.opacity(0.5), lineWidth: 1))
                            .clipShape(RoundedRectangle(cornerRadius: 7))
                        }
                        .buttonStyle(.plain)

                        if let roomID = match.biliLiveRoomID, let liveURL = URL(string: "https://live.bilibili.com/\(roomID)") {
                            Button {
                                DSHaptics.tap()
                                openingLiveTarget = CS2LiveRoomTarget(url: liveURL)
                            } label: {
                                Label("进入本场 B 站官方直播间（房间 \(roomID) · 免梯子）", systemImage: "dot.radiowaves.left.and.right")
                                    .font(.subheadline.weight(.bold))
                                    .foregroundStyle(.white)
                                    .frame(maxWidth: .infinity, minHeight: 46)
                                    .background(DS.Palette.danger, in: CutCornerShape(cut: 7))
                            }
                            .buttonStyle(.plain)
                        }

                        Button {
                            onOpenBiliSearch(match.biliSearchKeyword)
                        } label: {
                            Label("在客户端内 B 站直看本场直播 / 集锦", systemImage: "play.rectangle.fill")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(Color.black)
                                .frame(maxWidth: .infinity, minHeight: 46)
                                .background(DS.Palette.brass, in: CutCornerShape(cut: 7))
                        }
                        .buttonStyle(.plain)

                        // 免 VPN 国内专业 CS2 数据站直连（5EPlay + 完美世界电竞）
                        HStack(spacing: 8) {
                            if let u5e = URL(string: "https://event.5eplay.com/") {
                                Link(destination: u5e) {
                                    Label("5EPlay 赛事数据", systemImage: "chart.bar.fill")
                                        .font(.caption.weight(.bold))
                                        .foregroundStyle(DS.Palette.text1)
                                        .frame(maxWidth: .infinity, minHeight: 40)
                                        .background(DS.Palette.card)
                                        .overlay(RoundedRectangle(cornerRadius: 7).stroke(DS.Palette.separator, lineWidth: 1))
                                }
                            }
                            if let uwm = URL(string: "https://esports.wanmei.com/") {
                                Link(destination: uwm) {
                                    Label("完美世界电竞", systemImage: "trophy.fill")
                                        .font(.caption.weight(.bold))
                                        .foregroundStyle(DS.Palette.text1)
                                        .frame(maxWidth: .infinity, minHeight: 40)
                                        .background(DS.Palette.card)
                                        .overlay(RoundedRectangle(cornerRadius: 7).stroke(DS.Palette.separator, lineWidth: 1))
                                }
                            }
                        }

                        if !cs2LiveRooms.isEmpty {
                            VStack(alignment: .leading, spacing: 6) {
                                Text("B 站 CS2 分区正在直播（点此直接在客户端内观看）")
                                    .font(.system(size: 11, weight: .bold))
                                    .foregroundStyle(DS.Palette.success)
                                ScrollView(.horizontal, showsIndicators: false) {
                                    HStack(spacing: 8) {
                                        ForEach(cs2LiveRooms.prefix(6)) { room in
                                            Button {
                                                DSHaptics.tap()
                                                openingLiveTarget = CS2LiveRoomTarget(url: room.roomURL)
                                            } label: {
                                                VStack(alignment: .leading, spacing: 3) {
                                                    HStack(spacing: 4) {
                                                        Circle().fill(DS.Palette.danger).frame(width: 6, height: 6)
                                                        Text(room.uname)
                                                            .font(.system(size: 11.5, weight: .bold))
                                                            .foregroundStyle(DS.Palette.text1)
                                                            .lineLimit(1)
                                                    }
                                                    Text(room.title)
                                                        .font(.system(size: 10))
                                                        .foregroundStyle(DS.Palette.text3)
                                                        .lineLimit(1)
                                                }
                                                .frame(width: 146, alignment: .leading)
                                                .padding(8)
                                                .background(DS.Palette.card)
                                                .overlay(RoundedRectangle(cornerRadius: 7).stroke(DS.Palette.separator, lineWidth: 0.9))
                                                .clipShape(RoundedRectangle(cornerRadius: 7))
                                            }
                                            .buttonStyle(.plain)
                                        }
                                    }
                                }
                            }
                        }

                        if let slug = match.bo3Slug, let url = URL(string: "https://bo3.gg/matches/\(slug)") {
                            Link(destination: url) {
                                Label("在 BO3.GG 查看回合经济与地图热力图", systemImage: "chart.bar.xaxis")
                                    .font(.subheadline.weight(.medium))
                                    .foregroundStyle(DS.Palette.text1)
                                    .frame(maxWidth: .infinity, minHeight: 44)
                                    .background(DS.Palette.card)
                                    .overlay(Rectangle().stroke(DS.Palette.separator, lineWidth: 1))
                            }
                        }
                    }
                    .task {
                        if cs2LiveRooms.isEmpty {
                            cs2LiveRooms = await BiliExtraAPI.fetchCS2LiveRooms()
                        }
                    }
                    .fullScreenCover(item: $openingLiveTarget) { target in
                        BiliPlayer(space: store.spaceID, start: target.url)
                            .environmentObject(store)
                            .studyToneColorScheme()
                    }
                }
                .padding(.horizontal, DS.Spacing.page)
                .padding(.vertical, 16)
            }
            .background(DS.Palette.canvas.ignoresSafeArea())
            .navigationTitle("对阵与战绩")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("关闭") { dismiss() }
                }
            }
            .task {
                guard !match.games.isEmpty else { return }
                loadingStats = true
                gameStats = await CS2MatchStore.shared.fetchPlayerStats(for: match)
                loadingStats = false
            }
        }
    }

    private var scoreboardHeader: some View {
        VStack(spacing: 12) {
            Text(match.tournament)
                .font(.caption.weight(.bold))
                .foregroundStyle(DS.Palette.brass)
                .multilineTextAlignment(.center)
            Text("\(match.stage) · \(match.format)")
                .font(.caption2)
                .foregroundStyle(DS.Palette.text3)

            HStack(spacing: 12) {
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
                    Text(CS2ChinaTime.fullLabel(for: match.timestamp))
                        .font(.system(size: 10, weight: .semibold, design: .monospaced).monospacedDigit())
                        .foregroundStyle(DS.Palette.cold)
                        .multilineTextAlignment(.center)
                }
                detailTeam(match.right)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(16)
        .background(DS.Palette.card)
        .overlay(Rectangle().stroke(DS.Palette.separator, lineWidth: 1))
    }

    /// HLTV 风格地图池与选图进程卡片（清晰呈现各图选图顺序、比分、胜方与决胜图）
    private var mapVetoAndPoolCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Label("地图池与选图进程 (MAP POOL / BP)", systemImage: "map.fill")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(DS.Palette.brass)
                Spacer()
                Text(match.format)
                    .font(.system(size: 10, weight: .bold, design: .monospaced))
                    .foregroundStyle(DS.Palette.text3)
            }

            VStack(spacing: 6) {
                ForEach(match.games) { g in
                    let isPlayed = (g.winnerScore > 0 || g.loserScore > 0)
                    let isDecider = (g.number == match.games.count && match.games.count >= 3)
                    HStack(spacing: 8) {
                        Text(isDecider ? "决胜图" : "图 \(g.number)")
                            .font(.system(size: 10, weight: .bold, design: .monospaced))
                            .foregroundStyle(isDecider ? DS.Palette.accentBright : DS.Palette.cold)
                            .frame(width: 42, alignment: .leading)

                        Text(g.cleanMapName)
                            .font(.caption.weight(.bold))
                            .foregroundStyle(DS.Palette.text1)
                            .frame(width: 72, alignment: .leading)

                        if isPlayed {
                            Text("\(g.winnerName) 胜")
                                .font(.system(size: 10, weight: .semibold))
                                .foregroundStyle(DS.Palette.success)
                                .lineLimit(1)
                            Spacer(minLength: 4)
                            Text("\(g.winnerScore) : \(g.loserScore)")
                                .font(.system(size: 12, weight: .bold, design: .monospaced).monospacedDigit())
                                .foregroundStyle(DS.Palette.brass)
                        } else {
                            Text("未开打 / 已结束跳过")
                                .font(.system(size: 10))
                                .foregroundStyle(DS.Palette.text4)
                            Spacer()
                            Text("— : —")
                                .font(.system(size: 11, design: .monospaced))
                                .foregroundStyle(DS.Palette.text4)
                        }
                    }
                    .padding(.horizontal, 10).padding(.vertical, 7)
                    .background(selectedGameID == g.id ? DS.Palette.brass.opacity(0.14) : DS.Palette.card3)
                    .overlay(Rectangle().stroke(selectedGameID == g.id ? DS.Palette.brass : DS.Palette.separator, lineWidth: 0.8))
                    .onTapGesture {
                        if isPlayed {
                            DSHaptics.tap()
                            selectedGameID = g.id
                        }
                    }
                }
            }
        }
        .padding(12)
        .background(DS.Palette.card)
        .overlay(Rectangle().stroke(DS.Palette.separator, lineWidth: 1))
        .overlay(alignment: .leading) { Rectangle().fill(DS.Palette.cold).frame(width: 2.5) }
    }

    private var mapSelectorBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                mapChip(title: "全场总计", subtitle: "\(playedGames.count) 图", active: selectedGameID == nil) {
                    selectedGameID = nil
                }
                ForEach(playedGames) { g in
                    mapChip(
                        title: "图\(g.number) \(g.cleanMapName)",
                        subtitle: "\(g.winnerScore):\(g.loserScore)",
                        active: selectedGameID == g.id
                    ) {
                        selectedGameID = g.id
                    }
                }
            }
        }
    }

    private func mapChip(title: String, subtitle: String, active: Bool, action: @escaping () -> Void) -> some View {
        Button {
            DSHaptics.tap()
            action()
        } label: {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.caption.weight(.bold))
                    .foregroundStyle(active ? DS.Palette.brass : DS.Palette.text1)
                Text(subtitle)
                    .font(.system(size: 10, weight: .semibold, design: .monospaced).monospacedDigit())
                    .foregroundStyle(active ? DS.Palette.brass.opacity(0.9) : DS.Palette.text3)
            }
            .padding(.horizontal, 11).padding(.vertical, 7)
            .background(active ? DS.Palette.brass.opacity(0.16) : DS.Palette.card)
            .overlay(Rectangle().stroke(active ? DS.Palette.brass : DS.Palette.separator, lineWidth: 1))
        }
        .buttonStyle(.plain)
    }

    private func teamStatsTable(teamName: String, players: [CS2PlayerStat]) -> some View {
        VStack(spacing: 0) {
            // 队名与列头
            HStack(spacing: 4) {
                Text(teamName)
                    .font(.caption.weight(.bold))
                    .foregroundStyle(DS.Palette.brass)
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Text("K-D").frame(width: 44, alignment: .trailing)
                Text("+/-").frame(width: 34, alignment: .trailing)
                Text("ADR").frame(width: 38, alignment: .trailing)
                Text("KAST").frame(width: 42, alignment: .trailing)
                Text("RT").frame(width: 40, alignment: .trailing)
            }
            .font(.system(size: 10, weight: .bold, design: .monospaced))
            .foregroundStyle(DS.Palette.text3)
            .padding(.horizontal, 10).padding(.vertical, 8)
            .background(DS.Palette.card3)

            ForEach(Array(players.enumerated()), id: \.element.id) { idx, p in
                let isMVP = (p.id == mvpPlayerID)
                HStack(spacing: 4) {
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 4) {
                            Text(p.nickname)
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(DS.Palette.text1)
                                .lineLimit(1)
                            if isMVP {
                                Text("MVP")
                                    .font(.system(size: 8, weight: .black, design: .monospaced))
                                    .foregroundStyle(.black)
                                    .padding(.horizontal, 4).padding(.vertical, 1)
                                    .background(DS.Palette.brass)
                            }
                        }
                        Text("A:\(p.assists) · HS:\(p.hsPercent)% · FK:\(p.firstKills)")
                            .font(.system(size: 9, design: .monospaced))
                            .foregroundStyle(DS.Palette.text3)
                            .lineLimit(1)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)

                    Text("\(p.kills)-\(p.deaths)")
                        .font(.system(size: 11, weight: .semibold, design: .monospaced).monospacedDigit())
                        .foregroundStyle(DS.Palette.text1)
                        .frame(width: 44, alignment: .trailing)

                    Text(p.kdDiff >= 0 ? "+\(p.kdDiff)" : "\(p.kdDiff)")
                        .font(.system(size: 11, weight: .semibold, design: .monospaced).monospacedDigit())
                        .foregroundStyle(p.kdDiff > 0 ? DS.Palette.success : (p.kdDiff < 0 ? DS.Palette.danger : DS.Palette.text3))
                        .frame(width: 34, alignment: .trailing)

                    Text(String(format: "%.0f", p.adr))
                        .font(.system(size: 11, design: .monospaced).monospacedDigit())
                        .foregroundStyle(DS.Palette.text2)
                        .frame(width: 38, alignment: .trailing)

                    Text(String(format: "%.0f%%", p.kast))
                        .font(.system(size: 11, design: .monospaced).monospacedDigit())
                        .foregroundStyle(DS.Palette.text2)
                        .frame(width: 42, alignment: .trailing)

                    Text(String(format: "%.2f", p.rating))
                        .font(.system(size: 11, weight: .bold, design: .monospaced).monospacedDigit())
                        .foregroundStyle(ratingColor(p.rating))
                        .frame(width: 40, alignment: .trailing)
                }
                .padding(.horizontal, 10).padding(.vertical, 8)
                .background(idx % 2 == 0 ? DS.Palette.card : DS.Palette.card.opacity(0.72))

                if idx < players.count - 1 {
                    Rectangle().fill(DS.Palette.separator.opacity(0.6)).frame(height: 0.5)
                }
            }
        }
        .overlay(Rectangle().stroke(DS.Palette.separator, lineWidth: 1))
        .overlay(alignment: .leading) {
            Rectangle().fill(DS.Palette.brass.opacity(0.85)).frame(width: 2.5)
        }
    }

    private func ratingColor(_ r: Double) -> Color {
        if r >= 6.5 { return DS.Palette.success }
        if r >= 5.8 { return DS.Palette.brass }
        if r > 0 && r < 5.0 { return DS.Palette.danger }
        return DS.Palette.text1
    }

    private func detailTeam(_ side: CS2TeamSide) -> some View {
        VStack(spacing: 5) {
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
                .frame(width: 44, height: 44)
            } else {
                Text(String(side.shortName.prefix(2)).uppercased())
                    .font(.headline.monospaced())
                    .foregroundStyle(DS.Palette.brass)
                    .frame(width: 44, height: 44)
            }
            Text(side.name)
                .font(.caption.weight(.semibold))
                .foregroundStyle(side.isWinner ? DS.Palette.brass : DS.Palette.text1)
                .multilineTextAlignment(.center)
                .lineLimit(2)
            if let r = side.rank, r > 0 {
                Text("世界排名 #\(r)")
                    .font(.system(size: 9, weight: .semibold, design: .monospaced))
                    .foregroundStyle(DS.Palette.text3)
            }
        }
        .frame(maxWidth: .infinity)
    }
}
