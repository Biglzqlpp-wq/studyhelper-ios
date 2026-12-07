import CryptoKit
import Foundation
import UIKit

// MARK: - Today OS 3.0 考后四步复盘数据模型与双轨引擎（Node Core SQLite WAL + 本地离线降级）

enum ReviewOutcomeKind: String, Codable, CaseIterable, Identifiable {
    case wrong = "wrong"
    case guessed = "guessed"
    case processError = "process_error"

    var id: String { rawValue }

    var label: String {
        switch self {
        case .wrong: return "错题"
        case .guessed: return "蒙对"
        case .processError: return "过程错"
        }
    }
}

enum ReviewReasonTag: String, Codable, CaseIterable, Identifiable {
    case reading = "审题遗漏"
    case concept = "概念不清"
    case calculation = "计算失误"
    case model = "模型未识别"
    case time = "时间不够"
    case boundary = "定义域/分类漏讨论"

    var id: String { rawValue }
}

enum MasteryEvidenceStage: String, Codable, CaseIterable, Identifiable {
    case unverified = "unverified"
    case corrected = "corrected"
    case independentOnce = "independent_once"
    case spacedMastered = "spaced_mastered"

    var id: String { rawValue }

    var label: String {
        switch self {
        case .unverified: return "待验证"
        case .corrected: return "已订正"
        case .independentOnce: return "独立做对 1 次"
        case .spacedMastered: return "间隔独立稳固"
        }
    }

    var shortBadge: String {
        switch self {
        case .unverified: return "L0 待验证"
        case .corrected: return "L1 已订正"
        case .independentOnce: return "L2 独对"
        case .spacedMastered: return "L3 稳固"
        }
    }
}

struct ReviewQuestionEntry: Codable, Identifiable, Equatable {
    let id: String
    var questionNo: String
    var knowledgeTag: String
    var outcome: ReviewOutcomeKind
    var reasons: [ReviewReasonTag]
    /// 三份独立留档：① 原图文件名 ② 原始 OCR 文本 ③ 人工修订文本
    var originalImageFile: String?
    var ocrRawText: String
    var editedText: String
    /// #8 指尖辅助线/受力涂鸦独立透明 PNG 文件名（绝不破坏原图）
    var sketchOverlayFile: String?
    /// #21 我的手写解答图文件名（用于滑动对比镜）
    var userAttemptImageFile: String?
    var standardSolutionText: String
    var mastery: MasteryEvidenceStage
}

struct ExamReviewSessionV3: Codable, Identifiable, Equatable {
    let id: String
    let sourceHash: String
    var title: String
    var subject: String
    var examDate: String
    var scoreText: String
    var entries: [ReviewQuestionEntry]
    var syncedToNode: Bool
    var updatedAt: String
}

struct TargetShortPackItem: Codable, Identifiable, Equatable {
    let id: String
    let subject: String
    let typeLabel: String
    let stem: String
    let options: [String]
    let answer: String
    let analysis: String
    let knowledge: String
    let estimatedMinutes: Int
    var mastery: MasteryEvidenceStage
}

struct TargetShortPackV3: Codable, Identifiable, Equatable {
    let id: String
    let title: String
    let subject: String
    let source: String // "node-core-approved" | "ios-local-bank-approved"
    let totalMinutes: Int
    let createdAt: String
    var items: [TargetShortPackItem]
}

@MainActor
final class ExamReviewV3Store: ObservableObject {
    static let shared = ExamReviewV3Store()

    @Published private(set) var sessions: [ExamReviewSessionV3] = []
    @Published private(set) var generatedPacks: [TargetShortPackV3] = []

    private let sessionsKey = "todayos.review.v3.sessions"
    private let packsKey = "todayos.review.v3.packs"

    private init() {
        loadAll()
    }

    static func assetsDir() -> URL {
        let base = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        let dir = base.appendingPathComponent("ExamReviewV3Assets", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    func saveImageAsset(_ image: UIImage, prefix: String, png: Bool = false) -> String? {
        let name = "\(prefix)-\(UUID().uuidString.prefix(8)).\(png ? "png" : "jpg")"
        let url = Self.assetsDir().appendingPathComponent(name)
        let data = png ? image.pngData() : image.jpegData(compressionQuality: 0.82)
        guard let data else { return nil }
        do {
            try data.write(to: url, options: .atomic)
            return name
        } catch {
            return nil
        }
    }

    func loadImageAsset(_ filename: String?) -> UIImage? {
        guard let filename, !filename.isEmpty else { return nil }
        let url = Self.assetsDir().appendingPathComponent(filename)
        guard let data = try? Data(contentsOf: url) else { return nil }
        return UIImage(data: data)
    }

    static func makeSourceHash(subject: String, title: String, examDate: String) -> String {
        let raw = "\(subject.trimmingCharacters(in: .whitespaces))|\(title.trimmingCharacters(in: .whitespaces).lowercased())|\(examDate.trimmingCharacters(in: .whitespaces))"
        let digest = SHA256.hash(data: Data(raw.utf8))
        return digest.prefix(8).map { String(format: "%02x", $0) }.joined()
    }

    /// 同卷幂等保存复盘会话，在线同步至电脑端 /api/v3/review/sessions（SQLite WAL）。
    @discardableResult
    func upsertSession(title: String,
                       subject: String,
                       examDate: String,
                       scoreText: String,
                       entries: [ReviewQuestionEntry],
                       sync: SyncEngine) async -> ExamReviewSessionV3 {
        let cleanTitle = title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? "\(subject)考后复盘"
            : title.trimmingCharacters(in: .whitespacesAndNewlines)
        let hash = Self.makeSourceHash(subject: subject, title: cleanTitle, examDate: examDate)

        var session: ExamReviewSessionV3
        if let idx = sessions.firstIndex(where: { $0.sourceHash == hash }) {
            session = sessions[idx]
            session.title = cleanTitle
            session.scoreText = scoreText
            session.entries = entries
            session.updatedAt = LearningEventV1.isoTimestamp()
            sessions[idx] = session
        } else {
            session = ExamReviewSessionV3(
                id: UUID().uuidString.lowercased(),
                sourceHash: hash,
                title: cleanTitle,
                subject: subject,
                examDate: examDate,
                scoreText: scoreText,
                entries: entries,
                syncedToNode: false,
                updatedAt: LearningEventV1.isoTimestamp()
            )
            sessions.insert(session, at: 0)
        }

        // 推送到电脑 Node 3.0 核心（失败保留本地已保存状态）
        let itemsPayload: [[String: Any]] = entries.map { e in
            [
                "questionNo": e.questionNo,
                "knowledgeTag": e.knowledgeTag,
                "outcome": e.outcome.rawValue,
                "reasons": e.reasons.map(\.rawValue),
                "ocrRaw": e.ocrRawText,
                "editedText": e.editedText,
                "mastery": e.mastery.rawValue
            ]
        }
        let body: [String: Any] = [
            "sourceHash": hash,
            "title": cleanTitle,
            "subject": subject,
            "examDate": examDate,
            "scoreText": scoreText,
            "items": itemsPayload
        ]
        if let res = await TodayOSCoreMonitor.postJSON(path: "api/v3/review/sessions", body: body, sync: sync, timeout: 6),
           (res["ok"] as? Bool) == true {
            if let idx = sessions.firstIndex(where: { $0.sourceHash == hash }) {
                sessions[idx].syncedToNode = true
                session = sessions[idx]
            }
        }
        persistAll()
        return session
    }

    /// 生成 15-20 分钟 A4 靶向短卷（硬锁定只抽 approved 题库，0 泄露 pending）。
    func generateTargetShortPack(session: ExamReviewSessionV3,
                                 targetMinutes: Int = 18,
                                 sync: SyncEngine) async -> TargetShortPackV3 {
        let weakTags = Array(Set(session.entries.map(\.knowledgeTag).filter { !$0.isEmpty }))
        let body: [String: Any] = [
            "subject": session.subject,
            "sessionId": session.id,
            "targetMinutes": targetMinutes,
            "weakKnowledge": weakTags,
            "approvedOnly": true
        ]

        // 1. 优先从电脑端 SQLite WAL / sqe_v2.db 抽 approved 短卷
        if let res = await TodayOSCoreMonitor.postJSON(path: "api/v3/review/packs/generate", body: body, sync: sync, timeout: 6),
           (res["ok"] as? Bool) == true,
           let rawQuestions = (res["questions"] as? [[String: Any]]) ?? ((res["pack"] as? [String: Any])?["questions"] as? [[String: Any]]),
           !rawQuestions.isEmpty {
            let items: [TargetShortPackItem] = rawQuestions.map { q in
                let opts = (q["options"] as? [String]) ?? []
                return TargetShortPackItem(
                    id: (q["id"] as? String) ?? UUID().uuidString.lowercased(),
                    subject: (q["subject"] as? String) ?? session.subject,
                    typeLabel: (q["type"] as? String) ?? "解答/综合",
                    stem: (q["stem"] as? String) ?? "",
                    options: opts,
                    answer: (q["answer"] as? String) ?? "见教材或解析",
                    analysis: (q["analysis"] as? String) ?? "请先独立完成再核对过程。",
                    knowledge: (q["knowledge"] as? String) ?? weakTags.first ?? session.subject,
                    estimatedMinutes: (q["estimatedMinutes"] as? Int) ?? 4,
                    mastery: .unverified
                )
            }
            let totalM = items.reduce(0) { $0 + $1.estimatedMinutes }
            let pack = TargetShortPackV3(
                id: (res["packId"] as? String) ?? UUID().uuidString.lowercased(),
                title: "\(session.title) · \(max(15, min(22, totalM)))分钟靶向短卷",
                subject: session.subject,
                source: "node-core-approved",
                totalMinutes: totalM,
                createdAt: LearningEventV1.isoTimestamp(),
                items: items
            )
            generatedPacks.insert(pack, at: 0)
            persistAll()
            return pack
        }

        // 2. 电脑离线：从 iOS 内嵌 301 道已审 LocalExamBank 应急生成 15-20 分钟短卷
        let bank = LocalExamBank.shared
        let pool = bank.questions(subject: session.subject)
        let effectivePool = pool.isEmpty ? bank.allQuestions() : pool

        // 优先命中薄弱标签的题，其次补足到 18 分钟预算
        var picked: [ExamQuestion] = []
        var usedMinutes = 0
        let matched: [ExamQuestion] = effectivePool.filter { q in
            weakTags.contains { tag in
                q.knowledge.contains(where: { $0.contains(tag) }) || q.stem.contains(tag)
            }
        }
        let matchedIDs = Set(matched.map { $0.id })
        let rest: [ExamQuestion] = effectivePool.filter { !matchedIDs.contains($0.id) }
        let ordered: [ExamQuestion] = matched + rest
        for q in ordered {
            let est = (q.type == "solve" || q.type == "solution") ? 6 : 3
            if usedMinutes + est > targetMinutes + 2 && !picked.isEmpty { break }
            picked.append(q)
            usedMinutes += est
            if picked.count >= 5 || usedMinutes >= targetMinutes { break }
        }

        let items: [TargetShortPackItem] = picked.map { q in
            let optLines = q.options.map { o in o.k.isEmpty ? o.v : "\(o.k). \(o.v)" }
            let est = (q.type == "solve" || q.type == "solution") ? 6 : 3
            return TargetShortPackItem(
                id: q.id,
                subject: q.subject ?? session.subject,
                typeLabel: q.typeLabel,
                stem: q.stem,
                options: optLines,
                answer: q.answer ?? "请对照标准步骤核对",
                analysis: q.analysis ?? "独立完成后标记真实掌握阶段。",
                knowledge: q.knowledge.first ?? weakTags.first ?? session.subject,
                estimatedMinutes: est,
                mastery: .unverified
            )
        }

        let pack = TargetShortPackV3(
            id: UUID().uuidString.lowercased(),
            title: "\(session.title) · \(max(12, usedMinutes))分钟离线短卷",
            subject: session.subject,
            source: "ios-local-bank-approved",
            totalMinutes: max(12, usedMinutes),
            createdAt: LearningEventV1.isoTimestamp(),
            items: items
        )
        generatedPacks.insert(pack, at: 0)
        persistAll()
        return pack
    }

    /// 回填四阶掌握证据链（同时写入本地 LearningEventStore 与电脑端 /api/v3/review/evidence）。
    func recordMasteryEvidence(packID: String,
                               itemID: String,
                               stage: MasteryEvidenceStage,
                               sync: SyncEngine) async {
        guard let pIdx = generatedPacks.firstIndex(where: { $0.id == packID }),
              let iIdx = generatedPacks[pIdx].items.firstIndex(where: { $0.id == itemID }) else {
            return
        }
        generatedPacks[pIdx].items[iIdx].mastery = stage
        let item = generatedPacks[pIdx].items[iIdx]
        persistAll()

        // 仅当独立做对才记录为独立掌握证据，严防看解析虚标掌握
        let evidenceKind: LearningEvidenceType = {
            switch stage {
            case .spacedMastered: return .spacedIndependentCorrect
            case .independentOnce: return .independentCorrect
            case .corrected: return .afterAnswer
            case .unverified: return .selfReport
            }
        }()
        if let ev = LearningEventV1.answer(
            questionId: item.id,
            subject: item.subject,
            knowledgeIds: [item.knowledge],
            evidence: evidenceKind,
            result: evidenceKind.expectedResult
        ) {
            LearningEventStore.shared.record(ev)
        }

        let body: [String: Any] = [
            "packId": packID,
            "questionId": item.id,
            "subject": item.subject,
            "knowledge": item.knowledge,
            "stage": stage.rawValue,
            "independent": evidenceKind.isIndependent
        ]
        _ = await TodayOSCoreMonitor.postJSON(path: "api/v3/review/evidence", body: body, sync: sync, timeout: 4)
    }

    /// #20 构建 A4 靶向短卷 HTML（支持脱敏开关：发给打印店/同学时隐藏姓名、考分与私密失因备注）。
    func buildShortPackPrintDocument(pack: TargetShortPackV3,
                                     session: ExamReviewSessionV3?,
                                     desensitized: Bool) -> StudyPrintDocument {
        let safeTitle = desensitized ? "\(pack.subject) 专项巩固短卷（\(pack.totalMinutes) 分钟）" : pack.title
        let subline = desensitized
            ? "科目：\(pack.subject) · 建议限时：\(pack.totalMinutes) 分钟 · 脱敏打印版"
            : "科目：\(pack.subject) · 原始卷：\(session?.title ?? "考后复盘") · 考分：\(session?.scoreText.isEmpty == false ? session!.scoreText : "未填") · 建议限时：\(pack.totalMinutes) 分钟"

        var bodyHTML = ""
        for (idx, q) in pack.items.enumerated() {
            let optHTML = q.options.isEmpty ? "" : "<ul style='margin:6px 0 8px 18px;padding:0;'>" + q.options.map { "<li>\(escapeHTML($0))</li>" }.joined() + "</ul>"
            bodyHTML += """
            <div style="margin-bottom:18px;padding-bottom:12px;border-bottom:1px dashed #ccc;page-break-inside:avoid;">
              <div style="font-weight:bold;font-size:14px;margin-bottom:6px;">
                第 \(idx + 1) 题［\(escapeHTML(q.typeLabel)) · 考点：\(escapeHTML(q.knowledge)) · 约 \(q.estimatedMinutes) 分钟］
              </div>
              <div style="font-size:13.5px;line-height:1.65;">\(escapeHTML(q.stem))</div>
              \(optHTML)
              <div style="height:68px;border:1px dotted #ddd;margin-top:8px;padding:4px 8px;color:#999;font-size:11px;">独立作答区：</div>
            </div>
            """
        }

        // 答案参考附在末尾便于对折核对
        var ansHTML = ""
        for (idx, q) in pack.items.enumerated() {
            ansHTML += "<p style='font-size:12px;margin:4px 0;'><b>第 \(idx + 1) 题参考：</b>\(escapeHTML(q.answer)) — \(escapeHTML(q.analysis))</p>"
        }

        let html = """
        <!doctype html><html><head><meta charset="utf-8"><style>
        body { font-family: -apple-system, "PingFang SC", sans-serif; color: #111; margin: 0; padding: 12px; }
        h1 { font-size: 18px; margin: 0 0 6px; }
        .meta { font-size: 12px; color: #555; margin-bottom: 14px; padding-bottom: 8px; border-bottom: 2px solid #222; }
        .ans { margin-top: 24px; padding-top: 12px; border-top: 2px solid #333; page-break-before: auto; }
        </style></head><body>
        <h1>\(escapeHTML(safeTitle))</h1>
        <div class="meta">\(escapeHTML(subline))</div>
        \(bodyHTML)
        <div class="ans"><div style="font-weight:bold;font-size:13px;margin-bottom:6px;">参考答案与核对提示（独立做完后再看）</div>\(ansHTML)</div>
        </body></html>
        """
        return StudyPrintDocument(
            kind: .mistakes,
            title: safeTitle,
            subtitle: subline,
            html: html,
            itemCount: pack.items.count,
            estimatedPages: max(1, (pack.items.count + 2) / 3)
        )
    }

    /// #19 把当前复盘里收集的错题切块与修订题干本地 0 Token 排版成 A4 错题小册子 PDF。
    func buildMistakeBookletPDF(session: ExamReviewSessionV3, desensitized: Bool) -> URL? {
        let title = desensitized ? "\(session.subject) 精选错题重做册" : "\(session.title) · 个人错题重做册"
        var html = """
        <!doctype html><html><head><meta charset="utf-8"><style>
        body { font-family: -apple-system, "PingFang SC", sans-serif; color: #111; padding: 10px; }
        h1 { font-size: 18px; margin: 0 0 4px; }
        .meta { font-size: 11.5px; color: #555; border-bottom: 2px solid #111; padding-bottom: 8px; margin-bottom: 14px; }
        .item { margin-bottom: 18px; padding-bottom: 10px; border-bottom: 1px solid #ddd; page-break-inside: avoid; }
        .box { height: 74px; border: 1px dashed #bbb; margin-top: 8px; padding: 4px 8px; font-size: 11px; color: #888; }
        </style></head><body>
        <h1>\(escapeHTML(title))</h1>
        <div class="meta">日期：\(escapeHTML(session.examDate)) · 科目：\(escapeHTML(session.subject)) · 共 \(session.entries.count) 题\(desensitized ? " · 脱敏版" : "")</div>
        """
        for (idx, e) in session.entries.enumerated() {
            let reasonLine = desensitized ? "" : "<div style='font-size:11.5px;color:#666;margin:4px 0;'>类型：\(e.outcome.label) · 失因：\(e.reasons.map(\.rawValue).joined(separator: " / "))</div>"
            let stem = e.editedText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? e.ocrRawText : e.editedText
            html += """
            <div class="item">
              <div style="font-weight:bold;font-size:13.5px;">#\(idx + 1) 题号 \(escapeHTML(e.questionNo)) · 考点：\(escapeHTML(e.knowledgeTag.isEmpty ? session.subject : e.knowledgeTag))</div>
              \(reasonLine)
              <div style="font-size:13px;line-height:1.6;margin-top:4px;">\(escapeHTML(stem.isEmpty ? "（见原卷扫描图）" : stem))</div>
              <div class="box">独立重做区（切勿照抄解析）：</div>
            </div>
            """
        }
        html += "</body></html>"
        let doc = StudyPrintDocument(
            kind: .mistakes,
            title: title,
            subtitle: "\(session.subject) · \(session.entries.count) 题",
            html: html,
            itemCount: session.entries.count,
            estimatedPages: max(1, (session.entries.count + 2) / 3)
        )
        guard let data = StudyPrintService.pdfData(from: doc) else { return nil }
        return StudyPrintService.writeTemporary(data, title: title)
    }

    /// 供「考前 10 分钟口袋急救屏」和「黑屏 3 分钟口播」读取最近真实 Top 失因警钟。
    func topRecentReasons(subject: String? = nil, limit: Int = 5) -> [(tag: String, count: Int)] {
        var counts: [String: Int] = [:]
        for s in sessions {
            if let subject, !subject.isEmpty, s.subject != subject { continue }
            for e in s.entries {
                for r in e.reasons {
                    counts[r.rawValue, default: 0] += 1
                }
            }
        }
        return counts.sorted { $0.value > $1.value }.prefix(limit).map { ($0.key, $0.value) }
    }

    private func escapeHTML(_ text: String) -> String {
        text
            .replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\n", with: "<br/>")
    }

    private func loadAll() {
        let d = UserDefaults.standard
        if let raw = d.data(forKey: sessionsKey),
           let decoded = try? JSONDecoder().decode([ExamReviewSessionV3].self, from: raw) {
            sessions = decoded
        }
        if let rawP = d.data(forKey: packsKey),
           let decodedP = try? JSONDecoder().decode([TargetShortPackV3].self, from: rawP) {
            generatedPacks = decodedP
        }
    }

    private func persistAll() {
        let d = UserDefaults.standard
        if let raw = try? JSONEncoder().encode(Array(sessions.prefix(30))) {
            d.set(raw, forKey: sessionsKey)
        }
        if let rawP = try? JSONEncoder().encode(Array(generatedPacks.prefix(20))) {
            d.set(rawP, forKey: packsKey)
        }
    }
}
