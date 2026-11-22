import ActivityKit
import SwiftUI

@MainActor
final class LiveActivityProbe: ObservableObject {
    @Published var enabled: Bool = ActivityAuthorizationInfo().areActivitiesEnabled
    @Published var status: String = "未开始"
    @Published var activityID: String = "—"
    @Published var errorText: String?

    private var activity: Activity<ProbeActivityAttributes>?
    private var step = 0

    func refresh() {
        enabled = ActivityAuthorizationInfo().areActivitiesEnabled
        if activity == nil {
            activityID = "—"
        }
    }

    func start() {
        errorText = nil
        enabled = ActivityAuthorizationInfo().areActivitiesEnabled
        guard enabled else {
            status = "系统未允许实时活动"
            return
        }
        guard activity == nil else {
            status = "已有进行中的活动"
            return
        }

        step = 1
        let attributes = ProbeActivityAttributes(title: "能力探针 · 实时活动")
        let content = ActivityContent(
            state: ProbeActivityAttributes.ContentState(step: step, note: "已请求显示于灵动岛"),
            staleDate: nil
        )
        do {
            activity = try Activity.request(attributes: attributes, content: content, pushType: nil)
            activityID = activity?.id ?? "—"
            status = "已启动，回到桌面看灵动岛"
        } catch {
            errorText = String(describing: error)
            status = "启动失败"
        }
    }

    func update() {
        guard let activity else {
            status = "请先启动"
            return
        }
        step += 1
        let content = ActivityContent(
            state: ProbeActivityAttributes.ContentState(step: step, note: "第 \(step) 次更新"),
            staleDate: nil
        )
        Task {
            await activity.update(content)
            self.status = "已更新到第 \(step) 步"
        }
    }

    func end() {
        guard let activity else {
            status = "请先启动"
            return
        }
        Task {
            await activity.end(nil, dismissalPolicy: .immediate)
            self.activity = nil
            self.activityID = "—"
            self.status = "已结束"
        }
    }
}
