import ActivityKit
import Combine
import Foundation

/// 只管理用户明确选定的一个日程；选择按账号隔离，任务删除/完成/改期后自动重排。
@MainActor
final class PlanScheduleActivity: ObservableObject {
    static let shared = PlanScheduleActivity()

    @Published private(set) var selectedID: String?
    @Published private(set) var message: String?

    private var activity: Activity<PlanScheduleActivityAttributes>?
    private var signature = ""

    private init() {}

    func restore(store: LocalStore) {
        let restored = PlanScheduleSelectionStore.load(spaceID: store.spaceID)
        if restored != selectedID {
            endCurrent()
            signature = ""
            selectedID = restored
        }
        reconcile(store: store)
    }

    func select(_ task: PlanTask, store: LocalStore) {
        PlanScheduleSelectionStore.save(task.id, spaceID: store.spaceID)
        selectedID = task.id
        message = nil
        endCurrent()
        signature = ""
        reconcile(store: store)
    }

    func clear(store: LocalStore) {
        PlanScheduleSelectionStore.save(nil, spaceID: store.spaceID)
        selectedID = nil
        message = nil
        endCurrent()
        signature = ""
    }

    func reconcile(store: LocalStore, now: Date = Date()) {
        guard let selectedID,
              let task = store.allTasks().first(where: { $0.id == selectedID }) else {
            endCurrent()
            endOtherActivities(except: nil)
            signature = ""
            return
        }
        let status = store.status(for: task.id)
        let phase = PlanScheduleTimeline.phase(for: task, status: status, now: now)
        guard phase == .beforeStart,
              let moment = PlanScheduleTimeline.moment(for: task, now: now),
              moment.startAt.timeIntervalSince(now) <= 7 * 24 * 3600 else {
            endCurrent()
            endOtherActivities(except: nil)
            signature = ""
            return
        }

        let nextSignature = "\(task.id)|\(moment.startAt.timeIntervalSince1970)|\(task.name)|\(status)"
        let existing = Activity<PlanScheduleActivityAttributes>.activities.first {
            $0.attributes.taskID == selectedID && $0.attributes.startAt == moment.startAt
                && ($0.activityState == .active || $0.activityState == .pending)
        }
        endOtherActivities(except: existing?.id)
        if let existing {
            activity = existing
            signature = nextSignature
            return
        }
        endCurrent()
        signature = nextSignature
        guard ActivityAuthorizationInfo().areActivitiesEnabled else {
            message = "系统未允许实时活动；应用内倒计时仍可使用。"
            return
        }
        let attributes = PlanScheduleActivityAttributes(
            title: task.name,
            subject: subjectName(task),
            startAt: moment.startAt,
            totalMinutes: moment.durationMinutes,
            taskID: task.id
        )
        let content = ActivityContent(state: PlanScheduleActivityAttributes.ContentState(),
                                      staleDate: moment.startAt)
        do {
            activity = try Activity.request(attributes: attributes,
                                            content: content,
                                            pushType: nil)
            message = nil
        } catch {
            message = "锁屏倒计时未开启：\(error.localizedDescription)"
        }
    }

    private func endCurrent() {
        guard let activity else { return }
        self.activity = nil
        Task { await activity.end(nil, dismissalPolicy: .immediate) }
    }

    private func endOtherActivities(except keepID: String?) {
        for other in Activity<PlanScheduleActivityAttributes>.activities where other.id != keepID {
            Task { await other.end(nil, dismissalPolicy: .immediate) }
        }
    }

    private func subjectName(_ task: PlanTask) -> String {
        let head = task.name.split(separator: "·").first?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return head.isEmpty ? (task.type ?? "日程") : head
    }
}
