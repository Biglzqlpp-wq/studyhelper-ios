import SwiftUI
import UserNotifications

@MainActor
final class MemoStore: ObservableObject {
    static let shared = MemoStore()
    @Published private(set) var book = MemoCollection()
    @Published private(set) var ready = false
    @Published private(set) var busy = false
    @Published var status = ""
    private var owner = ""
    private var file: URL?
    private var snapshot: Data?
    private var generation = 0

    private static func location(_ store: LocalStore) throws -> URL {
        let dir = try FileManager.default.url(for:.applicationSupportDirectory,in:.userDomainMask,
                                              appropriateFor:nil,create:true).appendingPathComponent("Memos")
        try FileManager.default.createDirectory(at:dir,withIntermediateDirectories:true)
        return dir.appendingPathComponent(store.spaceFileToken + ".json")
    }

    func activate(_ store: LocalStore) {
        guard store.spaceID != owner || !ready else { return }
        generation += 1
        ready = false
        busy = false
        owner = store.spaceID
        status = ""
        snapshot = nil
        file = nil
        book = MemoCollection()
        guard owner.hasPrefix("account-") else { status = "登录学习账号后可以记录备忘。"; return }
        do {
            let url = try Self.location(store)
            if FileManager.default.fileExists(atPath:url.path) {
                let raw = try Data(contentsOf:url)
                let decoded = try JSONDecoder().decode(MemoCollection.self,from:raw)
                guard decoded.valid else { throw MemoIssue.invalid }
                book = decoded
                snapshot = raw
            }
            file = url
            ready = true
        } catch { status = "无法读取本机备忘，已暂停写入。请解锁手机后重试。" }
    }

    private func commit(_ next: MemoCollection, _ store: LocalStore) throws {
        guard ready, next.valid, let file, owner == store.spaceID else { throw MemoIssue.stale }
        let previous = FileManager.default.fileExists(atPath:file.path) ? try Data(contentsOf:file) : nil
        guard previous == snapshot else { throw MemoIssue.stale }
        let raw = try JSONEncoder().encode(next)
        try raw.write(to:file,options:[.atomic,.completeFileProtection])
        snapshot = raw
        book = next
    }

    func save(_ note: StudyMemo, in store: LocalStore) -> StudyMemo? {
        guard !busy, ready, owner == store.spaceID else { return nil }
        var n = note
        var updated = book
        n.touch(Int(Date().timeIntervalSince1970 * 1000))
        guard n.valid else { status = "请填写正文，最长 12000 个字符。"; return nil }
        updated.list.removeAll { $0.id == n.id }
        updated.list.insert(n,at:0)
        do {
            try commit(updated,store)
            status = "已保存在本机"
            return n
        } catch MemoIssue.stale {
            status = "其他页面已更新备忘。请先复制草稿，再重新进入。"
        } catch { status = "写入失败，请保留草稿并检查本机空间。" }
        return nil
    }

    func sync(_ store: LocalStore, with engine: SyncEngine) async {
        guard ready, !busy, owner == store.spaceID, owner == engine.currentSpace else { return }
        let gen = generation
        busy = true
        defer { if generation == gen { busy = false } }
        let current: @MainActor () -> Bool = { [weak self] in
            !Task.isCancelled && self?.generation == gen && self?.owner == store.spaceID && store.spaceID == engine.currentSpace
        }
        guard let client = await engine.activeClient(), current(), LocalStore.accountSpace(client.user) == owner else {
            if current() { status = "先连接主站并登录同一账号。" }
            return
        }
        let pass = E2EEKeychain.load(user:client.user)
        guard !pass.isEmpty else { status = "请在账号与同步中验证同步密钥。"; return }
        do {
            let rows: [HandoffPacket] = try await E2EEVaultClient.syncNamespace("handoff_v2",localItems:[],
                client:client,passphrase:pass,stillCurrent:current)
            guard current() else { return }
            var next = book
            let copies = try next.merge(rows,now:Int(Date().timeIntervalSince1970 * 1000))
            let dirty = next.pending
            guard Set(rows.map(\.id) + dirty.map(\.id)).count <= 500 else { throw MemoIssue.capacity }
            try commit(next,store)
            for offset in stride(from:0,to:dirty.count,by:16) {
                let batch = dirty.dropFirst(offset).prefix(16)
                let packets = try batch.map { try $0.packet() }
                let ack = try await E2EEVaultClient.syncNamespace("handoff_v2",localItems:packets,
                    client:client,passphrase:pass,stillCurrent:current)
                guard current() else { return }
                for n in batch {
                    guard let row = ack.first(where: { $0.id == n.id }), try StudyMemo.decode(row) == n else {
                        throw MemoIssue.invalid
                    }
                    next.synced[n.id] = n.modified
                }
                try commit(next,store)
            }
            status = copies == 0 ? "加密同步完成 · \(book.list.count) 条" : "已保留 \(copies) 条冲突副本"
        } catch MemoIssue.capacity { status = "云端空间不足，已保留本机备忘。" }
        catch MemoIssue.stale { status = "本机有更新，请重新进入后再同步。" }
        catch { if current() { status = "同步未完成。请检查网络与同步设置，稍后重试。" } }
    }
}

// The lock screen receives no memo content. Cancel alarms on account change,
// event completion, deletion or a change to the scheduled time.
@MainActor
enum MemoAlarms {
    private static var owner = ""
    private static var sequence = 0
    private static let prefix = "memo.local."
    static func refresh(_ store: LocalStore, request: Bool = false) {
        let space = store.spaceID
        owner = space
        sequence += 1
        let gen = sequence
        Task { @MainActor in
            let center = UNUserNotificationCenter.current()
            if request { _ = try? await center.requestAuthorization(options:[.alert,.sound]) }
            let items = await center.pendingNotificationRequests()
            guard gen == sequence, owner == space, space == store.spaceID else { return }
            let scheduled = CalendarData.load(store).filter {
                !$0.done && !$0.allDay && $0.start > Date() && [2,3].contains($0.memoLevel ?? 0)
            }.prefix(16)
            let ids = Set(scheduled.map { prefix + store.spaceFileToken + "." + $0.id })
            center.removePendingNotificationRequests(withIdentifiers:items.map(\.identifier).filter {
                $0.hasPrefix(prefix) && !ids.contains($0)
            })
            for event in scheduled {
                guard gen == sequence, space == store.spaceID else { return }
                let level = event.memoLevel ?? 2
                let rules = DeviceRelay.shared.data.box.rules
                let id = prefix + store.spaceFileToken + "." + event.id
                guard rules.enabled[level-1], !rules.quiet(EventDate.timeKey(event.start)) else {
                    center.removePendingNotificationRequests(withIdentifiers:[id])
                    continue
                }
                let content = UNMutableNotificationContent()
                content.title = "备忘提醒"
                content.body = "打开 Today OS 日历查看"
                if !rules.muted[level-1] && rules.volume > 0 {
                    let name = level == 2 ? "L2_gentle_chime.wav" : "L3_focus_bell.wav"
                    content.sound = UNNotificationSound(named:UNNotificationSoundName(rawValue:name))
                }
                let timer = UNTimeIntervalNotificationTrigger(timeInterval:max(1,event.start.timeIntervalSinceNow),repeats:false)
                try? await center.add(UNNotificationRequest(identifier:id,content:content,trigger:timer))
                if space != store.spaceID { center.removePendingNotificationRequests(withIdentifiers:[id]) }
            }
        }
    }
}
