import SwiftUI
import UIKit

struct ReminderCenterPage: View {
    @EnvironmentObject private var store: LocalStore
    @Environment(\.openURL) private var openURL
    @Environment(\.scenePhase) private var phase
    @ObservedObject private var scheduler = ReminderScheduler.shared
    @AppStorage(ReminderSettingsKey.enabled) private var enabled = true
    @AppStorage(ReminderSettingsKey.quietFrom) private var quietFrom = "22:30"
    @AppStorage(ReminderSettingsKey.quietTo) private var quietTo = "06:30"
    @AppStorage(ReminderSettingsKey.extraTen) private var extraTen = false
    @AppStorage(ReminderSettingsKey.early) private var early = false
    @AppStorage(ReminderSettingsKey.paper) private var paper = false
    @AppStorage(ReminderSettingsKey.names) private var names = false
    @AppStorage(ReminderSettingsKey.useRoutine) private var routine = true

    var body: some View {
        LSPage(no:"04", en:"NOTIFY", title:"计划提醒", sideTop:"\(scheduler.pendingCount)", sideBottom:"系统待发") {
            DSCard {
                VStack(alignment:.leading, spacing:DS.Spacing.control) {
                    Toggle("计划与待办",isOn:$enabled).tint(DS.Palette.accent)
                    Text(scheduler.lastSummary).font(DS.Typography.small).foregroundStyle(DS.Palette.text3)
                    if let failure = scheduler.failure { Text(failure).foregroundStyle(DS.Palette.accent) }
                    if !scheduler.authorized && enabled {
                        Button {
                            if scheduler.denied, let url = URL(string:UIApplication.openNotificationSettingsURLString) {
                                openURL(url)
                            } else {
                                Task {
                                    await scheduler.requestAuthorization()
                                    await scheduler.reschedule(store:store)
                                }
                            }
                        } label: {
                            Text(scheduler.denied ? "打开系统通知设置" : "允许 iPhone 通知").frame(maxWidth:.infinity)
                        }.buttonStyle(LSButtonStyle())
                    }
                }
            }
            if enabled {
                preview
                rules
            }
            Button { update() } label: {
                Label("重新检查系统排程",systemImage:"arrow.clockwise").frame(maxWidth:.infinity)
            }.buttonStyle(LSButtonStyle(kind:.ghost))
            Text("提醒在 iPhone 本机安排。电脑上的新增、改期或完成会在手机同步后生效。系统专注模式可能延后显示。")
                .font(DS.Typography.small).foregroundStyle(DS.Palette.text4)
        }
        .task { await scheduler.reschedule(store:store) }
        .onChange(of:phase) { _, next in if next == .active { update() } }
        .onChange(of:[enabled, early, extraTen, paper, routine, names]) { _,_ in update() }
        .onChange(of:[quietFrom,quietTo]) { _,_ in update() }
    }

    private var preview: some View {
        VStack(alignment:.leading,spacing:DS.Spacing.sm) {
            LSSection(index:"01", title:"接下来", trailing:"最近 8 条")
            if scheduler.queue.isEmpty {
                Text(scheduler.authorized ? "新建任务时开启到点提醒，或长按已有任务调整。" : "开启权限后，这里会显示系统实际接收的提醒。")
                    .font(DS.Typography.small).foregroundStyle(DS.Palette.text4)
            } else {
                ForEach(Array(scheduler.queue.prefix(8))) { item in
                    NavigationLink { ReminderTasksPage(target:.init(keys:item.keys)) } label: {
                        HStack(spacing:DS.Spacing.md) {
                            Rectangle().fill(DS.Palette.brass).frame(width:2,height:30)
                            VStack(alignment:.leading,spacing:DS.Spacing.xs) {
                                Text(item.fire.formatted(.dateTime.month().day().hour().minute()))
                                    .monospacedDigit().foregroundStyle(DS.Palette.brass)
                                Text(item.title).foregroundStyle(DS.Palette.text1)
                            }
                            Spacer()
                            Image(systemName:"chevron.right")
                        }.font(DS.Typography.small).padding(DS.Spacing.control).background(DS.Palette.card)
                    }.buttonStyle(.plain)
                }
            }
        }
    }

    private var rules: some View {
        DSCard {
            VStack(alignment:.leading,spacing:DS.Spacing.control) {
                LSCardHeader(kicker:"RULES / 提醒时机")
                Text("计划开始、分段学习和待办截止时提醒。同一时刻的任务合在一起。")
                    .font(DS.Typography.small).foregroundStyle(DS.Palette.text3)
                Toggle("提前 10 分钟",isOn:$early)
                Toggle("未开始时，10 分钟后再提醒",isOn:$extraTen)
                Toggle("工作日前一晚备好纸质材料",isOn:$paper)
                Toggle("在通知里显示任务名",isOn:$names)
                Rectangle().fill(DS.Palette.separator).frame(height:1)
                Toggle("只在已保存的可用时段提醒",isOn:$routine)
                DatePicker("免打扰开始",selection:clock($quietFrom, defaultMinute:1350),displayedComponents:.hourAndMinute)
                DatePicker("免打扰结束",selection:clock($quietTo, defaultMinute:390),displayedComponents:.hourAndMinute)
                Text(quietFrom == quietTo ? "起止相同，夜间免打扰已关闭。" : "免打扰期间跳过提醒。已保存的七天安排包含周末和临时调课。")
                    .font(DS.Typography.small).foregroundStyle(DS.Palette.text4)
            }.font(DS.Typography.body).tint(DS.Palette.accent)
        }
    }

    private func update() {
        Task { await scheduler.reschedule(store:store) }
    }

    private func clock(_ raw: Binding<String>, defaultMinute: Int) -> Binding<Date> {
        Binding(get:{
            let m = ReminderLogic.minute(raw.wrappedValue) ?? defaultMinute
            return Calendar.current.date(bySettingHour:m/60, minute:m%60, second:0, of:Date()) ?? Date()
        }, set:{ value in
            let c = Calendar.current
            raw.wrappedValue = ReminderLogic.time(c.component(.hour,from:value)*60 + c.component(.minute,from:value))
        })
    }
}
