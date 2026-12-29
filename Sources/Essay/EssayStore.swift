import Foundation
import Combine

/// 草稿与已完成的报告先落本地；服务端历史只用于跨设备找回，不在每次打开时覆盖本地。
@MainActor
final class EssayStore: ObservableObject {
    @Published private(set) var draft = EssayDraft()
    @Published private(set) var entries: [EssayEntry] = []
    @Published private(set) var remoteHistory: [EssayHistorySummary] = []
    @Published private(set) var busy = false
    @Published private(set) var loadingDetail = false
    @Published private(set) var errorText: String?
    @Published private(set) var remainingToday: Int?
    @Published private(set) var progressHint: String?

    private weak var store: LocalStore?
    private weak var sync: SyncEngine?
    private var user = ""
    private var space = ""
    private var revision = 0
    private var epoch = 0
    private var recordsReady = true
    private var active: Bool { !space.isEmpty && space == store?.spaceID && space == sync?.currentSpace }
    private var kindDrafts: [EssayKind: EssayDraft] = [:]
    private var gradeGeneration = 0
    private var historyGeneration = 0
    private var detailGeneration = 0

    private static let draftKey = "ios.essay.draft"
    private static let entriesKey = "ios.essay.reports"

    var selectedKind: EssayKind {
        get { EssayKind(rawValue: draft.kind) ?? .chinese }
        set {
            guard !busy, !loadingDetail, draft.kind != newValue.rawValue else { return }
            kindDrafts[selectedKind] = draft
            draft = kindDrafts[newValue] ?? EssayDraft(kind: newValue.rawValue)
            persistDraft()
        }
    }

    /// 本机完整报告优先；远端独有的记录显示摘要，点开时再取全文。
    var historyRows: [EssayHistorySummary] {
        let localIDs = Set(entries.map(\.id))
        var rows = entries.map { summary($0) }
        rows += remoteHistory.filter { !localIDs.contains($0.id) }
        return rows.sorted {
            ($0.date ?? .distantPast) > ($1.date ?? .distantPast)
        }
    }

    func prepare(store: LocalStore, sync: SyncEngine, user: String) {
        self.store = store
        self.sync = sync
        guard self.user != user || space != store.spaceID else { return }
        space = store.spaceID
        epoch += 1
        progressHint = nil
        self.user = user
        gradeGeneration += 1
        historyGeneration += 1
        detailGeneration += 1
        busy = false
        loadingDetail = false
        errorText = nil
        remainingToday = nil
        entries = []
        remoteHistory = []
        reload()
        Task { await refreshHistory() }
    }

    func reload() {
        guard let store else { return }
        let rawDrafts = store.rawValue(forKey: Self.draftKey) as? [String: Any] ?? [:]
        kindDrafts = [:]
        for kind in EssayKind.allCases {
            if let value = rawDrafts[kind.rawValue] as? [String: Any] {
                kindDrafts[kind] = EssayDraft(
                    kind: kind.rawValue,
                    prompt: value["prompt"] as? String ?? "",
                    text: value["text"] as? String ?? "",
                    updatedAt: (value["updatedAt"] as? Date)
                        ?? (value["updatedAt"] as? String).flatMap(EssayDate.parse)
                        ?? .now
                )
            }
        }
        // 兼容第一版单草稿存档。
        if kindDrafts.isEmpty, let value = rawDrafts["text"] as? String {
            let kind = EssayKind(rawValue: rawDrafts["kind"] as? String ?? "") ?? .chinese
            kindDrafts[kind] = EssayDraft(kind: kind.rawValue, prompt: rawDrafts["prompt"] as? String ?? "", text: value)
        }
        draft = kindDrafts[.chinese] ?? EssayDraft()
        let raw = store.rawValue(forKey: Self.entriesKey) as? [[String: Any]] ?? []
        entries = raw.compactMap { dict in
            guard let data = try? JSONSerialization.data(withJSONObject: dict),
                  let entry = try? JSONDecoder().decode(EssayEntry.self, from: data) else { return nil }
            return entry
        }.sorted {
            ($0.date ?? .distantPast) > ($1.date ?? .distantPast)
        }
        recordsReady = (store.rawValue(forKey:Self.entriesKey) == nil || store.rawValue(forKey:Self.entriesKey) is [[String:Any]]) && raw.count == entries.count
        if !recordsReady { errorText = "有历史报告无法读取，已暂停历史写入。请先备份。" }
    }

    func updatePrompt(_ value: String) {
        guard !busy, !loadingDetail else { return }
        draft.prompt = String(value.prefix(6000))
        draft.updatedAt = .now
    }

    func updateText(_ value: String) {
        guard !busy, !loadingDetail else { return }
        let maximum = selectedKind == .chinese ? 12000 : 6000
        draft.text = String(value.prefix(maximum))
        draft.updatedAt = .now
    }

    func setError(_ message: String?) { errorText = message }

    func saveDraft() {
        kindDrafts[selectedKind] = draft
        persistDraft()
    }

    func newEssay() {
        draft = EssayDraft(kind: selectedKind.rawValue)
        saveDraft()
        errorText = nil
    }

    private func persistDraft() {
        guard active, let store else { return }
        var raw: [String: Any] = [:]
        for (kind, value) in kindDrafts {
            raw[kind.rawValue] = [
                "kind": kind.rawValue,
                "prompt": value.prompt,
                "text": value.text,
                "updatedAt": EssayDate.stamp(value.updatedAt)
            ]
        }
        store.setRawValue(raw, forKey: Self.draftKey)
    }

    /// 本地快评：连上家里电脑时走服务端 v1.2 Python 单一引擎，断网/飞行模式自动切 iPhone 端侧规则秒出分。
    func gradeLocal() async -> EssayEntry? {
        guard !busy else { return nil }
        let kind = selectedKind
        let text = draft.text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard text.count >= 20 else {
            errorText = "作文太短：先写至少 20 个字符，并检查拍照识别结果。"
            return nil
        }
        saveDraft()
        busy = true
        errorText = nil
        progressHint = "正在检查结构与书写…"
        defer { busy = false; progressHint = nil }

        let submitted = draft.prompt
        let generation = gradeGeneration
        let localEntry = await Task.detached(priority:.userInitiated) {
            LocalEssayEvaluator.evaluate(kind: kind, prompt: submitted, text: text)
        }.value
        guard generation == gradeGeneration, active, !Task.isCancelled else { return nil }
        insert(localEntry)
        return localEntry
    }

    /// 电脑离线深评（调用家里电脑 Ollama qwen2.5:1.5b，后台异步轮询进度，0 Token）
    func gradeOfflineDeep() async -> EssayEntry? {
        guard !busy, let sync else { return nil }
        let kind = selectedKind
        let text = draft.text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard text.count >= 20 else {
            errorText = "作文太短：先写至少 20 个字符。"
            return nil
        }
        saveDraft()
        busy = true
        errorText = nil
        progressHint = "正在提交电脑离线深评（qwen2.5:1.5b）…"
        let owner = epoch
        let submitted = draft.prompt
        defer { if owner == epoch { busy = false; progressHint = nil } }
        do {
            guard let client = await sync.activeClient(), owner == epoch, active,
                  LocalStore.accountSpace(client.user) == space else { throw APIError.badPayload }
            let job = try await client.startOfflineDeepEssay(kind:kind.rawValue,prompt:submitted,text:text,submissionID:"ios-deep-"+UUID().uuidString.lowercased())
            guard let jid = job.jobId else { throw APIError.badPayload }
            for _ in 0..<75 {
                try await Task.sleep(nanoseconds:2_000_000_000)
                guard owner == epoch, active else { return nil }
                let reply = try await client.pollEssayJob(id:jid)
                guard owner == epoch, active else { return nil }
                if reply.status == "done", let entry = reply.entry, entry.kind == kind.rawValue,
                   entry.text.trimmingCharacters(in:.whitespacesAndNewlines) == text {
                    insert(entry)
                    return entry
                }
                if reply.status == "failed" || reply.status == "error" { break }
            }
        } catch { if Task.isCancelled { return nil } }
        guard owner == epoch, active else { return nil }
        errorText = "未收到完整电脑报告，已在手机上离线复核。"
        let fallback = LocalEssayEvaluator.evaluate(kind:kind,prompt:submitted,text:text)
        insert(fallback)
        return fallback
    }

    /// 保存修改稿（原文永不覆盖）
    func saveRevision(for entry: EssayEntry, revisedText: String, accepted: [String], rejected: [String]) async -> EssayEntry {
        let trimmed = revisedText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count >= 20 else { return entry }
        guard active, entry.revisions?.last?.text != trimmed else { return entry }
        let owner = epoch
        if !entry.report.isOffline, let sync, let client = await sync.activeClient(),
           owner == epoch, active, LocalStore.accountSpace(client.user) == space,
           let resp = try? await client.saveEssayRevision(id: entry.id, text: trimmed, accepted: accepted, rejected: rejected),
           let updated = resp.entry, updated.id == entry.id, owner == epoch, active {
            insert(updated)
            return updated
        }
        guard owner == epoch, active else { return entry }
        // 断网本地留存修改稿
        let localRep = LocalEssayEvaluator.evaluate(kind: entry.category, prompt: entry.prompt, text: trimmed).report
        var revs = entry.revisions ?? []
        let rev = EssayRevision(
            revId: "rev-\(revs.count + 1)",
            createdAt: EssayDate.stamp(),
            text: trimmed,
            acceptedIssueIds: accepted,
            rejectedIssueIds: rejected,
            localReport: localRep
        )
        revs.append(rev)
        let updated = EssayEntry(
            id: entry.id, kind: entry.kind, kindLabel: entry.kindLabel, title: entry.title,
            createdAt: entry.createdAt, prompt: entry.prompt, text: entry.text, rubric: entry.rubric,
            report: entry.report, model: entry.model, clientID: entry.clientID,
            updatedAtValue: EssayDate.stamp(), primarySource: entry.primarySource,
            consistency: entry.consistency, revisions: revs
        )
        insert(updated)
        return updated
    }

    /// 端到端加密同步作文记录（与 Windows 客户端互通）
    func syncE2EE() async {
        let owner = epoch, rev = revision
        guard active, recordsReady, let sync, let client = await sync.activeClient(), owner == epoch, active,
              rev == revision, LocalStore.accountSpace(client.user) == space else { return }
        let pass = E2EEKeychain.load(user:client.user)
        guard !pass.isEmpty else { return }
        let current: @MainActor () -> Bool = { [weak self] in
            self?.epoch == owner && self?.revision == rev && self?.active == true && !Task.isCancelled
        }
        if let merged = try? await E2EEVaultClient.syncNamespace("essays",localItems:entries,client:client,passphrase:pass,stillCurrent:current), current() {
            entries = merged
            persistEntries()
        }
    }

    func grade() async -> EssayEntry? {
        guard !busy, active, let sync else { return nil }
        let kind = selectedKind
        let text = draft.text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard text.count >= 20 else {
            errorText = "作文太短：先写至少 20 个字符，并检查拍照识别结果。"
            return nil
        }
        guard text.count <= kind.maximumCharacters else {
            errorText = "作文超出长度限制，请删减后再批改。"
            return nil
        }
        saveDraft()
        let submittedPrompt = draft.prompt
        busy = true
        errorText = nil
        gradeGeneration += 1
        let generation = gradeGeneration
        defer { if generation == gradeGeneration { busy = false } }
        do {
            guard let client = await sync.activeClient() else {
                throw APIError.server("连不上服务。草稿已保存在本机，恢复连接后可继续批改。")
            }
            guard generation == gradeGeneration, active, LocalStore.accountSpace(client.user) == space else { return nil }
            let response = try await client.gradeEssay(
                kind: kind.rawValue,
                prompt: submittedPrompt,
                text: text,
                clientID: UUID().uuidString
            )
            guard generation == gradeGeneration, active else { return nil }
            guard let entry = response.entry else { throw APIError.badPayload }
            insert(entry)
            remainingToday = max(0, (response.limit ?? 20) - (response.used ?? 0))
            if selectedKind == kind, draft.prompt == submittedPrompt, draft.text == text {
                newEssay()
            }
            return entry
        } catch {
            guard generation == gradeGeneration else { return nil }
            guard active, !Task.isCancelled else { return nil }
            errorText = "在线报告未通过校验或主站离线。已保留原稿并做结构体检，恢复连接后可重新精批。"
            let entry = await Task.detached(priority:.userInitiated) {
                LocalEssayEvaluator.evaluate(kind:kind,prompt:submittedPrompt,text:text)
            }.value
            guard generation == gradeGeneration, active, !Task.isCancelled else { return nil }
            insert(entry)
            return entry
        }
    }

    func refreshHistory() async {
        guard let sync else { return }
        historyGeneration += 1
        let generation = historyGeneration
        do {
            guard let client = await sync.activeClient() else { return }
            guard generation == historyGeneration else { return }
            let rows = try await client.essayHistory()
            guard generation == historyGeneration else { return }
            remoteHistory = rows
            if entries.isEmpty { errorText = nil }
        } catch {
            guard generation == historyGeneration else { return }
            if case APIError.unauthorized = error {
                errorText = "登录态已失效，暂时只能查看这台设备上的报告。"
            } else if entries.isEmpty {
                errorText = "历史同步失败：\(error.localizedDescription)"
            }
        }
    }

    func openRemote(_ row: EssayHistorySummary) async -> EssayEntry? {
        if let local = entries.first(where: { $0.id == row.id }) { return local }
        guard let sync else { return nil }
        guard !loadingDetail else { return nil }
        loadingDetail = true
        errorText = nil
        detailGeneration += 1
        let generation = detailGeneration
        defer { if generation == detailGeneration { loadingDetail = false } }
        do {
            guard let client = await sync.activeClient() else {
                throw APIError.server("连不上服务，无法打开这条云端报告。")
            }
            guard generation == detailGeneration else { return nil }
            let entry = try await client.essayDetail(id: row.id)
            guard generation == detailGeneration else { return nil }
            insert(entry)
            return entry
        } catch {
            guard generation == detailGeneration else { return nil }
            errorText = error.localizedDescription
            return nil
        }
    }

    func deleteLocal(_ id: String) {
        guard let entry = entries.first(where: { $0.id == id }) else { return }
        entries.removeAll { $0.id == id }
        persistEntries()
        let row = summary(entry)
        if !remoteHistory.contains(where: { $0.id == row.id }) {
            remoteHistory.append(row)
        }
    }

    private func insert(_ entry: EssayEntry) {
        entries.removeAll { $0.id == entry.id }
        entries.insert(entry, at: 0)
        persistEntries()
        let row = summary(entry)
        remoteHistory.removeAll { $0.id == entry.id }
        remoteHistory.append(row)
    }

    private func persistEntries() {
        guard active, recordsReady, let store else { return }
        revision += 1
        let raw = entries.compactMap { entry -> [String: Any]? in
            guard let data = try? JSONEncoder().encode(entry),
                  let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
            return object
        }
        guard raw.count == entries.count else { errorText = "报告编码失败，原记录已保留。"; return }
        do {
            _ = try store.commitStudyEdit(owner:space,version:store.dataVersion,keys:[Self.entriesKey]) {
                $0[Self.entriesKey] = raw
            }
        } catch { errorText = "报告未保存，请先检查本机剩余空间。" }
    }

    private func summary(_ entry: EssayEntry) -> EssayHistorySummary {
        EssayHistorySummary(
            id: entry.id, kind: entry.kind, kindLabel: entry.kindLabel,
            title: entry.title, createdAt: entry.createdAt, total: entry.report.total,
            maxScore: entry.report.maxScore, overallBand: entry.report.overallBand,
            count: entry.report.count, excerpt: String(entry.text.prefix(90)),
            primarySource: entry.primarySource ?? entry.report.evaluationSource,
            revisionCount: entry.revisions?.count ?? 0
        )
    }
}

private extension EssayKind {
    var maximumCharacters: Int { self == .chinese ? 12000 : 6000 }
}
