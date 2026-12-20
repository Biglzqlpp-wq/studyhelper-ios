import Foundation
import Combine
import UserNotifications
import UIKit

@MainActor
final class StudyStudioStore: ObservableObject {
    static let shared = StudyStudioStore()
    static let layers = ["洋流","气压带","季风","气候","降水","日照","地形","交通","人文"]
    static let subjects = ["数学","语文","英语","物理","化学","生物","地理","历史","政治","其他"]
    static let modes = ["task": "任务", "free": "自由计时", "drill": "逐题练习", "evening": "晚自习"]

    struct Preferences: Codable {
        var style = "up"
        var minutes = 25
        var rest = 5
        var rounds = 4
        var count = 10
        var target = 90
        var freeSubject = "其他"
        var drillSubject = "数学"
        var muted = false
    }
    struct Snapshot: Codable {
        var active: StudioSession?
        var records: [StudioSession] = []
        var settings = Preferences()
    }

    @Published private(set) var snapshot = Snapshot()
    @Published var notice = ""
    @Published var presentedCount = 0
    @Published var lastFinished: String?
    @Published private(set) var scope = ""
    private var blocked = false
    private var notified = ""
    private let runtime = StudyRuntime.shared
    private let alertID = "studyhelper.studio.end"

    var active: StudioSession? { snapshot.active }
    var preferences: Preferences { snapshot.settings }
    var available: Bool { !blocked && !scope.isEmpty }

    private func file(_ scope: String) throws -> URL {
        let directory = try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask,
                                                    appropriateFor: nil, create: true)
            .appendingPathComponent("StudyTimers", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory.appendingPathComponent(scope + ".json")
    }

    func activate(_ store: LocalStore) {
        let token = store.spaceFileToken
        guard token != scope else { return }
        notified = ""
        notice = ""
        blocked = false
        lastFinished = nil
        snapshot = Snapshot()
        scope = token
        do {
            let url = try file(token)
            if FileManager.default.fileExists(atPath: url.path) {
                let value = try JSONDecoder().decode(Snapshot.self, from: Data(contentsOf: url))
                guard value.active?.valid != false && value.records.allSatisfy(\.valid) else {
                    throw StudyRuntime.Failure("记录格式异常")
                }
                snapshot = value
            }
        } catch {
            blocked = true
            notice = "计时记录无法读取，已保留原文件。请解锁手机后重新打开。"
        }
        refreshReminder()
    }

    func recent(_ store: LocalStore) -> [StudioSession] {
        scope == store.spaceFileToken ? snapshot.records : []
    }

    @discardableResult
    private func persist(_ value: Snapshot, store: LocalStore) -> Bool {
        guard available, scope == store.spaceFileToken else { return false }
        do {
            let data = try JSONEncoder().encode(value)
            try data.write(to: file(scope), options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
            snapshot = value
            refreshReminder()
            return true
        } catch {
            notice = "这次计时未保存，请检查手机可用空间后重试。"
            return false
        }
    }

    func update(_ prefs: Preferences, store: LocalStore) {
        var value = snapshot
        value.settings = prefs
        persist(value, store: store)
    }

    private func refreshReminder() {
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: [alertID])
        guard let s = active, s.running, !preferences.muted else { return }
        let now = Date()
        let delta = s.isDrill ? s.target * 1000 - s.current(now) : s.cap - s.elapsed(now)
        let ms = min(delta, s.deadline > 0 ? s.deadline - StudioSession.ms(now) : delta)
        guard ms > 0 else { return }
        let reminder = UNMutableNotificationContent()
        reminder.title = s.isDrill ? "已到单题目标" : s.step.kind == "break" ? "休息结束" : "本轮到点"
        reminder.body = s.isDrill ? "可以记下卡点，继续下一题。" : "回到计时器，选择下一段或结束。"
        reminder.sound = .default
        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: max(1, Double(ms) / 1000), repeats: false)
        let request = UNNotificationRequest(identifier: alertID, content: reminder, trigger: trigger)
        center.add(request) { _ in }
    }

    private func noConflicts(_ store: LocalStore) -> Bool {
        let engine = FocusSessionEngine.shared
        engine.activateSpace(store.spaceID)
        engine.reconcile(store: store)
        if engine.isRunning || store.allTasks().contains(where: { store.timer(for: $0.id).isRunning }) {
            notice = "已有任务在计时。请先暂停并同步。"
            return false
        }
        return true
    }

    @discardableResult
    func start(_ config: [String: Any], store: LocalStore, preferences: Preferences? = nil) -> Bool {
        activate(store)
        guard available, active == nil, noConflicts(store) else {
            if active != nil { notice = "请先结束当前计时。" }
            return false
        }
        do {
            let payload: [String: Any] = ["config": config, "at": StudioSession.ms(), "id": UUID().uuidString]
            let s = try runtime.run("start", payload, as: StudioSession.self)
            guard s.valid else { throw StudyRuntime.Failure("计时参数有误，请重新设置。") }
            var value = snapshot
            value.active = s
            if let preferences { value.settings = preferences }
            notice = ""
            lastFinished = nil
            return persist(value, store: store)
        } catch { notice = error.localizedDescription; return false }
    }

    @discardableResult
    func bank(subject: String, topic: Int? = nil, count: Int = 5, target: Int? = nil, name: String = "",
              paper: [ExamQuestion]? = nil, focus: String? = nil, store: LocalStore) -> Bool {
        activate(store)
        do {
            let found = try StudySchedule.select(store: store, subject: subject, topic: topic, count: count, paper: paper, focus: focus)
            guard !found.questions.isEmpty else {
                notice = "没有内容完整的题，可换科目或使用纸笔打点。"
                return false
            }
            let title = topic.flatMap { i in Self.layers.indices.contains(i) ? "读图 · " + Self.layers[i] : nil }
            let config: [String: Any] = [
                "mode": "drill", "subject": subject, "target": target ?? preferences.target,
                "count": found.questions.count, "questions": try runtime.json(found.questions),
                "name": name.isEmpty ? (title ?? subject + " · 题库练习") : name
            ]
            let started = start(config, store: store)
            if started && found.available < count { notice = "可独立练习 \(found.available) 题，已按实际题量开始。" }
            return started
        } catch { notice = error.localizedDescription; return false }
    }

    func repeatSession(_ s: StudioSession, retry: Bool, store: LocalStore) -> Bool {
        guard recent(store).contains(where: { $0.id == s.id }) else { return false }
        var config: [String: Any] = ["subject": s.subject, "name": s.name, "prior": s.id, "mode": s.mode]
        if s.isDrill {
            let numbers = retry ? s.needReview : s.numbers
            guard !numbers.isEmpty else { return false }
            config["numbers"] = numbers
            config["target"] = s.target
            if !s.questions.isEmpty {
                let questions = zip(s.numbers, s.questions).compactMap { numbers.contains($0.0) ? $0.1 : nil }
                do { config["questions"] = try runtime.json(questions) }
                catch { notice = error.localizedDescription; return false }
            }
        } else {
            guard s.mode == "free", let first = s.steps.first else { return false }
            config["style"] = s.steps.count > 1 ? "rounds" : first.minutes == 0 ? "up" : "down"
            config["minutes"] = first.minutes
            config["rounds"] = (s.steps.count + 1) / 2
            if s.steps.count > 1 { config["rest"] = s.steps[1].minutes }
        }
        return start(config, store: store)
    }

    @discardableResult
    func act(_ op: String, _ fields: [String: Any] = [:], store: LocalStore) -> Bool {
        guard let s = active, scope == store.spaceFileToken else { return false }
        do {
            var payload = fields
            payload["op"] = op
            payload["session"] = try runtime.json(s)
            payload["at"] = StudioSession.ms()
            let updated = try runtime.run("act", payload, as: StudioSession.self)
            guard updated.valid else { throw StudyRuntime.Failure("未保存，请核对这次计时。") }
            var value = snapshot
            let ended = updated.phase == "finished"
            let hasRecord = !updated.blocks.isEmpty || !updated.splits.isEmpty
            value.active = ended ? nil : updated
            if ended && hasRecord {
                value.records.removeAll { $0.id == updated.id }
                value.records.insert(updated, at: 0)
                value.records = Array(value.records.prefix(120))
            }
            notice = ""
            guard persist(value, store: store) else { return false }
            if ended && hasRecord { lastFinished = updated.id }
            if op == "mark", let x = updated.splits.last, let q = s.question {
                if let key = q.atlasKey {
                    GeographyPractice.grade(key, correct: x.mark == "ok" && !x.assisted, scope: scope)
                }
            }
            return true
        } catch {
            notice = error.localizedDescription
            return false
        }
    }

    func task(_ store: LocalStore) -> PlanTask? {
        guard scope == store.spaceFileToken, let item = active?.step, item.kind == "task",
              let key = item.id else { return nil }
        let matches = store.allTasks().filter { $0.id == key }
        return matches.count == 1 ? matches[0] : nil
    }

    func play(_ store: LocalStore) {
        guard let s = active, scope == store.spaceFileToken else { return }
        if s.deadline > 0 && StudioSession.ms() >= s.deadline { notice = "已到收尾时间，可以结束自习了。"; return }
        if s.step.kind == "task" {
            guard let task = task(store), !["done", "stopped", "已完成", "已终止"].contains(store.status(for: task.id)) else {
                notice = "任务已变化，可跳到下一段或重排。"
                return
            }
            let timer = store.timer(for: task.id)
            let ms = timer.elapsedMs(now: Date())
            let left = timer.pendingRoundMs ?? s.step.minutes * 60000
            if s.deadline > 0 && left > s.deadline - StudioSession.ms() + 59999 {
                notice = "当前时段放不下这一项，请按剩余时间重排。"; return
            }
            let engine = FocusSessionEngine.shared
            if timer.isRunning {
                notice = timer.timerDevice == "windows" ? "电脑正在计时，请先暂停并同步。" : "本任务已经开始。"
                return
            }
            guard engine.begin(task, store: store, minutes: s.step.minutes, fromStudio: true) else {
                notice = "暂时无法开始，请核对其他任务的计时状态。"; return
            }
            if !act("linked", ["base": ms, "elapsed": ms], store: store) {
                engine.pause(store: store)
            }
        } else if noConflicts(store) {
            act("play", store: store)
        }
    }

    func pause(_ store: LocalStore) {
        guard let s = active, scope == store.spaceFileToken else { return }
        if s.step.kind != "task" { act("pause", store: store); return }
        guard let task = task(store), s.phase == "linked" else { return }
        let t = store.timer(for: task.id)
        if t.isRunning && t.timerDevice == "windows" { notice = "请先在电脑暂停并同步。"; return }
        if t.isRunning {
            let engine = FocusSessionEngine.shared
            if engine.snapshot?.taskID == task.id {
                engine.pause(store: store)
            } else {
                store.writeTimer(id: task.id, status: "paused", elapsedMs: t.elapsedMs(now: Date()), lastStart: nil)
            }
        }
        act("linked", ["elapsed": store.timer(for: task.id).elapsedMs], store: store)
    }

    func advance(_ store: LocalStore, end: Bool = false, complete: Bool = false, assisted: Bool? = nil) {
        guard let s = active, scope == store.spaceFileToken else { return }
        if let task = task(store), s.phase == "linked" {
            let current = store.timer(for: task.id)
            if current.isRunning && current.timerDevice == "windows" {
                notice = "电脑正在计时，请先暂停并同步。"; return
            }
            let engine = FocusSessionEngine.shared
            if engine.snapshot?.taskID == task.id {
                engine.finish(store: store, completed: complete, reason: complete ? "完成任务" : "自习换段")
            } else if current.isRunning {
                store.writeTimer(id: task.id, status: "paused", elapsedMs: current.elapsedMs(now: Date()), lastStart: nil)
            }
            let timer = store.timer(for: task.id)
            guard act("linked", ["elapsed": timer.elapsedMs], store: store) else { return }
            if complete && ["paused", "running"].contains(timer.status) {
                guard store.finishTask(task,status:"done",elapsedMs:timer.elapsedMs,assisted:assisted) else {
                    notice = "任务未保存，请先核对计划。"; return
                }
            }
        }
        act(end ? "finish" : "next", store: store)
    }

    func saveNote(_ note: String, store: LocalStore) {
        guard act("note", ["note": note], store: store) else { return }
        if let task = task(store) {
            let timer = store.timer(for: task.id)
            if timer.status == "paused" {
                store.writeTimer(id: task.id, status: "paused", elapsedMs: timer.elapsedMs,
                                 lastStart: nil, note: active?.note ?? "")
            }
        }
        notice = "已记下断点"
    }

    func replan(_ steps: [StudioStep], store: LocalStore) {
        guard let s = active, !s.running, !steps.isEmpty, noConflicts(store) else { return }
        do {
            if s.phase == "linked" { pause(store) }
            let items = try runtime.json(steps)
            act("replan", ["steps": items], store: store)
        } catch { notice = error.localizedDescription }
    }

    func tick(_ store: LocalStore, now: Date) {
        guard let s = active, store.spaceFileToken == scope, !blocked else { return }
        if s.phase == "linked", let task = task(store) {
            let t = store.timer(for: task.id)
            if t.isRunning && t.timerDevice != "windows" && s.deadline > 0 && StudioSession.ms(now) >= s.deadline {
                pause(store)
            } else if !t.isRunning && t.elapsedMs > s.base + s.bank {
                act("linked", ["elapsed": t.elapsedMs], store: store)
            }
            return
        }
        guard s.running else { return }
        let due = s.due(now)
        let overshot = s.isDrill && s.current(now) >= s.target * 1000
        let key = "\(s.id)-\(s.index)-\(s.extra)-\(s.splits.count)"
        if due { act("sync", store: store) }
        guard (due || overshot) && key != notified else { return }
        notified = key
        if !preferences.muted { UINotificationFeedbackGenerator().notificationOccurred(.warning) }
    }

    func pace(_ s: StudioSession, now: Date) -> StudioPace? {
        guard s.isDrill else { return nil }
        let prior = snapshot.records.first { $0.id == s.prior }?.splits ?? []
        do {
            let payload: [String: Any] = [
                "count": s.numbers.count, "goal": s.target, "current": s.current(now) / 1000,
                "splits": try runtime.json(s.splits), "previous": try runtime.json(prior)
            ]
            return try runtime.run("pace", payload, as: StudioPace.self)
        } catch { return nil }
    }

    func saveMistake(sessionID: String, index: Int, note: String, store: LocalStore) {
        guard scope == store.spaceFileToken, let i = snapshot.records.firstIndex(where: { $0.id == sessionID }),
              snapshot.records[i].splits.indices.contains(index) else { return }
        var next = snapshot
        let record = next.records[i]
        let mark = record.splits[index]
        guard !mark.saved else { return }
        let q = record.questions.indices.contains(index) ? record.questions[index] : nil
        let questionID = q?.id ?? "timer-\(record.prior.isEmpty ? sessionID : record.prior)-\(mark.number)"
        let stamp = TaskDate.stampFormatter.string(from: Date())
        let title = "\(record.name) · 第 \(mark.number) 题"
        let point = q?.knowledge.isEmpty == false ? (q?.knowledge ?? title) : title
        let clean = String(note.trimmingCharacters(in: .whitespacesAndNewlines).prefix(100))
        let reason = [mark.label, "\(mark.seconds) 秒", "目标 \(record.target) 秒", clean].filter { !$0.isEmpty }.joined(separator: " · ")
        let existing = ExamMistakeStore.records(from: store).first { $0.questionId == questionID }
        var row = existing ?? ExamMistakeRecord(subject: q?.subject ?? record.subject, point: point,
                                                 type: q?.type ?? "solve", source: "exam",
                                                 stem: q?.stem ?? title, answer: q?.answer ?? "", analysis: q?.analysis ?? "",
                                                 options: (q?.options ?? []).map { MistakeOption(k: $0.k, v: $0.v) },
                                                 questionId: questionID, firstWrongAt: stamp)
        if existing == nil || row.paperId != sessionID {
            if existing != nil { row.repeatCount += 1 }
            row.reason = reason
            row.reasonTag = mark.seconds > record.target ? "time" : MistakeReasonTag.infer(from: reason)
            row.given = mark.choice
            row.paperId = sessionID
            row.paperTitle = title
            row.lastWrongAt = stamp
            row.mastered = false
            row.masteredAt = ""
            row.reviewStage = 0
            row.nextReview = ExamMistakeRecord.defaultNextReview(from: stamp)
            ExamMistakeStore.update(row, in: store)
        }
        guard ExamMistakeStore.records(from: store).contains(where: { $0.id == row.id }) else {
            notice = "未保存，请检查错题本。"; return
        }
        next.records[i].splits[index].saved = true
        if persist(next, store: store) { notice = "已加入错题本，明天复习。" }
    }
}
