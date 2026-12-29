import Foundation
import Combine
import EventKit

// MARK: - 系统日历桥接（EventKit）

/// 把 App 内的日历事件与 iOS 系统日历打通。
///
/// 只读写主动连接的当前账号专属日历，旧版同名共享日历不认领、不搬迁。
/// 从系统读回时也只取标题、起止时间、全天、提醒、备注这几个必要字段。
@MainActor
final class SystemCalendarBridge: ObservableObject {

    static let calendarTitle = "学习助手"

    enum Access: Equatable {
        case notDetermined
        case granted
        case denied
        case restricted

        var label: String {
            switch self {
            case .notDetermined: return "未授权"
            case .granted: return "已连接"
            case .denied: return "已拒绝"
            case .restricted: return "受系统限制"
            }
        }
    }

    struct PullResult: Equatable {
        var imported = 0
        var updated = 0
        var removed = 0

        var isEmpty: Bool { imported + updated + removed == 0 }
    }

    @Published private(set) var access: Access = .notDetermined
    @Published private(set) var isBusy = false
    @Published private(set) var lastError: String?
    /// 最近一次成功的写入/读回时间，用于页面提示。
    @Published private(set) var lastSyncedAt: Date?

    // 旧版本依赖日历标题。标题可重复且可改，无法据此认领旧事件。
    private let eventStore: EKEventStore
    private let defaults: UserDefaults
    private var owner = ""
    @Published private(set) var connectedTitle: String?
    private var bindingKey: String {
        "today.calendar.binding.2." + Data(owner.utf8).base64EncodedString()
    }
    private var calendarID: String? { defaults.string(forKey: bindingKey) }
    private var identifiersKey: String { bindingKey + ".ids" }
    private var known: Set<String> {
        get { Set(defaults.stringArray(forKey:identifiersKey) ?? []) }
        set { defaults.set(Array(newValue), forKey:identifiersKey) }
    }

    init(eventStore: EKEventStore = EKEventStore(), defaults: UserDefaults = .standard) {
        self.eventStore = eventStore
        self.defaults = defaults
        access = Self.currentAccess()
    }

    func select(_ space: String) {
        if owner != space {
            owner=space
            lastError=nil
            lastSyncedAt=nil
            connectedTitle=nil
        }
        refreshAccess()
    }

    func refreshAccess() {
        access=Self.currentAccess()
        connectedTitle = scopedCalendar(for:owner)?.title
    }

    // 不按标题查找，也不因系统清空标识而自动新建或移走任何旧日程。
    private func scopedCalendar(for space: String) -> EKCalendar? {
        guard !space.isEmpty, space == owner, access == .granted, let id=calendarID,
              let calendar=eventStore.calendar(withIdentifier:id),calendar.allowsContentModifications
        else { return nil }
        return calendar
    }

    func connected(to space: String) -> Bool {
        scopedCalendar(for:space) != nil
    }

    private static func currentAccess() -> Access {
        // 用比较而不是 switch：EKAuthorizationStatus 里还有已废弃的 .authorized，
        // 逐个比较可以避免新 SDK 增删 case 时编译失败。
        let status = EKEventStore.authorizationStatus(for: .event)
        if status == .fullAccess { return .granted }
        if status == .notDetermined { return .notDetermined }
        if status == .restricted { return .restricted }
        // .denied / .writeOnly（只写读不回来）都按未授权降级处理。
        return .denied
    }

    /// 申请完整的日历读写权限。用户拒绝时返回 .denied，由页面显式提示并降级。
    @discardableResult
    func requestAccess() async -> Access {
        isBusy = true
        defer { isBusy = false }

        if access == .notDetermined {
            do {
                _ = try await eventStore.requestFullAccessToEvents()
            } catch {
                lastError = "申请日历权限失败：\(error.localizedDescription)"
            }
        }
        refreshAccess()
        return access
    }

    // MARK: - 日历账户

    /// 仅由该账号主动连接创建专属容器。iOS 对 App 的授权不等于对所有账号启用同步。
    func connect(to space: String) -> Bool {
        guard !space.isEmpty, space == owner, access == .granted else { return false }
        if connected(to:space) { return true }
        let calendar = EKCalendar(for: .event, eventStore: eventStore)
        calendar.title = Self.calendarTitle + " · " + String(UUID().uuidString.prefix(6))
        if let source = eventStore.defaultCalendarForNewEvents?.source {
            calendar.source = source
        } else if let local = eventStore.sources.first(where: { $0.sourceType == .local }) {
            calendar.source = local
        } else {
            lastError = "没有可写入的系统日历，请检查日历账户。"
            return false
        }
        do {
            try eventStore.saveCalendar(calendar, commit:true)
            known = []
            defaults.set(calendar.calendarIdentifier,forKey:bindingKey)
            connectedTitle=calendar.title
            lastError=nil
            return true
        } catch {
            lastError = "创建专属日历失败，请检查日历权限。"
            return false
        }
    }

    // MARK: - 单条写入 / 删除

    /// 新建或更新系统日历里对应的事件，返回系统事件标识。
    /// 已在本地存了 ekIdentifier 时只做更新，不会产生重复条目。
    func upsert(_ event: CalendarEvent, for space: String) -> String? {
        guard let calendar=scopedCalendar(for:space) else { return nil }
        let ekEvent: EKEvent
        if let identifier=event.ekIdentifier {
            guard known.contains(identifier),
                  let existing=eventStore.event(withIdentifier:identifier),
                  existing.calendar?.calendarIdentifier == calendar.calendarIdentifier else {
                lastError="原事件未绑定到本账号的专属日历，保留在原处。"
                return nil
            }
            ekEvent=existing
        } else {
            ekEvent=EKEvent(eventStore:eventStore)
            ekEvent.calendar=calendar
        }
        ekEvent.title = event.title
        ekEvent.isAllDay = event.allDay
        let cal = Calendar.current
        if event.allDay {
            let start = cal.startOfDay(for: event.start)
            ekEvent.startDate = start
            ekEvent.endDate = cal.date(byAdding: .day, value: 1, to: start)
                ?? start.addingTimeInterval(86_400)
        } else {
            ekEvent.startDate = event.start
            ekEvent.endDate = event.end ?? event.start.addingTimeInterval(3_600)
        }
        ekEvent.notes = CalendarNotesMarker.encode(event)

        for alarm in ekEvent.alarms ?? [] { ekEvent.removeAlarm(alarm) }
        for minutes in event.remind where minutes > 0 {
            ekEvent.addAlarm(EKAlarm(relativeOffset: -TimeInterval(minutes * 60)))
        }

        do {
            try eventStore.save(ekEvent, span: .thisEvent, commit: true)
            lastSyncedAt = Date()
            lastError = nil
            if let id=ekEvent.eventIdentifier { known.insert(id) }
            return ekEvent.eventIdentifier
        } catch {
            lastError = "写入系统日历失败：\(error.localizedDescription)"
            return nil
        }
    }

    /// 删除系统日历里对应的事件。
    @discardableResult
    func delete(identifier: String, for space: String) -> Bool {
        guard let calendar=scopedCalendar(for:space), known.contains(identifier) else { return false }
        guard let ekEvent=eventStore.event(withIdentifier:identifier) else {
            known.remove(identifier)
            return true
        }
        guard ekEvent.calendar?.calendarIdentifier == calendar.calendarIdentifier else { return false }
        do {
            try eventStore.remove(ekEvent, span: .thisEvent, commit: true)
            known.remove(identifier)
            lastSyncedAt = Date()
            return true
        } catch {
            lastError = "删除系统日历事件失败：\(error.localizedDescription)"
            return false
        }
    }

    // MARK: - 读回

    /// 把系统日历里「学习助手」这本日历的事件合并回本地存档。
    /// - 已绑定 ekIdentifier：以系统为准更新；
    /// - 未绑定但标题+时间对得上：认领为同一条，不重复建条目；
    /// - 系统里新建的：导入本地；
    /// - 系统里删掉的：本地同步删除（仅限本次时间窗，避免误删更早的记录）。
    func pullIntoStore(_ localStore: LocalStore,
                       daysBack: Int = 120,
                       daysAhead: Int = 240) -> PullResult? {
        guard let calendar=scopedCalendar(for:localStore.spaceID) else { return nil }

        let now = Date()
        let cal = Calendar.current
        guard let from = cal.date(byAdding: .day, value: -daysBack, to: now),
              let to = cal.date(byAdding: .day, value: daysAhead, to: now) else { return nil }

        let predicate = eventStore.predicateForEvents(withStart: from, end: to, calendars: [calendar])
        let systemEvents = eventStore.events(matching: predicate)

        var locals = CalendarData.load(localStore)
        var result = PullResult()
        var seen = Set<String>()
        let previous = known
        var retired = Set<String>()

        for ekEvent in systemEvents {
            guard ekEvent.calendar?.calendarIdentifier == calendar.calendarIdentifier,
                  let identifier=ekEvent.eventIdentifier else { continue }
            seen.insert(identifier)

            if let index = locals.firstIndex(where: { $0.ekIdentifier == identifier }) {
                if Self.apply(ekEvent, to: &locals[index]) { result.updated += 1 }
            } else if let index = locals.firstIndex(where: { local in
                local.ekIdentifier == nil
                    && local.title == (ekEvent.title ?? "")
                    && abs(local.start.timeIntervalSince(ekEvent.startDate ?? local.start)) < 60
            }) {
                // 早先推送成功但没回写标识：认领后再对齐，避免出现第二条。
                locals[index].ekIdentifier = identifier
                _ = Self.apply(ekEvent, to: &locals[index])
                result.updated += 1
            } else {
                locals.append(Self.makeLocal(from: ekEvent))
                result.imported += 1
            }
        }

        let before = locals.count
        locals.removeAll { event in
            guard let identifier=event.ekIdentifier,previous.contains(identifier),!seen.contains(identifier),
                  event.start >= from, event.start < to, eventStore.event(withIdentifier:identifier) == nil else { return false }
            retired.insert(identifier)
            return true
        }
        result.removed = before - locals.count
        if !result.isEmpty && !CalendarData.save(locals,to:localStore) {
            lastError="无法保存此次同步，请检查可用空间后重试。"
            return nil
        }
        known=previous.union(seen).subtracting(retired)
        lastError=nil
        lastSyncedAt=Date()
        return result
    }

    // MARK: - 映射

    private static func apply(_ ekEvent: EKEvent, to local: inout CalendarEvent) -> Bool {
        let meta = CalendarNotesMarker.decode(ekEvent.notes)
        var changed = false

        let title = ekEvent.title ?? local.title
        if local.title != title { local.title = title; changed = true }
        if let start = ekEvent.startDate, abs(local.start.timeIntervalSince(start)) > 1 {
            local.start = start
            changed = true
        }
        if local.allDay != ekEvent.isAllDay { local.allDay = ekEvent.isAllDay; changed = true }
        if ekEvent.isAllDay {
            if local.end != nil { local.end = nil; changed = true }
        } else if let end = ekEvent.endDate, (local.end.map { abs($0.timeIntervalSince(end)) > 1 } ?? true) {
            local.end = end
            changed = true
        }
        if local.kind != meta.kind { local.kind = meta.kind; changed = true }
        if local.subject != meta.subject { local.subject = meta.subject; changed = true }
        if local.note != meta.note { local.note = meta.note; changed = true }
        let remind = Self.remindMinutes(from: ekEvent)
        if local.remind != remind { local.remind = remind; changed = true }
        return changed
    }

    private static func makeLocal(from ekEvent: EKEvent) -> CalendarEvent {
        let meta = CalendarNotesMarker.decode(ekEvent.notes)
        let allDay = ekEvent.isAllDay
        return CalendarEvent(
            id: UUID().uuidString,
            title: ekEvent.title ?? "未命名事件",
            kind: meta.kind,
            subject: meta.subject,
            start: ekEvent.startDate ?? Date(),
            end: allDay ? nil : ekEvent.endDate,
            allDay: allDay,
            remind: Self.remindMinutes(from: ekEvent),
            done: false,
            note: meta.note,
            ekIdentifier: ekEvent.eventIdentifier
        )
    }

    private static func remindMinutes(from ekEvent: EKEvent) -> [Int] {
        (ekEvent.alarms ?? []).compactMap { alarm in
            let minutes = Int(abs(alarm.relativeOffset) / 60)
            return minutes > 0 ? minutes : nil
        }
        .sorted()
    }
}

// MARK: - 备注里的类型 / 科目标记

/// 系统日历的备注里写入类型与科目，读回时据此还原配色，
/// 也让用户在系统日历里能看出这条记录来自学习助手。
enum CalendarNotesMarker {
    static let header = "[StudyHelper]"

    static func encode(_ event: CalendarEvent) -> String {
        var lines = [header, "kind=\(event.kind)"]
        if !event.subject.isEmpty { lines.append("subject=\(event.subject)") }
        if !event.note.isEmpty { lines.append("note=\(event.note)") }
        return lines.joined(separator: "\n")
    }

    static func decode(_ notes: String?) -> (kind: String, subject: String, note: String) {
        guard let notes else {
            return (CalendarKind.task.rawValue, "", "")
        }
        var kind = CalendarKind.task.rawValue
        var subject = ""
        var noteLines: [String] = []

        for line in notes.split(separator: "\n", omittingEmptySubsequences: false) {
            let text = String(line)
            if text == header { continue }
            if let value = text.droppingPrefix("kind=") {
                kind = value
            } else if let value = text.droppingPrefix("subject=") {
                subject = value
            } else if let value = text.droppingPrefix("note=") {
                noteLines.append(value)
            } else if !text.isEmpty {
                noteLines.append(text)
            }
        }
        return (kind, subject, noteLines.joined(separator: "\n"))
    }
}

private extension String {
    func droppingPrefix(_ prefix: String) -> String? {
        hasPrefix(prefix) ? String(dropFirst(prefix.count)) : nil
    }
}
