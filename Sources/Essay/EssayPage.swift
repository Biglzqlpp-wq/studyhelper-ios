import SwiftUI
import PhotosUI
import UIKit

private enum EssayWorkspaceTab: String, CaseIterable {
    case write = "写作"
    case history = "历史"
    case growth = "成长"
}

private enum EssayGradeMode: String, CaseIterable {
    case local = "结构体检"
    case deep = "深评·电脑"
    case online = "在线·AI"
}

/// Today OS 作文工坊（v1.2 重构版）：顶部 3 分段 + 折叠题目 + 聚焦正文工具栏 + 底部悬浮行动栏
struct EssayPage: View {
    @EnvironmentObject private var store: LocalStore
    @EnvironmentObject private var sync: SyncEngine
    @EnvironmentObject private var auth: AuthStore
    @StateObject private var essays = EssayStore()

    @State private var activeTab: EssayWorkspaceTab = .write
    @State private var gradeMode: EssayGradeMode = .online
    @State private var aiConsent = false
    @State private var promptExpanded = false
    @State private var historyFilter: EssayKind? = nil

    @State private var pickerItems: [PhotosPickerItem] = []
    @State private var images: [EssayPickedImage] = []
    @State private var showCamera = false
    @State private var recognizing = false
    @State private var selectedReport: EssayEntry?

    var body: some View {
        VStack(spacing: 0) {
            LSPage(no: "14", en: "ESSAY LAB", title: "作文工坊",
                   subtitle: "先按题面检查原稿，再选择如何批改。",
                   sideTop: "CN / EN", sideBottom: "TODAY OS") {
                topSegmentBar

                if let error = essays.errorText {
                    ErrorBanner(message: error, onRetry: { Task { await essays.refreshHistory() } })
                }

                switch activeTab {
                case .write:
                    writeView
                case .history:
                    historyView
                case .growth:
                    growthView
                }
            }

            if activeTab == .write {
                stickyActionBar
            }
        }
        .background(DS.Palette.canvas)
        .onAppear {
            essays.prepare(store: store, sync: sync, user: auth.effectiveUser)
            Task { await essays.syncE2EE() }
        }
        .onChange(of:essays.draft.text) { _,_ in aiConsent = false }
        .onChange(of:essays.draft.prompt) { _,_ in aiConsent = false }
        .onChange(of:essays.selectedKind) { _,_ in aiConsent = false }
        .onChange(of:store.spaceID) { _,_ in
            selectedReport = nil
            images = []
            pickerItems = []
            aiConsent = false
            essays.prepare(store:store,sync:sync,user:auth.effectiveUser)
        }
        .onChange(of: auth.effectiveUser) { _, user in
            selectedReport = nil
            aiConsent = false
            essays.prepare(store: store, sync: sync, user: user)
        }
        .onDisappear { essays.saveDraft() }
        .task(id: essays.draft.text) {
            try? await Task.sleep(nanoseconds: 500_000_000)
            if !Task.isCancelled { essays.saveDraft() }
        }
        .task(id: essays.draft.prompt) {
            try? await Task.sleep(nanoseconds: 500_000_000)
            if !Task.isCancelled { essays.saveDraft() }
        }
        .sheet(isPresented: $showCamera) {
            CameraPicker { image in
                appendImage(image)
                showCamera = false
                Task { await recognizeImages() }
            }
            .ignoresSafeArea()
        }
        .sheet(item: $selectedReport) { entry in
            EssayReportPage(
                entry: entry,
                onSaveRevision: { revText, acc, rej in
                    Task {
                        let owner = store.spaceID
                            let updated = await essays.saveRevision(for: entry, revisedText: revText, accepted: acc, rejected: rej)
                        if owner == store.spaceID { selectedReport = updated }
                    }
                },
                onDelete: {
                    essays.deleteLocal(entry.id)
                    selectedReport = nil
                }
            )
        }
        .onChange(of: pickerItems) { _, items in
            guard !items.isEmpty else { return }
            Task { await loadPicker(items) }
        }
    }

    // MARK: - 顶部 3 分段

    private var topSegmentBar: some View {
        HStack(spacing: DS.Spacing.tight) {
            ForEach(EssayWorkspaceTab.allCases, id: \.self) { tab in
                Button {
                    withAnimation(.easeInOut(duration: 0.16)) { activeTab = tab }
                } label: {
                    HStack(spacing: DS.Spacing.xs) {
                        Text(tab.rawValue)
                            .font(DS.Typography.bodyStrong)
                        if tab == .history && !essays.historyRows.isEmpty {
                            Text("\(essays.historyRows.count)")
                                .font(DS.Typography.tag)
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, DS.Spacing.sm)
                    .foregroundStyle(activeTab == tab ? DS.Palette.text1 : DS.Palette.text3)
                    .background(activeTab == tab ? DS.Palette.accentSoft : DS.Palette.card)
                    .overlay(Rectangle().stroke(activeTab == tab ? DS.Palette.accent : DS.Palette.separator, lineWidth: 1))
                }
                .buttonStyle(.plain)
            }
        }
    }

    // MARK: - 1. 写作页（精简聚焦）

    private var writeView: some View {
        VStack(spacing: DS.Spacing.sm) {
            // 单行题型切换
            HStack(spacing: DS.Spacing.tight) {
                ForEach(EssayKind.allCases) { kind in
                    Button {
                        essays.selectedKind = kind
                        images.removeAll()
                    } label: {
                        Text("\(kind.shortTitle) · \(kind.mark)分")
                            .font(DS.Typography.small.weight(.semibold))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, DS.Spacing.tight)
                            .foregroundStyle(essays.selectedKind == kind ? DS.Palette.brass : DS.Palette.text3)
                            .background(essays.selectedKind == kind ? DS.Palette.brass.opacity(0.10) : DS.Palette.card)
                            .overlay(Rectangle().stroke(essays.selectedKind == kind ? DS.Palette.brass : DS.Palette.separator, lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                    .disabled(essays.busy)
                }
            }

            EssayDeskTools(kind:essays.selectedKind) { excerpt in
                let original = essays.draft.text
                essays.updateText(original.isEmpty ? excerpt : original + "\n" + excerpt)
            }.disabled(essays.busy)

            // 折叠式题目/材料条
            DSCard(padding: DS.Spacing.control) {
                VStack(alignment: .leading, spacing: DS.Spacing.sm) {
                    Button {
                        withAnimation(.easeInOut(duration: 0.18)) { promptExpanded.toggle() }
                    } label: {
                        HStack(spacing: DS.Spacing.sm) {
                            Image(systemName: promptExpanded ? "chevron.down" : "chevron.right")
                                .font(DS.Typography.micro.weight(.semibold))
                                .foregroundStyle(DS.Palette.brass)
                            Text("题目/材料")
                                .font(DS.Typography.small.weight(.semibold))
                                .foregroundStyle(DS.Palette.text2)
                            Text(essays.draft.prompt.isEmpty ? "选填（点击展开粘贴）" : String(essays.draft.prompt.prefix(18)) + "…")
                                .font(DS.Typography.small)
                                .foregroundStyle(DS.Palette.text4)
                                .lineLimit(1)
                            Spacer()
                            if !essays.draft.prompt.isEmpty {
                                Text("\(essays.draft.prompt.count)字")
                                    .font(DS.Typography.tag)
                                    .foregroundStyle(DS.Palette.text4)
                            }
                        }
                    }
                    .buttonStyle(.plain)

                    if promptExpanded {
                        TextEditor(text: Binding(
                            get: { essays.draft.prompt },
                            set: { essays.updatePrompt($0) }
                        ))
                        .font(DS.Typography.body)
                        .foregroundStyle(DS.Palette.text1)
                        .scrollContentBackground(.hidden)
                        .frame(minHeight: 76)
                        .padding(DS.Spacing.sm)
                        .studyPanel(DS.Palette.card3)
                    }
                }
            }

            // 唯一主焦点：正文工作区（顶栏嵌拍照/相册/清空）
            DSCard(padding: DS.Spacing.md) {
                VStack(alignment: .leading, spacing: DS.Spacing.sm) {
                    HStack(spacing: DS.Spacing.sm) {
                        Text("作文正文")
                            .font(DS.Typography.bodyStrong)
                            .foregroundStyle(DS.Palette.text1)
                        Spacer()
                        Button {
                            guard UIImagePickerController.isSourceTypeAvailable(.camera) else {
                                essays.setError("这台设备没有可用相机，请用相册或直接输入。")
                                return
                            }
                            showCamera = true
                        } label: {
                            Label("拍照", systemImage: "camera")
                                .font(DS.Typography.small)
                                .padding(.horizontal, DS.Spacing.sm).padding(.vertical, DS.Spacing.xs)
                                .foregroundStyle(DS.Palette.text2)
                                .studyPanel(DS.Palette.card3)
                        }
                        .buttonStyle(.plain)
                        .disabled(recognizing || essays.busy)

                        PhotosPicker(selection: $pickerItems, maxSelectionCount: 3, matching: .images) {
                            Label("相册", systemImage: "photo")
                                .font(DS.Typography.small)
                                .padding(.horizontal, DS.Spacing.sm).padding(.vertical, DS.Spacing.xs)
                                .foregroundStyle(DS.Palette.text2)
                                .studyPanel(DS.Palette.card3)
                        }
                        .disabled(recognizing || essays.busy)

                        if !essays.draft.text.isEmpty {
                            Button {
                                essays.newEssay()
                                images.removeAll()
                            } label: {
                                Image(systemName: "trash")
                                    .font(DS.Typography.small)
                                    .padding(DS.Spacing.xs)
                                    .foregroundStyle(DS.Palette.text4)
                            }
                            .buttonStyle(.plain)
                        }
                    }

                    if !images.isEmpty {
                        HStack(spacing: DS.Spacing.tight) {
                            ForEach(images) { item in
                                Image(uiImage: item.image)
                                    .resizable().scaledToFill()
                                    .frame(width: 44, height: 44).clipped()
                                    .overlay(Rectangle().stroke(DS.Palette.separator, lineWidth: 1))
                            }
                            Spacer()
                            Button {
                                Task { await recognizeImages() }
                            } label: {
                                Text(recognizing ? "识别中…" : "本机 OCR 提取")
                            }
                            .buttonStyle(LSButtonStyle(compact: true))
                            .disabled(recognizing || essays.busy)
                        }
                    }

                    TextEditor(text: Binding(
                        get: { essays.draft.text },
                        set: { essays.updateText($0) }
                    ))
                    .font(DS.Typography.body)
                    .foregroundStyle(DS.Palette.text1)
                    .scrollContentBackground(.hidden)
                    .frame(minHeight: 230)
                    .padding(DS.Spacing.control)
                    .studyPanel(DS.Palette.card3)
                    .disabled(essays.busy)

                    let cnt = essays.selectedKind.count(in: essays.draft.text)
                    let target = essays.selectedKind.targetCount
                    let ratio = min(1.0, Double(cnt) / Double(max(1, target)))
                    VStack(spacing: DS.Spacing.xs) {
                        ProgressView(value: ratio)
                            .tint(cnt >= target ? DS.Palette.success : DS.Palette.brass)
                            .scaleEffect(x: 1, y: 0.6, anchor: .center)
                        HStack {
                            Text("\(cnt) / \(target) \(essays.selectedKind.unit)")
                                .font(DS.Typography.tag)
                                .foregroundStyle(DS.Palette.brass)
                            Spacer()
                            if let hint = essays.progressHint {
                                Text(hint)
                                    .font(DS.Typography.tag)
                                    .foregroundStyle(DS.Palette.accent)
                            } else {
                                Text("首稿提交后永久保留，改稿不覆盖原文")
                                    .font(DS.Typography.tag)
                                    .foregroundStyle(DS.Palette.text4)
                            }
                        }
                    }
                }
            }
        }
    }

    // MARK: - 底部固定悬浮行动栏

    private var stickyActionBar: some View {
        VStack(spacing: DS.Spacing.sm) {
            HStack(spacing: DS.Spacing.tight) {
                ForEach(EssayGradeMode.allCases, id: \.self) { m in
                    Button {
                        gradeMode = m
                    } label: {
                        Text(m.rawValue)
                            .font(DS.Typography.tag)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, DS.Spacing.tight)
                            .foregroundStyle(gradeMode == m ? DS.Palette.text1 : DS.Palette.text4)
                            .background(gradeMode == m ? DS.Palette.card3 : Color.clear)
                            .overlay(Rectangle().stroke(gradeMode == m ? DS.Palette.brass : DS.Palette.separator, lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                }
            }

            if gradeMode == .online {
                Toggle(isOn: $aiConsent) {
                    Text("授权将本篇作文发送给在线 AI 批改")
                        .font(DS.Typography.small)
                        .foregroundStyle(DS.Palette.text3)
                }
                .tint(DS.Palette.accent)
            }

            Button {
                Task {
                    let result: EssayEntry?
                    switch gradeMode {
                    case .local:
                        result = await essays.gradeLocal()
                    case .deep:
                        result = await essays.gradeOfflineDeep()
                    case .online:
                        guard aiConsent else {
                            essays.setError("请先开启上方授权开关，再发起在线 AI 批改。")
                            return
                        }
                        aiConsent = false
                            result = await essays.grade()
                    }
                    if let entry = result {
                        selectedReport = entry
                        Task { await essays.syncE2EE() }
                    }
                }
            } label: {
                Text(actionButtonTitle)
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(LSButtonStyle())
            .disabled(essays.busy || recognizing || (gradeMode == .online && !aiConsent))
        }
        .padding(.horizontal, DS.Layout.gutter)
        .padding(.vertical, DS.Spacing.control)
        .background(DS.Palette.card)
        .overlay(alignment: .top) {
            Rectangle().fill(DS.Palette.separator).frame(height: 1)
        }
    }

    private var actionButtonTitle: String {
        if essays.busy { return essays.progressHint ?? "正在分析作文…" }
        switch gradeMode {
        case .local: return "检查结构与硬伤"
        case .deep: return "电脑离线深评（qwen2.5:1.5b · 0 Token）"
        case .online: return "发起在线 AI 深度批改"
        }
    }

    // MARK: - 2. 历史分段

    private var historyView: some View {
        VStack(spacing: DS.Spacing.sm) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: DS.Spacing.tight) {
                    filterChip(title: "全部", kind: nil)
                    ForEach(EssayKind.allCases) { k in
                        filterChip(title: k.shortTitle, kind: k)
                    }
                }
            }

            let rows = essays.historyRows.filter { historyFilter == nil || $0.category == historyFilter }
            if rows.isEmpty {
                DSCard(padding: DS.Layout.gutter) {
                    Text("暂无匹配的批改记录。完成体检或精批后可在这里对照原文与修改稿。")
                        .font(DS.Typography.small)
                        .foregroundStyle(DS.Palette.text4)
                }
            } else {
                ForEach(rows) { row in
                    Button {
                        Task {
                            if let entry = essays.entries.first(where: { $0.id == row.id }) {
                                selectedReport = entry
                            } else if let entry = await essays.openRemote(row) {
                                selectedReport = entry
                            }
                        }
                    } label: {
                        DSCard(padding: DS.Spacing.md) {
                            HStack(alignment: .center, spacing: DS.Spacing.control) {
                                VStack(alignment: .leading, spacing: DS.Spacing.xs) {
                                    HStack(spacing: DS.Spacing.tight) {
                                        Text(row.kindLabel).font(DS.Typography.tag).foregroundStyle(DS.Palette.brass)
                                        Text(EssayDate.label(row.createdAt)).font(DS.Typography.tag).foregroundStyle(DS.Palette.text4)
                                        if (row.revisionCount ?? 0) > 0 {
                                            Text("改稿 \(row.revisionCount!) 版")
                                                .font(DS.Typography.tag).foregroundStyle(DS.Palette.success)
                                        }
                                    }
                                    Text(row.title)
                                        .font(DS.Typography.bodyStrong)
                                        .foregroundStyle(DS.Palette.text1)
                                        .lineLimit(1)
                                }
                                Spacer()
                                VStack(alignment: .trailing, spacing: DS.Spacing.xxs) {
                                    let check = (row.primarySource ?? "").hasPrefix("offline") && row.primarySource != "offline-deep"
                                        Text(check ? "\(row.count)\(row.category.unit)" : "\(row.total)/\(row.maxScore)")
                                        .font(DS.Typography.numericSmall)
                                        .foregroundStyle(DS.Palette.text1)
                                    Text(check ? "结构体检" : row.overallBand)
                                        .font(DS.Typography.tag)
                                        .foregroundStyle(DS.Palette.text4)
                                }
                            }
                        }
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private func filterChip(title: String, kind: EssayKind?) -> some View {
        Button {
            historyFilter = kind
        } label: {
            Text(title)
                .font(DS.Typography.small)
                .padding(.horizontal, DS.Spacing.md).padding(.vertical, DS.Spacing.tight)
                .foregroundStyle(historyFilter == kind ? DS.Palette.text1 : DS.Palette.text3)
                .background(historyFilter == kind ? DS.Palette.accentSoft : DS.Palette.card)
                .overlay(Rectangle().stroke(historyFilter == kind ? DS.Palette.accent : DS.Palette.separator, lineWidth: 1))
        }
        .buttonStyle(.plain)
    }

    // MARK: - 3. 成长档案分段

    private var growthView: some View {
        VStack(spacing: DS.Spacing.sm) {
            DSCard(padding: DS.Layout.gutter) {
                VStack(alignment: .leading, spacing: DS.Spacing.sm) {
                    LSCardHeader(kicker: "GROWTH · 作文成长档案", tag: "\(essays.entries.count) 篇本机")
                    ForEach(EssayKind.allCases) { k in
                        let sub = essays.entries.filter { $0.category == k && !$0.report.isStructureCheck }
                        let avg = sub.isEmpty ? 0 : sub.reduce(0) { $0 + $1.report.total } / sub.count
                        HStack {
                            Text(k.title).font(DS.Typography.bodyStrong).foregroundStyle(DS.Palette.text2)
                            Spacer()
                            Text(sub.isEmpty ? "暂无记录" : "\(sub.count) 篇 · 均分 \(avg)/\(k.mark)")
                                .font(DS.Typography.small)
                                .foregroundStyle(DS.Palette.brass)
                        }
                    }
                }
            }

            let allTags = essays.entries.flatMap { $0.report.suspectedTags ?? [] }
            let freq = Dictionary(grouping: allTags, by: { $0 }).mapValues(\.count).sorted { $0.value > $1.value }
            DSCard(padding: DS.Layout.gutter) {
                VStack(alignment: .leading, spacing: DS.Spacing.sm) {
                    LSCardHeader(kicker: "WEAKNESS · 高频疑似弱项", tag: "\(freq.count) 项")
                    if freq.isEmpty {
                        Text("积累 2 篇以上批改记录后，这里会自动汇总你的高频弱项与连续 3 篇修正率。")
                            .font(DS.Typography.small)
                            .foregroundStyle(DS.Palette.text4)
                    } else {
                        ForEach(freq.prefix(6), id: \.key) { item in
                            HStack {
                                Text(item.key).font(DS.Typography.small).foregroundStyle(DS.Palette.text2)
                                Spacer()
                                Text("出现 \(item.value) 次").font(DS.Typography.tag).foregroundStyle(DS.Palette.warning)
                            }
                        }
                    }
                }
            }
        }
    }

    // MARK: - OCR 图片处理

    private func appendImage(_ image: UIImage) {
        guard images.count < 3 else {
            essays.setError("一次最多选择 3 张作文照片。")
            return
        }
        images.append(EssayPickedImage(image: image))
    }

    private func loadPicker(_ items: [PhotosPickerItem]) async {
        recognizing = true
        defer { recognizing = false; pickerItems = [] }
        for item in items.prefix(3) {
            guard images.count < 3 else { break }
            if let data = try? await item.loadTransferable(type: Data.self),
               let image = UIImage(data: data) {
                appendImage(image)
            }
        }
    }

    private func recognizeImages() async {
        guard !images.isEmpty, !recognizing, !essays.busy else { return }
        let kind = essays.selectedKind
        recognizing = true
        essays.setError(nil)
        defer { recognizing = false }
        var lines: [String] = []
        do {
            for image in images { lines.append(contentsOf: try await OCRService.recognize(image: image.image)) }
            let text = lines.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }.joined(separator: "\n")
            guard !text.isEmpty else {
                essays.setError("没有识别到文字，请重拍或直接输入。")
                return
            }
            guard essays.selectedKind == kind else { return }
            essays.updateText(text)
            images.removeAll()
        } catch {
            essays.setError("本机识别失败：\(error.localizedDescription)")
        }
    }
}

private struct EssayPickedImage: Identifiable {
    let id = UUID()
    let image: UIImage
}
