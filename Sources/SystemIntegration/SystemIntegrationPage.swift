import SwiftUI
import UserNotifications

/// 系统集成总览：每个入口做了什么、依赖什么、不可用时怎么降级。
struct SystemIntegrationPage: View {
    @EnvironmentObject private var store: LocalStore
    @EnvironmentObject private var review: ReviewStore
    @ObservedObject private var privacy = PrivacyLockManager.shared

    @AppStorage(SystemIntegrationKey.filterNotifications) private var filterNotifications = true
    @AppStorage(SystemIntegrationKey.defaultFocusMinutes) private var defaultMinutes = 25
    @AppStorage(SystemIntegrationKey.privacyLock) private var privacyEnabled = false
    @AppStorage(SystemIntegrationKey.briefDailyEnabled) private var briefDaily = true
    @AppStorage(SystemIntegrationKey.briefWeeklyEnabled) private var briefWeekly = true
    @AppStorage(SystemIntegrationKey.briefDailyTime) private var dailyTime = "21:30"
    @AppStorage(SystemIntegrationKey.briefWeeklyTime) private var weeklyTime = "20:00"
    @AppStorage(SystemIntegrationKey.briefWeeklyWeekday) private var weeklyWeekday = 1

    @State private var notificationStatus = "检查中"
    @State private var feedback: String?
    @State private var manualDND = SystemDND.isManualActive

    private let minuteOptions = [15, 25, 30, 45, 60, 90]
    private let weekdays = [1, 2, 3, 4, 5, 6, 7]

    var body: some View {
        LSPage(no: "18", en: "SYSTEM", title: "系统集成",
               subtitle: "把学习助手接到锁屏、桌面、控制中心与 Siri；每项都标明依赖。",
               sideTop: "SYS", sideBottom: "LOCAL FIRST") {

            statusCard

            LSSection(index: "01", title: "桌面与锁屏", trailing: "04")

            DSCard(padding: DS.Spacing.md) {
                VStack(spacing: 0) {
                    LSRouteRow(title: "桌面作战台", subtitle: "充电横放时显示专注 / 完成度 / 下一项 / 到期",
                               value: "StandBy", icon: "display") {
                        StandByGuidePage()
                    }
                    LSRouteRow(title: "每日一卡", subtitle: "公式 / 易错点 / 单词，每天轮换",
                               value: snapshot.dailyCardKind.isEmpty ? "生成" : "已生成",
                               icon: "rectangle.on.rectangle") {
                        DailyCardPage()
                    }
                    LSRouteRow(title: "二维码启动卡", subtitle: "打印固定流程，扫码直接进入",
                               value: "PRINT", icon: "qrcode") {
                        QRLaunchPage()
                    }
                    LSRouteRow(title: "小组件命令", subtitle: "按钮动作先排队，回到 App 结算",
                               value: "\(WidgetCommandCenter.pendingCount()) 条", icon: "square.stack.3d.up") {
                        WidgetCommandDetailPage()
                    }
                }
            }

            LSSection(index: "02", title: "速记与写作", trailing: "03")

            DSCard(padding: DS.Spacing.md) {
                VStack(spacing: 0) {
                    LSRouteRow(title: "语音速记", subtitle: "说一句自动转文字进收集箱",
                               value: "VOICE", icon: "mic") {
                        VoiceNotePage()
                    }
                    LSRouteRow(title: "收集箱", subtitle: "再分类到笔记 / 错题 / 计划",
                               value: "\(snapshot.inboxCount) 条", icon: "tray") {
                        InboxPage()
                    }
                    LSRouteRow(title: "快速备忘录", subtitle: "控制中心 / Siri 直接打开写作工具",
                               value: "WRITE", icon: "square.and.pencil") {
                        QuickNoteComposer()
                    }
                }
            }

            LSSection(index: "03", title: "免打扰与通知", trailing: "DND")

            DSCard {
                VStack(alignment: .leading, spacing: DS.Spacing.md) {
                    Toggle(isOn: $manualDND) {
                        VStack(alignment: .leading, spacing: DS.Spacing.xxs) {
                            Text("手动免打扰")
                                .font(DS.Typography.body)
                                .foregroundStyle(DS.Palette.text2)
                            Text("开启后暂停任务提醒与学习简报，只保留计时结束提醒；不读取系统专注状态。")
                                .font(DS.Typography.small)
                                .foregroundStyle(DS.Palette.text5)
                                .lineSpacing(2)
                        }
                    }
                    .tint(DS.Palette.accent)
                    .onChange(of: manualDND) { _, value in
                        SystemIntegrationCoordinator.shared.setManualDND(value)
                    }

                    Toggle(isOn: $filterNotifications) {
                        VStack(alignment: .leading, spacing: DS.Spacing.xxs) {
                            Text("专注时筛选通知")
                                .font(DS.Typography.body)
                                .foregroundStyle(DS.Palette.text2)
                            Text("手动免打扰开启时，暂停任务提醒与学习简报，只保留计时结束提醒。")
                                .font(DS.Typography.small)
                                .foregroundStyle(DS.Palette.text5)
                                .lineSpacing(2)
                        }
                    }
                    .tint(DS.Palette.accent)

                    pickerRow(title: "默认专注", selection: $defaultMinutes)

                    Text("免打扰完全在 App 内处理，不需要系统专注权限，也不访问 Focus API。")
                        .font(DS.Typography.small)
                        .foregroundStyle(DS.Palette.text5)
                        .lineSpacing(3)
                }
            }

            DSCard(padding: DS.Spacing.md) {
                LSRouteRow(title: "白噪音与休息",
                           subtitle: "雨声 / 咖啡馆 / 图书馆；每轮结束提醒远眺喝水",
                           value: "AUDIO", icon: "waveform") {
                    FocusView()
                }
            }

            LSSection(index: "04", title: "学习简报", trailing: "LOCAL")

            DSCard {
                VStack(alignment: .leading, spacing: DS.Spacing.md) {
                    HStack {
                        Toggle("每日简报", isOn: $briefDaily)
                            .font(DS.Typography.body)
                            .tint(DS.Palette.accent)
                        Spacer()
                        TextField("21:30", text: $dailyTime)
                            .font(DS.Typography.micro.monospaced())
                            .multilineTextAlignment(.trailing)
                            .frame(width: 70)
                            .padding(DS.Spacing.tight)
                            .background(DS.Palette.card3.opacity(0.5))
                            .overlay(Rectangle().stroke(DS.Palette.separator, lineWidth: 1))
                    }
                    HStack {
                        Toggle("每周简报", isOn: $briefWeekly)
                            .font(DS.Typography.body)
                            .tint(DS.Palette.accent)
                        Spacer()
                        Picker("", selection: $weeklyWeekday) {
                            ForEach(weekdays, id: \.self) { day in
                                Text(weekdayName(day)).tag(day)
                            }
                        }
                        .labelsHidden()
                        .tint(DS.Palette.text3)
                        TextField("20:00", text: $weeklyTime)
                            .font(DS.Typography.micro.monospaced())
                            .multilineTextAlignment(.trailing)
                            .frame(width: 70)
                            .padding(DS.Spacing.tight)
                            .background(DS.Palette.card3.opacity(0.5))
                            .overlay(Rectangle().stroke(DS.Palette.separator, lineWidth: 1))
                    }

                    Text("通知权限：\(notificationStatus)")
                        .font(DS.Typography.small)
                        .foregroundStyle(DS.Palette.text4)

                    HStack(spacing: DS.Spacing.sm) {
                        Button {
                            Task {
                                await ReminderScheduler.shared.requestAuthorization()
                                await ReminderScheduler.shared.reschedule(store: store)
                                await refreshNotificationStatus()
                                StudyBriefScheduler.shared.reschedule(store: store, review: review)
                            }
                        } label: {
                            Text("请求通知权限").frame(maxWidth: .infinity)
                        }
                        .buttonStyle(LSButtonStyle(kind: .ghost, compact: true))

                        Button {
                            StudyBriefScheduler.shared.reschedule(store: store, review: review)
                            feedback = "已按当前设置重排未来 7 天简报。"
                        } label: {
                            Text("立即重排").frame(maxWidth: .infinity)
                        }
                        .buttonStyle(LSButtonStyle(compact: true))
                    }

                    Text("简报全部本地计算：完成数、专注分钟、到期复习、错题与单词。App 每次启动/回前台会重排；后台刷新也会尽力补排。")
                        .font(DS.Typography.small)
                        .foregroundStyle(DS.Palette.text5)
                        .lineSpacing(3)
                }
            }

            LSSection(index: "05", title: "隐私锁", trailing: "FACE ID")

            DSCard {
                VStack(alignment: .leading, spacing: DS.Spacing.md) {
                    Toggle(isOn: $privacyEnabled) {
                        VStack(alignment: .leading, spacing: DS.Spacing.xxs) {
                            Text("保护成绩、问卷与笔记")
                                .font(DS.Typography.body)
                                .foregroundStyle(DS.Palette.text2)
                            Text("开启后这些页面需要 Face ID / 设备密码；切后台会盖住敏感预览。")
                                .font(DS.Typography.small)
                                .foregroundStyle(DS.Palette.text5)
                                .lineSpacing(2)
                        }
                    }
                    .tint(DS.Palette.accent)
                    .onChange(of: privacyEnabled) { _, value in
                        PrivacyLockManager.shared.setEnabled(value)
                        if value {
                            Task { _ = await PrivacyLockManager.shared.unlock() }
                        }
                    }

                    HStack(spacing: DS.Spacing.sm) {
                        Button {
                            Task { _ = await PrivacyLockManager.shared.unlock() }
                        } label: {
                            Text("验证 Face ID").frame(maxWidth: .infinity)
                        }
                        .buttonStyle(LSButtonStyle(kind: .ghost, compact: true))
                        .disabled(!privacyEnabled)

                        Text(privacy.enabled ? (privacy.isUnlocked ? "本次已解锁" : "当前已上锁") : "未开启")
                            .font(DS.Typography.small)
                            .foregroundStyle(privacy.enabled ? DS.Palette.success : DS.Palette.text5)
                    }

                    if let error = privacy.lastError {
                        Text(error)
                            .font(DS.Typography.small)
                            .foregroundStyle(DS.Palette.warning)
                            .lineSpacing(2)
                    }
                }
            }

            LSSection(index: "06", title: "能力与降级", trailing: "TRUTH")

            DSCard {
                VStack(alignment: .leading, spacing: DS.Spacing.sm) {
                    Text("• StandBy / 交互式小组件 / 锁屏卡 / 控制中心：现有 WidgetKit 扩展即可，不需要新 target。\n• 实时活动按钮：使用 LiveActivityIntent；需要 NSSupportsLiveActivities（已具备）。\n• 手动免打扰：只控制本 App 的提醒与简报，不读取系统专注状态。\n• 真正屏蔽其他 App：需要 Screen Time / Family Controls 特权，免费自签不可行（详见落实说明）。\n• Share Extension、Camera Control：本次没有新增 target；需要时再单独申请。")
                        .font(DS.Typography.small)
                        .foregroundStyle(DS.Palette.text4)
                        .lineSpacing(4)
                }
            }

            if let feedback {
                Text(feedback)
                    .font(DS.Typography.small)
                    .foregroundStyle(DS.Palette.success)
                    .padding(.horizontal, DS.Spacing.xxs)
            }
        }
        .task {
            await refreshNotificationStatus()
        }
        .onChange(of: briefDaily) { _, _ in rescheduleBriefs() }
        .onChange(of: briefWeekly) { _, _ in rescheduleBriefs() }
        .onChange(of: dailyTime) { _, _ in rescheduleBriefs() }
        .onChange(of: weeklyTime) { _, _ in rescheduleBriefs() }
        .onChange(of: weeklyWeekday) { _, _ in rescheduleBriefs() }
        .onChange(of: filterNotifications) { _, _ in
            SystemIntegrationCoordinator.shared.refreshNotificationPolicy()
        }
        .onChange(of: defaultMinutes) { _, value in SystemIntegrationSettings.defaultFocusMinutes = value }
    }

    private var snapshot: WidgetSnapshot { WidgetSnapshotStore.load() }

    private var statusCard: some View {
        DSCard {
            VStack(alignment: .leading, spacing: DS.Spacing.control) {
                LSCardHeader(kicker: "STATUS / 当前状态",
                             tag: SystemDND.isActive ? "DND ON" : "NORMAL")
                HStack(spacing: DS.Spacing.sm) {
                    statusChip("手动免打扰", value: SystemDND.isActive ? "已开启" : "已关闭",
                               ok: SystemDND.isActive)
                    statusChip("隐私锁", value: privacy.enabled ? (privacy.isUnlocked ? "已解锁" : "已上锁") : "关闭",
                               ok: privacy.enabled)
                }
                HStack(spacing: DS.Spacing.sm) {
                    statusChip("小组件命令", value: "\(WidgetCommandCenter.pendingCount()) 条待结算",
                               ok: WidgetCommandCenter.pendingCount() == 0)
                    statusChip("收集箱", value: "\(snapshot.inboxCount) 条",
                               ok: snapshot.inboxCount == 0)
                }
                Text("手动免打扰只控制本 App 的提醒与简报；计时、打卡、锁屏卡和小组件始终可用。")
                    .font(DS.Typography.small)
                    .foregroundStyle(DS.Palette.text5)
                    .lineSpacing(3)
            }
        }
    }

    private func statusChip(_ title: String, value: String, ok: Bool) -> some View {
        VStack(alignment: .leading, spacing: DS.Spacing.xxs) {
            Text(title)
                .font(DS.Typography.label)
                .foregroundStyle(DS.Palette.text5)
            Text(value)
                .font(DS.Typography.small)
                .foregroundStyle(ok ? DS.Palette.success : DS.Palette.text3)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .padding(DS.Spacing.sm)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.white.opacity(0.025))
        .overlay(Rectangle().stroke(DS.Palette.separator, lineWidth: 1))
    }

    private func pickerRow(title: String, selection: Binding<Int>) -> some View {
        HStack {
            Text(title)
                .font(DS.Typography.body)
                .foregroundStyle(DS.Palette.text3)
            Spacer()
            Picker("", selection: selection) {
                ForEach(minuteOptions, id: \.self) { value in
                    Text("\(value) 分钟").tag(value)
                }
            }
            .labelsHidden()
            .tint(DS.Palette.text3)
        }
    }

    private func weekdayName(_ day: Int) -> String {
        switch day {
        case 1: return "周日"
        case 2: return "周一"
        case 3: return "周二"
        case 4: return "周三"
        case 5: return "周四"
        case 6: return "周五"
        default: return "周六"
        }
    }

    private func rescheduleBriefs() {
        SystemIntegrationSettings.briefDailyTime = dailyTime
        SystemIntegrationSettings.briefWeeklyTime = weeklyTime
        SystemIntegrationSettings.briefWeeklyWeekday = weeklyWeekday
        StudyBriefScheduler.shared.reschedule(store: store, review: review)
    }

    private func refreshNotificationStatus() async {
        let settings = await UNUserNotificationCenter.current().notificationSettings()
        switch settings.authorizationStatus {
        case .authorized: notificationStatus = "已允许"
        case .provisional: notificationStatus = "临时允许"
        case .denied: notificationStatus = "已拒绝，需到系统设置打开"
        case .notDetermined: notificationStatus = "尚未请求"
        case .ephemeral: notificationStatus = "临时会话"
        @unknown default: notificationStatus = "未知"
        }
    }
}

/// 小组件命令队列的可视化，方便确认按钮动作是否已结算。
struct WidgetCommandDetailPage: View {
    @EnvironmentObject private var store: LocalStore
    @State private var rows: [WidgetCommand] = []
    @State private var message: String?

    var body: some View {
        LSPage(no: "18", en: "COMMANDS", title: "小组件命令",
               subtitle: "按钮先写队列，回到 App 后按顺序结算；失败不会静默丢。",
               sideTop: "\(rows.count) PENDING", sideBottom: "APP GROUP") {

            if rows.isEmpty {
                EmptyStateView(icon: "checkmark.seal",
                               title: "没有待结算命令",
                               message: "在小组件或控制中心点按钮后，回到 App 会在这里短暂出现。")
            } else {
                ForEach(rows) { row in
                    DSCard(padding: DS.Spacing.md) {
                        VStack(alignment: .leading, spacing: DS.Spacing.xs) {
                            Text(row.kind.rawValue)
                                .font(DS.Typography.bodyStrong)
                                .foregroundStyle(DS.Palette.text2)
                            if !row.title.isEmpty {
                                Text(row.title)
                                    .font(DS.Typography.small)
                                    .foregroundStyle(DS.Palette.text4)
                            }
                            Text(Self.stamp.string(from: row.createdAt))
                                .font(DS.Typography.label)
                                .foregroundStyle(DS.Palette.text5)
                        }
                    }
                }
            }

            Button {
                SystemIntegrationCoordinator.shared.activate(store: store, review: nil)
                reload()
                message = "已尝试结算；失败项会留在队列里。"
            } label: {
                Text("立即结算").frame(maxWidth: .infinity)
            }
            .buttonStyle(LSButtonStyle())

            if let message {
                Text(message)
                    .font(DS.Typography.small)
                    .foregroundStyle(DS.Palette.success)
            }

            Text("队列存于 App Group：group.asia.fxerly.studyhelper。超过 24 小时的动作会自动丢弃，避免几天后突然开始专注。")
                .font(DS.Typography.small)
                .foregroundStyle(DS.Palette.text5)
                .lineSpacing(3)
                .padding(.horizontal, DS.Spacing.xxs)
        }
        .onAppear { reload() }
    }

    private func reload() {
        rows = WidgetCommandCenter.all()
    }

    private static let stamp: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "MM-dd HH:mm:ss"
        return f
    }()
}