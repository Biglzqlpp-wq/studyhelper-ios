import Foundation
import SwiftUI
import UIKit

enum GeminiPetPose: String, CaseIterable, Identifiable {
    case idle, focus, happy, sleep, cheer, side

    var id: String { rawValue }

    var label: String {
        switch self {
        case .idle: return "待机"
        case .focus: return "专注"
        case .happy: return "开心"
        case .sleep: return "打盹"
        case .cheer: return "加油"
        case .side: return "漫步"
        }
    }
}

struct GeminiPetRecord: E2EESyncable {
    var id: String = "pet_main"
    var schema: Int = 1
    var name: String = "哈基米 · 星轨猫娘"
    var level: Int = 1
    var affection: Int = 0
    var fish: Int = 30
    var mood: Int = 88
    var totalFocusMinutes: Int = 0
    var petCount: Int = 0
    var feedCount: Int = 0
    var dailySignDate: String = ""
    var signStreak: Int = 0
    var pose: String = "idle"
    var updatedAt: String = ISO8601DateFormatter().string(from: Date())
    var updatedAtMs: Int64 = Int64(Date().timeIntervalSince1970 * 1000)
}

@MainActor
final class GeminiPetStore: ObservableObject {
    static let shared = GeminiPetStore()

    static let levelThresholds: [Int] = [0, 60, 150, 280, 460, 700, 1020, 1420, 1920, 2550]
    static let levelTitles: [String] = [
        "初遇星轨", "软萌搭子", "贴心学伴", "默契同桌", "星夜守望",
        "灵感猫娘", "极速提分官", "首席星轨官", "命定羁绊", "永恒星辰伴侣"
    ]
    static let unlockLines: [String] = [
        "Lv.1 喵呜~ 我是你的专属星轨猫娘哈基米，今天也一起加油吧！",
        "Lv.2 摸摸头可以充能哦，怀里的小白猫也在偷偷给你打气！",
        "Lv.3 每次专注学习都会掉小鱼干，我最喜欢看你认真解题的样子啦~",
        "Lv.4 遇到卡壳的题别慌，随时去问 AI 我们一起拆解！",
        "Lv.5 已经一起走过这么多番茄钟啦，你比自己想象的还要厉害！",
        "Lv.6 错题本复盘完奖励你一个超大星光拥抱，喵~",
        "Lv.7 夜晚学习也别熬太晚呀，我会一直守在屏幕角落陪着你。",
        "Lv.8 咱们的默契值已经突破天际，冲刺目标一定稳稳拿下！",
        "Lv.9 不管是电脑独立桌宠还是 iOS 手机端，我都在你身边哦~",
        "Lv.10 永恒星轨契约达成！这颗宇宙里最闪亮的星永远为你亮着~"
    ]
    static let petQuotes: [String] = [
        "喵呜~ 被摸头了好开心，学习效率 +10%！",
        "嘿嘿，怀里的小白猫也在咕噜咕噜响呢~",
        "再摸一下猫耳就要翘上天啦！",
        "星轨充能完毕！今天也要把任务稳稳拿下哦~",
        "别忘喝口水放松一下眼睛呀，我在这里陪你！",
        "专注完成会自动掉小鱼干，喂我吃可以涨超多好感哦！"
    ]

    private let stateKey = "todayos.pet.v1"
    private let visibleKey = "todayos.pet.visible.v1"
    private let collapsedKey = "todayos.pet.collapsed.v1"

    @Published var state: GeminiPetRecord
    @Published var currentPose: GeminiPetPose = .idle
    @Published var bubbleText: String = ""
    @Published var statusNote: String = ""
    @Published var showSheet: Bool = false
    @Published var visible: Bool {
        didSet { UserDefaults.standard.set(visible, forKey: visibleKey) }
    }
    @Published var collapsed: Bool {
        didSet { UserDefaults.standard.set(collapsed, forKey: collapsedKey) }
    }
    @Published var bounceCounter: Int = 0

    private var imageCache: [String: UIImage] = [:]
    private var bubbleTask: Task<Void, Never>?
    private var revertTask: Task<Void, Never>?

    private init() {
        let ud = UserDefaults.standard
        self.visible = ud.object(forKey: visibleKey) as? Bool ?? true
        self.collapsed = ud.bool(forKey: collapsedKey)
        if let data = ud.data(forKey: stateKey),
           let decoded = try? JSONDecoder().decode(GeminiPetRecord.self, from: data) {
            var s = decoded
            s.level = Self.calcLevel(s.affection)
            self.state = s
        } else {
            self.state = GeminiPetRecord()
        }
    }

    static func calcLevel(_ aff: Int) -> Int {
        var lv = 1
        for (i, th) in levelThresholds.enumerated() {
            if aff >= th { lv = i + 1 }
        }
        return lv
    }

    var levelTitle: String {
        let idx = max(0, min(state.level - 1, Self.levelTitles.count - 1))
        return Self.levelTitles[idx]
    }

    var nextThreshold: Int {
        if state.level >= Self.levelThresholds.count {
            return Self.levelThresholds.last ?? 2550
        }
        return Self.levelThresholds[state.level]
    }

    var levelProgress: Double {
        if state.level >= Self.levelThresholds.count { return 1.0 }
        let base = Self.levelThresholds[max(0, state.level - 1)]
        let next = nextThreshold
        return max(0, min(1, Double(state.affection - base) / Double(max(1, next - base))))
    }

    func spriteImage(for name: String) -> UIImage? {
        if let cached = imageCache[name] { return cached }
        let url = Bundle.main.url(forResource: name, withExtension: "png", subdirectory: "Pet")
            ?? Bundle.main.url(forResource: name, withExtension: "png")
        if let url, let img = UIImage(contentsOfFile: url.path) {
            imageCache[name] = img
            return img
        }
        return nil
    }

    func saveLocal() {
        state.level = Self.calcLevel(state.affection)
        if let data = try? JSONEncoder().encode(state) {
            UserDefaults.standard.set(data, forKey: stateKey)
        }
    }

    func say(_ text: String, seconds: Double = 3.8) {
        bubbleText = text
        bubbleTask?.cancel()
        bubbleTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
            guard !Task.isCancelled else { return }
            self?.bubbleText = ""
        }
    }

    func setPose(_ pose: GeminiPetPose, autoRevertSeconds: Double? = nil) {
        currentPose = pose
        revertTask?.cancel()
        if let sec = autoRevertSeconds {
            revertTask = Task { [weak self] in
                try? await Task.sleep(nanoseconds: UInt64(sec * 1_000_000_000))
                guard !Task.isCancelled else { return }
                self?.currentPose = .idle
            }
        }
    }

    private func touchTimestamp() {
        let now = Date()
        state.updatedAtMs = Int64(now.timeIntervalSince1970 * 1000)
        state.updatedAt = ISO8601DateFormatter().string(from: now)
        state.level = Self.calcLevel(state.affection)
    }

    private func todayString() -> String {
        let df = DateFormatter()
        df.dateFormat = "yyyy-MM-dd"
        return df.string(from: Date())
    }

    func pet(sync: SyncEngine? = nil, auth: AuthStore? = nil) {
        DSHaptics.tap()
        let oldLv = state.level
        state.petCount += 1
        state.affection += 5
        state.mood = min(100, state.mood + 6)
        touchTimestamp()
        saveLocal()
        bounceCounter += 1
        setPose(.happy, autoRevertSeconds: 8)
        let quote = Self.petQuotes.randomElement() ?? "喵呜~"
        let note = "好感度 +5，心情 +6"
        statusNote = note
        if state.level > oldLv {
            setPose(.cheer, autoRevertSeconds: 10)
            say("升级啦！Lv.\(state.level) \(levelTitle)\n[\(note)]", seconds: 4.5)
        } else {
            say("\(quote)\n[\(note)]", seconds: 3.8)
        }
        pushActionAsync("pet", extra: nil, sync: sync, auth: auth)
    }

    func feed(sync: SyncEngine? = nil, auth: AuthStore? = nil) {
        DSHaptics.tap()
        guard state.fish >= 10 else {
            let msg = "小鱼干不够啦（需要 10 条），专注学习或签到就能赚哦！"
            statusNote = msg
            say(msg, seconds: 4.0)
            return
        }
        let oldLv = state.level
        state.fish -= 10
        state.feedCount += 1
        state.affection += 25
        state.mood = min(100, state.mood + 18)
        touchTimestamp()
        saveLocal()
        bounceCounter += 1
        setPose(.happy, autoRevertSeconds: 9)
        let note = "消耗 10 小鱼干，好感度 +25，心情 +18"
        statusNote = note
        if state.level > oldLv {
            setPose(.cheer, autoRevertSeconds: 10)
            say("升级啦！Lv.\(state.level) \(levelTitle)\n\(note)", seconds: 4.5)
        } else {
            say("咔嚓咔嚓~ 小鱼干真香！\n\(note)", seconds: 4.0)
        }
        pushActionAsync("feed", extra: nil, sync: sync, auth: auth)
    }

    func signIn(sync: SyncEngine? = nil, auth: AuthStore? = nil) {
        DSHaptics.tap()
        let today = todayString()
        guard state.dailySignDate != today else {
            let msg = "今天已经领过小鱼干啦，明天再来找我吧~"
            statusNote = msg
            say(msg, seconds: 3.6)
            return
        }
        let cal = Calendar.current
        let yesterdayStr: String = {
            let d = cal.date(byAdding: .day, value: -1, to: Date()) ?? Date()
            let df = DateFormatter()
            df.dateFormat = "yyyy-MM-dd"
            return df.string(from: d)
        }()
        state.signStreak = (state.dailySignDate == yesterdayStr) ? (state.signStreak + 1) : 1
        state.dailySignDate = today
        let bonus = 30 + min(20, (state.signStreak - 1) * 5)
        state.fish += bonus
        state.affection += 15
        state.mood = min(100, state.mood + 12)
        touchTimestamp()
        saveLocal()
        bounceCounter += 1
        setPose(.cheer, autoRevertSeconds: 10)
        let note = "连续签到第 \(state.signStreak) 天：小鱼干 +\(bonus)，好感度 +15"
        statusNote = note
        say(note, seconds: 4.4)
        pushActionAsync("signin", extra: nil, sync: sync, auth: auth)
    }

    func rewardFocus(minutes: Int, sync: SyncEngine? = nil, auth: AuthStore? = nil) {
        let m = max(1, min(240, minutes))
        let earnFish = max(5, Int((Double(m) * 0.8).rounded()))
        let earnAff = max(5, Int((Double(m) * 0.6).rounded()))
        state.totalFocusMinutes += m
        state.fish += earnFish
        state.affection += earnAff
        state.mood = min(100, state.mood + 10)
        touchTimestamp()
        saveLocal()
        bounceCounter += 1
        setPose(.cheer, autoRevertSeconds: 10)
        let note = "专注 \(m) 分钟结算：小鱼干 +\(earnFish)，好感度 +\(earnAff)"
        statusNote = note
        say(note, seconds: 4.5)
        pushActionAsync("focus_reward", extra: ["minutes": m], sync: sync, auth: auth)
    }

    func rename(_ newName: String, sync: SyncEngine? = nil, auth: AuthStore? = nil) {
        let trimmed = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        state.name = String(trimmed.prefix(24))
        touchTimestamp()
        saveLocal()
        statusNote = "已改名为「\(state.name)」"
        pushActionAsync("rename", extra: ["name": state.name], sync: sync, auth: auth)
    }

    private func pushActionAsync(_ action: String, extra: [String: Any]?, sync: SyncEngine?, auth: AuthStore?) {
        guard let sync, let auth else { return }
        Task {
            await syncNow(sync: sync, auth: auth, silent: true)
        }
    }

    private func mergeRecord(_ inc: GeminiPetRecord) {
        let newer = inc.updatedAtMs >= state.updatedAtMs || inc.updatedAt > state.updatedAt
        if newer && !inc.name.isEmpty { state.name = inc.name }
        state.affection = max(state.affection, inc.affection)
        if newer { state.fish = max(0, inc.fish); state.mood = max(0, min(100, inc.mood)) }
        state.totalFocusMinutes = max(state.totalFocusMinutes, inc.totalFocusMinutes)
        state.petCount = max(state.petCount, inc.petCount)
        state.feedCount = max(state.feedCount, inc.feedCount)
        if inc.dailySignDate > state.dailySignDate {
            state.dailySignDate = inc.dailySignDate
            state.signStreak = inc.signStreak
        } else {
            state.signStreak = max(state.signStreak, inc.signStreak)
        }
        state.updatedAtMs = max(state.updatedAtMs, inc.updatedAtMs)
        if inc.updatedAt > state.updatedAt { state.updatedAt = inc.updatedAt }
        state.level = Self.calcLevel(state.affection)
        saveLocal()
    }

    func syncNow(sync: SyncEngine, auth: AuthStore, silent: Bool = false) async {
        guard let client = await sync.activeClient() else {
            if !silent { statusNote = "未连上电脑服务端，进度已保存在本机。" }
            return
        }
        // 1. 与服务端 /api/pet/state 实时合并（与 Win 独立桌宠直连互通）
        let pushBody: [String: Any] = [
            "state": [
                "name": state.name,
                "affection": state.affection,
                "fish": state.fish,
                "mood": state.mood,
                "totalFocusMinutes": state.totalFocusMinutes,
                "petCount": state.petCount,
                "feedCount": state.feedCount,
                "dailySignDate": state.dailySignDate,
                "signStreak": state.signStreak,
                "pose": currentPose.rawValue,
                "updatedAt": state.updatedAtMs
            ]
        ]
        if let raw = try? await client.postData(path: "api/pet/state", body: pushBody, timeout: 10),
           let obj = try? JSONSerialization.jsonObject(with: raw) as? [String: Any],
           (obj["ok"] as? Bool) == true,
           let sd = obj["state"] as? [String: Any] {
            var r = state
            if let nm = sd["name"] as? String, !nm.isEmpty { r.name = nm }
            if let af = sd["affection"] as? Int { r.affection = af }
            if let fi = sd["fish"] as? Int { r.fish = fi }
            if let mo = sd["mood"] as? Int { r.mood = mo }
            if let fm = sd["totalFocusMinutes"] as? Int { r.totalFocusMinutes = fm }
            if let pc = sd["petCount"] as? Int { r.petCount = pc }
            if let fc = sd["feedCount"] as? Int { r.feedCount = fc }
            if let ds = sd["dailySignDate"] as? String { r.dailySignDate = ds }
            if let ss = sd["signStreak"] as? Int { r.signStreak = ss }
            if let ts = sd["updatedAt"] as? Int64 { r.updatedAtMs = ts }
            else if let tsNum = sd["updatedAt"] as? NSNumber { r.updatedAtMs = tsNum.int64Value }
            mergeRecord(r)
        }

        // 2. 若已配置 E2EE 密钥，同时写入加密命名空间 pet
        let pass = E2EEKeychain.load(user: auth.effectiveUser)
        if !pass.isEmpty {
            if let merged = try? await E2EEVaultClient.syncNamespace("pet", localItems: [state], client: client, passphrase: pass).first {
                mergeRecord(merged)
            }
        }
        if !silent {
            statusNote = "已与电脑端同步最新进度（Lv.\(state.level) · \(state.fish) 条小鱼干）"
        }
    }
}
