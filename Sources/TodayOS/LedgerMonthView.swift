import SwiftUI
import UserNotifications

struct MonthSpending {
    struct Group: Identifiable {
        let id: String
        let cents: Int
        let start: Double
        let end: Double
    }
    let days: [Int]
    let groups: [Group]
    let total: Int

    init(rows:[LedgerRowItem], now:Date = Date()) {
        let calendar = Calendar(identifier:.gregorian)
        let keys = (-29...0).compactMap { delta in calendar.date(byAdding:.day,value:delta,to:now).map { TaskDate.dayKey(for:$0) } }
        let valid = Set(keys)
        var daily: [String:Int] = [:]
        var cats: [String:Int] = [:]
        for r in rows where r.kind == "out" && valid.contains(r.day) {
            daily[r.day,default:0] += r.amount
            cats[r.category,default:0] += r.amount
        }
        days = keys.map { daily[$0] ?? 0 }
        let amount = daily.values.reduce(0,+)
        total = amount
        var running = 0
        var result: [Group] = []
        let sorted = cats.keys.sorted { a,b in
            let x = cats[a] ?? 0, y = cats[b] ?? 0
            return x == y ? a < b : x > y
        }
        for key in sorted where amount > 0 {
            let value = cats[key] ?? 0
            let previous = running
            running += value
            result.append(Group(id:key,cents:value,start:Double(previous)/Double(amount),end:Double(running)/Double(amount)))
        }
        groups = result
    }
}

struct LedgerMonthView: View {
    let rows: [LedgerRowItem]
    private let colors: [Color] = [.blue,.teal,.orange,.purple,.pink,.indigo,.brown]
    var body: some View {
        let report = MonthSpending(rows:rows)
        let peak = max(1, report.days.max() ?? 1)
        DSCard(padding:DS.Layout.gutter) {
            VStack(alignment:.leading,spacing:DS.Spacing.md) {
                HStack {
                    Text("近 30 天支出").font(.subheadline.bold())
                    Spacer()
                    Text(PersonalLedgerSummaryStore.formatYuan(report.total)).monospacedDigit()
                }
                HStack(spacing:DS.Layout.section) {
                    ZStack {
                        Circle().stroke(.secondary.opacity(0.15),lineWidth:12)
                        ForEach(report.groups.indices,id:\.self) { i in
                            let g = report.groups[i]
                            Circle().trim(from:CGFloat(g.start),to:CGFloat(g.end))
                                .stroke(colors[i % colors.count],lineWidth:12).rotationEffect(.degrees(-90))
                        }
                    }.frame(width:84,height:84).padding(DS.Spacing.sm)
                    VStack(alignment:.leading,spacing:DS.Spacing.xs) {
                        if report.groups.isEmpty { Text("暂无支出") }
                        ForEach(report.groups.indices.prefix(6),id:\.self) { i in
                            let g = report.groups[i]
                            HStack {
                                Circle().fill(colors[i % colors.count]).frame(width:7,height:7)
                                Text(g.id).lineLimit(1)
                                Spacer()
                                Text((g.end-g.start).formatted(.percent.precision(.fractionLength(0))))
                            }
                        }
                    }.font(.caption)
                }
                HStack(alignment:.bottom,spacing:DS.Spacing.xxs) {
                    ForEach(report.days.indices,id:\.self) { i in
                        let cost = report.days[i]
                        RoundedRectangle(cornerRadius:DS.Layout.marker)
                            .fill(DS.Palette.cold.opacity(cost == 0 ? 0.16 : 0.95))
                            .frame(height:max(2,74 * CGFloat(cost) / CGFloat(peak)))
                            .accessibilityLabel("\(29-i) 天前支出 "+PersonalLedgerSummaryStore.formatYuan(cost))
                    }
                }.frame(height:76,alignment:.bottom)
                HStack {
                    Text("29 天前")
                    Spacer()
                    Text("今天")
                }.font(.caption).foregroundStyle(.secondary)
            }
        }
    }
}

@MainActor
enum SchoolBudgetNotice {
    private static let prefix = "todayos.budget."
    private static var space = ""
    private static var generation = 0
    private static var pending = Set<String>()

    static func activate(_ owner:String) {
        guard space != owner else { return }
        generation += 1
        let gen = generation
        space = owner
        pending.removeAll()
        let accountPrefix = prefix + owner + "."
        Task { @MainActor in
            let center = UNUserNotificationCenter.current()
            let old = await center.pendingNotificationRequests()
            let delivered = await center.deliveredNotifications()
            guard gen == generation else { return }
            func stale(_ id:String) -> Bool {
                id.hasPrefix(prefix) && !id.hasPrefix(accountPrefix)
            }
            center.removePendingNotificationRequests(withIdentifiers:old.map(\.identifier).filter(stale))
            center.removeDeliveredNotifications(withIdentifiers:delivered.map(\.request.identifier).filter(stale))
        }
    }

    static func check(_ ledger: PersonalLedgerSummaryStore, owner:String) {
        guard owner == space, ledger.monthlyBudgetCents > 0, ledger.monthOutCents > ledger.monthlyBudgetCents else { return }
        let rules = DeviceRelay.shared.data.box.rules
        let month = String(TaskDate.dayKey(for:Date()).prefix(7))
        let flag = "ledger.l2." + owner + "." + month
        let defaults = UserDefaults.standard
        guard !defaults.bool(forKey:flag), rules.enabled[1], !rules.quiet(EventDate.timeKey(Date())),
              pending.insert(flag).inserted else { return }
        let gen = generation
        let id = prefix + owner + "." + month
        Task { @MainActor in
            defer { if generation == gen { pending.remove(flag) } }
            let center = UNUserNotificationCenter.current()
            let settings = await center.notificationSettings()
            guard generation == gen, owner == space, ledger.monthlyBudgetCents > 0,
                  ledger.monthOutCents > ledger.monthlyBudgetCents,
                  [.authorized,.provisional,.ephemeral].contains(settings.authorizationStatus) else { return }
            let note = UNMutableNotificationContent()
            note.title = "本月支出已超预算"
            note.body = "打开记账本核对分类与可用金额。"
            if !rules.muted[1] && rules.volume > 0 {
                note.sound = UNNotificationSound(named:UNNotificationSoundName(rawValue:"L2_gentle_chime.wav"))
            }
            do {
                try await center.add(UNNotificationRequest(identifier:id,content:note,trigger:nil))
                guard generation == gen else {
                    center.removeDeliveredNotifications(withIdentifiers:[id])
                    center.removePendingNotificationRequests(withIdentifiers:[id])
                    return
                }
                defaults.set(true,forKey:flag)
            } catch { return }
        }
    }
}
