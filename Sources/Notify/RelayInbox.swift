import Foundation

/// The encrypted handoff collection contains one bounded outgoing mailbox per platform.
/// Message and receipt times are Unix milliseconds. The packet itself uses UTC ISO 8601.
struct RelayMessage: Codable, Equatable, Identifiable {
    let id: String
    let title: String
    let body: String
    let level: Int
    let route: String
    let at: Int
    static let routes = ["home","ledger","night","plan","timer","calendar","mistake","inbox","sprint","handoff","essay","dict","geo3d"]
    var valid: Bool {
        !title.isEmpty && title.utf16.count <= 80 && body.utf16.count <= 600 &&
        (1...4).contains(level) && Self.routes.contains(route) && (0...9_000_000_000_000).contains(at) &&
        id.range(of: "^[A-Za-z0-9.:_-]{1,124}$", options: .regularExpression) != nil
    }
    static func recent(_ list: [Self], max: Int) -> [Self] {
        var seen = Set<String>()
        return Array(list.sorted { $0.at > $1.at }.filter { $0.valid && seen.insert($0.id).inserted }.prefix(max))
    }
}

struct RelayRules: Codable, Equatable {
    var enabled = [true,true,true,true]
    var muted = [true,false,false,false]
    var volume = 45
    var from = "23:30"
    var to = "06:30"
    var modified = 0
    var valid: Bool {
        enabled.count == 4 && muted.count == 4 && (0...100).contains(volume) &&
        [from,to].allSatisfy { $0.range(of: "^([01][0-9]|2[0-3]):[0-5][0-9]$", options: .regularExpression) != nil }
    }
    func quiet(_ time: String) -> Bool {
        if from == to { return false }
        return from < to ? (time >= from && time < to) : (time >= from || time < to)
    }
}

struct RelayEnvelope: Codable, Equatable {
    var version = 1
    var rules = RelayRules()
    var messages: [RelayMessage] = []
    var alarms: [RelayMessage] = []
    var seen: [String:Int] = [:]
    var valid: Bool {
        version == 1 && rules.valid && messages.count <= 80 && alarms.count <= 80 &&
        seen.count <= 180 && (messages + alarms).allSatisfy(\.valid)
    }
}

struct RelayInbox: Codable {
    var active = false
    var box = RelayEnvelope()
    var inbox: [RelayMessage] = []
    var peerRead: [String:Int] = [:]
    var pending = Set<String>()
    var dirty = false
    var unread: Int { inbox.filter { box.seen[$0.id] == nil }.count }

    mutating func acknowledge(_ id: String, at: Int) {
        box.seen[id] = at
        box.seen = Dictionary(uniqueKeysWithValues: box.seen.sorted { $0.value > $1.value }.prefix(150).map { ($0.key,$0.value) })
        dirty = true
    }
    mutating func merge(_ mine: RelayEnvelope?, _ other: RelayEnvelope?, at: Int) -> [RelayMessage] {
        if let local = mine {
            pending.subtract(local.messages.map(\.id))
            let all = RelayMessage.recent(box.messages + local.messages,max:80)
            box.messages = Array((all.filter { pending.contains($0.id) } + all.filter { !pending.contains($0.id) }).prefix(40))
            box.seen.merge(local.seen,uniquingKeysWith:max)
            box.seen = Dictionary(uniqueKeysWithValues: box.seen.sorted { $0.value > $1.value }.prefix(150).map { ($0.key,$0.value) })
            if local.rules.modified > box.rules.modified { box.rules = local.rules }
        }
        guard let remote = other else { return [] }
        if remote.rules.modified > box.rules.modified { box.rules = remote.rules }
        peerRead = remote.seen
        let ids = Set(inbox.map(\.id))
        let fresh = remote.messages.filter { !ids.contains($0.id) && box.seen[$0.id] == nil && $0.at >= at - 14*86_400_000 }
        inbox = RelayMessage.recent(fresh + inbox,max:80)
        return fresh
    }
}
