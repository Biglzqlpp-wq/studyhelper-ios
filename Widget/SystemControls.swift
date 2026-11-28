import AppIntents
import SwiftUI
import WidgetKit

/// 控制中心：专注开关（开始 / 暂停 / 继续）。
struct StudyFocusControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "asia.fxerly.studyhelper.control.focus") {
            ControlWidgetButton(action: ToggleFocusWidgetIntent()) {
                Label("专注", systemImage: "timer")
            }
            .tint(WidgetSystemColor.accent)
        }
        .displayName("专注开关")
        .description("开始、暂停或继续当前的专注计时。")
    }
}

/// 控制中心：完成今天下一项任务。
struct StudyCompleteTaskControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "asia.fxerly.studyhelper.control.complete") {
            ControlWidgetButton(action: CompleteNextTaskWidgetIntent()) {
                Label("完成今日任务", systemImage: "checkmark.circle")
            }
            .tint(WidgetSystemColor.mint)
        }
        .displayName("完成今日任务")
        .description("把今天下一项未完成任务标记完成。")
    }
}

/// 控制中心：进入每日三题。
struct StudyDailyThreeControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "asia.fxerly.studyhelper.control.daily3") {
            ControlWidgetButton(action: OpenDailyThreeWidgetIntent()) {
                Label("每日三题", systemImage: "3.circle")
            }
            .tint(WidgetSystemColor.brass)
        }
        .displayName("每日三题")
        .description("打开今天的三道薄弱题。")
    }
}

/// 控制中心：进入到期复习。
struct StudyReviewControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "asia.fxerly.studyhelper.control.review") {
            ControlWidgetButton(action: OpenReviewWidgetIntent()) {
                Label("到期复习", systemImage: "arrow.triangle.2.circlepath")
            }
            .tint(WidgetSystemColor.mint)
        }
        .displayName("到期复习")
        .description("打开 SM-2 到期考点。")
    }
}

/// 控制中心：快速速记。
struct StudyQuickNoteControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "asia.fxerly.studyhelper.control.quicknote") {
            ControlWidgetButton(action: QuickNoteWidgetIntent()) {
                Label("快速速记", systemImage: "square.and.pencil")
            }
            .tint(WidgetSystemColor.text2)
        }
        .displayName("快速速记")
        .description("打开一句话速记，先记进收集箱。")
    }
}