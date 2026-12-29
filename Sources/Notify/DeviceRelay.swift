import SwiftUI
import UserNotifications

@MainActor
final class DeviceRelay: ObservableObject {
    static let shared = DeviceRelay()
    @Published private(set) var data = RelayInbox()
    @Published private(set) var status = ""
    @Published private(set) var busy = false
    @Published var presented = false
    private var space = ""
    private var generation = 0
    private var revision = 0
    private var readable = true
    private weak var syncEngine: SyncEngine?
    private weak var local: LocalStore?
    private var key: String { "todayos.relay.1." + space }
    private var now: Int { Int(Date().timeIntervalSince1970 * 1000) }
    static let prefix = "todayos.relay."
    private let center = UNUserNotificationCenter.current()
    private var scheduledKey: String { "relay.pending." + space }
    private var scheduled: [String] { UserDefaults.standard.stringArray(forKey: scheduledKey) ?? [] }

    func ownsInbox(for owner:String) -> Bool {
        readable && !owner.isEmpty && owner != LocalStore.anonymousSpace && owner == space && local?.spaceID == owner
    }

    func activate(_ store: LocalStore, sync: SyncEngine) {
        syncEngine = sync
        local = store
        guard space != store.spaceID else { return }
        if !space.isEmpty { clearSystem() }
        generation += 1
        space = store.spaceID
        busy = false
        presented = false
        status = ""
        data = RelayInbox()
        readable = true
        if let raw = UserDefaults.standard.data(forKey:key) {
            if let saved = try? JSONDecoder().decode(RelayInbox.self,from:raw), saved.box.valid, saved.inbox.allSatisfy(\.valid) {
                data = saved
            } else {
                readable = false
                status = "消息存储不可读，已暂停写入。"
            }
        }
    }

    private func clearSystem() {
        let all = scheduled + data.inbox.map { Self.prefix + $0.id }
        center.removePendingNotificationRequests(withIdentifiers: all)
        center.removeDeliveredNotifications(withIdentifiers: all)
        UserDefaults.standard.removeObject(forKey:scheduledKey)
    }
    private func save(_ dirty: Bool = false) {
        guard readable, local?.spaceID == space else { return }
        if dirty { revision += 1; data.dirty = true }
        if let raw = try? JSONEncoder().encode(data) { UserDefaults.standard.set(raw,forKey:key) }
    }

    func enable(_ enabled: Bool) {
        guard readable, local?.spaceID == space, space != LocalStore.anonymousSpace else {
            status = "请先登录学习账号。"
            return
        }
        generation += 1
        busy = false
        data.active = enabled
        save(true)
        if !enabled { clearSystem(); status = "已暂停同步"; return }
        Task {
            let granted = (try? await center.requestAuthorization(options:[.alert,.sound,.badge])) == true
            await refresh()
            if !granted && data.active { status = "系统通知未开启，消息可在此查看。" }
        }
    }
    func edit(_ rule: RelayRules) {
        guard rule.valid, readable else { return }
        data.box.rules = rule
        data.box.rules.modified = now
        if let store = local { MemoAlarms.refresh(store) }
        save(true)
    }
    @discardableResult
    func send(_ title: String, text: String, level: Int, route: String) -> Bool {
        guard data.active, local?.spaceID == space, readable else { status = "请先开启双端消息。"; return false }
        guard data.pending.count < 40 else { status = "请先刷新并发送积压的消息。"; return false }
        let msg = RelayMessage(id:"ios."+UUID().uuidString.lowercased(),title:title.trimmingCharacters(in:.whitespacesAndNewlines),body:text,level:level,route:route,at:now)
        guard msg.valid else { status = "请填写标题，标题最多 80 字，正文最多 600 字。"; return false }
        data.pending.insert(msg.id)
        let all = [msg] + data.box.messages
        data.box.messages = Array((all.filter { data.pending.contains($0.id) } + all.filter { !data.pending.contains($0.id) }).prefix(40))
        status = "已排队"
        save(true)
        Task { await refresh() }
        return true
    }
    func read(_ id: String) {
        guard local?.spaceID == space else { return }
        data.acknowledge(id, at: now)
        center.removeDeliveredNotifications(withIdentifiers:[Self.prefix+id])
        save(true)
        Task { await refresh() }
    }
    func receiveTap(_ id: String) {
        guard data.active, local?.spaceID == space, let message = data.inbox.first(where:{$0.id == id}) else { return }
        read(id)
        switch message.route {
        case "dict": AppRouter.shared.present(.dictation)
        case "mistake": AppRouter.shared.present(.mistakes)
        case "inbox": AppRouter.shared.present(.inbox)
        default: presented = true
        }
    }

    private func systemRequest(_ item: RelayMessage, scheduled date: Date? = nil) async {
        let rules = data.box.rules
        guard data.active, item.valid, rules.enabled[item.level-1], item.level > 1, data.box.seen[item.id] == nil else { return }
        let when = date ?? Date()
        let hh = Calendar.current.component(.hour, from:when), mm = Calendar.current.component(.minute, from:when)
        if rules.quiet(String(format:"%02d:%02d",hh,mm)) { return }
        let content = UNMutableNotificationContent()
        content.title = date == nil ? "电脑有一条新消息" : "电脑日程即将开始"
        content.body = "打开 Today OS 查看详情"
        content.threadIdentifier = "devices"
        content.interruptionLevel = .active
        if !rules.muted[item.level-1] && rules.volume > 0 {
            let file = ["","L2_gentle_chime.wav","L3_focus_bell.wav","L4_urgent_pulse.wav"][item.level-1]
            content.sound = UNNotificationSound(named: UNNotificationSoundName(rawValue:file))
        }
        let trigger = date.map { UNTimeIntervalNotificationTrigger(timeInterval:max(1,$0.timeIntervalSinceNow),repeats:false) }
        let id = Self.prefix + item.id, gen = generation
        try? await center.add(UNNotificationRequest(identifier:id,content:content,trigger:trigger))
        if gen != generation {
            center.removePendingNotificationRequests(withIdentifiers:[id])
            center.removeDeliveredNotifications(withIdentifiers:[id])
        }
    }

    private func unpack(_ packets: [HandoffPacket], _ source: String) throws -> RelayEnvelope? {
        guard let pkt = packets.first(where:{$0.id=="notice."+source+".v1"}) else { return nil }
        let box = try JSONDecoder().decode(RelayEnvelope.self,from:Data(pkt.payload.utf8))
        guard pkt.kind == "notice_v1", pkt.sourceDevice == source, box.valid else { throw E2EEError.serverMessage("消息格式不匹配") }
        return box
    }
    private func alarms(_ store: LocalStore) -> [RelayMessage] {
        let at = Date()
        return CalendarData.load(store).filter {
            !$0.done && !$0.allDay && $0.memoLevel != 0 && $0.start > at && $0.start.timeIntervalSince(at) < 14 * 86400
        }.sorted { $0.start < $1.start }.prefix(24).map {
            let sec = Int($0.start.timeIntervalSince1970)
            let code = String($0.id.filter { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-") }.prefix(64))
            return RelayMessage(id:"ioscal.\(code).\(sec)",title:"日程即将开始",body:String($0.title.prefix(120))+" · "+$0.timeText,level:$0.memoLevel ?? 3,route:"calendar",at:(sec-($0.memoLevel == nil ? 600 : 0))*1000)
        }
    }
    func refresh() async {
        guard readable, !busy, data.active, let sync = syncEngine, let store = local,
              space == store.spaceID, space == sync.currentSpace else { return }
        let gen = generation
        busy = true
        defer { if gen == generation { busy = false } }
        let current: @MainActor () -> Bool = { [weak self] in
            !Task.isCancelled && self?.generation == gen && self?.data.active == true && self?.space == sync.currentSpace && store.spaceID == sync.currentSpace
        }
        guard let client = await sync.activeClient(),current(),LocalStore.accountSpace(client.user)==space else {
            if current() { status = "请在两端登录同一账号。" }; return
        }
        let pass = E2EEKeychain.load(user:client.user)
        guard !pass.isEmpty else { status = "请先在账号与同步中验证同步密钥。"; return }
        do {
            let rows: [HandoffPacket] = try await E2EEVaultClient.syncNamespace("handoff_v2",localItems:[],client:client,passphrase:pass,stillCurrent:current)
            guard current() else { return }
            let remote = try unpack(rows,"windows")
            let fresh = data.merge(try unpack(rows,"ios"),remote,at:now)
            let calendar = alarms(store)
            if data.box.alarms != calendar { data.box.alarms = calendar; save(true) }
            save()
            if let newest = fresh.max(by:{$0.at<$1.at}), now-newest.at < 43_200_000 { await systemRequest(newest) }
            guard current() else { return }
            let alarms = (remote?.alarms ?? []).filter { $0.at > now && data.box.seen[$0.id] == nil }
            let prior = scheduled
            let planned = Array(alarms.sorted { $0.at < $1.at }.prefix(12))
            data.inbox.removeAll { $0.id.hasPrefix("cal.") && $0.at>now && !planned.contains($0) }
            data.inbox = RelayMessage.recent(planned+data.inbox,max:80)
            center.removePendingNotificationRequests(withIdentifiers:prior)
            UserDefaults.standard.set(planned.map{Self.prefix+$0.id},forKey:scheduledKey)
            for msg in planned {
                guard current() else { return }
                await systemRequest(msg,scheduled:Date(timeIntervalSince1970:Double(msg.at)/1000))
            }
            guard current() else { return }
            save()
            if data.dirty || !data.pending.isEmpty {
                let rev = revision
                let iso = ISO8601DateFormatter()
                iso.formatOptions = [.withInternetDateTime,.withFractionalSeconds]
                let raw = try JSONEncoder().encode(data.box)
                let packet = HandoffPacket(id:"notice.ios.v1",sourceDevice:"ios",kind:"notice_v1",title:"通知",payload:String(decoding:raw,as:UTF8.self),progress:0,updatedAt:iso.string(from:Date()))
                let merged = try await E2EEVaultClient.syncNamespace("handoff_v2",localItems:[packet],client:client,passphrase:pass,stillCurrent:current)
                guard current(), let result = try unpack(merged,"ios") else { return }
                data.pending.subtract(result.messages.map(\.id))
                if rev == revision { data.dirty = false }
                save()
            }
            status = "上次同步 " + Date().formatted(date:.omitted,time:.shortened)
        } catch {
            if current() { status = "消息已留在本机。请检查网络与同步设置，稍后刷新。" }
        }
    }
}

struct DeviceRelayPage: View {
    @ObservedObject var relay = DeviceRelay.shared
    @EnvironmentObject private var store: LocalStore
    @EnvironmentObject private var sync: SyncEngine
    @Environment(\.dismiss) private var dismiss
    @State private var title = ""
    @State private var detail = ""
    @State private var level = 2
    @State private var target = "inbox"
    private let levels = ["静默","温和","重点","紧急"]

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Toggle("同步双端消息、提醒和日程闹钟",isOn: Binding(get: {relay.data.active},set:relay.enable))
                    if !relay.status.isEmpty { Text(relay.status).font(.footnote).foregroundStyle(.secondary) }
                } footer: {
                    Text("前台定时接收，后台取决于系统刷新。两端需使用同一账号并开启加密同步。")
                }
                WristPairSection()
                if relay.data.active {
                    Section("发到 Windows") {
                        TextField("标题",text:$title)
                        TextField("补充内容",text:$detail,axis:.vertical).lineLimit(1...4)
                        Picker("打开",selection:$target) {
                            Text("备忘录").tag("inbox")
                            Text("今日计划").tag("plan")
                            Text("自习").tag("night")
                            Text("日历").tag("calendar")
                            Text("作文工坊").tag("essay")
                            Text("错题本").tag("mistake")
                            Text("地理地图").tag("geo3d")
                        }
                        Picker("级别",selection:$level) {
                            ForEach(1...4,id:\.self) { i in Text(levels[i-1]).tag(i) }
                        }.pickerStyle(.segmented)
                        Button("推给电脑",systemImage:"paperplane.fill") {
                            if relay.send(title,text:detail,level:level,route:target) { title = ""; detail = "" }
                        }.disabled(title.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty)
                    }
                    if !relay.data.inbox.isEmpty {
                        Section("来自电脑") {
                            ForEach(relay.data.inbox) { message in
                                NavigationLink {
                                    RelayDestination(route:message.route).onAppear { relay.read(message.id) }
                                } label: { summary(message, state:relay.data.box.seen[message.id] == nil ? "未读":"已读") }
                            }
                        }
                    }
                    if !relay.data.box.messages.isEmpty {
                        Section("已发送") {
                            ForEach(relay.data.box.messages) { message in
                                summary(message,state:relay.data.pending.contains(message.id) ? "待同步" : (relay.data.peerRead[message.id] == nil ? "已同步":"电脑已读"))
                            }
                        }
                    }
                    Section("提醒偏好") {
                        ForEach(0..<4,id:\.self) { i in
                            HStack {
                                Toggle("L\(i+1) "+levels[i],isOn:flag(i,false))
                                if i > 0 { Toggle("静音",isOn:flag(i,true)).fixedSize() }
                            }
                        }
                        DatePicker("免打扰开始",selection:time(true),displayedComponents:.hourAndMinute)
                        DatePicker("结束",selection:time(false),displayedComponents:.hourAndMinute)
                        Text("手机音量由系统控制。免打扰开始和结束设为同一时间可关闭免打扰。").font(.footnote).foregroundStyle(.secondary)
                    }
                }
            }
            .navigationTitle("双端消息")
            .toolbar {
                ToolbarItem(placement:.confirmationAction) { Button("完成"){ dismiss() } }
                ToolbarItem(placement:.cancellationAction) {
                    Button("刷新",systemImage:"arrow.clockwise") { Task { await relay.refresh() } }
                        .disabled(relay.busy || !relay.data.active)
                }
            }
            .onAppear { relay.activate(store,sync:sync) }
            .onDisappear { Task { await relay.refresh() } }
        }
    }

    private func summary(_ message:RelayMessage, state:String) -> some View {
        VStack(alignment:.leading,spacing:DS.Spacing.tight) {
            Text("L\(message.level) · "+state+" · "+Date(timeIntervalSince1970:Double(message.at)/1000).formatted(date:.abbreviated,time:.shortened))
                .font(.caption).foregroundStyle(.secondary)
            Text(message.title).font(.headline)
            if !message.body.isEmpty { Text(message.body).font(.subheadline) }
        }
    }
    private func flag(_ i:Int,_ mute:Bool) -> Binding<Bool> {
        Binding(get:{ mute ? relay.data.box.rules.muted[i] : relay.data.box.rules.enabled[i] },set:{ value in
            var r = relay.data.box.rules
            if mute { r.muted[i] = value } else { r.enabled[i] = value }
            relay.edit(r)
        })
    }
    private func time(_ start:Bool) -> Binding<Date> {
        Binding(get:{
            let rule = relay.data.box.rules
            let parts = (start ? rule.from : rule.to).split(separator:":").compactMap { Int($0) }
            guard parts.count == 2, (0...23).contains(parts[0]), (0...59).contains(parts[1]) else { return Date() }
            return Calendar.current.date(bySettingHour:parts[0],minute:parts[1],second:0,of:Date()) ?? Date()
        },set:{ value in
            var rule = relay.data.box.rules
            let text = String(format:"%02d:%02d",Calendar.current.component(.hour,from:value),Calendar.current.component(.minute,from:value))
            if start {rule.from = text} else {rule.to = text}
            relay.edit(rule)
        })
    }
}

private struct RelayDestination: View {
    let route: String
    @ViewBuilder var body: some View {
        switch route {
        case "calendar": CalendarPage()
        case "geo3d": GeoMapPage()
        case "timer","night": FocusView()
        case "mistake": MistakeBookPage()
        case "dict": DictationPage()
        case "essay": EssayPage()
        case "inbox": MemoPage()
        case "ledger": PersonalLedgerPage()
        case "plan": PlanPage()
        default: WeekendBoardPage()
        }
    }
}


/// Settings can itself be presented as a sheet. Present inside that hierarchy
/// and use the same privacy protection as notifications opened from the root.
struct ProtectedDeviceMessages: View {
    @ObservedObject private var privacy = PrivacyLockManager.shared
    @EnvironmentObject private var store: LocalStore
    var body: some View {
        ZStack {
            DeviceRelayPage().id(store.spaceID)
                .opacity(privacy.enabled && privacy.shieldVisible ? 0 : 1)
                .accessibilityHidden(privacy.enabled && privacy.shieldVisible)
            if privacy.enabled && privacy.shieldVisible { PrivacyShieldView() }
        }
        .privacySensitive(privacy.enabled)
        .studyToneColorScheme()
    }
}
