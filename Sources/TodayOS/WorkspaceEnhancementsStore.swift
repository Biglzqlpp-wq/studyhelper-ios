import Foundation
import SwiftUI

// MARK: - 1. 固定攻关知识点（Pinned Knowledge Raids）

struct KnowledgeRaidItem: Identifiable, Codable, Equatable {
    var id: String = "raid_\(UUID().uuidString.prefix(8))"
    var subject: String
    var topic: String
    var note: String
    var targetRounds: Int
    var doneRounds: Int
    var isLocked: Bool
    var updatedAt: TimeInterval = Date().timeIntervalSince1970

    var progressRatio: Double {
        let target = max(1, targetRounds)
        return min(1.0, Double(max(0, doneRounds)) / Double(target))
    }
}

final class KnowledgeRaidStore: ObservableObject {
    static let shared = KnowledgeRaidStore()
    static let subjects: [String] = ["数学", "物理", "化学", "语文", "英语", "生物", "政治", "历史", "地理"]

    @Published private(set) var items: [KnowledgeRaidItem] = []

    private let oldKey = "todayos.ios.raids.v1"
    private var storageKey = ""
    @Published private(set) var canImport = false
    @Published private(set) var storageIssue = false

    private init() {}

    func activate(_ owner: String) {
        let key = oldKey + "." + owner
        guard key != storageKey else { return }
        storageKey = key
        let defaults = UserDefaults.standard
        canImport = defaults.data(forKey:oldKey) != nil && defaults.string(forKey:oldKey + ".claimed") == nil
        items = []
        storageIssue = false
        if let data = defaults.data(forKey:key) {
            do { items = try JSONDecoder().decode([KnowledgeRaidItem].self,from:data) }
            catch { storageIssue = true }
        }
    }

    func importPrevious() {
        let defaults = UserDefaults.standard
        guard canImport, !storageKey.isEmpty, !storageIssue, defaults.string(forKey:oldKey + ".claimed") == nil,
              let data = defaults.data(forKey:oldKey),
              let old = try? JSONDecoder().decode([KnowledgeRaidItem].self,from:data) else { return }
        var known = Set(items.map { $0.id })
        let combined = items + old.filter { known.insert($0.id).inserted }
        guard let encoded = try? JSONEncoder().encode(combined) else { return }
        defaults.set(encoded,forKey:storageKey)
        guard defaults.data(forKey:storageKey) == encoded else { storageIssue = true; return }
        items = combined
        defaults.set(storageKey,forKey:oldKey + ".claimed")
        canImport = false
    }

    var lockedItem: KnowledgeRaidItem? {
        items.first(where: { $0.isLocked }) ?? items.first
    }

    func add(subject: String, topic: String, note: String, targetRounds: Int) {
        guard !storageKey.isEmpty, !storageIssue else { return }
        let cleanTopic = topic.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanTopic.isEmpty else { return }
        for i in items.indices { items[i].isLocked = false }
        let entry = KnowledgeRaidItem(
            subject: subject.isEmpty ? "数学" : subject,
            topic: cleanTopic,
            note: note.trimmingCharacters(in: .whitespacesAndNewlines),
            targetRounds: max(1, min(30, targetRounds)),
            doneRounds: 0,
            isLocked: true
        )
        items.insert(entry, at: 0)
        save()
    }

    func lock(id: String) {
        guard !storageKey.isEmpty, !storageIssue else { return }
        for i in items.indices {
            items[i].isLocked = (items[i].id == id)
        }
        save()
    }

    func incrementRound(id: String) {
        guard !storageKey.isEmpty, !storageIssue else { return }
        guard let idx = items.firstIndex(where: { $0.id == id }) else { return }
        items[idx].doneRounds += 1
        items[idx].updatedAt = Date().timeIntervalSince1970
        save()
    }

    func remove(id: String) {
        guard !storageKey.isEmpty, !storageIssue else { return }
        items.removeAll(where: { $0.id == id })
        if !items.isEmpty && !items.contains(where: { $0.isLocked }) {
            items[0].isLocked = true
        }
        save()
    }

    private func save() {
        guard !storageKey.isEmpty, !storageIssue, let data = try? JSONEncoder().encode(items) else { return }
        UserDefaults.standard.set(data,forKey:storageKey)
        if UserDefaults.standard.data(forKey:storageKey) != data { storageIssue = true }
    }
}

// MARK: - 2. 灵感速记本（Idea Spark）

enum IdeaSparkTag: String, CaseIterable, Identifiable, Codable {
    case spark = "spark"
    case essay = "essay"
    case solve = "solve"
    case anime = "anime"
    case todo  = "todo"

    var id: String { rawValue }

    var label: String {
        switch self {
        case .spark: return "💡 奇思妙想"
        case .essay: return "✍️ 作文金句"
        case .solve: return "🧠 解题顿悟"
        case .anime: return "🎬 番剧台词"
        case .todo:  return "📌 随手待办"
        }
    }
}

struct IdeaSparkItem: Identifiable, Codable, Equatable {
    var id: String = "idea_\(UUID().uuidString.prefix(8))"
    var tag: IdeaSparkTag
    var text: String
    var isPinned: Bool = false
    var syncedToInbox: Bool = false
    var createdAt: TimeInterval = Date().timeIntervalSince1970
}

final class IdeaSparkStore: ObservableObject {
    static let shared = IdeaSparkStore()

    @Published private(set) var items: [IdeaSparkItem] = []

    private let oldKey = "todayos.ios.ideas.v1"
    private var storageKey = ""
    @Published private(set) var canImport = false
    @Published private(set) var storageIssue = false

    private init() {}

    func activate(_ owner: String) {
        let key = oldKey + "." + owner
        guard key != storageKey else { return }
        storageKey = key
        let defaults = UserDefaults.standard
        canImport = defaults.data(forKey:oldKey) != nil && defaults.string(forKey:oldKey + ".claimed") == nil
        items = []
        storageIssue = false
        if let data = defaults.data(forKey:key) {
            do { items = try JSONDecoder().decode([IdeaSparkItem].self,from:data) }
            catch { storageIssue = true }
        }
    }

    func importPrevious() {
        let defaults = UserDefaults.standard
        guard canImport, !storageKey.isEmpty, !storageIssue, defaults.string(forKey:oldKey + ".claimed") == nil,
              let data = defaults.data(forKey:oldKey),
              let old = try? JSONDecoder().decode([IdeaSparkItem].self,from:data) else { return }
        var known = Set(items.map { $0.id })
        let combined = items + old.filter { known.insert($0.id).inserted }
        guard let encoded = try? JSONEncoder().encode(combined) else { return }
        defaults.set(encoded,forKey:storageKey)
        guard defaults.data(forKey:storageKey) == encoded else { storageIssue = true; return }
        items = combined
        defaults.set(storageKey,forKey:oldKey + ".claimed")
        canImport = false
    }

    func add(text: String, tag: IdeaSparkTag) {
        guard !storageKey.isEmpty, !storageIssue else { return }
        let clean = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return }
        let entry = IdeaSparkItem(tag: tag, text: clean)
        items.insert(entry, at: 0)
        save()
    }

    func togglePin(id: String) {
        guard !storageKey.isEmpty, !storageIssue else { return }
        guard let idx = items.firstIndex(where: { $0.id == id }) else { return }
        items[idx].isPinned.toggle()
        save()
    }

    func markSynced(id: String) {
        guard !storageKey.isEmpty, !storageIssue else { return }
        guard let idx = items.firstIndex(where: { $0.id == id }) else { return }
        items[idx].syncedToInbox = true
        save()
    }

    func remove(id: String) {
        guard !storageKey.isEmpty, !storageIssue else { return }
        items.removeAll(where: { $0.id == id })
        save()
    }

    func sortedItems(filter: IdeaSparkTag?, keyword: String) -> [IdeaSparkItem] {
        let kw = keyword.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return items
            .filter { filter == nil || $0.tag == filter }
            .filter { kw.isEmpty || $0.text.lowercased().contains(kw) }
            .sorted { lhs, rhs in
                if lhs.isPinned != rhs.isPinned { return lhs.isPinned }
                return lhs.createdAt > rhs.createdAt
            }
    }

    private func save() {
        guard !storageKey.isEmpty, !storageIssue, let data = try? JSONEncoder().encode(items) else { return }
        UserDefaults.standard.set(data,forKey:storageKey)
        if UserDefaults.standard.data(forKey:storageKey) != data { storageIssue = true }
    }
}

// MARK: - 3. 休整护航站（正版免费番剧 / 音乐 / 阅读 / 自定义站点）

enum RelaxSiteCategory: String, CaseIterable, Identifiable, Codable {
    case anime   = "ANIME"
    case music   = "MUSIC"
    case reading = "READING"
    case custom  = "CUSTOM"

    var id: String { rawValue }

    var label: String {
        switch self {
        case .anime:   return "🎬 番剧视频"
        case .music:   return "🎵 音乐伴播"
        case .reading: return "📖 阅读自习"
        case .custom:  return "⭐ 自定义"
        }
    }

    var badgeText: String { rawValue }
}

struct RelaxSiteItem: Identifiable, Codable, Equatable {
    var id: String = "rx_\(UUID().uuidString.prefix(8))"
    var category: RelaxSiteCategory
    var name: String
    var desc: String
    var url: String
}

final class RelaxSanctuaryStore: ObservableObject {
    static let shared = RelaxSanctuaryStore()

    @Published private(set) var sites: [RelaxSiteItem] = []
    @Published var adBlockEnabled: Bool = true {
        didSet { UserDefaults.standard.set(adBlockEnabled, forKey: adBlockKey) }
    }

    private let storageKey = "todayos.ios.relax.sites.v1"
    private let adBlockKey = "todayos.ios.relax.adblock.v1"

    static let defaults: [RelaxSiteItem] = [
        RelaxSiteItem(id: "bili_anime", category: .anime, name: "Bilibili 免费番剧", desc: "官方免费筛选 · 正版限免老番", url: "https://www.bilibili.com/anime/index/#season_status=1&order=3"),
        RelaxSiteItem(id: "acfun", category: .anime, name: "AcFun 番剧专区", desc: "正版番剧免费看 · 清爽无广", url: "https://www.acfun.cn/bangumi/list"),
        RelaxSiteItem(id: "bangumi", category: .anime, name: "Bangumi 番组计划", desc: "最全中文番剧索引与排期评分", url: "https://bgm.tv/anime"),
        RelaxSiteItem(id: "qq_anime", category: .anime, name: "腾讯视频 · 动漫", desc: "正版国漫 / 日漫免费专区", url: "https://v.qq.com/channel/cartoon"),
        RelaxSiteItem(id: "iqiyi_ani", category: .anime, name: "爱奇艺 · 动漫", desc: "正规高清番剧与经典动画", url: "https://www.iqiyi.com/dongman/"),
        RelaxSiteItem(id: "bili_home", category: .anime, name: "Bilibili 主站", desc: "科普 / 番剧 / 轻松充电", url: "https://m.bilibili.com"),
        RelaxSiteItem(id: "qqmusic", category: .music, name: "QQ 音乐", desc: "收藏专属纯音乐 / 放松歌单", url: "https://y.qq.com"),
        RelaxSiteItem(id: "netease", category: .music, name: "网易云音乐", desc: "Lo-Fi / 晚自习纯音乐电台", url: "https://music.163.com"),
        RelaxSiteItem(id: "weread", category: .reading, name: "微信读书", desc: "课外轻阅读 10 分钟换脑", url: "https://weread.qq.com"),
        RelaxSiteItem(id: "zhihu", category: .reading, name: "知乎精选", desc: "轻松看点感兴趣的话题", url: "https://www.zhihu.com"),
        RelaxSiteItem(id: "lofi", category: .reading, name: "B站白噪音直播", desc: "图书馆雨声 / 自习室氛围", url: "https://search.bilibili.com/all?keyword=学习白噪音")
    ]

    private init() {
        if UserDefaults.standard.object(forKey: adBlockKey) != nil {
            adBlockEnabled = UserDefaults.standard.bool(forKey: adBlockKey)
        }
        load()
    }

    func add(category: RelaxSiteCategory, name: String, url: String, desc: String) {
        let cleanName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        var cleanUrl = url.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanName.isEmpty, !cleanUrl.isEmpty else { return }
        if !cleanUrl.lowercased().hasPrefix("http://") && !cleanUrl.lowercased().hasPrefix("https://") {
            cleanUrl = "https://" + cleanUrl
        }
        let item = RelaxSiteItem(
            category: category,
            name: cleanName,
            desc: desc.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? cleanUrl : desc.trimmingCharacters(in: .whitespacesAndNewlines),
            url: cleanUrl
        )
        sites.insert(item, at: 0)
        save()
    }

    func remove(id: String) {
        sites.removeAll(where: { $0.id == id })
        save()
    }

    private func load() {
        if let data = UserDefaults.standard.data(forKey: storageKey),
           let decoded = try? JSONDecoder().decode([RelaxSiteItem].self, from: data),
           !decoded.isEmpty {
            sites = decoded
            return
        }
        sites = Self.defaults
    }

    private func save() {
        if let data = try? JSONEncoder().encode(sites) {
            UserDefaults.standard.set(data, forKey: storageKey)
        }
    }
}
