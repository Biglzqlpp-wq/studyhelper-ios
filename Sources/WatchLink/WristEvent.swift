import Foundation

struct WristPacket: Codable {
    let id: String
    let packet: String
}

struct WristReply: Decodable {
    var id: String?
    var pub: String?
    var code: String?
    var device: String?
    var ready: Bool?
    var ttl: Int?
    var queue: [WristPacket]?
}

enum WristResult: Decodable {
    case grade(Int)
    case answer(String)
    init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if let n = try? c.decode(Int.self) { self = .grade(n) }
        else { self = .answer(try c.decode(String.self)) }
    }
}
struct WristEvent: Decodable {
    let id, day, type: String
    let at: Int
    var start, finish, minutes, cents, energy: Int?
    var task, ref, stage, kind, text, mood, card, front, subject: String?
    var result: WristResult?

    static func dayKey(_ date: Date) -> String {
        let c = Calendar(identifier: .gregorian).dateComponents([.year,.month,.day], from:date)
        return String(format:"%04d-%02d-%02d",c.year ?? 0,c.month ?? 0,c.day ?? 0)
    }
    static func uuid(_ id: String) -> String? {
        guard id.utf8.count == 32, id.allSatisfy({$0.isHexDigit}),id.lowercased()==id else { return nil }
        var s = id
        for p in [20,16,12,8] { s.insert("-",at:s.index(s.startIndex,offsetBy:p)) }
        return UUID(uuidString:s)?.uuidString.lowercased()
    }
    func valid(id expected: String, now: Int) -> Bool {
        guard id == expected, Self.uuid(id) != nil, at > 0, at<=now+300000, day.count==10,
              day.range(of:"^[0-9]{4}-[0-9]{2}-[0-9]{2}$",options:.regularExpression) != nil else { return false }
        switch type {
        case "note": return !(text ?? "").trimmingCharacters(in:.whitespacesAndNewlines).isEmpty && (text?.utf16.count ?? 0)<=420
        case "read": return !(ref ?? "").isEmpty
        case "water": return true
        case "mood": return (1...5).contains(energy ?? 0) && ["轻松","平静","疲惫","紧绷"].contains(mood ?? "")
        case "spend": return (1...999999).contains(cents ?? 0) && ["食堂","打印","交通","其他"].contains(kind ?? "")
        case "done": return task?.hasPrefix("plan:")==true
        case "retry": return transition != nil && ref != nil
        case "flash":
            guard case .grade(let n)? = result, (0...2).contains(n) else { return false }
            return (1...128).contains(card?.utf16.count ?? 0) && (1...200).contains(front?.utf16.count ?? 0)
        case "focus":
            guard let a=start,let b=finish,let m=minutes,[15,20,25,40].contains(m),a>=now-90*86_400_000,
                  b<=now+60000,b>a,b-a==60000*m else { return false }
            return Self.dayKey(Date(timeIntervalSince1970:Double(b-1)/1000))==day
        default: return false
        }
    }
    var split: [String:Int] {
        guard var t=start,let end=finish,t>0,t<end,end-t<=2400000 else {return [:]}
        var map=[String:Int]()
        let cal=Calendar(identifier:.gregorian)
        while t<end {
            let d=Date(timeIntervalSince1970:Double(t)/1000)
            guard let next=cal.date(byAdding:.day,value:1,to:cal.startOfDay(for:d)) else {return [:]}
            let stop=min(Int((next.timeIntervalSince1970*1000).rounded()),end)
            guard stop>t else {return [:]}
            map[Self.dayKey(d),default:0]+=stop-t
            t=stop
        }
        return map
    }
    var transition: (state:String,days:Int)? {
        guard case .answer(let s)?=result,let stage,["D1","D3","D7"].contains(stage) else {return nil}
        if s=="stuck" {return ("INCORRECT",1)}
        guard s=="ok" else {return nil}
        switch stage {
        case "D1": return ("INDEPENDENT_RETRY",2)
        case "D3": return ("VARIANT_PASSED",4)
        default: return ("DELAYED_REVIEW_PASSED",0)
        }
    }
}

// 只撤回本机按钮生成的记录，手表重传依旧按原始事件 ID 去重。
enum CampusWater {
    static func key(_ space: String, _ day: String) -> String {
        "wrist5." + space + ".water." + day
    }
    static func list(_ key: String, in defaults: UserDefaults = .standard) -> [String]? {
        if defaults.object(forKey:key) == nil { return [] }
        return defaults.stringArray(forKey:key)
    }
    @discardableResult
    static func record(_ id: String?, key: String, in defaults: UserDefaults = .standard) -> Bool {
        guard var ids = list(key, in:defaults) else { return false }
        if let id {
            if ids.contains(id) { return true }
            ids.append(id)
        } else {
            guard let i = ids.lastIndex(where:{ $0.hasPrefix("ios.") }) else { return false }
            ids.remove(at:i)
        }
        defaults.set(ids,forKey:key)
        return defaults.stringArray(forKey:key) == ids
    }
}
