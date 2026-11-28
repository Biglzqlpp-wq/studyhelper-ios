import AppIntents
import Foundation

// MARK: - Siri / 快捷指令

struct StartMathFocusAppIntent: AppIntent {
    static var title: LocalizedStringResource = "开始数学 25 分钟专注"
    static var description = IntentDescription("在学习助手里直接开始一轮 25 分钟数学专注。")
    static var openAppWhenRun: Bool { true }

    func perform() async throws -> some IntentResult {
        await MainActor.run { SystemIntentRuntime.startMathFocus() }
        WidgetCommandCenter.enqueue(.open(.math25))
        return .result(dialog: "数学 25 分钟专注已开始。")
    }
}

struct StartFocusAppIntent: AppIntent {
    static var title: LocalizedStringResource = "开始专注"
    static var description = IntentDescription("按默认时长开始一轮专注。")
    static var openAppWhenRun: Bool { true }

    func perform() async throws -> some IntentResult {
        let minutes = SystemIntegrationSettings.defaultFocusMinutes
        await MainActor.run {
            SystemIntentRuntime.startFocus(title: "专注", subject: "专注", minutes: minutes)
        }
        return .result(dialog: "已开始 \(minutes) 分钟专注。")
    }
}

struct CompleteTodayTaskAppIntent: AppIntent {
    static var title: LocalizedStringResource = "完成今日任务"
    static var description = IntentDescription("完成今天下一项未完成任务。")
    static var openAppWhenRun: Bool { true }

    func perform() async throws -> some IntentResult {
        await MainActor.run { SystemIntentRuntime.completeNextTask() }
        return .result(dialog: "已完成下一项任务。")
    }
}

struct OpenDailyThreeAppIntent: AppIntent {
    static var title: LocalizedStringResource = "打开每日三题"
    static var description = IntentDescription("进入今天的三道薄弱题。")
    static var openAppWhenRun: Bool { true }

    func perform() async throws -> some IntentResult {
        WidgetCommandCenter.enqueue(.open(.daily3))
        return .result()
    }
}

struct OpenReviewAppIntent: AppIntent {
    static var title: LocalizedStringResource = "打开到期复习"
    static var description = IntentDescription("进入 SM-2 到期考点复习。")
    static var openAppWhenRun: Bool { true }

    func perform() async throws -> some IntentResult {
        WidgetCommandCenter.enqueue(.open(.review))
        return .result()
    }
}

struct OpenQuickNoteAppIntent: AppIntent {
    static var title: LocalizedStringResource = "快速速记"
    static var description = IntentDescription("打开一句话速记，先记进收集箱。")
    static var openAppWhenRun: Bool { true }

    func perform() async throws -> some IntentResult {
        WidgetCommandCenter.enqueue(.simple(.quickNote))
        return .result()
    }
}

struct OpenDailyCardAppIntent: AppIntent {
    static var title: LocalizedStringResource = "查看每日一卡"
    static var description = IntentDescription("展开今天的公式 / 易错点 / 单词卡。")
    static var openAppWhenRun: Bool { true }

    func perform() async throws -> some IntentResult {
        WidgetCommandCenter.enqueue(.open(.dailyCard))
        return .result()
    }
}

/// 在「快捷指令」App 与 Siri 里可用的口令。
struct StudyHelperShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        return [
        AppShortcut(intent: StartMathFocusAppIntent(),
                    phrases: [
                        "用\(.applicationName)开始数学二十五分钟",
                        "让\(.applicationName)开始数学专注"
                    ],
                    shortTitle: "数学 25 分钟",
                    systemImageName: "function"),
        AppShortcut(intent: StartFocusAppIntent(),
                    phrases: [
                        "用\(.applicationName)开始专注",
                        "帮我用\(.applicationName)开一轮专注"
                    ],
                    shortTitle: "开始专注",
                    systemImageName: "timer"),
        AppShortcut(intent: CompleteTodayTaskAppIntent(),
                    phrases: [
                        "用\(.applicationName)完成今天的任务",
                        "帮我把\(.applicationName)的下一项任务完成"
                    ],
                    shortTitle: "完成今日任务",
                    systemImageName: "checkmark.circle"),
        AppShortcut(intent: OpenDailyThreeAppIntent(),
                    phrases: [
                        "用\(.applicationName)打开每日三题",
                        "在\(.applicationName)里做每日三题"
                    ],
                    shortTitle: "每日三题",
                    systemImageName: "3.circle"),
        AppShortcut(intent: OpenReviewAppIntent(),
                    phrases: [
                        "用\(.applicationName)复习到期考点",
                        "打开\(.applicationName)的到期复习"
                    ],
                    shortTitle: "到期复习",
                    systemImageName: "arrow.triangle.2.circlepath"),
        AppShortcut(intent: OpenQuickNoteAppIntent(),
                    phrases: [
                        "用\(.applicationName)快速记一句",
                        "打开\(.applicationName)速记"
                    ],
                    shortTitle: "快速速记",
                    systemImageName: "mic"),
        AppShortcut(intent: OpenDailyCardAppIntent(),
                    phrases: [
                        "看看\(.applicationName)今天的每日一卡",
                        "打开\(.applicationName)每日一卡"
                    ],
                    shortTitle: "每日一卡",
                    systemImageName: "rectangle.on.rectangle")
        ]
    }
}