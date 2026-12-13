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
    case idle, prep, walk, groom, stretch, roll, perch, hunt, pounce, study, play, sit, snack, nap
}

private struct PetChoreoStep {
    let act: GeminiPetActivity
    let pose: String
    let duration: Double
    var flip: Bool? = nil
    var walkSteps: Int = 0
    var tiltDeg: Double = 0
    var sayText: String? = nil
    var triggerTouch: Bool = false
    var hearts: Bool = false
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
    private let linkageKey = "todayos.pet.linkage.v1"
    private let purrKey = "todayos.pet.purr.v1"
    private let smoothRigKey = "todayos.pet.smoothrig.v1"
    private let nightReminderDateKey = "todayos.pet.nightReminderDate.v1"

    @Published var state: GeminiPetRecord
    @Published var currentForm: GeminiPetForm {
        didSet { UserDefaults.standard.set(currentForm.rawValue, forKey: formKey) }
    }
    @Published var linkageEnabled: Bool {
        didSet { UserDefaults.standard.set(linkageEnabled, forKey: linkageKey) }
    }
    @Published var purrHapticsEnabled: Bool {
        didSet { UserDefaults.standard.set(purrHapticsEnabled, forKey: purrKey) }
    }
    @Published var smoothCatRigEnabled: Bool {
        didSet { UserDefaults.standard.set(smoothCatRigEnabled, forKey: smoothRigKey) }
    }
    @Published private(set) var isFocusSilenced: Bool = false
    private var lastEventTimeByKind: [String: Date] = [:]
    @Published var activeSpriteKey: String = "bigcat_sit"
    @Published var activity: GeminiPetActivity = .idle
    @Published var flipX: Bool = false
    @Published var bubbleText: String = ""
    @Published var statusNote: String = ""
    @Published var showSheet: Bool = false
    @Published var visible: Bool {
        didSet { UserDefaults.standard.set(visible, forKey: visibleKey); startAutonomousLoop() }
    }
    @Published var collapsed: Bool {
        didSet { UserDefaults.standard.set(collapsed, forKey: collapsedKey); startAutonomousLoop() }
    }
    @Published var autonomousLife: Bool = true
    @Published var touchEventId: Int = 0
    @Published var morphEventId: Int = 0
    @Published var burstHearts: Bool = false
    @Published var actionTiltDeg: Double = 0

    private var imageCache: [String: UIImage] = [:]
    private var bubbleTask: Task<Void, Never>?
    private var lifeTask: Task<Void, Never>?
    private var choreoTask: Task<Void, Never>?
    private var isScriptRunning: Bool = false
    private var comboPets: Int = 0
    private var lastPetAt: Date = .distantPast

    private init() {
        let ud = UserDefaults.standard
        self.visible = ud.object(forKey: visibleKey) as? Bool ?? true
        self.collapsed = ud.object(forKey: collapsedKey) as? Bool ?? true
        self.linkageEnabled = ud.object(forKey: linkageKey) as? Bool ?? true
        self.purrHapticsEnabled = ud.object(forKey: purrKey) as? Bool ?? true
        self.smoothCatRigEnabled = ud.object(forKey: smoothRigKey) as? Bool ?? false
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
        guard !isFocusSilenced else { return }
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
        choreoTask?.cancel()
        isScriptRunning = false
        currentForm = form
        activity = .idle
        flipX = false
        withAnimation(.easeInOut(duration: 0.24)) {
            actionTiltDeg = 0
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
            choreoTask?.cancel()
            isScriptRunning = false
            activity = .idle
            withAnimation(.easeInOut(duration: 0.24)) {
                actionTiltDeg = 0
                activeSpriteKey = Self.idleSprite(for: currentForm)
            }
        }
    }

    private func runScript(_ steps: [PetChoreoStep]) {
        choreoTask?.cancel()
        isScriptRunning = true
        choreoTask = Task { [weak self] in
            defer {
                Task { @MainActor [weak self] in
                    self?.isScriptRunning = false
                }
            }
            for step in steps {
                guard !Task.isCancelled, let self else { return }
                self.activity = step.act
                if let fl = step.flip { self.flipX = fl }
                if let text = step.sayText { self.say(text, seconds: max(2.2, min(4.0, step.duration))) }
                if step.triggerTouch {
                    self.burstHearts = step.hearts
                    self.touchEventId += 1
                }
                if step.walkSteps > 0 {
                    let isCat = (self.currentForm == .bigcat)
                    let f1 = isCat ? "bigcat_walk1" : "girl_walk1"
                    let f2 = isCat ? "bigcat_walk2" : "girl_walk2"
                    for i in 0..<step.walkSteps {
                        guard !Task.isCancelled else { return }
                        withAnimation(.easeInOut(duration: 0.16)) {
                            self.activeSpriteKey = (i % 2 == 0) ? f1 : f2
                            self.actionTiltDeg = (i % 2 == 0) ? 2.2 : -2.2
                        }
                        try? await Task.sleep(nanoseconds: 230_000_000)
                    }
                    withAnimation(.easeInOut(duration: 0.2)) { self.actionTiltDeg = 0 }
                } else {
                    withAnimation(.easeInOut(duration: 0.24)) {
                        self.activeSpriteKey = step.pose
                        self.actionTiltDeg = step.tiltDeg
                    }
                    if step.act == .roll {
                        let halfNs = UInt64(max(0.3, step.duration / 4.0) * 1_000_000_000)
                        for r in 0..<4 {
                            guard !Task.isCancelled else { return }
                            withAnimation(.easeInOut(duration: 0.45)) {
                                self.actionTiltDeg = (r % 2 == 0) ? 4.2 : -4.2
                            }
                            try? await Task.sleep(nanoseconds: halfNs)
                        }
                        withAnimation(.easeInOut(duration: 0.22)) { self.actionTiltDeg = 0 }
                    } else {
                        let ns = UInt64(max(0.15, step.duration) * 1_000_000_000)
                        try? await Task.sleep(nanoseconds: ns)
                    }
                }
            }
            guard !Task.isCancelled, let self else { return }
            self.activity = .idle
            self.flipX = false
            withAnimation(.easeInOut(duration: 0.24)) {
                self.actionTiltDeg = 0
                self.activeSpriteKey = Self.idleSprite(for: self.currentForm)
            }
        }
    }

    func startActivity(_ act: GeminiPetActivity, forceForm: GeminiPetForm? = nil) {
        if let fm = forceForm { currentForm = fm }
        let faceRight = Bool.random()
        switch act {
        case .walk:
            if currentForm == .kitten || currentForm == .loaf { currentForm = .bigcat }
            if currentForm == .bigcat {
                runScript([
                    PetChoreoStep(act: .prep, pose: "bigcat_sit", duration: 0.4, flip: faceRight),
                    PetChoreoStep(act: .walk, pose: "bigcat_walk1", duration: 3.8, flip: faceRight, walkSteps: 16, sayText: "优雅地走个猫步巡逻一圈~"),
                    PetChoreoStep(act: .prep, pose: "bigcat_sit", duration: 0.55, flip: false),
                    PetChoreoStep(act: .groom, pose: "bigcat_groom", duration: 3.4, flip: false, sayText: "巡逻回来舔舔爪子理顺毛发~"),
                    PetChoreoStep(act: .idle, pose: "bigcat_sit", duration: 0.4, flip: false)
                ])
            } else {
                runScript([
                    PetChoreoStep(act: .prep, pose: "girl_idle", duration: 0.4, flip: faceRight),
                    PetChoreoStep(act: .walk, pose: "girl_walk1", duration: 3.4, flip: faceRight, walkSteps: 14, sayText: "出来散散步活动一下~"),
                    PetChoreoStep(act: .idle, pose: "girl_hero", duration: 0.5, flip: false)
                ])
            }
        case .groom:
            currentForm = .bigcat
            runScript([
                PetChoreoStep(act: .prep, pose: "bigcat_sit", duration: 0.4, flip: false),
                PetChoreoStep(act: .groom, pose: "bigcat_groom", duration: 4.8, flip: false, sayText: "舔舔爪子洗个脸，保持星轨大猫的优雅~"),
                PetChoreoStep(act: .stretch, pose: "bigcat_stretch", duration: 2.0, flip: false),
                PetChoreoStep(act: .idle, pose: "bigcat_sit", duration: 0.45, flip: false)
            ])
        case .stretch:
            currentForm = .bigcat
            runScript([
                PetChoreoStep(act: .prep, pose: "bigcat_sit", duration: 0.35, flip: false),
                PetChoreoStep(act: .stretch, pose: "bigcat_stretch", duration: 3.0, flip: false, sayText: "喵呜~~~ 伸一个超级舒服的大懒腰！"),
                PetChoreoStep(act: .roll, pose: "bigcat_roll", duration: 3.4, flip: false, sayText: "顺势倒下来打个小滚~", triggerTouch: true, hearts: true),
                PetChoreoStep(act: .idle, pose: "bigcat_sit", duration: 0.45, flip: false)
            ])
        case .roll:
            currentForm = .bigcat
            runScript([
                PetChoreoStep(act: .prep, pose: "bigcat_stretch", duration: 0.75, flip: false),
                PetChoreoStep(act: .roll, pose: "bigcat_roll", duration: 4.6, flip: false, sayText: "咕噜咕噜~ 翻出软乎乎肚皮给你摸摸！", triggerTouch: true, hearts: true),
                PetChoreoStep(act: .idle, pose: "bigcat_sit", duration: 0.45, flip: false)
            ])
        case .perch:
            currentForm = .bigcat
            runScript([
                PetChoreoStep(act: .walk, pose: "bigcat_walk1", duration: 1.4, flip: faceRight, walkSteps: 6),
                PetChoreoStep(act: .prep, pose: "bigcat_sit", duration: 0.4, flip: false),
                PetChoreoStep(act: .perch, pose: "bigcat_perch", duration: 7.5, flip: false, sayText: "趴好把蓬松大尾巴垂下来看你学习~"),
                PetChoreoStep(act: .stretch, pose: "bigcat_stretch", duration: 1.8, flip: false),
                PetChoreoStep(act: .idle, pose: "bigcat_sit", duration: 0.45, flip: false)
            ])
        case .hunt:
            currentForm = .bigcat
            runScript([
                PetChoreoStep(act: .prep, pose: "bigcat_sit", duration: 0.35, flip: faceRight),
                PetChoreoStep(act: .hunt, pose: "bigcat_hunt", duration: 2.0, flip: faceRight, tiltDeg: faceRight ? 2.5 : -2.5, sayText: "盯—— 发现猎物，准备扑抓！"),
                PetChoreoStep(act: .pounce, pose: "bigcat_pounce", duration: 0.9, flip: faceRight, tiltDeg: faceRight ? 5.0 : -5.0, sayText: "扑中啦！喵哈哈~", triggerTouch: true, hearts: false),
                PetChoreoStep(act: .roll, pose: "bigcat_roll", duration: 2.6, flip: false, triggerTouch: true, hearts: true),
                PetChoreoStep(act: .idle, pose: "bigcat_sit", duration: 0.45, flip: false)
            ])
        case .pounce:
            currentForm = .bigcat
            runScript([
                PetChoreoStep(act: .hunt, pose: "bigcat_hunt", duration: 0.55, flip: false),
                PetChoreoStep(act: .pounce, pose: "bigcat_pounce", duration: 0.85, flip: false, triggerTouch: true, hearts: false),
                PetChoreoStep(act: .idle, pose: "bigcat_sit", duration: 0.45, flip: false)
            ])
        case .study:
            currentForm = .girl
            runScript([
                PetChoreoStep(act: .prep, pose: "girl_sit", duration: 0.6, flip: false),
                PetChoreoStep(act: .study, pose: "girl_study", duration: 12.0, flip: false, sayText: "搬出星轨笔记本，和小白猫一起认真陪你学习~"),
                PetChoreoStep(act: .prep, pose: "girl_sit", duration: 0.65, flip: false),
                PetChoreoStep(act: .idle, pose: "girl_hero", duration: 0.45, flip: false)
            ])
        case .play:
            currentForm = .girl
            runScript([
                PetChoreoStep(act: .prep, pose: "girl_idle", duration: 0.45, flip: false),
                PetChoreoStep(act: .play, pose: "girl_play", duration: 7.2, flip: false, sayText: "来来来小白猫，抓这颗会发光的小星星！", triggerTouch: true, hearts: false),
                PetChoreoStep(act: .prep, pose: "girl_charm", duration: 1.4, flip: false),
                PetChoreoStep(act: .idle, pose: "girl_hero", duration: 0.45, flip: false)
            ])
        case .sit:
            currentForm = .girl
            runScript([
                PetChoreoStep(act: .prep, pose: "girl_idle", duration: 0.45, flip: false),
                PetChoreoStep(act: .sit, pose: "girl_sit", duration: 8.0, flip: false, sayText: "坐下来晃晃小腿陪你刷题~"),
                PetChoreoStep(act: .idle, pose: "girl_hero", duration: 0.45, flip: false)
            ])
        case .snack:
            currentForm = .girl
            runScript([
                PetChoreoStep(act: .prep, pose: "girl_charm", duration: 0.6, flip: false),
                PetChoreoStep(act: .snack, pose: "girl_happy", duration: 6.0, flip: false, sayText: "偷偷摸出一块金黄鲷鱼烧，咔嚓咔嚓真香~", triggerTouch: true, hearts: false),
                PetChoreoStep(act: .idle, pose: "girl_hero", duration: 0.45, flip: false)
            ])
        case .nap:
            currentForm = .girl
            runScript([
                PetChoreoStep(act: .prep, pose: "girl_sit", duration: 0.8, flip: false),
                PetChoreoStep(act: .nap, pose: "girl_nap", duration: 12.5, flip: false, sayText: "Zzz... 抱紧小白猫在星紫软枕上打个小盹~"),
                PetChoreoStep(act: .prep, pose: "girl_sit", duration: 0.8, flip: false),
                PetChoreoStep(act: .idle, pose: "girl_hero", duration: 0.45, flip: false)
            ])
        case .idle, .prep:
            choreoTask?.cancel()
            isScriptRunning = false
            activity = .idle
            flipX = false
            withAnimation(.easeInOut(duration: 0.24)) {
                actionTiltDeg = 0
                activeSpriteKey = Self.idleSprite(for: currentForm)
            }
        }
    }

    private func startAutonomousLoop() {
        lifeTask?.cancel()
        guard visible, !collapsed else { lifeTask = nil; return }
        lifeTask = Task { [weak self] in
            while !Task.isCancelled {
                let waitSec = UInt64.random(in: 7...12)
                try? await Task.sleep(nanoseconds: waitSec * 1_000_000_000)
                guard !Task.isCancelled, let self else { return }
                guard self.visible, !self.collapsed, self.autonomousLife, !self.isScriptRunning else { continue }
                let hour = Calendar.current.component(.hour, from: Date())
                if (hour >= 23 || hour < 5) && Int.random(in: 0..<100) < 40 {
                    self.startActivity(.nap)
                    continue
                }
                if self.currentForm == .bigcat {
                    let pool: [GeminiPetActivity] = [.walk, .groom, .stretch, .perch, .roll, .hunt]
                    self.startActivity(pool.randomElement() ?? .groom)
                } else if self.currentForm == .girl {
                    let pool: [GeminiPetActivity] = [.study, .play, .sit, .snack, .walk, .nap]
                    self.startActivity(pool.randomElement() ?? .study)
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
        if purrHapticsEnabled && !isFocusSilenced {
            TodayOSHapticsEngine.shared.playCatPurr()
        } else {
            DSHaptics.tap()
        }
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
            if comboPets >= 2 {
                runScript([
                    PetChoreoStep(act: .prep, pose: "bigcat_stretch", duration: 0.4, flip: false),
                    PetChoreoStep(act: .roll, pose: "bigcat_roll", duration: 4.4, flip: false),
                    PetChoreoStep(act: .idle, pose: "bigcat_sit", duration: 0.45, flip: false)
                ])
            } else {
                runScript([
                    PetChoreoStep(act: .groom, pose: "bigcat_groom", duration: 3.8, flip: false),
                    PetChoreoStep(act: .idle, pose: "bigcat_sit", duration: 0.45, flip: false)
                ])
            }
        } else if currentForm == .girl {
            runScript([
                PetChoreoStep(act: .idle, pose: (comboPets % 2 == 0) ? "girl_happy" : "girl_charm", duration: 4.2, flip: false),
                PetChoreoStep(act: .idle, pose: "girl_hero", duration: 0.45, flip: false)
            ])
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

    // MARK: - Today OS 3.0 温和学习事件联动护栏（专注静音 / 180s 冷却 / 晚间最多 1 次 / 一键关闭）

    func setFocusSilence(_ silent: Bool) {
        isFocusSilenced = silent
        if silent {
            bubbleTask?.cancel()
            bubbleText = ""
        }
    }

    func notifyLearningEvent(kind: String, detail: String) {
        guard linkageEnabled, !isFocusSilenced else { return }
        let now = Date()
        // 同类事件 180s 冷却，绝不刷屏打扰
        if let last = lastEventTimeByKind[kind], now.timeIntervalSince(last) < 180 {
            return
        }
        // 晚间 22:00 后最多温和提醒 1 次
        let hour = Calendar.current.component(.hour, from: now)
        if hour >= 22 {
            let todayTag = Self.linkageTodayKey()
            if UserDefaults.standard.string(forKey: nightReminderDateKey) == todayTag {
                return
            }
            UserDefaults.standard.set(todayTag, forKey: nightReminderDateKey)
        }
        lastEventTimeByKind[kind] = now
        state.fish += 2
        state.affection += 4
        saveLocal()
        burstHearts = true
        say("喵呜~ \(detail)，奖励 +2 小鱼干！", seconds: 4.0)
        if purrHapticsEnabled {
            TodayOSHapticsEngine.shared.playCatPurr(duration: 0.45)
        }
    }

    private static func linkageTodayKey() -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        return f.string(from: Date())
    }
}
