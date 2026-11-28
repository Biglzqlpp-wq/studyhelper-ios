import AppIntents
import Foundation

// MARK: - 小组件 / 控制中心按钮

/// 开始或暂停：小组件不知道真实计时状态时，用快照里的 focus 字段判断。
struct ToggleFocusWidgetIntent: AppIntent {
    static var title: LocalizedStringResource = "开始或暂停专注"
    static var description = IntentDescription("根据当前状态开始、暂停或继续专注计时。")
    /// 主存档在 App Documents，扩展无法直接写；打开 App 后按命令队列结算。
    static var openAppWhenRun: Bool { true }

    func perform() async throws -> some IntentResult {
        let snapshot = WidgetSnapshotStore.load()
        if snapshot.focusPaused {
            WidgetCommandCenter.enqueue(.simple(.resumeFocus))
            return .result(dialog: "已请求继续专注，回到 App 后恢复计时。")
        }
        if snapshot.hasFocus {
            WidgetCommandCenter.enqueue(.simple(.pauseFocus))
            return .result(dialog: "已请求暂停专注，回到 App 后停表。")
        }
        let title = snapshot.nextTaskName.isEmpty ? "专注" : snapshot.nextTaskName
        let subject = snapshot.focusSubject.isEmpty ? "专注" : snapshot.focusSubject
        WidgetCommandCenter.enqueue(.startFocus(title: title,
                                               subject: subject,
                                               minutes: 25,
                                               taskID: snapshot.nextTaskID))
        return .result(dialog: "已在小组件记下 25 分钟专注，打开 App 后开始计时。")
    }
}

struct CompleteNextTaskWidgetIntent: AppIntent {
    static var title: LocalizedStringResource = "完成今日任务"
    static var description = IntentDescription("把今天下一项未完成任务标记完成。")
    static var openAppWhenRun: Bool { true }

    func perform() async throws -> some IntentResult {
        let snapshot = WidgetSnapshotStore.load()
        guard !snapshot.nextTaskID.isEmpty else {
            return .result(dialog: "今天没有待完成任务。")
        }
        WidgetCommandCenter.enqueue(.complete(taskID: snapshot.nextTaskID))
        return .result(dialog: "已标记完成，回到 App 后写入学习记录。")
    }
}

struct OpenDailyThreeWidgetIntent: AppIntent {
    static var title: LocalizedStringResource = "打开每日三题"
    static var description = IntentDescription("进入今天的三道薄弱题。")
    static var openAppWhenRun: Bool { true }

    func perform() async throws -> some IntentResult {
        WidgetCommandCenter.enqueue(.open(.daily3))
        return .result()
    }
}

struct OpenReviewWidgetIntent: AppIntent {
    static var title: LocalizedStringResource = "打开到期复习"
    static var description = IntentDescription("进入 SM-2 到期考点复习。")
    static var openAppWhenRun: Bool { true }

    func perform() async throws -> some IntentResult {
        WidgetCommandCenter.enqueue(.open(.review))
        return .result()
    }
}

struct QuickNoteWidgetIntent: AppIntent {
    static var title: LocalizedStringResource = "快速速记"
    static var description = IntentDescription("打开一句话速记，先记进收集箱。")
    static var openAppWhenRun: Bool { true }

    func perform() async throws -> some IntentResult {
        WidgetCommandCenter.enqueue(.simple(.quickNote))
        return .result()
    }
}

// MARK: - 灵动岛 / 锁屏实时活动按钮

/// Live Activity 的按钮要求 `LiveActivityIntent`。
/// 在 App 进程执行时直接结算；在扩展进程编译时只写命令队列，避免引用 App 单例。
struct PauseFocusLiveActivityIntent: LiveActivityIntent {
    static var title: LocalizedStringResource = "暂停专注"

    func perform() async throws -> some IntentResult {
        #if APP_TARGET
        await MainActor.run { SystemIntentRuntime.pauseFocus() }
        #else
        WidgetCommandCenter.enqueue(.simple(.pauseFocus))
        #endif
        return .result()
    }
}

struct ResumeFocusLiveActivityIntent: LiveActivityIntent {
    static var title: LocalizedStringResource = "继续专注"

    func perform() async throws -> some IntentResult {
        #if APP_TARGET
        await MainActor.run { SystemIntentRuntime.resumeFocus() }
        #else
        WidgetCommandCenter.enqueue(.simple(.resumeFocus))
        #endif
        return .result()
    }
}

struct EndFocusLiveActivityIntent: LiveActivityIntent {
    static var title: LocalizedStringResource = "结束并结算专注"

    func perform() async throws -> some IntentResult {
        #if APP_TARGET
        await MainActor.run { SystemIntentRuntime.finishFocus() }
        #else
        WidgetCommandCenter.enqueue(.simple(.endFocus))
        #endif
        return .result()
    }
}