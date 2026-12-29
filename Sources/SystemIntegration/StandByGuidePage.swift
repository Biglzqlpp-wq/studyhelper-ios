import SwiftUI

/// StandBy（待机显示）说明与预览。真正的桌面卡片由 StudyDeskWidget 渲染。
struct StandByGuidePage: View {
    @EnvironmentObject private var store: LocalStore
    @State private var snapshot = WidgetSnapshotStore.load()
    @State private var now = Date()
    private let ticker = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    var body: some View {
        LSPage(no: "11", en: "STANDBY", title: "桌面作战台",
               subtitle: "充电横放时，锁屏直接显示专注、完成度、下一项和到期复习。",
               sideTop: "WIDGET", sideBottom: "NO ENTITLEMENT") {

            LSSection(index: "01", title: "预览", trailing: "SMALL")

            DSCard {
                VStack(alignment: .leading, spacing: DS.Spacing.md) {
                    HStack {
                        Text("STUDY DESK / 作战台")
                            .font(DS.Typography.label)
                            .tracking(1.8)
                            .foregroundStyle(DS.Palette.text4)
                        Spacer()
                        Text(snapshot.hasFocus ? "FOCUS" : "READY")
                            .font(DS.Typography.tag)
                            .foregroundStyle(snapshot.hasFocus ? DS.Palette.accent : DS.Palette.text4)
                    }

                    if snapshot.hasFocus {
                        Text(snapshot.focusTitle)
                            .font(DS.Typography.cardTitle)
                            .foregroundStyle(DS.Palette.text1)
                            .lineLimit(1)
                        HStack(alignment: .firstTextBaseline, spacing: DS.Spacing.sm) {
                            Text(countdown)
                                .font(DS.Typography.numericLarge)
                                .foregroundStyle(snapshot.focusPaused ? DS.Palette.warning : DS.Palette.accent)
                                .monospacedDigit()
                            Text(snapshot.focusPaused ? "已暂停" : "\(snapshot.focusTotalMinutes) MIN")
                                .font(DS.Typography.label)
                                .foregroundStyle(DS.Palette.text4)
                        }
                    } else {
                        Text(snapshot.nextTaskName.isEmpty ? "今天没有待办" : "下一项：\(snapshot.nextTaskName)")
                            .font(DS.Typography.bodyStrong)
                            .foregroundStyle(DS.Palette.text1)
                            .lineLimit(2)
                        Text(snapshot.nextTaskTime.isEmpty ? "打开 App 排今天的计划" : "时间 \(snapshot.nextTaskTime)")
                            .font(DS.Typography.small)
                            .foregroundStyle(DS.Palette.text4)
                    }

                    VStack(spacing: DS.Spacing.xs) {
                        LSProgressBar(value: snapshot.taskProgress)
                        LSProgressMeta(left: "今日完成 \(snapshot.todayDone)/\(snapshot.todayTotal)",
                                       right: "到期 \(snapshot.dueReviewCount) 考点")
                    }

                    HStack(spacing: DS.Spacing.sm) {
                        deskMetric("词 \(snapshot.dueVocabCount)", icon: "textformat.abc")
                        deskMetric("错题 \(snapshot.dueMistakeCount)", icon: "exclamationmark.bubble")
                        deskMetric("三题 \(snapshot.quizDone)/3", icon: "3.circle")
                    }
                }
            }
            .onReceive(ticker) { now = $0 }

            LSSection(index: "02", title: "怎么用", trailing: "3 STEPS")

            DSCard {
                VStack(alignment: .leading, spacing: DS.Spacing.control) {
                    step("1", "把 iPhone 接上充电器，锁屏后横放。")
                    step("2", "StandBy 会显示小组件；长按进入编辑，添加「学习助手」的「桌面作战台」。")
                    step("3", "点专注按钮开始 / 暂停；点完成按钮结算下一项任务。")
                    Text("StandBy 只在小锁屏 + 充电 + 横放时出现，这是系统行为，App 无法强制唤起。")
                        .font(DS.Typography.small)
                        .foregroundStyle(DS.Palette.text5)
                        .lineSpacing(3)
                        .padding(.top, DS.Spacing.xxs)
                }
            }

            LSSection(index: "03", title: "依赖", trailing: "NONE")

            DSCard {
                VStack(alignment: .leading, spacing: DS.Spacing.tight) {
                    Text("• 不需要新 target，也不需要额外 entitlement；使用现有 WidgetKit 扩展。\n• 需要 iOS 17+ 的交互式小组件；本工程部署目标为 iOS 26。\n• 小组件按钮先写 App Group 命令队列，回到 App 后结算；这是沙盒限制下的可靠做法。")
                        .font(DS.Typography.small)
                        .foregroundStyle(DS.Palette.text4)
                        .lineSpacing(4)
                }
            }
        }
        .onAppear {
            snapshot = WidgetSnapshotStore.load()
            WidgetSnapshotPublisher.publish(store: store)
            snapshot = WidgetSnapshotStore.load()
        }
    }

    private var countdown: String {
        let seconds = snapshot.focusRemaining(at: now)
        let h = seconds / 3600
        let m = (seconds % 3600) / 60
        let s = seconds % 60
        if h > 0 { return String(format: "%d:%02d:%02d", h, m, s) }
        return String(format: "%02d:%02d", m, s)
    }

    private func deskMetric(_ text: String, icon: String) -> some View {
        HStack(spacing: DS.Spacing.xs) {
            Image(systemName: icon).font(DS.Typography.micro)
            Text(text).font(DS.Typography.small)
        }
        .foregroundStyle(DS.Palette.text3)
        .padding(.horizontal, DS.Spacing.sm)
        .padding(.vertical, DS.Spacing.tight)
        .background(Color.white.opacity(0.025))
    }

    private func step(_ number: String, _ text: String) -> some View {
        HStack(alignment: .top, spacing: DS.Spacing.sm) {
            Text(number)
                .font(DS.Typography.micro.monospaced().weight(.bold))
                .foregroundStyle(DS.Palette.accent)
                .frame(width: 18, height: 18)
                .overlay(Rectangle().stroke(DS.Palette.accent.opacity(0.4), lineWidth: 1))
            Text(text)
                .font(DS.Typography.small)
                .foregroundStyle(DS.Palette.text3)
                .lineSpacing(3)
        }
    }
}