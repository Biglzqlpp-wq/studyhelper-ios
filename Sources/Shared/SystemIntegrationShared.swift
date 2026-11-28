import Foundation

/// App、Widget、控制中心共用的系统集成契约。
/// 只放枚举、URL 与 App Group 键名，避免把 App 侧模型带进扩展。
enum SystemSharedKey {
    static let appGroupID = "group.asia.fxerly.studyhelper"
    static let lastSpace = "studyhelper.widget.last-space"
    static let widgetCommands = "studyhelper.widget.commands.v1"
    static let dailyCardKey = "studyhelper.daily-card.v1"

    static var defaults: UserDefaults {
        UserDefaults(suiteName: appGroupID) ?? .standard
    }
}

/// 固定流程深链。二维码、Widget、控制中心与 Siri 共用同一套地址。
enum SystemDeepLink: String, CaseIterable, Identifiable, Codable {
    case math25 = "flow/math25"
    case dictation = "dictation"
    case mistakes = "mistakes"
    case daily3 = "daily3"
    case review = "review"
    case quickNote = "quicknote"
    case dailyCard = "daily-card"
    case inbox = "inbox"
    case standby = "standby"
    case qr = "qr"
    case integration = "system"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .math25: return "数学 25 分钟"
        case .dictation: return "英语默写"
        case .mistakes: return "今日错题"
        case .daily3: return "每日三题"
        case .review: return "到期复习"
        case .quickNote: return "快速速记"
        case .dailyCard: return "每日一卡"
        case .inbox: return "收集箱"
        case .standby: return "桌面作战台"
        case .qr: return "二维码启动卡"
        case .integration: return "系统集成"
        }
    }

    var subtitle: String {
        switch self {
        case .math25: return "扫码直接开始 25 分钟数学专注"
        case .dictation: return "打开英语默写流程"
        case .mistakes: return "按到期顺序重做错题"
        case .daily3: return "今天的三道薄弱题"
        case .review: return "SM-2 到期考点"
        case .quickNote: return "一句话先记进收集箱"
        case .dailyCard: return "公式 / 易错点 / 单词全文"
        case .inbox: return "把速记分类到笔记、错题或计划"
        case .standby: return "充电横放时的桌面卡片说明"
        case .qr: return "生成并打印固定流程二维码"
        case .integration: return "系统能力、依赖与降级"
        }
    }

    var icon: String {
        switch self {
        case .math25: return "function"
        case .dictation: return "character.book.closed"
        case .mistakes: return "exclamationmark.bubble"
        case .daily3: return "3.circle"
        case .review: return "arrow.triangle.2.circlepath"
        case .quickNote: return "mic"
        case .dailyCard: return "rectangle.on.rectangle"
        case .inbox: return "tray"
        case .standby: return "display"
        case .qr: return "qrcode"
        case .integration: return "switch.2"
        }
    }

    var url: URL {
        URL(string: "studyhelper://" + rawValue) ?? URL(string: "studyhelper://system")!
    }

    init?(url: URL) {
        guard url.scheme?.lowercased() == "studyhelper" else { return nil }
        var pieces: [String] = []
        if let host = url.host, !host.isEmpty { pieces.append(host) }
        pieces.append(contentsOf: url.pathComponents.filter { $0 != "/" })
        let path = pieces.joined(separator: "/")
        guard let match = SystemDeepLink(rawValue: path) else { return nil }
        self = match
    }
}

/// 系统专注模式联动时的免打扰标记。
/// 写进标准 UserDefaults，通知代理与页面都能立即读到。
/// 分两路：系统专注自动置位，以及拿不到 focus-status 时用户手动开启。
enum SystemDND {
    static let key = "fx.focus.dnd.active"
    static let manualKey = "fx.focus.dnd.manual"

    static var isSystemActive: Bool {
        UserDefaults.standard.bool(forKey: key)
    }

    static var isManualActive: Bool {
        UserDefaults.standard.bool(forKey: manualKey)
    }

    /// 任意一路开启即视为免打扰。
    static var isActive: Bool {
        isSystemActive || isManualActive
    }

    static func setActive(_ value: Bool) {
        UserDefaults.standard.set(value, forKey: key)
    }

    static func setManual(_ value: Bool) {
        UserDefaults.standard.set(value, forKey: manualKey)
    }
}

/// 每日一卡的共享模型。小组件只读快照，本模型用于 App 内详情与历史。
enum DailyCardKind: String, Codable, CaseIterable {
    case formula
    case tip
    case word

    var title: String {
        switch self {
        case .formula: return "公式"
        case .tip: return "易错点"
        case .word: return "单词"
        }
    }

    var icon: String {
        switch self {
        case .formula: return "function"
        case .tip: return "exclamationmark.triangle"
        case .word: return "textformat.abc"
        }
    }
}

struct DailyCardContent: Codable, Equatable, Identifiable {
    var dateKey: String
    var kind: DailyCardKind
    var title: String
    var body: String
    var detail: String
    var source: String

    var id: String { dateKey }
}