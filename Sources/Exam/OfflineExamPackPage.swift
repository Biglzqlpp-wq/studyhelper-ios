import SwiftUI

struct OfflineExamPackPage: View {
    @EnvironmentObject private var localStore: LocalStore
    @EnvironmentObject private var sync: SyncEngine
    @StateObject private var store = OfflineExamPackStore.shared

    @State private var subject = ""
    @State private var message: String?
    @State private var pendingDelete: OfflineExamPack?

    private var subjects: [String] {
        store.state?.subjects.map(\.name) ?? []
    }

    private var papers: [ExamState.PaperRow] {
        guard let rows = store.state?.papers else { return [] }
        guard !subject.isEmpty else { return rows }
        return rows.filter { $0.subject == subject }
    }

    var body: some View {
        LSPage(no: "OFF", en: "OFFLINE EXAM", title: "考前离线包",
               subtitle: "提前下载整卷、科目或单元；断网也能作答、存草稿，联网自动补报判分。",
               sideTop: "\(store.packs.count) 包", sideBottom: "OFFLINE") {

            statusCard
            pendingCard
            catalogCard
            subjectCard
            unitCard
            localPacks
        }
        .task {
            await store.prepare(store: localStore, sync: sync)
            await store.loadCatalog()
        }
        .onChange(of: subject) { _, value in
            guard !value.isEmpty else { return }
            Task { await store.loadUnits(subject: value) }
        }
        .confirmationDialog("删除这个离线包？",
                            isPresented: Binding(get: { pendingDelete != nil },
                                                 set: { if !$0 { pendingDelete = nil } }),
                            titleVisibility: .visible) {
            Button("删除", role: .destructive) {
                if let pack = pendingDelete { store.delete(pack) }
                pendingDelete = nil
            }
            Button("取消", role: .cancel) { pendingDelete = nil }
        } message: {
            Text("已下载的题面与答案副本会被删除，不影响服务端数据。")
        }
        .alert("考前离线包", isPresented: Binding(get: { message != nil },
                                               set: { if !$0 { message = nil } })) {
            Button("好", role: .cancel) { message = nil }
        } message: {
            Text(message ?? "")
        }
    }

    private var statusCard: some View {
        DSCard {
            VStack(alignment: .leading, spacing: DS.Spacing.sm) {
                LSCardHeader(kicker: "STATUS / 下载状态", tag: store.building ? "下载中" : "就绪")
                if store.building {
                    HStack(spacing: DS.Spacing.sm) {
                        ProgressView().scaleEffect(0.7).tint(DS.Palette.accent)
                        Text(store.progressText.isEmpty ? "正在准备…" : store.progressText)
                            .font(DS.Typography.small)
                            .foregroundStyle(DS.Palette.text3)
                            .lineLimit(2)
                    }
                } else {
                    LSStatStrip(items: [
                        .init(value: "\(store.packs.count)", label: "离线包", hot: true),
                        .init(value: "\(store.packs.reduce(0) { $0 + $1.questionCount })", label: "题目"),
                        .init(value: "\(store.pending.count)", label: "待补报")
                    ])
                }
                if let error = store.errorText {
                    Text(error)
                        .font(DS.Typography.small)
                        .foregroundStyle(DS.Palette.warning)
                        .lineSpacing(2)
                }
                Text("判分只用现有题库答案做比对，不调用生成式 AI；单元包是本地按考点拼出的卷，只在本机判分。")
                    .font(DS.Typography.small)
                    .foregroundStyle(DS.Palette.text5)
                    .lineSpacing(2)
            }
        }
    }

    @ViewBuilder
    private var pendingCard: some View {
        if !store.pending.isEmpty {
            DSCard {
                VStack(alignment: .leading, spacing: DS.Spacing.sm) {
                    LSCardHeader(kicker: "PENDING / 待补报", tag: "\(store.pending.count)")
                    Text("离线交卷的作答已保存在本机，联网后按原试卷重新提交，服务端会重新判分并入库。")
                        .font(DS.Typography.small)
                        .foregroundStyle(DS.Palette.text3)
                        .lineSpacing(2)
                    Button {
                        Task {
                            await store.syncPending(store: localStore)
                            message = store.pending.isEmpty ? "已全部补报。" : "仍有 \(store.pending.count) 份未补报，检查网络后重试。"
                        }
                    } label: {
                        Text("立即补报").frame(maxWidth: .infinity)
                    }
                    .buttonStyle(LSButtonStyle(kind: .ghost))
                }
            }
        }
    }

    private var catalogCard: some View {
        DSCard {
            VStack(alignment: .leading, spacing: DS.Spacing.sm) {
                LSCardHeader(kicker: "CATALOG / 按整卷下载", tag: store.state == nil ? "未连接" : "\(papers.count) 份")
                if store.state == nil {
                    Text("连接服务端后会列出科目与历史试卷；也可以只用随包题库资料。")
                        .font(DS.Typography.small)
                        .foregroundStyle(DS.Palette.text4)
                    Button {
                        Task { await store.loadCatalog(force: true) }
                    } label: {
                        Text("重新读取题库目录").frame(maxWidth: .infinity)
                    }
                    .buttonStyle(LSButtonStyle(kind: .ghost))
                } else {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: DS.Spacing.tight) {
                            chip("全部", active: subject.isEmpty) { subject = "" }
                            ForEach(subjects, id: \.self) { item in
                                chip(item, active: subject == item) { subject = item }
                            }
                        }
                    }
                    if papers.isEmpty {
                        Text("这个科目还没有历史试卷。")
                            .font(DS.Typography.small)
                            .foregroundStyle(DS.Palette.text4)
                    } else {
                        ForEach(papers) { row in
                            paperRow(row)
                        }
                    }
                }
            }
        }
    }

    private func paperRow(_ row: ExamState.PaperRow) -> some View {
        HStack(spacing: DS.Spacing.sm) {
            VStack(alignment: .leading, spacing: DS.Spacing.xxs) {
                Text(row.title)
                    .font(DS.Typography.bodyStrong)
                    .foregroundStyle(DS.Palette.text1)
                    .lineLimit(1)
                Text("\(row.subject) · \(row.count) 题 · \(row.totalScore) 分")
                    .font(DS.Typography.small)
                    .foregroundStyle(DS.Palette.text4)
            }
            Spacer(minLength: 4)
            if alreadyPacked(paperID: row.id) {
                LSTag(text: "已下载", tone: .cold)
            } else {
                Button("下载") {
                    Task {
                        await store.buildPaper(row)
                        if store.errorText == nil { message = "《\(row.title)》已加入离线包。" }
                    }
                }
                .buttonStyle(LSButtonStyle(kind: .ghost, compact: true))
                .disabled(store.building)
            }
        }
        .padding(.vertical, DS.Spacing.tight)
        .overlay(alignment: .bottom) {
            Rectangle().fill(DS.Palette.separator).frame(height: 1)
        }
    }

    private var subjectCard: some View {
        DSCard {
            VStack(alignment: .leading, spacing: DS.Spacing.sm) {
                LSCardHeader(kicker: "SUBJECT / 按科目打包", tag: subject.isEmpty ? "先选科目" : subject)
                Text("一次下载该科目最近 20 份试卷；适合期末或模考前把整科资料带走。")
                    .font(DS.Typography.small)
                    .foregroundStyle(DS.Palette.text4)
                    .lineSpacing(2)
                Button {
                    guard !subject.isEmpty else {
                        message = "先在上面选一个科目。"
                        return
                    }
                    Task {
                        await store.buildSubject(subject)
                        if store.errorText == nil { message = "\(subject) 科目离线包已生成。" }
                    }
                } label: {
                    Text(subject.isEmpty ? "选择科目后可打包" : "打包 \(subject)")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(LSButtonStyle(kind: .ghost))
                .disabled(subject.isEmpty || store.building)
            }
        }
    }

    private var unitCard: some View {
        DSCard {
            VStack(alignment: .leading, spacing: DS.Spacing.sm) {
                LSCardHeader(kicker: "UNIT / 按单元打包", tag: subject.isEmpty ? "先选科目" : "\(store.units.count) 单元")
                if subject.isEmpty {
                    Text("选择科目后，会按服务端考点图列出单元，每个单元最多取 3 个考点、约 12 道带答案的题。")
                        .font(DS.Typography.small)
                        .foregroundStyle(DS.Palette.text4)
                        .lineSpacing(2)
                } else if store.units.isEmpty {
                    Button {
                        Task { await store.loadUnits(subject: subject) }
                    } label: {
                        Text("读取 \(subject) 单元列表").frame(maxWidth: .infinity)
                    }
                    .buttonStyle(LSButtonStyle(kind: .ghost))
                } else {
                    ForEach(store.units) { unit in
                        HStack(spacing: DS.Spacing.sm) {
                            VStack(alignment: .leading, spacing: DS.Spacing.xxs) {
                                Text(unit.name)
                                    .font(DS.Typography.bodyStrong)
                                    .foregroundStyle(DS.Palette.text1)
                                Text("\(unit.pointCount) 个考点 · 已练 \(unit.attempts) 次")
                                    .font(DS.Typography.small)
                                    .foregroundStyle(DS.Palette.text4)
                            }
                            Spacer(minLength: 4)
                            Button("下载") {
                                Task {
                                    await store.buildUnit(subject: subject, unit: unit)
                                    if store.errorText == nil { message = "\(unit.name) 单元离线包已生成。" }
                                }
                            }
                            .buttonStyle(LSButtonStyle(kind: .ghost, compact: true))
                            .disabled(store.building)
                        }
                        .padding(.vertical, DS.Spacing.tight)
                        .overlay(alignment: .bottom) {
                            Rectangle().fill(DS.Palette.separator).frame(height: 1)
                        }
                    }
                }
            }
        }
    }

    private var localPacks: some View {
        VStack(alignment: .leading, spacing: DS.Spacing.sm) {
            LSSection(index: "01", title: "已下载", trailing: "\(store.packs.count)")
            if store.packs.isEmpty {
                DSCard {
                    Text("还没有离线包。上方选一份整卷、一个科目或单元开始下载。")
                        .font(DS.Typography.small)
                        .foregroundStyle(DS.Palette.text4)
                        .lineSpacing(2)
                }
            } else {
                ForEach(store.packs) { pack in
                    packCard(pack)
                }
            }
        }
    }

    private func packCard(_ pack: OfflineExamPack) -> some View {
        DSCard(padding: DS.Spacing.md) {
            VStack(alignment: .leading, spacing: DS.Spacing.sm) {
                HStack(spacing: DS.Spacing.sm) {
                    VStack(alignment: .leading, spacing: DS.Spacing.xxs) {
                        Text(pack.title)
                            .font(DS.Typography.bodyStrong)
                            .foregroundStyle(DS.Palette.text1)
                            .lineLimit(1)
                        Text("\(pack.kind.title) · \(pack.papers.count) 份卷 · \(pack.questionCount) 题 · \(pack.submittable ? "可补报" : "仅本机")")
                            .font(DS.Typography.small)
                            .foregroundStyle(DS.Palette.text4)
                    }
                    Spacer(minLength: 4)
                    Text(byteText(store.packFileSize(pack)))
                        .font(DS.Typography.label)
                        .foregroundStyle(DS.Palette.text5)
                }
                HStack(spacing: DS.Spacing.sm) {
                    NavigationLink {
                        OfflinePackDetailPage(pack: pack)
                    } label: {
                        Text("打开").frame(maxWidth: .infinity)
                    }
                    .buttonStyle(LSButtonStyle(compact: true))

                    Button("删除", role: .destructive) {
                        pendingDelete = pack
                    }
                    .buttonStyle(LSButtonStyle(kind: .ghost, compact: true))
                }
            }
        }
    }

    private func chip(_ title: String, active: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(DS.Typography.micro.weight(.medium))
                .foregroundStyle(active ? DS.Palette.text1 : DS.Palette.text4)
                .padding(.horizontal, DS.Spacing.sm)
                .padding(.vertical, DS.Spacing.tight)
                .background {
                    Rectangle().fill(active ? DS.Palette.accentSoft : DS.Palette.card3)
                }
                .overlay {
                    Rectangle().stroke(active ? DS.Palette.accent.opacity(0.5) : DS.Palette.separator,
                                       lineWidth: 1)
                }
        }
        .buttonStyle(.plain)
    }

    private func alreadyPacked(paperID: String) -> Bool {
        store.packs.contains { pack in
            pack.papers.contains { $0.paper.id == paperID }
        }
    }

    private func byteText(_ bytes: Int) -> String {
        ByteCountFormatter.string(fromByteCount: Int64(bytes), countStyle: .file)
    }
}

// MARK: - 包内试卷

private struct OfflineAttempt: Identifiable {
    let pack: OfflineExamPack
    let entry: OfflineExamPaper
    let mode: ExamRunMode
    var id: String { pack.id + "-" + entry.paper.id + "-" + mode.rawValue }
}

struct OfflinePackDetailPage: View {
    let pack: OfflineExamPack

    @EnvironmentObject private var localStore: LocalStore
    @State private var attempt: OfflineAttempt?

    var body: some View {
        LSPage(no: "PACK", en: "OFFLINE PACK", title: pack.title,
               subtitle: "\(pack.kind.title) · \(pack.papers.count) 份卷",
               sideTop: "\(pack.questionCount) 题", sideBottom: pack.submittable ? "SYNC" : "LOCAL") {

            DSCard {
                VStack(alignment: .leading, spacing: DS.Spacing.tight) {
                    LSCardHeader(kicker: "HOW / 使用方式", tag: "断网可用")
                    Text("点「练习」逐题作答，或点「模拟考」启动倒计时。答案自动存草稿；交卷时先尝试联网，失败就用本地答案判分并排进补报队列。")
                        .font(DS.Typography.small)
                        .foregroundStyle(DS.Palette.text3)
                        .lineSpacing(3)
                    if !pack.submittable {
                        Text("单元卷由本机按考点拼出，服务端没有这张卷，因此不会补报。")
                            .font(DS.Typography.label)
                            .foregroundStyle(DS.Palette.warning)
                    }
                }
            }

            ForEach(pack.papers) { entry in
                entryCard(entry)
            }
        }
        .sheet(item: $attempt) { item in
            ExamPracticeSheet(paper: item.entry.paper,
                              spaceID: localStore.spaceID,
                              mode: item.mode,
                              offlineAnswers: item.entry.answers,
                              offlinePackID: item.pack.id)
        }
    }

    private func entryCard(_ entry: OfflineExamPaper) -> some View {
        let draft = ExamDraftStore.read(spaceID: localStore.spaceID, paperID: entry.paper.id, mode: .practice)
        let mockDraft = ExamDraftStore.read(spaceID: localStore.spaceID, paperID: entry.paper.id, mode: .mock)
        let answered = draft?.answers.values.filter { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }.count ?? 0
        let mockAnswered = mockDraft?.answers.values.filter { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }.count ?? 0

        return DSCard {
            VStack(alignment: .leading, spacing: DS.Spacing.sm) {
                LSCardHeader(kicker: "PAPER / 试卷", tag: "\(entry.paper.questionCount) 题")
                Text(entry.paper.title)
                    .font(DS.Typography.heroTitle)
                    .foregroundStyle(DS.Palette.text1)
                Text(metaLine(entry.paper))
                    .font(DS.Typography.small)
                    .foregroundStyle(DS.Palette.text4)
                HStack(spacing: DS.Spacing.sm) {
                    LSStatStrip(items: [
                        .init(value: "\(entry.paper.questionCount)", label: "题目", hot: true),
                        .init(value: "\(entry.answers.count)", label: "有答案"),
                        .init(value: "\(entry.paper.totalScore ?? 0)", label: "满分")
                    ])
                }
                if answered > 0 || mockAnswered > 0 {
                    Text("练习草稿已答 \(answered) 题 · 模考草稿已答 \(mockAnswered) 题")
                        .font(DS.Typography.label)
                        .foregroundStyle(DS.Palette.success)
                }
                HStack(spacing: DS.Spacing.sm) {
                    Button {
                        attempt = OfflineAttempt(pack: pack, entry: entry, mode: .practice)
                    } label: {
                        Text("练习").frame(maxWidth: .infinity)
                    }
                    .buttonStyle(LSButtonStyle())
                    Button {
                        attempt = OfflineAttempt(pack: pack, entry: entry, mode: .mock)
                    } label: {
                        Text("模拟考（倒计时）").frame(maxWidth: .infinity)
                    }
                    .buttonStyle(LSButtonStyle(kind: .ghost))
                }
            }
        }
    }

    private func metaLine(_ paper: ExamPaper) -> String {
        var parts: [String] = []
        if !paper.subject.isEmpty { parts.append(paper.subject) }
        if let minutes = paper.minutes, minutes > 0 { parts.append("\(minutes) 分钟") }
        parts.append("\(paper.questionCount) 题")
        parts.append("\(paper.totalScore ?? 0) 分")
        return parts.joined(separator: " · ")
    }
}