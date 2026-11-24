import SwiftUI

/// 提醒中心：通知总开关、夜间免打扰、排程预览与重排。
struct ReminderCenterPage: View {
    @EnvironmentObject private var store: LocalStore
    @ObservedObject private var scheduler = ReminderScheduler.shared

    @AppStorage(ReminderSettingsKey.enabled) private var enabled = true
    @AppStorage(ReminderSettingsKey.quietFrom) private var quietFrom = "22:30"
    @AppStorage(ReminderSettingsKey.quietTo) private var quietTo = "06:30"
    @AppStorage(ReminderSettingsKey.extraTen) private var extraTen = false

    var body: some View {
        LSPage(no: "04", en: "NOTIFY", title: "提醒中心",
               subtitle: "到点提醒，按预算排队，不轰炸。",
               sideTop: "\(scheduler.pendingCount) / 60", sideBottom: "LOCAL") {

            statusCard
            rulesCard
            previewSection

            Button {
                Task {
                    await scheduler.reschedule(store: store)
                    ScheduledTaskActivity.shared.reschedule(store: store)
                }
            } label: {
                Text("立即重排 RESCHEDULE").frame(maxWidth: .infinity)
            }
            .buttonStyle(LSButtonStyle())

            Text("免费自签不能使用「时效性通知」。若开启了专注模式，请把本 App 加入允许列表，否则普通提醒可能延后。")
                .font(DS.Typography.small)
                .foregroundStyle(DS.Palette.text5)
                .lineSpacing(3)
                .padding(.horizontal, 2)
        }
        .task { await scheduler.refreshStatus() }
        .onChange(of: enabled) { _, _ in
            Task { await scheduler.reschedule(tasks: ReminderScheduler.activeTasks(store)) }
        }
        .onChange(of: quietFrom) { _, _ in
            Task { await scheduler.reschedule(tasks: ReminderScheduler.activeTasks(store)) }
        }
        .onChange(of: quietTo) { _, _ in
            Task { await scheduler.reschedule(tasks: ReminderScheduler.activeTasks(store)) }
        }
        .onChange(of: extraTen) { _, _ in
            Task { await scheduler.reschedule(tasks: ReminderScheduler.activeTasks(store)) }
        }
    }

    // MARK: - 状态

    private var statusCard: some View {
        DSCard {
            VStack(alignment: .leading, spacing: 10) {
                LSCardHeader(kicker: "STATUS / 通知状态",
                             tag: scheduler.authorized ? "AUTHORIZED" : "NEED AUTH")

                HStack {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(enabled ? "提醒已开启" : "提醒已关闭")
                            .font(DS.Typography.body)
                            .foregroundStyle(DS.Palette.text1)
                        Text(scheduler.lastSummary)
                            .font(DS.Typography.label)
                            .foregroundStyle(DS.Palette.text4)
                    }
                    Spacer()
                    Toggle("", isOn: $enabled)
                        .labelsHidden()
                        .tint(DS.Palette.accent)
                }

                if !scheduler.authorized {
                    Button {
                        Task {
                            await scheduler.requestAuthorization()
                            await scheduler.reschedule(store: store)
                        }
                    } label: {
                        Text("开启系统通知权限").frame(maxWidth: .infinity)
                    }
                    .buttonStyle(LSButtonStyle(kind: .ghost))
                }

                HStack(spacing: 6) {
                    Chip(text: "待发 \(scheduler.pendingCount) 条", tint: DS.Palette.accent)
                    Chip(text: "上限 60 条")
                    Chip(text: "系统上限 64")
                }
            }
        }
    }

    // MARK: - 规则

    private var rulesCard: some View {
        DSCard {
            VStack(alignment: .leading, spacing: 11) {
                LSCardHeader(kicker: "RULES / 提醒规则")

                Text("每个任务默认 4 个提醒点：提前 1 天 / 2 小时 / 10 分钟 / 到点。开启补提醒会再加一条 +10 分钟。加入任务时取消勾选「到点提醒」的任务不参与排程；填了「提醒时间」的按该时间算。")
                    .font(DS.Typography.small)
                    .foregroundStyle(DS.Palette.text4)
                    .lineSpacing(3)

                Toggle(isOn: $extraTen) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("+10 分钟补提醒")
                            .font(DS.Typography.body)
                            .foregroundStyle(DS.Palette.text2)
                        Text("每个任务最多 5 条")
                            .font(DS.Typography.label)
                            .foregroundStyle(DS.Palette.text5)
                    }
                }
                .tint(DS.Palette.accent)

                Rectangle().fill(DS.Palette.separator).frame(height: 1)

                HStack(spacing: 10) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("免打扰开始")
                            .font(DS.Typography.label)
                            .tracking(1.2)
                            .foregroundStyle(DS.Palette.text4)
                        TextField("22:30", text: $quietFrom)
                            .font(.system(size: 12, design: .monospaced))
                            .foregroundStyle(DS.Palette.text1)
                            .padding(9)
                            .background(DS.Palette.card)
                            .overlay(Rectangle().stroke(DS.Palette.separator, lineWidth: 1))
                    }
                    VStack(alignment: .leading, spacing: 6) {
                        Text("免打扰结束")
                            .font(DS.Typography.label)
                            .tracking(1.2)
                            .foregroundStyle(DS.Palette.text4)
                        TextField("06:30", text: $quietTo)
                            .font(.system(size: 12, design: .monospaced))
                            .foregroundStyle(DS.Palette.text1)
                            .padding(9)
                            .background(DS.Palette.card)
                            .overlay(Rectangle().stroke(DS.Palette.separator, lineWidth: 1))
                    }
                }

                Text("免打扰时段内的提醒会被跳过；格式为 HH:mm，可跨午夜。")
                    .font(DS.Typography.label)
                    .foregroundStyle(DS.Palette.text5)
            }
        }
    }

    // MARK: - 预览

    private var previewSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            LSSection(index: "01", title: "接下来会提醒", trailing: "最多 8 条")

            let items = scheduler.preview(tasks: ReminderScheduler.activeTasks(store))
            DSCard(padding: 12) {
                if items.isEmpty {
                    EmptyStateView(icon: "bell.slash",
                                   title: "近期没有排程",
                                   message: "给任务填上日期和提醒时间（HH:mm），提醒会自动排进来。")
                } else {
                    VStack(spacing: 0) {
                        ForEach(items) { item in
                            HStack(spacing: 8) {
                                Rectangle()
                                    .fill(DS.Palette.accent)
                                    .frame(width: 2, height: 16)
                                Text(item.title)
                                    .font(DS.Typography.small)
                                    .foregroundStyle(DS.Palette.text2)
                                    .lineLimit(1)
                                Spacer()
                            }
                            .padding(.vertical, 8)
                            .overlay(alignment: .bottom) {
                                Rectangle().fill(DS.Palette.separator).frame(height: 1)
                            }
                        }
                    }
                }
            }
        }
    }
}
