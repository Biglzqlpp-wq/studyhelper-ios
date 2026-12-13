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

struct OpenLightningInboxAppIntent: AppIntent {
    static var title: LocalizedStringResource = "1 秒闪电入箱"
    static var description = IntentDescription("支持绑定操作按钮或系统「轻点背面两下」，直接打开闪电收件箱语音或文字暂存。")
    static var openAppWhenRun: Bool { true }

    func perform() async throws -> some IntentResult {
        WidgetCommandCenter.enqueue(.open(.inbox))
        return .result(dialog: "闪电收件箱已打开，直接说或记下来。")
    }
}

struct OpenWirelessScanAppIntent: AppIntent {
    static var title: LocalizedStringResource = "拍卷传给电脑"
    static var description = IntentDescription("打开手机无线高清高拍仪，拍完直推电脑端复盘与收件箱。")
    static var openAppWhenRun: Bool { true }

    func perform() async throws -> some IntentResult {
        WidgetCommandCenter.enqueue(.open(.wirelessScan))
        return .result()
    }
}

struct OpenExamEmergencyAppIntent: AppIntent {
    static var title: LocalizedStringResource = "考前 10 分钟急救"
    static var description = IntentDescription("进考场前离线查看高频失因警钟与 3 条核心公式。")
    static var openAppWhenRun: Bool { true }

    func perform() async throws -> some IntentResult {
        WidgetCommandCenter.enqueue(.open(.emergency))
        return .result()
    }
}

// 保留原有十个 App Shortcuts。此操作可在系统「快捷指令」里搜索并绑定操作按钮。
struct OpenPersonalLedgerIntent: AppIntent {
    static var title: LocalizedStringResource = "快速记账"
    static var description = IntentDescription("打开 Today OS 金额键盘，选择平台后记录收入、支出或转账。")
    static var openAppWhenRun: Bool { true }
    static var authenticationPolicy: IntentAuthenticationPolicy { .requiresAuthentication }
    static var isDiscoverable: Bool { true }

    @MainActor func perform() async throws -> some IntentResult {
        AppFlowCoordinator.shared.activeSheet = .quickLedger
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
                    systemImageName: "rectangle.on.rectangle"),
        AppShortcut(intent: OpenLightningInboxAppIntent(),
                    phrases: [
                        "用\(.applicationName)闪电入箱",
                        "在\(.applicationName)记一条灵感"
                    ],
                    shortTitle: "闪电入箱",
                    systemImageName: "bolt.fill"),
        AppShortcut(intent: OpenWirelessScanAppIntent(),
                    phrases: [
                        "用\(.applicationName)拍卷传电脑"
                    ],
                    shortTitle: "拍卷传电脑",
                    systemImageName: "camera.viewfinder"),
        AppShortcut(intent: OpenExamEmergencyAppIntent(),
                    phrases: [
                        "打开\(.applicationName)考前急救"
                    ],
                    shortTitle: "考前急救",
                    systemImageName: "cross.case.fill")
        ]
    }
}
