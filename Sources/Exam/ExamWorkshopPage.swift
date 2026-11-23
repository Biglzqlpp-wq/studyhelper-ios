import SwiftUI

/// 试卷工坊：按科目取题 → 勾选 → 组卷 → 查看 / 导出 PDF。
/// 数据全部来自 Windows 主站的 /api/exam/*，失败一律显式提示，不再静默。
struct ExamWorkshopPage: View {
    @EnvironmentObject private var sync: SyncEngine
    @StateObject private var store = ExamWorkshopStore()
    @State private var confirmClear = false

    var body: some View {
        LSPage(no: "04", en: "EXAM", title: "试卷工坊",
               subtitle: "按科目取题、选题组卷、查看与导出。",
               sideTop: store.sideTopText,
               sideBottom: store.sideBottomText) {

            statusCard

            if let errorText = store.errorText {
                ErrorBanner(message: errorText, onRetry: { Task { await reload() } })
            }
            if let notice = store.notice {
                noticeBanner(notice)
            }

            if store.loadState == .loading {
                loadingCard
            } else {
                subjectSection
                bankSection
                historySection
            }
        }
        .task {
            guard store.loadState == .idle else { return }
            await reload()
        }
        .sheet(item: $store.viewingPaper) { paper in
            ExamPaperSheet(paper: paper)
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            toolbar
        }
        .confirmationDialog("清空已选题目？",
                            isPresented: $confirmClear,
                            titleVisibility: .visible) {
            Button("清空已选", role: .destructive) {
                store.clearSelection()
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text("已选的 \(store.selectedIDs.count) 道题会全部取消，题库本身不受影响。")
        }
    }

    // MARK: - 概览

    private var statusCard: some View {
        DSCard {
            VStack(alignment: .leading, spacing: 10) {
                LSCardHeader(kicker: "EXAM BANK / 题库",
                             tag: store.loadState == .loading ? "LOADING" : "SERVER")
                LSStatStrip(items: [
                    .init(value: "\(store.bankCount)", label: "题目总数"),
                    .init(value: "\(store.subjects.count)", label: "可组科目"),
                    .init(value: "\(store.papers.count)", label: "历史试卷", hot: true)
                ])
                Text(store.connectionText)
                    .font(DS.Typography.label)
                    .foregroundStyle(DS.Palette.text4)
            }
        }
    }

    private var loadingCard: some View {
        DSCard {
            HStack(spacing: 10) {
                ProgressView().tint(DS.Palette.accent)
                Text("正在连接服务端读取题库…")
                    .font(DS.Typography.small)
                    .foregroundStyle(DS.Palette.text3)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func noticeBanner(_ text: String) -> some View {
        HStack(alignment: .top, spacing: 9) {
            Image(systemName: "checkmark.seal")
                .font(.system(size: 11))
                .foregroundStyle(DS.Palette.success)
            Text(text)
                .font(DS.Typography.small)
                .foregroundStyle(DS.Palette.text3)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(11)
        .background(DS.Palette.success.opacity(0.07))
        .overlay(Rectangle().stroke(DS.Palette.success.opacity(0.30), lineWidth: 1))
    }

    // MARK: - 科目

    private var subjectSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            LSSection(index: "01", title: "选择科目", trailing: "\(store.subjects.count)")
            if store.subjects.isEmpty {
                EmptyStateView(icon: "tray",
                               title: "题库还是空的",
                               message: "先在电脑端「试卷工坊」导入或抓取题目，再回到这里组卷。")
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(store.subjects) { subject in
                            Button {
                                Task { await store.selectSubject(subject.name) }
                            } label: {
                                Chip(text: "\(subject.name) \(subject.count)",
                                     tint: store.selectedSubject == subject.name
                                        ? DS.Palette.accent
                                        : DS.Palette.text3)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.vertical, 2)
                }
            }
        }
    }

    // MARK: - 题目

    private var bankSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            LSSection(index: "02", title: "题库选题", trailing: "已选 \(store.selectedIDs.count)")

            if store.bankLoading {
                DSCard {
                    HStack(spacing: 10) {
                        ProgressView().tint(DS.Palette.accent)
                        Text("正在读取「\(store.selectedSubject)」题目…")
                            .font(DS.Typography.small)
                            .foregroundStyle(DS.Palette.text3)
                    }
                }
            } else if store.selectedSubject.isEmpty {
                EmptyStateView(icon: "hand.tap", title: "先选一个科目", message: "上方科目条里选一个，题目会加载到这里。")
            } else if store.bank.isEmpty {
                EmptyStateView(icon: "tray", title: "这个科目还没有题",
                               message: "题库里「\(store.selectedSubject)」暂时没有可用的题，换一科或在电脑端补题。")
            } else {
                DSCard(padding: 12) {
                    VStack(spacing: 0) {
                        ForEach(store.bank) { question in
                            bankRow(question)
                        }
                    }
                }
                Text("当前展示 \(store.bank.count) 道题；勾选后点下方「组卷」。")
                    .font(DS.Typography.label)
                    .foregroundStyle(DS.Palette.text5)
            }
        }
    }

    private func bankRow(_ question: ExamQuestion) -> some View {
        let selected = store.selectedIDs.contains(question.id)
        return Button {
            store.toggle(question.id)
        } label: {
            HStack(alignment: .top, spacing: 9) {
                ZStack {
                    Rectangle()
                        .fill(selected ? DS.Palette.accent : .clear)
                        .overlay(Rectangle().stroke(
                            selected ? DS.Palette.accent : DS.Palette.hairline,
                            lineWidth: 1))
                    if selected {
                        Image(systemName: "checkmark")
                            .font(.system(size: 7, weight: .bold))
                            .foregroundStyle(.white)
                    }
                }
                .frame(width: 14, height: 14)
                .padding(.top, 2)

                VStack(alignment: .leading, spacing: 6) {
                    Text(question.stem)
                        .font(DS.Typography.small)
                        .foregroundStyle(DS.Palette.text2)
                        .multilineTextAlignment(.leading)
                        .lineLimit(2)
                    HStack(spacing: 5) {
                        Chip(text: question.typeLabel,
                             tint: question.type == "single" ? DS.Palette.cold : DS.Palette.text3)
                        if let first = question.knowledge.first {
                            Chip(text: first)
                        }
                        if !question.hasAnswer {
                            Chip(text: "缺答案", tint: DS.Palette.warning)
                        }
                    }
                }
                Spacer(minLength: 0)
            }
            .padding(.vertical, 9)
            .contentShape(Rectangle())
            .overlay(alignment: .bottom) {
                Rectangle().fill(DS.Palette.separator).frame(height: 1)
            }
        }
        .buttonStyle(.plain)
    }

    // MARK: - 底部工具条

    private var toolbar: some View {
        LSToolbar {
            LSToolbarInfo(
                text: "已选 \(store.selectedIDs.count) 题",
                note: store.selectedSubject.isEmpty
                    ? "先选科目再勾题"
                    : "\(store.selectedSubject) · 题库 \(store.bank.count) 道",
                hot: !store.selectedIDs.isEmpty
            )
        } actions: {
            LSToolbarIconButton(icon: "trash",
                                title: "清空",
                                role: .danger,
                                disabled: store.selectedIDs.isEmpty || store.composing) {
                confirmClear = true
            }
            Button {
                Task { await store.compose() }
            } label: {
                Text(store.composing ? "组卷中…" : "组卷")
            }
            .buttonStyle(LSToolbarPrimaryButtonStyle())
            .disabled(store.selectedIDs.isEmpty || store.composing)
            .opacity(store.selectedIDs.isEmpty ? 0.4 : 1)
        }
    }

    // MARK: - 历史

    private var historySection: some View {
        VStack(alignment: .leading, spacing: 8) {
            LSSection(index: "03", title: "历史试卷", trailing: "\(store.papers.count)")

            if store.papers.isEmpty {
                EmptyStateView(icon: "doc.text", title: "还没有历史试卷",
                               message: "第一次组卷成功后，这里会出现可再次查看与导出的试卷。")
            } else {
                DSCard(padding: 12) {
                    VStack(spacing: 0) {
                        ForEach(store.papers) { paper in
                            historyRow(paper)
                        }
                    }
                }
            }
        }
    }

    private func historyRow(_ paper: ExamState.PaperRow) -> some View {
        Button {
            Task { await store.openPaper(paper) }
        } label: {
            HStack(alignment: .center, spacing: 8) {
                VStack(alignment: .leading, spacing: 5) {
                    Text(paper.title)
                        .font(DS.Typography.body)
                        .foregroundStyle(DS.Palette.text1)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                    Text(store.metaLine(paper))
                        .font(DS.Typography.label)
                        .foregroundStyle(DS.Palette.text4)
                }
                Spacer(minLength: 4)
                if store.loadingPaperID == paper.id {
                    ProgressView().tint(DS.Palette.accent)
                } else {
                    HStack(alignment: .firstTextBaseline, spacing: 2) {
                        Text("\(paper.totalScore)")
                            .font(DS.Typography.numericSmall)
                            .foregroundStyle(DS.Palette.success)
                        Text("分")
                            .font(DS.Typography.label)
                            .foregroundStyle(DS.Palette.text5)
                    }
                }
            }
            .padding(.vertical, 9)
            .contentShape(Rectangle())
            .overlay(alignment: .bottom) {
                Rectangle().fill(DS.Palette.separator).frame(height: 1)
            }
        }
        .buttonStyle(.plain)
    }

    private func reload() async {
        let client = await sync.activeClient()
        await store.loadOverview(client: client)
    }
}

// MARK: - 状态

@MainActor
final class ExamWorkshopStore: ObservableObject {
    enum LoadState: Equatable {
        case idle
        case loading
        case ready
        case failed(String)
    }

    @Published private(set) var loadState: LoadState = .idle
    @Published private(set) var subjects: [ExamState.Subject] = []
    @Published private(set) var papers: [ExamState.PaperRow] = []
    @Published private(set) var bankCount = 0
    @Published private(set) var bank: [ExamQuestion] = []
    @Published private(set) var bankLoading = false
    @Published private(set) var composing = false
    @Published private(set) var loadingPaperID: String?
    @Published private(set) var errorText: String?
    @Published private(set) var notice: String?
    @Published var selectedSubject: String = ""
    @Published var selectedIDs: Set<String> = []
    @Published var viewingPaper: ExamPaper?

    private var client: APIClient?

    private static let subjectOrder = ["数学", "物理", "化学", "生物", "语文", "英语", "政治", "历史", "地理", "通用技术"]

    var sideTopText: String {
        bankCount > 0 ? "\(bankCount) 题" : "EXAM"
    }

    var sideBottomText: String {
        papers.isEmpty ? "待组卷" : "\(papers.count) 份历史"
    }

    var connectionText: String {
        guard let client else { return "尚未连接到服务端" }
        let host = client.baseURL.host ?? client.baseURL.absoluteString
        return "服务端：\(host) · 用户：\(client.user)"
    }

    func loadOverview(client: APIClient?) async {
        guard let client else {
            loadState = .failed("没有可用的服务端地址")
            errorText = "找不到可用的同步地址。请到「我的 → 同步设置」确认局域网 IP 或 https://fxerly.asia 可达，再回来重试。"
            return
        }
        self.client = client
        loadState = .loading
        errorText = nil
        notice = nil
        do {
            let state = try await client.examState()
            bankCount = state.bankCount
            subjects = state.subjects
                .filter { $0.count > 0 }
                .sorted { lhs, rhs in
                    let li = Self.subjectOrder.firstIndex(of: lhs.name) ?? 99
                    let ri = Self.subjectOrder.firstIndex(of: rhs.name) ?? 99
                    return li == ri ? lhs.name < rhs.name : li < ri
                }
            papers = state.papers
            if selectedSubject.isEmpty || !subjects.contains(where: { $0.name == selectedSubject }) {
                selectedSubject = subjects.first?.name ?? ""
            }
            loadState = .ready
            if !selectedSubject.isEmpty {
                await loadBank()
            }
        } catch {
            let text = "题库加载失败：\(Self.describe(error))"
            loadState = .failed(text)
            errorText = text
        }
    }

    func selectSubject(_ name: String) async {
        guard name != selectedSubject || bank.isEmpty else { return }
        selectedSubject = name
        selectedIDs = []
        bank = []
        notice = nil
        await loadBank()
    }

    func loadBank() async {
        guard let client, !selectedSubject.isEmpty else { return }
        bankLoading = true
        errorText = nil
        defer { bankLoading = false }
        do {
            let response = try await client.examBank(subject: selectedSubject, limit: 100)
            bank = response.rows.filter { !$0.stem.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
            selectedIDs = selectedIDs.intersection(Set(bank.map(\.id)))
        } catch {
            bank = []
            errorText = "「\(selectedSubject)」题目加载失败：\(Self.describe(error))"
        }
    }

    func toggle(_ id: String) {
        if selectedIDs.contains(id) {
            selectedIDs.remove(id)
        } else {
            selectedIDs.insert(id)
        }
    }

    func clearSelection() {
        selectedIDs.removeAll()
    }

    func compose() async {
        guard let client else {
            errorText = "还没有连接服务端，先重试连接。"
            return
        }
        let picked = bank.filter { selectedIDs.contains($0.id) }
        guard !picked.isEmpty else {
            errorText = "先勾选至少一道题再组卷。"
            return
        }

        composing = true
        errorText = nil
        notice = nil
        defer { composing = false }

        var types: [String] = []
        for question in picked {
            let type = question.type ?? (question.options.isEmpty ? "solve" : "single")
            if !types.contains(type) { types.append(type) }
        }

        let title = "\(selectedSubject) · 选题组卷"
        do {
            let response = try await client.examGenerate(
                subject: selectedSubject,
                questionIDs: picked.map(\.id),
                types: types,
                title: title,
                perScore: 5,
                minutes: max(15, picked.count * 3)
            )
            guard let paper = response.paper else {
                errorText = "组卷失败：服务端没有返回试卷。"
                return
            }
            viewingPaper = paper
            selectedIDs.removeAll()
            notice = "已组卷：\(paper.title) · \(paper.questionCount) 题 / \(paper.totalScore ?? 0) 分"
                + (response.note.map { "（\($0)）" } ?? "")
            await refreshPapers(using: client)
        } catch {
            errorText = "组卷失败：\(Self.describe(error))"
        }
    }

    func openPaper(_ row: ExamState.PaperRow) async {
        guard let client else {
            errorText = "还没有连接服务端，先重试连接。"
            return
        }
        guard loadingPaperID == nil else { return }
        loadingPaperID = row.id
        errorText = nil
        defer { loadingPaperID = nil }
        do {
            viewingPaper = try await client.examPaper(id: row.id)
        } catch {
            errorText = "试卷打开失败：\(Self.describe(error))"
        }
    }

    func metaLine(_ paper: ExamState.PaperRow) -> String {
        var parts: [String] = []
        if !paper.subject.isEmpty { parts.append(paper.subject) }
        if !paper.created.isEmpty { parts.append(paper.created.replacingOccurrences(of: "T", with: " ")) }
        parts.append("\(paper.count) 题")
        parts.append("\(paper.totalScore) 分")
        return parts.joined(separator: " · ")
    }

    private func refreshPapers(using client: APIClient) async {
        guard let state = try? await client.examState() else { return }
        papers = state.papers
        bankCount = state.bankCount
    }

    static func describe(_ error: Error) -> String {
        if let api = error as? APIError {
            return api.localizedDescription
        }
        let ns = error as NSError
        if ns.domain == NSURLErrorDomain || ns.domain == NSPOSIXErrorDomain {
            let failure = APIClient.classify(ns)
            return "\(failure.title)。\(failure.advice)"
        }
        return error.localizedDescription
    }
}
