import Foundation
import SwiftUI

struct StudyHabitPool: Codable, Equatable {
    var version: Int = 1
    var rows: [[Int]] = []
}

// 数值特征和设备来源分开。自己的完成记录只生成本机包，合并结果绝不作为另一份原始记录回传。
@MainActor
final class StudyHabits: ObservableObject {
    static let shared = StudyHabits()
    @Published private(set) var revision = 0
    @Published private(set) var message = ""
    @Published private(set) var busy = false
    @Published private(set) var sampleCount = 0
    private var space = ""
    private var lastAttempt: Date?
    private var pending: Task<Void, Never>?
    private struct Cache: Codable {
        var when: Date
        var pool: StudyHabitPool
    }
    private var peers: Cache?
    private var runtime: StudyRuntime { StudyRuntime.shared }
    private var cacheKey: String { "today.habits.peers.1." + space }
    private var installation: String {
        let key = "today.habits.installation.1"
        if let saved = UserDefaults.standard.string(forKey: key), UUID(uuidString: saved) != nil { return saved }
        let id = UUID().uuidString.lowercased()
        UserDefaults.standard.set(id, forKey: key)
        return id
    }
    func activate(_ store: LocalStore) {
        guard space != store.spaceFileToken else { return }
        space = store.spaceFileToken
        pending?.cancel()
        lastAttempt = nil
        message = ""
        busy = false
        sampleCount = 0
        peers = nil
        if let data = UserDefaults.standard.data(forKey: cacheKey) {
            do { peers = try JSONDecoder().decode(Cache.self, from: data) }
            catch { message = "暂用本机习惯，请重新同步。" }
        }
        revision += 1
    }
    private func build(day: String, history: [[String:Any]], drills: [[String:Any]], pools: [StudyHabitPool]) throws -> StudyHabitPool {
        let input: [String:Any] = ["today":day,"history":history,"drills":drills,"pools":try runtime.json(pools)]
        return try runtime.run("habit", input, as: StudyHabitPool.self)
    }
    func features(_ store: LocalStore, history: [[String:Any]], now: Date, localOnly: Bool = false) throws -> StudyHabitPool {
        let day = TaskDate.dayKey(for: now)
        let drills = StudyStudioStore.shared.recent(store).compactMap { s -> [String:Any]? in
            guard s.isDrill, s.ended > 0, !s.splits.isEmpty else { return nil }
            let date = Date(timeIntervalSince1970: TimeInterval(s.ended) / 1000)
            return ["day": TaskDate.dayKey(for: date), "subject":s.subject, "id":s.id,
                    "n":s.splits.count, "bad":s.needReview.count]
        }
        if !localOnly, space == store.spaceFileToken, let peers,
           let both = try? build(day:day, history:history, drills:drills, pools:[peers.pool]) {
            return both
        }
        return try build(day:day, history:history, drills:drills, pools:[])
    }
    func schedule(store: LocalStore, sync: SyncEngine) {
        activate(store)
        guard store.spaceID != LocalStore.anonymousSpace else { return }
        let expected = space
        pending?.cancel()
        pending = Task {
            do { try await Task.sleep(for: .seconds(2)) } catch { return }
            guard expected == store.spaceFileToken else { return }
            await refresh(store: store, sync: sync, manual: false)
        }
    }
    func refresh(store: LocalStore, sync: SyncEngine, manual: Bool) async {
        activate(store)
        guard !busy else { return }
        let now = Date(), key = space
        if !manual, let lastAttempt, now.timeIntervalSince(lastAttempt) < 90 { return }
        if store.spaceID == LocalStore.anonymousSpace {
            message = "本机学习 · 登录同一账号后可合并。"
            return
        }
        lastAttempt = now
        busy = true
        defer { if key == space { busy = false } }
        do {
            guard let client = await sync.activeClient() else {
                if key == space { message = "未联网，使用上次合并的习惯。" }
                return
            }
            guard key == space, store.spaceID == LocalStore.accountSpace(client.user), !(client.token ?? "").isEmpty else {
                if key == space { message = "请重新登录当前学习账号。" }
                return
            }
            let pass = E2EEKeychain.load(user: client.user)
            guard !pass.isEmpty else { message = "请在同步密钥中填写与电脑一致的密钥。"; return }
            let mine = try features(store, history: StudySchedule.history(store, now: now), now: now, localOnly:true)
            let id = "habits." + installation
            let iso = ISO8601DateFormatter()
            iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            let pkt = HandoffPacket(id:id, sourceDevice:"ios", kind:"learning_habits_v1", title:"学习习惯",
                payload:String(decoding:try JSONEncoder().encode(mine), as:UTF8.self), progress:0, updatedAt:iso.string(from:now))
            let all = try await E2EEVaultClient.syncNamespace("handoff_v2", localItems:[pkt], client:client, passphrase:pass)
            guard space == key, key == store.spaceFileToken, E2EEKeychain.load(user:client.user) == pass else { return }
            guard all.contains(where: { $0.id == id && $0.payload == pkt.payload }) else {
                message = "请核对本机时间后再同步。"; return
            }
            let others = try all.filter { $0.id != id && $0.id.hasPrefix("habits.") && $0.kind == pkt.kind }.map {
                try JSONDecoder().decode(StudyHabitPool.self, from:Data($0.payload.utf8))
            }
            let data = try build(day:TaskDate.dayKey(for:now),history:[],drills:[],pools:others)
            let merged = try build(day:TaskDate.dayKey(for:now),history:[],drills:[],pools:[mine,data])
            let fresh = Cache(when:Date(),pool:data)
            UserDefaults.standard.set(try JSONEncoder().encode(fresh), forKey:cacheKey)
            peers = fresh
            sampleCount = merged.rows.count
            message = ""
            revision += 1
        } catch {
            guard space == key else { return }
            message = (error as? E2EEError)?.errorDescription ?? "同步未完成，保留本机记录。可联网后重试。"
        }
    }
    var status: String {
        if busy { return "正在合并两端的习惯…" }
        if !message.isEmpty { return message }
        if let peers { return "上次合并 " + peers.when.formatted(date:.abbreviated, time:.shortened) }
        return "根据本机记录判断"
    }
}

struct HabitSyncLine: View {
    @EnvironmentObject private var store: LocalStore
    @EnvironmentObject private var sync: SyncEngine
    @ObservedObject private var habits = StudyHabits.shared
    @ObservedObject private var studio = StudyStudioStore.shared
    @State private var count = 0
    var body: some View {
        VStack(alignment: .leading, spacing: DS.Spacing.xxs) {
            GuideSentence(before: "近 56 天有 \(count) 条学习样本，", link: habits.busy ? "同步中" : "合并两端习惯", after: "后用于估时和排序。") {
                Task { await habits.refresh(store: store, sync: sync, manual: true) }
            }.disabled(habits.busy)
            Text(habits.status).font(.caption).foregroundStyle(DS.Palette.text3)
        }
        .onAppear { habits.activate(store); update() }
        .onChange(of: habits.revision) { _, _ in update() }
        .onChange(of: store.dataVersion) { _, _ in update() }
        .onChange(of: studio.snapshot.records.first?.id) { _, _ in update() }
    }
    private func update() {
        let now = Date()
        count = (try? habits.features(store, history:StudySchedule.history(store, now:now), now:now).rows.count) ?? 0
    }
}
