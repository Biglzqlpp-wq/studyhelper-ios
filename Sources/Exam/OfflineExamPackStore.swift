import Foundation
import Combine

/// 考前离线包：整卷 / 科目 / 单元三种打包方式。
///
/// 题面来自服务端现有试卷，答案来自现有题库；判分是字符串比对，
/// 不调用生成式模型。离线交卷进入补报队列，联网后按原试卷 id 重新提交。
@MainActor
final class OfflineExamPackStore: ObservableObject {
    static let shared = OfflineExamPackStore()

    @Published private(set) var packs: [OfflineExamPack] = []
    @Published private(set) var pending: [OfflinePendingSubmission] = []
    @Published private(set) var state: ExamState?
    @Published private(set) var units: [ExamUnit] = []
    @Published private(set) var loadingCatalog = false
    @Published private(set) var building = false
    @Published private(set) var progressText = ""
    @Published private(set) var errorText: String?

    private weak var store: LocalStore?
    private weak var sync: SyncEngine?
    private var client: APIClient?
    private var spaceID = LocalStore.anonymousSpace
    private var prepared = false
    private let fileManager = FileManager.default

    private init() {}

    func prepare(store: LocalStore, sync: SyncEngine) async {
        self.store = store
        self.sync = sync
        if !prepared || spaceID != store.spaceID {
            spaceID = store.spaceID
            prepared = true
            reload()
        }
        pending = OfflineSubmissionStore.load(spaceID: spaceID)
        if client == nil {
            client = await sync.activeClient()
        }
    }

    func reload() {
        let dir = OfflineExamPaths.directory(spaceID: spaceID)
        guard let names = try? fileManager.contentsOfDirectory(atPath: dir.path) else {
            packs = []
            pending = []
            return
        }
        var loaded: [OfflineExamPack] = []
        for name in names where name.hasSuffix(".json") && name != "pending.json" {
            let url = dir.appendingPathComponent(name)
            guard let data = try? Data(contentsOf: url),
                  let pack = try? JSONDecoder().decode(OfflineExamPack.self, from: data) else { continue }
            loaded.append(pack)
        }
        packs = loaded.sorted { $0.createdAt > $1.createdAt }
        pending = OfflineSubmissionStore.load(spaceID: spaceID)
    }

    func loadCatalog(force: Bool = false) async {
        guard client != nil || force else { return }
        if client == nil { client = await sync?.activeClient() }
        guard let client, !loadingCatalog else { return }
        loadingCatalog = true
        defer { loadingCatalog = false }
        do {
            state = try await client.examState()
            errorText = nil
        } catch {
            errorText = "题库目录加载失败：\(ExamWorkshopStore.describe(error))"
        }
    }

    func loadUnits(subject: String) async {
        guard let client else { return }
        do {
            units = try await client.examUnits(subject: subject).rows
        } catch {
            units = []
            errorText = "单元列表加载失败：\(ExamWorkshopStore.describe(error))"
        }
    }

    func packFileSize(_ pack: OfflineExamPack) -> Int {
        let url = OfflineExamPaths.packURL(spaceID: spaceID, packID: pack.id)
        let attributes = try? fileManager.attributesOfItem(atPath: url.path)
        return (attributes?[.size] as? NSNumber)?.intValue ?? 0
    }

    // MARK: - 打包

    func buildPaper(_ row: ExamState.PaperRow) async {
        guard let client, !building else { return }
        building = true
        progressText = "正在下载《\(row.title)》…"
        errorText = nil
        defer { building = false; progressText = "" }

        do {
            let paper = try await client.examPaper(id: row.id)
            let answers = try await answerMap(client: client, subject: paper.subject, paper: paper)
            let entry = OfflineExamPaper(paper: paper, answers: answers)
            let pack = OfflineExamPack(id: "pack-paper-" + token(paper.id),
                                       kind: .paper,
                                       title: paper.title,
                                       subject: paper.subject,
                                       createdAt: Self.stamp(),
                                       papers: [entry],
                                       submittable: true)
            try save(pack)
            reload()
        } catch {
            errorText = "整卷下载失败：\(ExamWorkshopStore.describe(error))"
        }
    }

    func buildSubject(_ subject: String) async {
        guard let client, !building else { return }
        building = true
        errorText = nil
        defer { building = false; progressText = "" }

        do {
            let catalog = try await client.examState()
            state = catalog
            let rows = catalog.papers.filter { $0.subject == subject }
            guard !rows.isEmpty else {
                errorText = "这个科目下还没有试卷。"
                return
            }
            let answers = try await answerMap(client: client, subject: subject, paper: nil)
            var entries: [OfflineExamPaper] = []
            for (index, row) in rows.prefix(20).enumerated() {
                progressText = "正在下载 \(index + 1)/\(min(rows.count, 20))：《\(row.title)》"
                do {
                    let paper = try await client.examPaper(id: row.id)
                    entries.append(OfflineExamPaper(paper: paper, answers: answers))
                } catch {
                    // 单份失败不拖垮整包，继续下一份。
                }
            }
            guard !entries.isEmpty else {
                errorText = "没有成功下载任何试卷。"
                return
            }
            let pack = OfflineExamPack(id: "pack-subject-" + token(subject) + "-" + Self.stamp(),
                                       kind: .subject,
                                       title: "\(subject) · 科目离线包",
                                       subject: subject,
                                       createdAt: Self.stamp(),
                                       papers: entries,
                                       submittable: true)
            try save(pack)
            reload()
        } catch {
            errorText = "科目打包失败：\(ExamWorkshopStore.describe(error))"
        }
    }

    func buildUnit(subject: String, unit: ExamUnit) async {
        guard let client, !building else { return }
        building = true
        errorText = nil
        defer { building = false; progressText = "" }

        do {
            progressText = "正在读取单元考点…"
            let review = try await client.examUnitReview(subject: subject, unit: unit.name)
            var pointNames = review.mastery.points.map(\.name)
            if pointNames.isEmpty { pointNames = review.knowledge.map(\.name) }
            if pointNames.isEmpty { pointNames = [unit.name] }
            pointNames = Array(pointNames.prefix(3))

            var sections: [ExamSection] = []
            var answers: [String: OfflineAnswerKey] = [:]
            var no = 1
            for point in pointNames {
                progressText = "正在下载考点：\(point)"
                let response = try await client.examByKnowledge(point: point, limit: 40)
                VariantBankCache.store(questions: response.questions, subject: subject, point: point)
                let usable = response.questions.filter { question in
                    guard let answer = question.answer, !answer.isEmpty else { return false }
                    return !question.stem.isEmpty
                }.prefix(4)
                var questions: [ExamPaperQuestion] = []
                for question in usable {
                    let item = ExamPaperQuestion(no: no,
                                                 id: question.id,
                                                 type: question.type ?? "single",
                                                 stem: question.stem,
                                                 options: question.options.map { ExamOption(k: $0.k, v: $0.v) },
                                                 score: 5)
                    questions.append(item)
                    answers[question.id] = OfflineAnswerKey(answer: question.answer ?? "",
                                                            analysis: question.analysis ?? "",
                                                            point: question.knowledge.first ?? point,
                                                            type: question.type ?? "single")
                    no += 1
                }
                if !questions.isEmpty {
                    sections.append(ExamSection(title: point, questions: questions))
                }
            }

            guard !sections.isEmpty else {
                errorText = "这个单元还没有带答案的题目，换一个单元或联网后再试。"
                return
            }

            let paper = ExamPaper(id: "unit-" + token(subject + unit.name) + "-" + Self.stamp(),
                                  title: "\(unit.name) · 单元离线卷",
                                  subject: subject,
                                  created: TaskDate.stampFormatter.string(from: Date()),
                                  minutes: max(15, sections.reduce(0) { $0 + $1.questions.count } * 2),
                                  totalScore: sections.reduce(0) { $0 + $1.questions.reduce(0) { $0 + $1.score } },
                                  sections: sections,
                                  note: "按单元考点从现有题库组卷；只在本机判分与复盘。")
            let pack = OfflineExamPack(id: "pack-unit-" + token(subject + unit.name) + "-" + Self.stamp(),
                                       kind: .unit,
                                       title: "\(unit.name) · 单元离线包",
                                       subject: subject,
                                       createdAt: Self.stamp(),
                                       papers: [OfflineExamPaper(paper: paper, answers: answers)],
                                       submittable: false)
            try save(pack)
            reload()
        } catch {
            errorText = "单元打包失败：\(ExamWorkshopStore.describe(error))"
        }
    }

    func delete(_ pack: OfflineExamPack) {
        let url = OfflineExamPaths.packURL(spaceID: spaceID, packID: pack.id)
        try? fileManager.removeItem(at: url)
        reload()
    }

    // MARK: - 补报

    func syncPending(store: LocalStore) async {
        guard let client else {
            client = await sync?.activeClient()
            guard let client else { return }
        }
        var remaining = OfflineSubmissionStore.load(spaceID: spaceID)
        for row in remaining {
            do {
                _ = try await client.examSubmit(paperID: row.paperID, answers: row.answers)
                remaining.removeAll { $0.id == row.id }
                OfflineSubmissionStore.save(remaining, spaceID: spaceID)
            } catch {
                // 网络或鉴权失败就保留，下次再补。
                break
            }
        }
        pending = remaining
    }

    // MARK: - 私有

    private func answerMap(client: APIClient, subject: String, paper: ExamPaper?) async throws -> [String: OfflineAnswerKey] {
        let bank = try await client.examBank(subject: subject, limit: 2000)
        var map: [String: OfflineAnswerKey] = [:]
        for question in bank.rows {
            guard let answer = question.answer, !answer.isEmpty else { continue }
            map[question.id] = OfflineAnswerKey(answer: answer,
                                                analysis: question.analysis ?? "",
                                                point: question.knowledge.first ?? "",
                                                type: question.type ?? "")
        }
        if let paper {
            let ids = Set(paper.allQuestions.map(\.id))
            if map.keys.contains(where: { ids.contains($0) }) {
                map = map.filter { ids.contains($0.key) }
            }
        }
        return map
    }

    private func save(_ pack: OfflineExamPack) throws {
        let dir = OfflineExamPaths.directory(spaceID: spaceID)
        try fileManager.createDirectory(at: dir, withIntermediateDirectories: true)
        let url = OfflineExamPaths.packURL(spaceID: spaceID, packID: pack.id)
        let data = try JSONEncoder().encode(pack)
        try data.write(to: url, options: .atomic)
    }

    private func token(_ text: String) -> String {
        let hash = Data(text.utf8).reduce(UInt64(5381)) { ($0 << 5) &+ $0 &+ UInt64($1) }
        return String(hash, radix: 16)
    }

    private static func stamp() -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        return formatter.string(from: Date())
    }
}