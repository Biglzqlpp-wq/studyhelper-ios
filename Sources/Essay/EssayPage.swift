import SwiftUI
import PhotosUI
import UIKit

/// 作文批改入口：三类高考写作题型、端上 OCR、可编辑草稿与历史报告。
struct EssayPage: View {
    @EnvironmentObject private var store: LocalStore
    @EnvironmentObject private var sync: SyncEngine
    @EnvironmentObject private var auth: AuthStore
    @StateObject private var essays = EssayStore()

    @State private var pickerItems: [PhotosPickerItem] = []
    @State private var images: [EssayPickedImage] = []
    @State private var showCamera = false
    @State private var recognizing = false
    @State private var selectedReport: EssayEntry?

    var body: some View {
        LSPage(no: "14", en: "ESSAY", title: "作文批改",
               subtitle: "按评分维度找证据，逐句改，再给升格示例。",
               sideTop: "CN / EN", sideBottom: "REFERENCE") {
            kindCard
            sourceCard
            promptCard
            textCard
            submitCard

            if let error = essays.errorText {
                ErrorBanner(message: error, onRetry: { Task { await essays.refreshHistory() } })
            }

            historySection
        }
        .onAppear {
            essays.prepare(store: store, sync: sync, user: auth.effectiveUser)
        }
        .onChange(of: auth.effectiveUser) { _, user in
            essays.prepare(store: store, sync: sync, user: user)
        }
        .onDisappear { essays.saveDraft() }
        .task(id: essays.draft.text) {
            try? await Task.sleep(nanoseconds: 500_000_000)
            essays.saveDraft()
        }
        .task(id: essays.draft.prompt) {
            try? await Task.sleep(nanoseconds: 500_000_000)
            essays.saveDraft()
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
            EssayReportPage(entry: entry) {
                essays.deleteLocal(entry.id)
                selectedReport = nil
            }
        }
        .onChange(of: pickerItems) { _, items in
            guard !items.isEmpty else { return }
            Task { await loadPicker(items) }
        }
    }

    private var kindCard: some View {
        DSCard {
            VStack(alignment: .leading, spacing: 10) {
                LSCardHeader(kicker: "RUBRIC / 评分口径", tag: essays.selectedKind.mark + " 分")
                HStack(spacing: 6) {
                    ForEach(EssayKind.allCases) { kind in
                        Button {
                            essays.selectedKind = kind
                            images.removeAll()
                        } label: {
                            VStack(spacing: 5) {
                                Text(kind.shortTitle)
                                    .font(DS.Typography.bodyStrong)
                                Text(kind.mark + " 分")
                                    .font(DS.Typography.tag)
                            }
                            .foregroundStyle(essays.selectedKind == kind ? .white : DS.Palette.text3)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 10)
                            .background(essays.selectedKind == kind ? DS.Palette.accentSoft : Color.white.opacity(0.015))
                            .overlay(Rectangle().stroke(
                                essays.selectedKind == kind ? DS.Palette.accent : DS.Palette.separator,
                                lineWidth: 1
                            ))
                        }
                        .buttonStyle(.plain)
                        .disabled(essays.busy || essays.loadingDetail)
                    }
                }
                Text(rubricHint)
                    .font(DS.Typography.small)
                    .foregroundStyle(DS.Palette.text3)
                    .lineSpacing(3)
            }
        }
    }

    private var sourceCard: some View {
        DSCard {
            VStack(alignment: .leading, spacing: 10) {
                LSCardHeader(kicker: "INPUT / 取文", tag: recognizing ? "LOCAL OCR" : "LOCAL FIRST")
                HStack(spacing: 8) {
                    Button {
                        guard UIImagePickerController.isSourceTypeAvailable(.camera) else {
                            essays.setError("这台设备没有可用相机，请使用相册或直接输入。")
                            return
                        }
                        showCamera = true
                    } label: {
                        Label("拍照", systemImage: "camera").frame(maxWidth: .infinity)
                    }
                    .buttonStyle(LSButtonStyle(kind: .ghost))
                    .disabled(recognizing || essays.busy)

                    PhotosPicker(selection: $pickerItems, maxSelectionCount: 3, matching: .images) {
                        Label("相册", systemImage: "photo.on.rectangle")
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 10)
                            .foregroundStyle(DS.Palette.text1)
                            .background(Color.white.opacity(0.02))
                            .overlay(Rectangle().stroke(DS.Palette.separator, lineWidth: 1))
                    }
                    .disabled(recognizing || essays.busy)
                }

                if !images.isEmpty {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            ForEach(images) { item in
                                ZStack(alignment: .topTrailing) {
                                    Image(uiImage: item.image)
                                        .resizable().scaledToFill()
                                        .frame(width: 60, height: 60).clipped()
                                        .overlay(Rectangle().stroke(DS.Palette.separator, lineWidth: 1))
                                    Button {
                                        images.removeAll { $0.id == item.id }
                                    } label: {
                                        Image(systemName: "xmark")
                                            .font(.system(size: 8, weight: .bold)).foregroundStyle(.white)
                                            .padding(4).background(Color.black.opacity(0.75))
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                    }
                    Button {
                        Task { await recognizeImages() }
                    } label: {
                        Text(recognizing ? "正在本机识别…" : "识别 \(images.count) 张照片")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(LSButtonStyle())
                    .disabled(recognizing || essays.busy)
                }
                Text("照片只在这台设备上识别；发送给服务端的是可编辑文字，不包含原图。")
                    .font(DS.Typography.small)
                    .foregroundStyle(DS.Palette.text4)
                    .lineSpacing(3)
            }
        }
    }

    private var promptCard: some View {
        DSCard {
            VStack(alignment: .leading, spacing: 9) {
                LSCardHeader(kicker: "TASK / 题目材料", tag: "\(essays.draft.prompt.count) 字")
                TextEditor(text: Binding(
                    get: { essays.draft.prompt },
                    set: { essays.updatePrompt($0) }
                ))
                .font(DS.Typography.body)
                .foregroundStyle(DS.Palette.text2)
                .scrollContentBackground(.hidden)
                .frame(minHeight: 82)
                .padding(8)
                .background(DS.Palette.card3)
                .overlay(Rectangle().stroke(DS.Palette.separator, lineWidth: 1))
                .accessibilityLabel("作文题目和材料")
                .disabled(essays.busy || essays.loadingDetail)
            }
        }
    }

    private var textCard: some View {
        DSCard {
            VStack(alignment: .leading, spacing: 9) {
                LSCardHeader(kicker: "ESSAY / 作文正文",
                             tag: "\(essays.selectedKind.count(in: essays.draft.text)) / \(essays.selectedKind.targetCount) \(essays.selectedKind.unit)")
                TextEditor(text: Binding(
                    get: { essays.draft.text },
                    set: { essays.updateText($0) }
                ))
                .font(DS.Typography.body)
                .foregroundStyle(DS.Palette.text2)
                .scrollContentBackground(.hidden)
                .frame(minHeight: 210)
                .padding(10)
                .background(DS.Palette.card3)
                .overlay(Rectangle().stroke(DS.Palette.separator, lineWidth: 1))
                .accessibilityLabel("作文正文")
                .disabled(essays.busy || essays.loadingDetail)
                Text("目标约 \(essays.selectedKind.targetCount) \(essays.selectedKind.unit)。实际字数扣分由服务端按统一参考规则重算。")
                    .font(DS.Typography.small)
                    .foregroundStyle(DS.Palette.text4)
            }
        }
    }

    private var submitCard: some View {
        DSCard {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 8) {
                    LSTag(text: "ESTIMATE", tone: .rust)
                    Text("全国卷参考口径 · 练习估分")
                        .font(DS.Typography.small)
                        .foregroundStyle(DS.Palette.text3)
                }
                Button {
                    Task { _ = await essays.grade() }
                } label: {
                    Text(essays.busy ? "正在评分与定位问题…" : "开始批改")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(LSButtonStyle())
                .disabled(essays.busy || recognizing)
                .opacity(essays.busy || recognizing ? 0.45 : 1)
                if let remaining = essays.remainingToday {
                    Text("服务端今日剩余 \(remaining) 次；草稿与已完成报告可离线查看。")
                        .font(DS.Typography.small)
                        .foregroundStyle(DS.Palette.text4)
                } else {
                    Text("一次云端评分，返回维度证据、逐句问题和升格示例；通常需要几十秒。")
                        .font(DS.Typography.small)
                        .foregroundStyle(DS.Palette.text4)
                }
                Button {
                    essays.newEssay()
                    images.removeAll()
                } label: {
                    Text("新建空白作文")
                }
                .buttonStyle(LSButtonStyle(kind: .ghost, compact: true))
                .disabled(essays.busy)
            }
        }
    }

    private var historySection: some View {
        Group {
            LSSection(index: "02", title: "批改历史", trailing: "\(essays.historyRows.count)")
            if essays.historyRows.isEmpty {
                DSCard {
                    Text("还没有报告。完成第一篇批改后，这里会保留分数、题目和作文原文。")
                        .font(DS.Typography.small)
                        .foregroundStyle(DS.Palette.text4)
                        .lineSpacing(3)
                }
            } else {
                VStack(spacing: DS.Spacing.sm) {
                    ForEach(essays.historyRows) { row in
                        Button {
                            Task {
                                if let entry = essays.entries.first(where: { $0.id == row.id }) {
                                    selectedReport = entry
                                } else if let entry = await essays.openRemote(row) {
                                    selectedReport = entry
                                }
                            }
                        } label: {
                            historyCard(row)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }

    private func historyCard(_ row: EssayHistorySummary) -> some View {
        DSCard(padding: 12) {
            HStack(alignment: .top, spacing: 10) {
                VStack(alignment: .leading, spacing: 5) {
                    HStack(spacing: 6) {
                        Text(row.kindLabel).font(DS.Typography.tag).foregroundStyle(DS.Palette.brass)
                        Text(EssayDate.label(row.createdAt)).font(DS.Typography.small).foregroundStyle(DS.Palette.text4)
                    }
                    Text(row.title).font(DS.Typography.bodyStrong).foregroundStyle(DS.Palette.text2).lineLimit(2)
                    Text(row.excerpt).font(DS.Typography.small).foregroundStyle(DS.Palette.text3).lineLimit(2)
                }
                Spacer(minLength: 4)
                VStack(alignment: .trailing, spacing: 2) {
                    Text("\(row.total)").font(DS.Typography.numericSmall).foregroundStyle(DS.Palette.text1)
                    Text("/ \(row.maxScore)").font(DS.Typography.tag).foregroundStyle(DS.Palette.text4)
                }
            }
        }
    }

    private var rubricHint: String {
        switch essays.selectedKind {
        case .chinese:
            return "内容 20 + 表达 20 + 发展 20；发展等级考察深刻、丰富、有文采、有创意。"
        case .englishApplication:
            return "内容要点、语言运用、篇章结构各 5 分；重点检查交际任务是否完整。"
        case .englishContinuation:
            return "内容质量 10 + 语言表达 10 + 段落衔接 5；结合原文线索判断。"
        }
    }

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
            do {
                guard let data = try await item.loadTransferable(type: Data.self),
                      let image = UIImage(data: data) else {
                    essays.setError("有张照片无法读取，请重选。")
                    continue
                }
                appendImage(image)
            } catch {
                essays.setError("读取照片失败：\(error.localizedDescription)")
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
            let text = lines.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }.joined(separator: "\n")
            guard !text.isEmpty else {
                essays.setError("没有识别到文字。请重拍、减少反光，或直接手动输入。")
                return
            }
            guard essays.selectedKind == kind, !essays.busy else {
                essays.setError("识别期间题型已变化，照片仍保留；请重新识别后再写入。")
                return
            }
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
