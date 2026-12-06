import Foundation
import SwiftUI
import UIKit

enum GeminiPetForm: String, CaseIterable, Identifiable {
    case bigcat
    case girl
    case kitten
    case loaf

    var id: String { rawValue }

    var label: String {
        switch self {
        case .bigcat: return "星轨大猫"
        case .girl: return "星轨猫娘"
        case .kitten: return "软糯小猫"
        case .loaf: return "揣手猫饼"
        }
    }

    var morphMessage: String {
        switch self {
        case .bigcat: return "星轨流转~ 变身优雅星轨大猫！（完整 9 动作模组）"
        case .girl: return "星轨闪耀~ 变回星轨猫娘陪你学习！"
        case .kitten: return "噗咻~ 变身软糯小奶猫，举起小肉垫喵~"
        case .loaf: return "呼噜呼噜~ 缩成蓝紫星轨揣手猫饼打个盹..."
        }
    }

    var displayScale: CGFloat {
        switch self {
        case .bigcat, .girl: return 1.0
        case .kitten: return 0.80
        case .loaf: return 0.84
        }
    }
}

enum GeminiPetActivity: String {
    case idle, walk, groom, stretch, roll, perch, hunt, pounce, study, play, sit, snack, nap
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
    var pose: String = "bigcat_sit"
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
        "Lv.1 喵呜~ 我是你的专属星轨猫娘哈基米，也可以随时变身优雅星轨大猫陪你！",
        "Lv.2 我会自己巡逻走猫步、闭眼洗脸、伸大懒腰、逗小白猫、搬星轨笔记本写笔记~",
        "Lv.3 每次专注学习都会掉小鱼干，我最喜欢坐在旁边写星轨笔记陪你啦！",
        "Lv.4 遇到卡壳的题别慌，随时去问 AI 我们一起拆解！",
        "Lv.5 变身星轨大猫时多摸几下，我会开心得翻肚皮四爪朝天打滚哦~",
        "Lv.6 错题本复盘完奖励你一个超大星光拥抱和蹭蹭，咕噜咕噜~",
        "Lv.7 夜晚学习也别熬太晚呀，23点后我会抱紧小白猫或变揣手猫饼提醒你早睡。",
        "Lv.8 咱们的默契值已经突破天际，冲刺目标一定稳稳拿下！",
        "Lv.9 不管是电脑独立桌宠还是 iOS 手机端，我都在你身边哦~",
        "Lv.10 永恒星轨契约达成！这颗宇宙里最闪亮的星永远为你亮着~"
    ]
    static let bigCatQuotes: [String] = [
        "咕噜咕噜~ 摸得好舒服，要不要看我翻肚皮打滚？",
        "喵呜~ 蓬松蓝紫大尾巴给你扫扫灰尘~",
        "舔舔爪子洗个脸，今天也要保持星轨大猫的优雅！",
        "盯—— 我随时准备扑上去捉住小星星！"
    ]
    static let girlQuotes: [String] = [
        "喵呜~ 被摸头啦，好感度充能完毕！",
        "我在写星轨笔记陪你哦，点「变身」可切星轨大猫完整动作模组~",
        "怀里的小白猫也在偷偷给你打气呢！",
        "别忘喝口水放松一下眼睛呀，我一直在这里陪你！"
    ]

    private let stateKey = "todayos.pet.v1"
    private let visibleKey = "todayos.pet.visible.v1"
    private let collapsedKey = "todayos.pet.collapsed.v1"
    private let formKey = "todayos.pet.form.v3"

    @Published var state: GeminiPetRecord
    @Published var currentForm: GeminiPetForm {
        didSet { UserDefaults.standard.set(currentForm.rawValue, forKey: formKey) }
    }
    @Published var activeSpriteKey: String = "bigcat_sit"
    @Published var activity: GeminiPetActivity = .idle
    @Published var flipX: Bool = false
    @Published var bubbleText: String = ""
    @Published var statusNote: String = ""
    @Published var showSheet: Bool = false
    @Published var visible: Bool {
        didSet { UserDefaults.standard.set(visible, forKey: visibleKey) }
    }
    @Published var collapsed: Bool {
        didSet { UserDefaults.standard.set(collapsed, forKey: collapsedKey) }
    }
    @Published var autonomousLife: Bool = true
    @Published var touchEventId: Int = 0
    @Published var morphEventId: Int = 0
    @Published var burstHearts: Bool = false

    private var imageCache: [String: UIImage] = [:]
    private var bubbleTask: Task<Void, Never>?
    private var lifeTask: Task<Void, Never>?
    private var walkTask: Task<Void, Never>?
    private var comboPets: Int = 0
    private var lastPetAt: Date = .distantPast

    private init() {
        let ud = UserDefaults.standard
        self.visible = ud.object(forKey: visibleKey) as? Bool ?? true
        self.collapsed = ud.bool(forKey: collapsedKey)
        let savedForm = ud.string(forKey: formKey) ?? GeminiPetForm.bigcat.rawValue
        let fm = GeminiPetForm(rawValue: savedForm) ?? .bigcat
        self.currentForm = fm
        self.activeSpriteKey = Self.idleSprite(for: fm)
        if let data = ud.data(forKey: stateKey),
           let decoded = try? JSONDecoder().decode(GeminiPetRecord.self, from: data) {
            var s = decoded
            s.level = Self.calcLevel(s.affection)
            self.state = s
        } else {
            self.state = GeminiPetRecord()
        }
        startAutonomousLoop()
    }

    static func idleSprite(for form: GeminiPetForm) -> String {
        switch form {
        case .bigcat: return "bigcat_sit"
        case .girl: return "girl_hero"
        case .kitten: return "kitten"
        case .loaf: return "loaf"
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

    func morph(to form: GeminiPetForm) {
        DSHaptics.tap()
        walkTask?.cancel()
        currentForm = form
        activity = .idle
        flipX = false
        withAnimation(.easeInOut(duration: 0.22)) {
            activeSpriteKey = Self.idleSprite(for: form)
        }
        burstHearts = false
        morphEventId += 1
        statusNote = form.morphMessage
        say(form.morphMessage, seconds: 3.8)
    }

    func cycleForm() {
        let all = GeminiPetForm.allCases
        let idx = all.firstIndex(of: currentForm) ?? 0
        morph(to: all[(idx + 1) % all.count])
    }

    /// 兼容旧专注计时器入口调用
    func setPoseForFocus(active: Bool) {
        if active {
            startActivity(.study, forceForm: .girl)
        } else {
            activity = .idle
            withAnimation(.easeInOut(duration: 0.22)) {
                activeSpriteKey = Self.idleSprite(for: currentForm)
            }
        }
    }

    func startActivity(_ act: GeminiPetActivity, forceForm: GeminiPetForm? = nil) {
        walkTask?.cancel()
        if let fm = forceForm { currentForm = fm }
        activity = act
        flipX = false
        switch act {
        case .walk:
            if currentForm == .kitten || currentForm == .loaf { currentForm = .bigcat }
            let isCat = (currentForm == .bigcat)
            let f1 = isCat ? "bigcat_walk1" : "girl_walk1"
            let f2 = isCat ? "bigcat_walk2" : "girl_walk2"
            flipX = Bool.random()
            activeSpriteKey = f1
            walkTask = Task { [weak self] in
                for i in 0..<18 {
                    try? await Task.sleep(nanoseconds: 240_000_000)
                    guard !Task.isCancelled, let self else { return }
                    withAnimation(.easeInOut(duration: 0.14)) {
                        self.activeSpriteKey = (i % 2 == 0) ? f2 : f1
                    }
                }
                guard !Task.isCancelled, let self else { return }
                self.flipX = false
                self.activity = .idle
                withAnimation(.easeInOut(duration: 0.2)) {
                    self.activeSpriteKey = Self.idleSprite(for: self.currentForm)
                }
            }
        case .groom:
            currentForm = .bigcat
            withAnimation(.easeInOut(duration: 0.22)) { activeSpriteKey = "bigcat_groom" }
            say("舔舔爪子洗个脸，保持星轨大猫的优雅~", seconds: 3.4)
        case .stretch:
            currentForm = .bigcat
            withAnimation(.easeInOut(duration: 0.22)) { activeSpriteKey = "bigcat_stretch" }
            say("喵呜~~~ 伸一个超级舒服的大懒腰！", seconds: 3.2)
        case .roll:
            currentForm = .bigcat
            withAnimation(.easeInOut(duration: 0.22)) { activeSpriteKey = "bigcat_roll" }
            burstHearts = true
            touchEventId += 1
            say("咕噜咕噜~ 翻出软乎乎肚皮给你摸摸！", seconds: 3.5)
        case .perch:
            currentForm = .bigcat
            withAnimation(.easeInOut(duration: 0.22)) { activeSpriteKey = "bigcat_perch" }
            say("趴着把蓬松大尾巴垂下来看你学习~", seconds: 3.5)
        case .hunt:
            currentForm = .bigcat
            withAnimation(.easeInOut(duration: 0.2)) { activeSpriteKey = "bigcat_hunt" }
            say("盯—— 发现猎物，准备扑抓！", seconds: 2.0)
            walkTask = Task { [weak self] in
                try? await Task.sleep(nanoseconds: 1_800_000_000)
                guard !Task.isCancelled, let self else { return }
                self.activity = .pounce
                withAnimation(.easeInOut(duration: 0.15)) { self.activeSpriteKey = "bigcat_pounce" }
                self.burstHearts = false
                self.touchEventId += 1
                self.say("扑中啦！喵哈哈~", seconds: 2.5)
                try? await Task.sleep(nanoseconds: 900_000_000)
                guard !Task.isCancelled else { return }
                self.activity = .idle
                withAnimation(.easeInOut(duration: 0.2)) { self.activeSpriteKey = "bigcat_sit" }
            }
        case .pounce:
            currentForm = .bigcat
            withAnimation(.easeInOut(duration: 0.18)) { activeSpriteKey = "bigcat_pounce" }
            touchEventId += 1
        case .study:
            currentForm = .girl
            withAnimation(.easeInOut(duration: 0.22)) { activeSpriteKey = "girl_study" }
            say("搬出星轨笔记本，和小白猫一起认真陪你学习~", seconds: 3.8)
        case .play:
            currentForm = .girl
            withAnimation(.easeInOut(duration: 0.22)) { activeSpriteKey = "girl_play" }
            say("来来来小白猫，抓这颗会发光的小星星！", seconds: 3.6)
        case .sit:
            currentForm = .girl
            withAnimation(.easeInOut(duration: 0.22)) { activeSpriteKey = "girl_sit" }
            say("坐下来晃晃小腿陪你刷题~", seconds: 3.4)
        case .snack:
            currentForm = .girl
            withAnimation(.easeInOut(duration: 0.22)) { activeSpriteKey = "girl_happy" }
            say("偷偷摸出一块金黄鲷鱼烧，咔嚓咔嚓真香~", seconds: 3.6)
        case .nap:
            currentForm = .girl
            withAnimation(.easeInOut(duration: 0.22)) { activeSpriteKey = "girl_nap" }
            say("Zzz... 抱紧小白猫在星紫软枕上打个小盹~", seconds: 3.8)
        case .idle:
            withAnimation(.easeInOut(duration: 0.22)) { activeSpriteKey = Self.idleSprite(for: currentForm) }
        }
    }

    private func startAutonomousLoop() {
        lifeTask?.cancel()
        lifeTask = Task { [weak self] in
            while !Task.isCancelled {
                let waitSec = UInt64.random(in: 8...14)
                try? await Task.sleep(nanoseconds: waitSec * 1_000_000_000)
                guard !Task.isCancelled, let self else { return }
                guard self.visible, !self.collapsed, self.autonomousLife, self.activity != .walk else { continue }
                let hour = Calendar.current.component(.hour, from: Date())
                if (hour >= 23 || hour < 5) && Int.random(in: 0..<100) < 40 {
                    self.startActivity(.nap)
                    continue
                }
                if self.currentForm == .bigcat {
                    let pool: [GeminiPetActivity] = [.walk, .groom, .stretch, .perch, .roll, .hunt, .idle]
                    self.startActivity(pool.randomElement() ?? .idle)
                } else if self.currentForm == .girl {
                    let pool: [GeminiPetActivity] = [.study, .play, .sit, .snack, .walk, .nap, .idle]
                    self.startActivity(pool.randomElement() ?? .idle)
                }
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
        let now = Date()
        comboPets = now.timeIntervalSince(lastPetAt) < 2.5 ? (comboPets + 1) : 1
        lastPetAt = now

        let oldLv = state.level
        state.petCount += 1
        state.affection += 5
        state.mood = min(100, state.mood + 6)
        touchTimestamp()
        saveLocal()

        burstHearts = true
        touchEventId += 1
        if currentForm == .bigcat {
            let nextKey = comboPets >= 2 ? "bigcat_roll" : "bigcat_groom"
            activity = comboPets >= 2 ? .roll : .groom
            withAnimation(.easeInOut(duration: 0.2)) { activeSpriteKey = nextKey }
        } else if currentForm == .girl {
            let nextKey = (comboPets % 2 == 0) ? "girl_happy" : "girl_charm"
            withAnimation(.easeInOut(duration: 0.2)) { activeSpriteKey = nextKey }
        }
        let pool = currentForm == .girl ? Self.girlQuotes : Self.bigCatQuotes
        let quote = pool.randomElement() ?? "喵呜~"
        let note = "好感度 +5，心情 +6"
        statusNote = note
        if state.level > oldLv {
            morphEventId += 1
            say("升级啦！Lv.\(state.level) \(levelTitle)\n[\(note)]", seconds: 4.5)
        } else {
            say("\(quote)\n[\(note)]", seconds: 3.8)
        }
        pushSyncAsync(sync: sync, auth: auth)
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
        burstHearts = false
        touchEventId += 1
        if currentForm == .bigcat { startActivity(.roll) }
        else if currentForm == .girl { startActivity(.snack) }
        let note = "消耗 10 小鱼干，好感度 +25，心情 +18"
        statusNote = note
        if state.level > oldLv {
            morphEventId += 1
            say("升级啦！Lv.\(state.level) \(levelTitle)\n\(note)", seconds: 4.5)
        } else {
            say("咔嚓咔嚓~ 小鱼干真香！\n\(note)", seconds: 4.0)
        }
        pushSyncAsync(sync: sync, auth: auth)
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
        burstHearts = false
        morphEventId += 1
        let note = "连续签到第 \(state.signStreak) 天：小鱼干 +\(bonus)，好感度 +15"
        statusNote = note
        say(note, seconds: 4.4)
        pushSyncAsync(sync: sync, auth: auth)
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
        morphEventId += 1
        let note = "专注 \(m) 分钟结算：小鱼干 +\(earnFish)，好感度 +\(earnAff)"
        statusNote = note
        say(note, seconds: 4.5)
        pushSyncAsync(sync: sync, auth: auth)
    }

    func rename(_ newName: String, sync: SyncEngine? = nil, auth: AuthStore? = nil) {
        let trimmed = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        state.name = String(trimmed.prefix(24))
        touchTimestamp()
        saveLocal()
        statusNote = "已改名为「\(state.name)」"
        pushSyncAsync(sync: sync, auth: auth)
    }

    private func pushSyncAsync(sync: SyncEngine?, auth: AuthStore?) {
        guard let sync, let auth else { return }
        Task { await syncNow(sync: sync, auth: auth, silent: true) }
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
                "pose": activeSpriteKey,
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
