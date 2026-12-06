import Foundation

/// 随包本地题库引擎（Resources/Exam/bank.json）：
/// 断网或连不上电脑服务端时自动接管试卷工坊，支持 100% 本机离线选科、组卷、作答与判分。
final class LocalExamBank {
    static let shared = LocalExamBank()

    private struct RawRoot: Codable {
        let questions: [ExamQuestion]
    }

    private var cached: [ExamQuestion]?
    private let kLastSyncKey = "fx.ios.exam_bank_hot_sync_at"

    private init() {}

    var cacheFileURL: URL? {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first?
            .appendingPathComponent("exam_bank_cache.json")
    }

    var lastHotSyncAt: String {
        UserDefaults.standard.string(forKey: kLastSyncKey) ?? ""
    }

    /// 连接服务端时热同步题库到本机 Documents/exam_bank_cache.json（按 id 合并去重，保留随包底库）
    func hotSyncFromServer(client: APIClient, subjects: [String]) async -> Int {
        var merged: [String: ExamQuestion] = [:]
        for q in allQuestions() { merged[q.id] = q }
        var fetchedAny = false
        for sub in subjects where !sub.isEmpty {
            if let resp = try? await client.examBank(subject: sub, limit: 500) {
                for q in resp.rows where !q.stem.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    merged[q.id] = q
                    fetchedAny = true
                }
            }
        }
        guard fetchedAny else { return allQuestions().count }
        let list = Array(merged.values).sorted { ($0.subject ?? "") < ($1.subject ?? "") }
        if let url = cacheFileURL,
           let data = try? JSONEncoder().encode(RawRoot(questions: list)) {
            let tmp = url.appendingPathExtension("tmp")
            if (try? data.write(to: tmp, options: .atomic)) != nil {
                try? FileManager.default.removeItem(at: url)
                try? FileManager.default.moveItem(at: tmp, to: url)
                cached = list
                let stamp = TaskDate.stampFormatter.string(from: Date())
                UserDefaults.standard.set(stamp, forKey: kLastSyncKey)
            }
        }
        return list.count
    }

    func allQuestions() -> [ExamQuestion] {
        if let cached { return cached }
        let loaded = loadFromBundleOrDocs()
        cached = loaded
        return loaded
    }

    private func loadFromBundleOrDocs() -> [ExamQuestion] {
        let urls: [URL?] = [
            FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first?
                .appendingPathComponent("exam_bank_cache.json"),
            Bundle.main.url(forResource: "bank", withExtension: "json", subdirectory: "Exam"),
            Bundle.main.url(forResource: "bank", withExtension: "json")
        ]
        for case let url? in urls {
            guard FileManager.default.fileExists(atPath: url.path),
                  let data = try? Data(contentsOf: url) else { continue }
            if let root = try? JSONDecoder().decode(RawRoot.self, from: data), !root.questions.isEmpty {
                return root.questions.filter { !$0.stem.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
            }
            if let list = try? JSONDecoder().decode([ExamQuestion].self, from: data), !list.isEmpty {
                return list.filter { !$0.stem.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
            }
        }
        return []
    }

    func subjects(order: [String]) -> [ExamState.Subject] {
        var counts: [String: Int] = [:]
        for q in allQuestions() {
            let s = (q.subject ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            guard !s.isEmpty else { continue }
            counts[s, default: 0] += 1
        }
        return counts.map { ExamState.Subject(name: $0.key, count: $0.value) }
            .sorted { lhs, rhs in
                let li = order.firstIndex(of: lhs.name) ?? 99
                let ri = order.firstIndex(of: rhs.name) ?? 99
                return li == ri ? lhs.name < rhs.name : li < ri
            }
    }

    func questions(subject: String) -> [ExamQuestion] {
        allQuestions().filter { ($0.subject ?? "") == subject }
    }

    /// 规范化选项：把 "A. 选项内容" 拆出 k="A", v="选项内容"，兼容原有 k/v 对象。
    static func normalizedOptions(_ raw: [ExamOption]) -> [ExamOption] {
        raw.enumerated().map { idx, opt in
            if !opt.k.isEmpty { return opt }
            let trimmed = opt.v.trimmingCharacters(in: .whitespacesAndNewlines)
            let letters = ["A", "B", "C", "D", "E", "F"]
            if trimmed.count >= 2 {
                let first = String(trimmed.prefix(1)).uppercased()
                let second = trimmed[trimmed.index(trimmed.startIndex, offsetBy: 1)]
                if letters.contains(first), second == "." || second == "、" || second == " " || second == ":" {
                    let rest = trimmed.dropFirst(2).trimmingCharacters(in: .whitespacesAndNewlines)
                    return ExamOption(k: first, v: String(rest))
                }
            }
            let fallbackKey = idx < letters.count ? letters[idx] : "\(idx + 1)"
            return ExamOption(k: fallbackKey, v: trimmed)
        }
    }

    func composeOffline(
        subject: String,
        pickedIDs: [String]? = nil,
        singleCount: Int = 5,
        fillCount: Int = 2,
        solveCount: Int = 1,
        difficultyPreset: Int = 1,
        title: String? = nil
    ) -> (paper: ExamPaper, answers: [String: OfflineAnswerKey])? {
        let pool = questions(subject: subject)
        guard !pool.isEmpty else { return nil }

        var chosen: [ExamQuestion] = []
        if let pickedIDs, !pickedIDs.isEmpty {
            let set = Set(pickedIDs)
            chosen = pool.filter { set.contains($0.id) }
        } else {
            let preferredDiffs: Set<Int>
            switch difficultyPreset {
            case 0: preferredDiffs = [1, 2]
            case 2: preferredDiffs = [4, 5]
            default: preferredDiffs = [2, 3, 4]
            }
            func pick(_ types: Set<String>, limit: Int) -> [ExamQuestion] {
                guard limit > 0 else { return [] }
                let typed = pool.filter { types.contains(($0.type ?? "single").lowercased()) }
                let pri = typed.filter { preferredDiffs.contains($0.difficulty ?? 3) }.shuffled()
                let sec = typed.filter { !preferredDiffs.contains($0.difficulty ?? 3) }.shuffled()
                return Array((pri + sec).prefix(limit))
            }
            chosen.append(contentsOf: pick(["single", "multi", "multiple", "judge"], limit: singleCount))
            chosen.append(contentsOf: pick(["fill"], limit: fillCount))
            chosen.append(contentsOf: pick(["solve", "solution"], limit: solveCount))
            if chosen.isEmpty {
                chosen = Array(pool.shuffled().prefix(max(3, singleCount + fillCount + solveCount)))
            }
        }
        guard !chosen.isEmpty else { return nil }

        var paperQuestions: [ExamPaperQuestion] = []
        var answerMap: [String: OfflineAnswerKey] = [:]
        var totalScore = 0
        for (i, q) in chosen.enumerated() {
            let rawType = (q.type ?? (q.options.isEmpty ? "solve" : "single")).lowercased()
            let normType = (rawType == "multi") ? "multiple" : rawType
            let score = (normType == "solve" || normType == "solution") ? 10 : 5
            totalScore += score
            let pq = ExamPaperQuestion(
                no: i + 1,
                id: q.id,
                type: normType,
                stem: q.stem,
                options: Self.normalizedOptions(q.options),
                score: score
            )
            paperQuestions.append(pq)
            answerMap[q.id] = OfflineAnswerKey(
                answer: q.answer ?? "",
                analysis: q.analysis ?? "",
                point: q.knowledge.first ?? subject,
                type: normType
            )
        }

        let section = ExamSection(title: "本地离线试题", questions: paperQuestions)
        let paper = ExamPaper(
            id: "offline-\(Int(Date().timeIntervalSince1970))",
            title: title ?? "\(subject) · 本机离线组卷",
            subject: subject,
            created: TaskDate.stampFormatter.string(from: Date()),
            minutes: max(10, paperQuestions.count * 3),
            totalScore: totalScore,
            sections: [section],
            note: "由本机随包题库（离线）生成，支持本地自动判分与解析。"
        )
        return (paper, answerMap)
    }
}
