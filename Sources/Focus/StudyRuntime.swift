import Foundation
import JavaScriptCore

// 保持与 StudyFlow 中同一份本机规则一致。只运行包内静态脚本，数据通过 JSON 传入。
struct StudioStep: Codable, Equatable {
    var kind: String
    var id: String?
    var name: String
    var subject: String
    var minutes: Int
    var offset: Int?
    var why: String?
    var partial: Bool?
    var left: Int?
    var estimated: Int?
    var samples: Int?
    var uncertainty: Int?
}

struct StudioPlan: Codable, Equatable {
    struct Deferred: Codable, Equatable {
        let id: String
        let name: String
        let why: String
    }
    let items: [StudioStep]
    let deferred: [Deferred]
    let study: Int
    let total: Int
    let free: Int
    let budget: Int
}

struct StudioQuestion: Identifiable, Codable, Equatable {
    struct Option: Identifiable, Codable, Equatable {
        let k: String
        let v: String
        var id: String { k }
    }
    var id: String
    var subject: String
    var stem: String
    var type: String
    var options: [Option]
    var answer: String
    var knowledge: String
    var analysis: String
    var topic: Int?

    var atlasKey: String? {
        guard id.range(of: #"^atlas-[0-6]-[0-2]$"#, options: .regularExpression) != nil else { return nil }
        return String(id.suffix(3))
    }
}

struct StudioQuestionSet: Decodable {
    let questions: [StudioQuestion]
    let available: Int
}

struct StudioSplit: Codable, Equatable {
    let number: Int
    let mark: String
    let note: String
    let elapsed: Int
    let seconds: Int
    let at: Int
    var saved: Bool
    let index: Int
    let choice: String
    let assisted: Bool

    var label: String {
        switch mark {
        case "stuck": return "卡住"
        case "wrong": return "答错"
        case "skip": return "跳过"
        default: return "已做"
        }
    }
}

struct StudioPace: Decodable {
    let normal: Int
    let next: Int
    let eta: Int
    let remaining: Int
    let slow: [Int]
    let hint: String
}

struct StudioSession: Identifiable, Codable, Equatable {
    struct Range: Codable, Equatable {
        let start: Int
        let end: Int
    }
    struct Block: Codable, Equatable {
        let index: Int
        let subject: String
        let name: String
        let kind: String
        let ms: Int
    }
    let id: String
    let mode: String
    let name: String
    let subject: String
    let steps: [StudioStep]
    let index: Int
    let created: Int
    let deadline: Int
    let phase: String
    let anchor: Int
    let bank: Int
    let extra: Int
    let target: Int
    let numbers: [Int]
    var splits: [StudioSplit]
    let ranges: [Range]
    let blocks: [Block]
    let prior: String
    let note: String
    let ended: Int
    let base: Int
    let questions: [StudioQuestion]
    let feedback: Bool
    let assisted: Bool
    let revealed: Bool

    var step: StudioStep { steps[index] }
    var running: Bool { phase == "running" }
    var isDrill: Bool { mode == "drill" }
    var isPlan: Bool { mode == "evening" }
    var valid: Bool {
        steps.indices.contains(index) && !id.isEmpty && steps.count <= 240 &&
        ["drill","free","evening"].contains(mode) && (questions.isEmpty || questions.count == numbers.count) &&
        (0...21_600_000).contains(extra) && bank >= 0 && steps.allSatisfy { (0...480).contains($0.minutes) }
    }
    var position: Int { max(0, splits.count - (feedback ? 1 : 0)) }
    var question: StudioQuestion? { questions.indices.contains(position) ? questions[position] : nil }
    var number: Int? { numbers.indices.contains(position) ? numbers[position] : nil }
    var totalMs: Int { blocks.reduce(0) { $0 + $1.ms } }
    var cap: Int { (step.minutes == 0 ? 21_600_000 : step.minutes * 60_000) + extra }
    var needReview: [Int] { splits.filter { $0.mark != "ok" || $0.seconds > target || $0.assisted }.map(\.number) }

    func elapsed(_ now: Date) -> Int {
        let stamp = Self.ms(now)
        let end = deadline == 0 ? stamp : min(stamp, deadline)
        return min(cap, bank + (running ? max(0, end - anchor) : 0))
    }

    func current(_ now: Date) -> Int {
        if feedback, let last = splits.last { return last.seconds * 1000 }
        let before = splits.last.flatMap { $0.index == index ? $0.elapsed : nil } ?? 0
        return max(0, elapsed(now) - before)
    }

    func due(_ now: Date) -> Bool {
        elapsed(now) >= cap || (deadline != 0 && Self.ms(now) >= deadline)
    }

    static func ms(_ date: Date = Date()) -> Int { Int(date.timeIntervalSince1970 * 1000) }
    static func date(_ ms: Int) -> Date { Date(timeIntervalSince1970: Double(ms) / 1000) }
    static func time(_ ms: Int) -> String {
        let sec = max(0, ms / 1000)
        if sec < 3600 { return String(format: "%02d:%02d", sec / 60, sec % 60) }
        return String(format: "%02d:%02d:%02d", sec / 3600, sec / 60 % 60, sec % 60)
    }
    static func shortTime(_ ms: Int) -> String {
        ms > 0 && ms < 60000 ? "\(max(1, ms / 1000)) 秒" : "\(max(0, ms / 60000)) 分"
    }
}

struct StudioWeek: Decodable {
    struct Day: Decodable, Identifiable {
        let date: String
        let ms: Int
        let future: Bool
        var id: String { date }
    }
    let key: String
    let today: String
    struct Sample: Decodable {
        let date: String
        let minutes: Int?
        let done: Int?
        let attempts: Int?
        let independent: Int?
        func value(_ metric: Int) -> Int? {
            switch metric {
            case 1: return done
            case 2: return attempts
            case 3: return independent
            default: return minutes
            }
        }
    }
    let days: [Day]
    let trend: [Sample]
    let total: Int
    let prior: Int
    let missing: Int
    let completed: Int
    let stuck: Int
    let skipped: Int
    let wrong: Int
    let assisted: Int
    let independent: String
    let independentCount: Int
    let recovered: Int
    let attempts: Int
    let slow: Int
    let retry: String
    let retryLabel: String
    let weak: String
    let due: Int
    let geo: Int
    var issues: Int { stuck + skipped + wrong }
}

@MainActor
final class StudyRuntime {
    static let shared = StudyRuntime()
    private let context: JSContext?
    struct Failure: LocalizedError {
        let errorDescription: String?
        init(_ text: String) { errorDescription = text }
    }

    init(resourceFolder: URL? = Bundle.main.url(forResource: "StudyFlow", withExtension: nil)) {
        guard let folder = resourceFolder, let js = JSContext() else { context = nil; return }
        for name in ["study-schedule", "study-practice", "study-clock"] {
            let file = folder.appendingPathComponent(name + ".js")
            guard let source = try? String(contentsOf: file, encoding: .utf8) else { context = nil; return }
            js.evaluateScript(source)
            guard js.exception == nil else { context = nil; return }
        }
        self.context = js
    }

    func json<T: Encodable>(_ value: T) throws -> Any {
        try JSONSerialization.jsonObject(with: JSONEncoder().encode(value))
    }

    func run<T: Decodable>(_ method: String, _ payload: [String: Any], as: T.Type) throws -> T {
        guard let js = context, let api = js.objectForKeyedSubscript("SHStudyClock"), !api.isUndefined else {
            throw Failure("缺少本机计时组件，请重新安装完整版本。")
        }
        let bytes = try JSONSerialization.data(withJSONObject: payload)
        let input = String(decoding: bytes, as: UTF8.self)
        js.exception = nil
        let result = api.invokeMethod("invoke", withArguments: [method, input])
        if let exception = js.exception {
            let message = exception.forProperty("message")?.toString() ?? ""
            js.exception = nil
            throw Failure(message.isEmpty ? "本次操作未保存，请重新核对计时状态。" : message)
        }
        guard let text = result?.toString() else { throw Failure("计时状态未更新，请重试。") }
        return try JSONDecoder().decode(T.self, from: Data(text.utf8))
    }
}
