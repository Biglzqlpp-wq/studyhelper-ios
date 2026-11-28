import Foundation
import WidgetKit

/// 小组件 / 控制中心的按钮不能直接读 App Documents 里的主存档，
/// 统一把动作写进 App Group 命令队列；App 启动或回到前台时逐条结算。
struct WidgetCommand: Codable, Identifiable, Equatable {
    enum Kind: String, Codable {
        case startFocus
        case pauseFocus
        case resumeFocus
        case endFocus
        case completeTask
        case openRoute
        case quickNote
    }

    var id: String = UUID().uuidString
    var kind: Kind
    var createdAt: Date = Date()
    var taskID: String = ""
    var title: String = ""
    var subject: String = ""
    var minutes: Int = 0
    var route: String = ""

    static func startFocus(title: String, subject: String, minutes: Int, taskID: String) -> WidgetCommand {
        WidgetCommand(kind: .startFocus, taskID: taskID, title: title,
                      subject: subject, minutes: minutes)
    }

    static func complete(taskID: String) -> WidgetCommand {
        WidgetCommand(kind: .completeTask, taskID: taskID)
    }

    static func open(_ route: SystemDeepLink) -> WidgetCommand {
        WidgetCommand(kind: .openRoute, route: route.rawValue)
    }

    static func simple(_ kind: Kind) -> WidgetCommand {
        WidgetCommand(kind: kind)
    }
}

enum WidgetCommandCenter {
    /// 超过一天的命令不再执行，避免用户几天没开 App 后突然开始一段专注。
    private static let maxAge: TimeInterval = 24 * 3600

    static func enqueue(_ command: WidgetCommand) {
        var rows = all()
        rows.append(command)
        save(rows)
        applyOptimistic(command)
    }

    static func all() -> [WidgetCommand] {
        guard let data = SystemSharedKey.defaults.data(forKey: SystemSharedKey.widgetCommands),
              let rows = try? JSONDecoder().decode([WidgetCommand].self, from: data) else {
            return []
        }
        return rows
    }

    /// 取出并清空，保证同一个动作只结算一次。
    static func drain() -> [WidgetCommand] {
        let rows = all()
        SystemSharedKey.defaults.removeObject(forKey: SystemSharedKey.widgetCommands)
        let cutoff = Date().addingTimeInterval(-maxAge)
        return rows.filter { $0.createdAt >= cutoff }
    }

    static func pendingCount() -> Int {
        all().count
    }

    private static func save(_ rows: [WidgetCommand]) {
        guard let data = try? JSONEncoder().encode(rows) else { return }
        SystemSharedKey.defaults.set(data, forKey: SystemSharedKey.widgetCommands)
    }

    /// 先让小组件看起来有反馈；真正结算由 App 完成。
    private static func applyOptimistic(_ command: WidgetCommand) {
        switch command.kind {
        case .completeTask:
            WidgetSnapshotStore.mutate { snapshot in
                guard !command.taskID.isEmpty, snapshot.nextTaskID == command.taskID else { return }
                snapshot.todayDone = min(snapshot.todayTotal, snapshot.todayDone + 1)
                snapshot.nextTaskID = ""
                snapshot.nextTaskName = ""
                snapshot.nextTaskTime = ""
            }
        case .startFocus:
            let minutes = max(1, command.minutes > 0 ? command.minutes : 25)
            WidgetSnapshotStore.mutate { snapshot in
                snapshot.focusTitle = command.title.isEmpty ? "专注" : command.title
                snapshot.focusSubject = command.subject
                snapshot.focusTotalMinutes = minutes
                snapshot.focusEndAt = Date().addingTimeInterval(TimeInterval(minutes * 60))
                snapshot.focusPaused = false
                snapshot.focusPausedRemaining = nil
            }
        case .pauseFocus:
            WidgetSnapshotStore.mutate { snapshot in
                guard snapshot.hasFocus, !snapshot.focusPaused else { return }
                snapshot.focusPausedRemaining = snapshot.focusRemaining()
                snapshot.focusPaused = true
                snapshot.focusEndAt = nil
            }
        case .resumeFocus:
            WidgetSnapshotStore.mutate { snapshot in
                guard snapshot.focusPaused else { return }
                let remaining = max(1, snapshot.focusPausedRemaining ?? 0)
                snapshot.focusEndAt = Date().addingTimeInterval(TimeInterval(remaining))
                snapshot.focusPaused = false
                snapshot.focusPausedRemaining = nil
            }
        case .endFocus:
            WidgetSnapshotStore.mutate { snapshot in
                snapshot.focusTitle = ""
                snapshot.focusSubject = ""
                snapshot.focusEndAt = nil
                snapshot.focusPaused = false
                snapshot.focusPausedRemaining = nil
                snapshot.focusTotalMinutes = 0
            }
        case .openRoute, .quickNote:
            break
        }
        WidgetCenter.shared.reloadAllTimelines()
    }
}