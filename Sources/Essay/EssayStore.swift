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

    private weak var store: LocalStore?
    private weak var sync: SyncEngine?
    private var user = ""
    private var kindDrafts: [EssayKind: EssayDraft] = [:]
    private var gradeGeneration = 0
    private var historyGeneration = 0
    private var detailGeneration = 0
    private let localCapacity = 20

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
        guard self.user != user else { return }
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
        guard let store else { return }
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

    func grade() async -> EssayEntry? {
        guard !busy, let store, let sync else { return nil }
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
            guard generation == gradeGeneration else { return nil }
            let response = try await client.gradeEssay(
                kind: kind.rawValue,
                prompt: submittedPrompt,
                text: text,
                clientID: UUID().uuidString
            )
            guard generation == gradeGeneration else { return nil }
            guard let entry = response.entry else { throw APIError.badPayload }
            insert(entry)
            remainingToday = max(0, (response.limit ?? 20) - (response.used ?? 0))
            if selectedKind == kind, draft.prompt == submittedPrompt, draft.text == text {
                newEssay()
            }
            return entry
        } catch {
            guard generation == gradeGeneration else { return nil }
            if case APIError.unauthorized = error {
                errorText = "登录凭据已失效。草稿已保留，请重新登录后再批改。"
            } else {
                errorText = error.localizedDescription
            }
            return nil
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
        entries = Array(entries.prefix(localCapacity))
        persistEntries()
        let row = summary(entry)
        remoteHistory.removeAll { $0.id == entry.id }
        remoteHistory.append(row)
    }

    private func persistEntries() {
        guard let store else { return }
        let raw = entries.compactMap { entry -> [String: Any]? in
            guard let data = try? JSONEncoder().encode(entry),
                  let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
            return object
        }
        store.setRawValue(raw, forKey: Self.entriesKey)
    }

    private func summary(_ entry: EssayEntry) -> EssayHistorySummary {
        EssayHistorySummary(
            id: entry.id, kind: entry.kind, kindLabel: entry.kindLabel,
            title: entry.title, createdAt: entry.createdAt, total: entry.report.total,
            maxScore: entry.report.maxScore, overallBand: entry.report.overallBand,
            count: entry.report.count, excerpt: String(entry.text.prefix(90))
        )
    }
}

private extension EssayKind {
    var maximumCharacters: Int { self == .chinese ? 12000 : 6000 }
}
