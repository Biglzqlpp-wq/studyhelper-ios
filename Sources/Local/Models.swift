import Foundation

// MARK: - 主存档里用到的结构
//
// 只做「读」用的轻量视图模型；写回时一律走 JSON 字典，避免 Codable 丢掉未知字段。
// 字段名与 Windows 端完全一致（见 `study-lan-server.ps1` / `学习计划助手.html` L6545–6567）。

struct PlanTask: Identifiable, Hashable {
    let date: String          // 日期：MM.dd
    let slot: String          // 时段：上午 / 下午 / 晚上
    let name: String          // 名称
    let type: String?         // 类型：作业 / 教辅 …
    var subject: String? = nil // 科目：语文 / 数学 / 英语 / 物理 / 化学 / 地理 / 生物 / 历史 / 政治 / 其他
    let plannedMinutes: Int?  // 预计分钟
    let floor: String?        // 保底
    var time: String?         // 时间：HH:mm
    /// 是否参与到点提醒。存档缺这个键时按旧行为视为开启。
    var reminderEnabled: Bool = true
    /// 单独的提醒时间（HH:mm）。留空时退回任务时间。
    var reminderTime: String? = nil
    /// 2.0 P0 持久任务身份（UUID）与旧键别名（日期|时段|名称），向后兼容旧版任务状态/计时。
    var taskUUID: String? = nil
    var legacyRefs: [String] = []
    var fullDate: String? = nil
    struct StudySegment: Hashable {
        let date: String
        let start: Int
        let end: Int
    }
    var studySegments: [StudySegment] = []
    var dueDate: String? = nil
    var dueTime: String? = nil
    var markedComplete: Bool = false
    var independentReviewOf: String? = nil
    var subjectLocked: Bool = false
    var vocabBatch:String? = nil

    func onSegmentDay(_ date: String) -> PlanTask? {
        guard let part = studySegments.first(where: {
            $0.date == date || String($0.date.suffix(5)).replacingOccurrences(of: "-", with: ".") == date
        }) else { return nil }
        var copy = self
        copy.time = String(format: "%02d:%02d", part.start / 60, part.start % 60)
        return copy
    }

    /// 与 Windows 端兼容任务键一致：日期|时段|名称
    var id: String { "\(date)|\(slot)|\(name)" }

    /// 优先返回持久 UUID，缺省回退旧复合键。
    var stableId: String {
        if let uuid = taskUUID?.trimmingCharacters(in: .whitespacesAndNewlines), !uuid.isEmpty {
            return uuid
        }
        return id
    }

    /// 提醒基准时间：优先用单独设置的提醒时间，其次任务时间。
    var reminderBaseTime: String? {
        if let text = reminderTime?.trimmingCharacters(in: .whitespaces), !text.isEmpty { return text }
        if let text = time?.trimmingCharacters(in: .whitespaces), !text.isEmpty { return text }
        return nil
    }
}

struct TaskTimer: Equatable {
    var status: String        // todo / running / paused / done / stopped
    var elapsedMs: Int
    var lastStart: Int?       // epoch 毫秒，与 Date.now() 同构
    var note: String
    var teachRewarded: Bool
    var roundTargetMs: Int? = nil
    var roundMinutes: Int? = nil
    var timerDevice: String? = nil

    static let idle = TaskTimer(status: "todo", elapsedMs: 0, lastStart: nil, note: "", teachRewarded: false)

    var isRunning: Bool { status == "running" && lastStart != nil }
    var pendingRoundMs: Int? {
        guard status == "paused", let target = roundTargetMs,
              elapsedMs >= 0, target > elapsedMs, target - elapsedMs <= 28_800_000 else { return nil }
        return target - elapsedMs
    }

    var roundLengthMs: Int? {
        guard let minutes = roundMinutes, (1...480).contains(minutes) else { return nil }
        return minutes * 60_000
    }

    /// 已累计时长（毫秒）。运行中要把当前这一段算进去。
    func elapsedMs(now: Date) -> Int {
        guard let lastStart, status == "running" else { return elapsedMs }
        let started = max(0, lastStart)
        let delta = max(0, Int(now.timeIntervalSince1970 * 1000) - started)
        let total = max(0, min(Int.max - delta, elapsedMs)) + delta
        guard let target = roundTargetMs, target > 0 else { return total }
        return max(elapsedMs, min(target, total))
    }
}

struct SleepEntry: Equatable {
    let date: String          // yyyy-MM-dd
    let hours: Double
    let at: String?
    let source: String?
}

// MARK: - 网络契约

struct RemoteMeta: Equatable {
    let rev: Int
    let updatedBy: String?
    let updatedAt: String?
}

struct SaveResult: Equatable {
    let ok: Bool
    let rev: Int
}

enum StoreError: LocalizedError {
    case invalidJSON
    case noData

    var errorDescription: String? {
        switch self {
        case .invalidJSON: return "服务端返回的不是合法 JSON"
        case .noData: return "本地还没有主存档"
        }
    }
}

// MARK: - 日期工具

enum TaskDate {
    static let taskFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "zh_CN")
        f.dateFormat = "MM.dd"
        return f
    }()

    static let dayFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "zh_CN")
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()

    static let stampFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "zh_CN")
        f.dateFormat = "yyyy/MM/dd HH:mm:ss"
        return f
    }()

    static func taskKey(for date: Date) -> String { taskFormatter.string(from: date) }
    static func dayKey(for date: Date) -> String { dayFormatter.string(from: date) }
}
