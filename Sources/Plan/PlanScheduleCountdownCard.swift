import SwiftUI

/// 选定时程后的应用内倒计时卡；绝对时间每秒重算，不依赖后台递减。
struct PlanScheduleCountdownCard: View {
    @EnvironmentObject private var store: LocalStore
    let task: PlanTask
    @ObservedObject var manager: PlanScheduleActivity
    var onClose: () -> Void

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            let now = context.date
            let status = store.status(for: task.id)
            let phase = PlanScheduleTimeline.phase(for: task, status: status, now: now)
            let moment = PlanScheduleTimeline.moment(for: task, now: now)
            DSCard {
                VStack(alignment: .leading, spacing: DS.Spacing.control) {
                    HStack {
                        LSCardHeader(kicker: "SCHEDULE / 日程倒计时", tag: "已选定")
                        Spacer(minLength: 4)
                        Button(action: onClose) {
                            Image(systemName: "xmark")
                                .font(DS.Typography.small.weight(.semibold))
                                .foregroundStyle(DS.Palette.text4)
                                .frame(width: 28, height: 28)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("取消选定日程")
                    }
                    Text(task.name)
                        .font(DS.Typography.cardTitle)
                        .foregroundStyle(DS.Palette.text1)
                        .fixedSize(horizontal: false, vertical: true)
                    Text(displayText(phase: phase, moment: moment, now: now))
                        .font(DS.Typography.display.monospaced().weight(.bold))
                        .monospacedDigit()
                        .foregroundStyle(color(phase: phase, moment: moment, now: now))
                        .lineLimit(1)
                        .minimumScaleFactor(0.65)
                        .accessibilityLabel("日程倒计时 \(displayText(phase: phase, moment: moment, now: now))")
                    Text(detailText(phase: phase, moment: moment))
                        .font(DS.Typography.small)
                        .foregroundStyle(DS.Palette.text3)
                        .fixedSize(horizontal: false, vertical: true)
                        .lineSpacing(3)
                    if let message = manager.message {
                        Text(message)
                            .font(DS.Typography.label)
                            .foregroundStyle(DS.Palette.warning)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Text("按任务填写的开始时间计算，不使用提醒时间。锁屏倒计时与专注、考试活动互不干扰。")
                        .font(DS.Typography.label)
                        .foregroundStyle(DS.Palette.text5)
                        .fixedSize(horizontal: false, vertical: true)
                        .lineSpacing(2)
                }
            }
            .overlay(Rectangle().stroke(DS.Palette.brass.opacity(0.55), lineWidth: 1))
        }
    }

    private func displayText(phase: PlanSchedulePhase, moment: PlanScheduleMoment?, now: Date) -> String {
        switch phase {
        case .beforeStart:
            return PlanScheduleTimeline.remainingText(until: moment?.startAt ?? now, now: now)
        case .inProgress:
            return "还剩 " + PlanScheduleTimeline.remainingText(until: moment?.endAt ?? now, now: now)
        case .ended: return "已结束"
        case .inactive: return "已停止"
        case .missingTime: return "未定时间"
        case .invalidTime: return "时间无效"
        }
    }

    private func detailText(phase: PlanSchedulePhase, moment: PlanScheduleMoment?) -> String {
        switch phase {
        case .beforeStart, .inProgress, .ended:
            guard let moment else { return "日程时间不可用。" }
            return "\(PlanScheduleTimeline.startLabel(moment.startAt)) 开始 · \(moment.durationMinutes) 分钟"
        case .inactive:
            return "任务已完成或已终止，应用内与锁屏倒计时均已停止。"
        case .missingTime:
            return "这个任务没有填写 HH:mm。请重新添加一个带开始时间的任务再选定。"
        case .invalidTime:
            return "日期或时间格式无法识别，请使用 MM.dd 与 HH:mm。"
        }
    }

    private func color(phase: PlanSchedulePhase, moment: PlanScheduleMoment?, now: Date) -> Color {
        if phase == .beforeStart, let moment, moment.startAt.timeIntervalSince(now) <= 300 {
            return DS.Palette.danger
        }
        if phase == .inProgress { return DS.Palette.success }
        if phase == .beforeStart { return DS.Palette.brass }
        return DS.Palette.text4
    }
}
