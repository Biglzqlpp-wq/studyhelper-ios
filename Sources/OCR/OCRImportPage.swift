import PhotosUI
import SwiftUI
import UIKit
import UniformTypeIdentifiers

/// 一张待导入的图片：同时保留可显示的 UIImage 与原始字节（原版上传用）。
struct PickedImage: Identifiable {
    let id = UUID()
    let image: UIImage
    let data: Data?
    let name: String
    /// VisionKit 文档扫描已经完成四角矫正，端上 OCR 不再重复透视裁剪。
    let isDocumentScan: Bool

    init(image: UIImage, data: Data?, name: String, isDocumentScan: Bool = false) {
        self.image = image
        self.data = data
        self.name = name
        self.isDocumentScan = isDocumentScan
    }
}

/// 识图导入：相机/相册取图 → 原版留存或 OCR → 可编辑确认 → 选择去向保存。
/// 本机增强走 Apple Vision；电脑清理只做几何 / 去色墨 / OCR，不调用视觉大模型。
/// 原版模式不抽文字、不改画质。
struct OCRImportPage: View {
    @EnvironmentObject private var store: LocalStore
    @EnvironmentObject private var sync: SyncEngine

    /// 导入方式：原版直传 or 识别文字。
    enum ImportMode: String, CaseIterable, Identifiable {
        case original, ocr
        var id: String { rawValue }
        var title: String {
            self == .original ? "原版上传" : "识别文字（OCR）"
        }
        var icon: String {
            self == .original ? "photo.on.rectangle.angled" : "text.viewfinder"
        }
        var hint: String {
            switch self {
            case .original:
                return "保留原始图片，不识别文字、不压缩；可多张。笔记存原件，题库只交图片 + 考点。"
            case .ocr:
                return "识别成可编辑文字，保存到笔记、任务、词汇或题库；「电脑清理」只走几何矫正和经典去色墨，不调用视觉模型。"
            }
        }
    }

    enum RecognitionMode: String, CaseIterable, Identifiable {
        case original, enhanced, cleaned
        var id: String { rawValue }
        var title: String {
            switch self {
            case .original: return "原图 OCR"
            case .enhanced: return "本机增强"
            case .cleaned: return "电脑清理"
            }
        }
        var hint: String {
            switch self {
            case .original: return "直接识别原图，字迹最完整，但也会读到手写答案。"
            case .enhanced: return "本机做透视矫正与保边增强，对比原图后保留更完整的结果；不删除黑笔手写。"
            case .cleaned: return "连接电脑端做几何矫正、去彩色笔迹，可框选黑笔答案区；全程不调用视觉大模型。黑笔与印刷字重叠处无法真正还原。"
            }
        }
    }

    enum Destination: String, CaseIterable, Identifiable {
        case note, task, vocab, exam
        var id: String { rawValue }
        var title: String {
            switch self {
            case .note: return "笔记"
            case .task: return "任务"
            case .vocab: return "词汇本"
            case .exam: return "题库"
            }
        }
        var icon: String {
            switch self {
            case .note: return "note.text"
            case .task: return "checklist"
            case .vocab: return "character.book.closed"
            case .exam: return "tray.and.arrow.down"
            }
        }
    }

    @State private var picked: [PickedImage] = []
    @State private var importMode: ImportMode = .ocr
    @State private var recognitionMode: RecognitionMode = .enhanced
    @State private var removeColorInk = true
    @State private var scanStage: String?
    @State private var scanWarnings: [String] = []
    @State private var scanResults: [UUID: RemoteScanResult] = [:]
    @State private var eraseRectsByID: [UUID: [ScanEraseRect]] = [:]
    @State private var keepScanOriginals = true
    @State private var previewItem: PickedImage?
    @State private var text: String = ""
    @State private var destination: Destination = .note
    @State private var pickerItems: [PhotosPickerItem] = []
    @State private var showCamera = false
    @State private var showScanner = false
    @State private var busy = false
    @State private var message: String?
    @State private var alertTitle = "已保存"
    @State private var errorText: String?
    @State private var uploadStatus: String?

    // 题库补题：空考点 + 待核表单。
    @State private var emptyPoints: [ExamEmptyPoint] = []
    @State private var pointsLoading = false
    @State private var pointsLoaded = false
    @State private var selectedSubject = ""
    @State private var selectedPointID = ""
    @State private var examType = "single"
    @State private var stem = ""
    @State private var optionsText = ""
    @State private var answer = ""
    @State private var analysis = ""
    @State private var attachImage = true
    @State private var submitting = false

    private static let examTypes: [(String, String)] = [
        ("single", "选择题"), ("fill", "填空题"), ("solve", "解答题"), ("judge", "判断题")
    ]

    var body: some View {
        LSPage(no: "03", en: "SCAN", title: "识图导入",
               subtitle: "纸上的字，拍一下就能改、能存。",
               sideTop: picked.isEmpty ? "NO IMAGE" : "\(picked.count) IMG",
               sideBottom: importMode == .original ? "ORIGINAL" : (recognitionMode == .cleaned ? "SERVER CLEAN" : "LOCAL OCR")) {

            modeCard
            if importMode == .ocr { recognitionCard }
            sourceCard
            if importMode == .ocr {
                resultCard
            }
            destinationCard

            if destination == .exam {
                examCard
            }

            if let errorText {
                ErrorBanner(message: errorText, onRetry: retryAction)
            }

            if let uploadStatus {
                Text(uploadStatus)
                    .font(DS.Typography.small)
                    .foregroundStyle(DS.Palette.text4)
            }

            Button {
                save()
            } label: {
                Text(saveButtonTitle)
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(LSButtonStyle())
            .disabled(!canSave)
            .opacity(canSave ? 1 : 0.4)
        }
        .sheet(isPresented: $showScanner) {
            DocumentScanner { pages in
                appendScannedPages(pages)
                showScanner = false
                if importMode == .ocr { Task { await runOCR() } }
            }
            .ignoresSafeArea()
        }
        .sheet(isPresented: $showCamera) {
            CameraPicker { image in
                appendCamera(image)
                showCamera = false
                if importMode == .ocr { Task { await runOCR() } }
            }
            .ignoresSafeArea()
        }
        .onChange(of: pickerItems) { _, items in
            guard !items.isEmpty else { return }
            Task { await loadPickerItems(items) }
        }
        .fullScreenCover(item: $previewItem) { item in
            ScanPreviewSheet(
                item: item,
                result: scanResults[item.id],
                eraseRects: Binding(
                    get: { eraseRectsByID[item.id] ?? [] },
                    set: { rects in
                        if rects.isEmpty {
                            eraseRectsByID.removeValue(forKey: item.id)
                        } else {
                            eraseRectsByID[item.id] = Array(rects.prefix(16))
                        }
                    }
                ),
                allowsErase: recognitionMode == .cleaned,
                busy: busy,
                onRerun: {
                    Task { await runOCR() }
                }
            )
        }
        .onChange(of: importMode) { _, mode in
            if mode == .original && (destination == .task || destination == .vocab) {
                destination = .note
            }
            errorText = nil
        }
        .onChange(of: destination) { _, newValue in
            guard newValue == .exam else { return }
            seedStem()
            if !pointsLoaded { Task { await loadEmptyPoints() } }
        }
        .alert(alertTitle, isPresented: Binding(
            get: { message != nil },
            set: { if !$0 { message = nil } }
        )) {
            Button("好", role: .cancel) { message = nil }
        } message: {
            Text(message ?? "")
        }
    }

    // MARK: - 模式

    private var modeCard: some View {
        DSCard {
            VStack(alignment: .leading, spacing: DS.Spacing.control) {
                LSCardHeader(kicker: "MODE / 导入方式",
                             tag: importMode == .original ? "ORIGINAL" : "OCR")
                HStack(spacing: DS.Spacing.tight) {
                    ForEach(ImportMode.allCases) { mode in
                        Button {
                            withAnimation(.easeOut(duration: 0.18)) { importMode = mode }
                        } label: {
                            VStack(spacing: DS.Spacing.xs) {
                                Image(systemName: mode.icon)
                                    .font(DS.Typography.caption.weight(.medium))
                                Text(mode.title)
                                    .font(DS.Typography.label)
                            }
                            .foregroundStyle(importMode == mode ? .white : DS.Palette.text3)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, DS.Spacing.control)
                            .background(importMode == mode ? DS.Palette.accentSoft : Color.white.opacity(0.015))
                            .overlay {
                                Rectangle().stroke(importMode == mode ? DS.Palette.accent : DS.Palette.separator,
                                                   lineWidth: 1)
                            }
                        }
                        .buttonStyle(.plain)
                    }
                }
                Text(importMode.hint)
                    .font(DS.Typography.small)
                    .foregroundStyle(DS.Palette.text5)
                    .lineSpacing(3)
            }
        }
    }

    // MARK: - 识别模式

    private var recognitionCard: some View {
        DSCard {
            VStack(alignment: .leading, spacing: DS.Spacing.sm) {
                LSCardHeader(kicker: "OCR / 识别方式",
                             tag: recognitionMode == .cleaned ? "SERVER / NO AI" : "ON DEVICE")
                HStack(spacing: DS.Spacing.xs) {
                    ForEach(RecognitionMode.allCases) { mode in
                        Button {
                            withAnimation(.easeOut(duration: 0.18)) { recognitionMode = mode }
                            scanWarnings = []
                        } label: {
                            Text(mode.title)
                                .font(DS.Typography.label)
                                .lineLimit(1)
                                .minimumScaleFactor(0.8)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, DS.Spacing.sm)
                                .foregroundStyle(recognitionMode == mode ? .white : DS.Palette.text3)
                                .background(recognitionMode == mode ? DS.Palette.accentSoft : Color.white.opacity(0.015))
                                .overlay(Rectangle().stroke(recognitionMode == mode ? DS.Palette.accent : DS.Palette.separator,
                                                            lineWidth: 1))
                        }
                        .buttonStyle(.plain)
                    }
                }
                Text(recognitionMode.hint)
                    .font(DS.Typography.small)
                    .foregroundStyle(DS.Palette.text4)
                    .lineSpacing(3)

                if recognitionMode == .cleaned {
                    Toggle(isOn: $removeColorInk) {
                        Text("去除独立红 / 蓝 / 绿笔迹（彩色印刷内容可能受影响）")
                            .font(DS.Typography.small)
                            .foregroundStyle(DS.Palette.text3)
                    }
                    .tint(DS.Palette.accent)
                    Text("黑笔只能先识别一次，再在「原件 / 矫正 / 清理 / 掩膜」预览里框选擦除；框内印刷字会一起丢失，被盖住的原文无法还原。")
                        .font(DS.Typography.small)
                        .foregroundStyle(DS.Palette.brass)
                        .lineSpacing(3)
                }
            }
        }
    }

    // MARK: - 取图

    private var sourceCard: some View {
        DSCard {
            VStack(alignment: .leading, spacing: DS.Spacing.control) {
                LSCardHeader(kicker: "SOURCE / 取图",
                             tag: busy ? "WORKING" : (importMode == .original ? "ORIGINAL" : "LOCAL"))

                HStack(spacing: DS.Spacing.sm) {
                    Button {
                        showScanner = true
                    } label: {
                        Label("扫描文档", systemImage: "doc.viewfinder")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(LSButtonStyle())
                    .disabled(!DocumentScanner.isAvailable)

                    Button {
                        showCamera = true
                    } label: {
                        Label("拍照", systemImage: "camera")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(LSButtonStyle(kind: .ghost))

                    PhotosPicker(selection: $pickerItems,
                                 maxSelectionCount: importMode == .original ? 9 : 5,
                                 matching: .images) {
                        Label("相册", systemImage: "photo.on.rectangle")
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, DS.Spacing.control)
                            .foregroundStyle(DS.Palette.text1)
                            .background(Color.white.opacity(0.02))
                            .overlay(Rectangle().stroke(DS.Palette.separator, lineWidth: 1))
                    }
                }

                if !picked.isEmpty {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: DS.Spacing.tight) {
                            ForEach(picked) { item in
                                ZStack(alignment: .topTrailing) {
                                    Button {
                                        previewItem = item
                                    } label: {
                                        Image(uiImage: item.image)
                                            .resizable()
                                            .scaledToFill()
                                            .frame(width: 64, height: 64)
                                            .clipped()
                                            .overlay(Rectangle().stroke(DS.Palette.separator, lineWidth: 1))
                                    }
                                    .buttonStyle(.plain)
                                    Button {
                                        picked.removeAll { $0.id == item.id }
                                        scanResults.removeValue(forKey: item.id)
                                        eraseRectsByID.removeValue(forKey: item.id)
                                    } label: {
                                        Image(systemName: "xmark")
                                            .font(.system(size: 7, weight: .bold))
                                            .foregroundStyle(.white)
                                            .padding(DS.Spacing.xxs)
                                            .background(Color.black.opacity(0.75))
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                    }
                    Text("\(picked.count) 张 · \(pickedSizeText)（原件编码保留）")
                        .font(DS.Typography.small)
                        .foregroundStyle(DS.Palette.text5)
                    if importMode == .ocr {
                        Text("点缩略图可看原件 / 增强 / 矫正 / 清理 / 掩膜；清理图只用于识别，不覆盖原件。")
                            .font(DS.Typography.small)
                            .foregroundStyle(DS.Palette.text5)
                    }
                }

                HStack(spacing: DS.Spacing.sm) {
                    if importMode == .ocr {
                        Button {
                            Task { await runOCR() }
                        } label: {
                            Text(busy ? (scanStage.map(stageTitle) ?? "识别中…") : ocrButtonTitle)
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(LSButtonStyle())
                        .disabled(picked.isEmpty || busy)
                        .opacity(picked.isEmpty || busy ? 0.4 : 1)
                    }

                    Button {
                        picked.removeAll()
                        text = ""
                        errorText = nil
                        scanWarnings = []
                        scanResults.removeAll()
                        eraseRectsByID.removeAll()
                        previewItem = nil
                    } label: {
                        Text("清空")
                            .frame(maxWidth: importMode == .original ? .infinity : nil)
                    }
                    .buttonStyle(LSButtonStyle(kind: .ghost))
                    .disabled(picked.isEmpty || busy)
                }

                Text(importMode == .original
                     ? "文档扫描保存矫正后的高清 PNG；笔记存原件，题库只交图片与考点；可在「笔记」里对原件补 OCR。"
                     : "「本机增强」不上传原图；「电脑清理」把图片交给已设置的电脑端做经典几何 / 去色墨处理，不调用视觉大模型。结果必须由你确认后才会写入数据。")
                    .font(DS.Typography.small)
                    .foregroundStyle(DS.Palette.text5)
                    .lineSpacing(3)
            }
        }
    }

    // MARK: - 结果

    private var resultCard: some View {
        DSCard {
            VStack(alignment: .leading, spacing: DS.Spacing.sm) {
                HStack {
                    LSCardHeader(kicker: "RESULT / 识别结果")
                    Spacer()
                    Text("\(text.count) 字")
                        .font(DS.Typography.label)
                        .foregroundStyle(DS.Palette.text5)
                }

                ZStack(alignment: .topLeading) {
                    if text.isEmpty {
                        Text("识别出的文字会出现在这里，可以直接改；也可以手动输入。")
                            .font(DS.Typography.small)
                            .foregroundStyle(DS.Palette.text5)
                            .padding(.horizontal, DS.Spacing.md)
                            .padding(.vertical, DS.Spacing.md)
                    }
                    TextEditor(text: $text)
                        .font(DS.Typography.body)
                        .foregroundStyle(DS.Palette.text2)
                        .scrollContentBackground(.hidden)
                        .frame(height: 170)
                        .padding(DS.Spacing.tight)
                }
                .background(DS.Palette.card3.opacity(0.5))
                .overlay(Rectangle().stroke(DS.Palette.separator, lineWidth: 1))

                if !scanWarnings.isEmpty {
                    VStack(alignment: .leading, spacing: DS.Spacing.xs) {
                        ForEach(scanWarnings, id: \.self) { warning in
                            Text("· \(warning)")
                                .font(DS.Typography.small)
                                .foregroundStyle(DS.Palette.brass)
                        }
                    }
                }
                if recognitionMode == .cleaned, let result = latestScanResult {
                    HStack(spacing: DS.Spacing.control) {
                        if let recall = result.protectedTokenRecall {
                            Text("印刷保护 \(percentText(recall))")
                                .font(DS.Typography.small)
                                .foregroundStyle(DS.Palette.text4)
                        }
                        if let key = result.keyTokenRecall {
                            Text("关键 \(percentText(key))")
                                .font(DS.Typography.small)
                                .foregroundStyle(DS.Palette.text4)
                        }
                        Spacer()
                        if let item = latestScanItem {
                            Button("看识别图 / 框选") { previewItem = item }
                                .font(DS.Typography.label)
                                .buttonStyle(.plain)
                                .foregroundStyle(DS.Palette.accentBright)
                        }
                    }
                    if result.selectedPass == "original_fallback" {
                        Text("清理图未通过印刷内容保护校验，文字已回退为原图 OCR。")
                            .font(DS.Typography.small)
                            .foregroundStyle(DS.Palette.warning)
                    }
                }
                Toggle(isOn: $keepScanOriginals) {
                    Text("保存文字时同时保留扫描原件（本机）")
                        .font(DS.Typography.small)
                        .foregroundStyle(DS.Palette.text3)
                }
                .tint(DS.Palette.accent)
            }
        }
    }

    // MARK: - 去向

    private var destinationCard: some View {
        DSCard {
            VStack(alignment: .leading, spacing: DS.Spacing.sm) {
                LSCardHeader(kicker: "SAVE TO / 去向")
                HStack(spacing: DS.Spacing.tight) {
                    ForEach(availableDestinations) { item in
                        Button {
                            withAnimation(.easeOut(duration: 0.18)) { destination = item }
                        } label: {
                            HStack(spacing: DS.Spacing.xs) {
                                Image(systemName: item.icon)
                                    .font(DS.Typography.micro.weight(.medium))
                                Text(item.title)
                                    .font(DS.Typography.label)
                            }
                            .foregroundStyle(destination == item ? .white : DS.Palette.text3)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, DS.Spacing.sm)
                            .background(destination == item ? DS.Palette.accentSoft : Color.white.opacity(0.015))
                            .overlay {
                                Rectangle().stroke(destination == item ? DS.Palette.accent : DS.Palette.separator,
                                                   lineWidth: 1)
                            }
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }

    // MARK: - 题库补题

    private var examCard: some View {
        DSCard {
            VStack(alignment: .leading, spacing: DS.Spacing.control) {
                LSCardHeader(kicker: "EXAM / 题库补题",
                             tag: pointsLoading ? "LOADING" : "\(emptyPoints.count) 空考点")
                Text("只收当前空考点。提交后进入待核队列（来源：用户导入 · 待核），在网页端 review.html 人工通过后才进题库。")
                    .font(DS.Typography.small)
                    .foregroundStyle(DS.Palette.text4)
                    .lineSpacing(3)

                if pointsLoading && emptyPoints.isEmpty {
                    HStack(spacing: DS.Spacing.sm) {
                        ProgressView().tint(DS.Palette.accent)
                        Text("正在拉取空考点…")
                            .font(DS.Typography.small)
                            .foregroundStyle(DS.Palette.text3)
                    }
                    .padding(.vertical, DS.Spacing.tight)
                } else if emptyPoints.isEmpty {
                    HStack(spacing: DS.Spacing.sm) {
                        Text(pointsLoaded ? "暂无空考点，题库已补齐。" : "还没有拿到空考点清单。")
                            .font(DS.Typography.small)
                            .foregroundStyle(DS.Palette.text4)
                        Spacer()
                        Button("重试") { Task { await loadEmptyPoints(force: true) } }
                            .font(DS.Typography.label)
                            .buttonStyle(.plain)
                            .foregroundStyle(DS.Palette.accent)
                    }
                } else {
                    subjectChips
                    pointMenu

                    if importMode == .original {
                        Text("原版模式只提交图片与考点：题干可空，进待审队列会标「原图 · 题面待补」，不会因为空题干被卡住。")
                            .font(DS.Typography.small)
                            .foregroundStyle(DS.Palette.brass)
                            .lineSpacing(3)
                        Text(picked.isEmpty
                             ? "还没有图片：先在上方拍照或选相册。"
                             : "将上传 \(min(picked.count, 6)) 张原图（最多 6 张，单张 ≤5MB，合计 ≤20MB）。")
                            .font(DS.Typography.small)
                            .foregroundStyle(DS.Palette.text5)
                    } else {
                        typeSelector
                        examEditor("题干", "题目原文；默认已带入上面的识别结果", text: $stem, height: 96)
                        examEditor("选项", "一行一个，可带 A. / B. 前缀；无选项留空", text: $optionsText, height: 84)
                        examField("答案", "必填，如 A / 2 / 证明要点", text: $answer)
                        examEditor("解析", "必填，说明为什么是这个答案", text: $analysis, height: 84)

                        if picked.isEmpty {
                            Text("未选图片：只提交文本。")
                                .font(DS.Typography.small)
                                .foregroundStyle(DS.Palette.text5)
                        } else {
                            Toggle(isOn: $attachImage) {
                                Text("附带原图留档（取第 1 张，压缩后上传）")
                                    .font(DS.Typography.small)
                                    .foregroundStyle(DS.Palette.text3)
                            }
                            .tint(DS.Palette.accent)
                        }
                    }
                }
            }
        }
    }

    private var subjectChips: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: DS.Spacing.tight) {
                chip("全部", selected: selectedSubject.isEmpty) {
                    selectedSubject = ""
                }
                ForEach(examSubjects, id: \.self) { subject in
                    chip("\(subject) \(count(subject))", selected: selectedSubject == subject) {
                        selectedSubject = subject
                        if selectedPoint?.subject != subject { selectedPointID = "" }
                    }
                }
            }
        }
    }

    private func chip(_ title: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(DS.Typography.label)
                .padding(.horizontal, DS.Spacing.sm)
                .padding(.vertical, DS.Spacing.tight)
                .foregroundStyle(selected ? .white : DS.Palette.text3)
                .background(selected ? DS.Palette.accentSoft : Color.white.opacity(0.015))
                .overlay {
                    Rectangle().stroke(selected ? DS.Palette.accent : DS.Palette.separator, lineWidth: 1)
                }
        }
        .buttonStyle(.plain)
    }

    private var pointMenu: some View {
        VStack(alignment: .leading, spacing: DS.Spacing.tight) {
            fieldLabel("考点", note: "空考点 \(filteredPoints.count) 个")
            Menu {
                if filteredPoints.isEmpty {
                    Text("该科目暂无空考点")
                } else {
                    ForEach(filteredPoints) { point in
                        Button {
                            selectedPointID = point.id
                        } label: {
                            Text("\(point.display)（\(point.id)）")
                        }
                    }
                }
            } label: {
                HStack(spacing: DS.Spacing.sm) {
                    Text(selectedPoint?.display ?? "选择空考点…")
                        .font(DS.Typography.body)
                        .foregroundStyle(selectedPoint == nil ? DS.Palette.text5 : DS.Palette.text2)
                        .lineLimit(1)
                    Spacer()
                    Image(systemName: "chevron.up.chevron.down")
                        .font(DS.Typography.micro.weight(.bold))
                        .foregroundStyle(DS.Palette.text4)
                }
                .padding(.horizontal, DS.Spacing.control)
                .padding(.vertical, DS.Spacing.control)
                .background(DS.Palette.card3.opacity(0.5))
                .overlay(Rectangle().stroke(DS.Palette.separator, lineWidth: 1))
            }
            if let point = selectedPoint {
                Text("讲解可看 · 题目待补：\(point.subject) · \(point.chapter ?? "") · \(point.name)")
                    .font(DS.Typography.small)
                    .foregroundStyle(DS.Palette.brass)
                    .lineSpacing(2)
            }
        }
    }

    private var typeSelector: some View {
        VStack(alignment: .leading, spacing: DS.Spacing.tight) {
            fieldLabel("题型", note: nil)
            HStack(spacing: DS.Spacing.tight) {
                ForEach(Self.examTypes.indices, id: \.self) { index in
                    typeButton(Self.examTypes[index].0, Self.examTypes[index].1)
                }
            }
        }
    }

    private func typeButton(_ code: String, _ label: String) -> some View {
        Button {
            examType = code
        } label: {
            Text(label)
                .font(DS.Typography.label)
                .frame(maxWidth: .infinity)
                .padding(.vertical, DS.Spacing.sm)
                .foregroundStyle(examType == code ? .white : DS.Palette.text3)
                .background(examType == code ? DS.Palette.accentSoft : Color.white.opacity(0.015))
                .overlay {
                    Rectangle().stroke(examType == code ? DS.Palette.accent : DS.Palette.separator,
                                       lineWidth: 1)
                }
        }
        .buttonStyle(.plain)
    }

    private func fieldLabel(_ title: String, note: String?) -> some View {
        HStack(spacing: DS.Spacing.tight) {
            Text(title)
                .font(DS.Typography.label)
                .tracking(1)
                .foregroundStyle(DS.Palette.text4)
            Spacer()
            if let note {
                Text(note)
                    .font(DS.Typography.small)
                    .foregroundStyle(DS.Palette.text5)
            }
        }
    }

    private func examEditor(_ title: String, _ placeholder: String,
                            text: Binding<String>, height: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: DS.Spacing.tight) {
            fieldLabel(title, note: nil)
            ZStack(alignment: .topLeading) {
                if text.wrappedValue.isEmpty {
                    Text(placeholder)
                        .font(DS.Typography.small)
                        .foregroundStyle(DS.Palette.text5)
                        .padding(.horizontal, DS.Spacing.sm)
                        .padding(.vertical, DS.Spacing.sm)
                }
                TextEditor(text: text)
                    .font(DS.Typography.body)
                    .foregroundStyle(DS.Palette.text2)
                    .scrollContentBackground(.hidden)
                    .frame(height: height)
                    .padding(DS.Spacing.xxs)
            }
            .background(DS.Palette.card3.opacity(0.5))
            .overlay(Rectangle().stroke(DS.Palette.separator, lineWidth: 1))
        }
    }

    private func examField(_ title: String, _ placeholder: String, text: Binding<String>) -> some View {
        VStack(alignment: .leading, spacing: DS.Spacing.tight) {
            fieldLabel(title, note: "必填")
            TextField(placeholder, text: text)
                .font(DS.Typography.body)
                .foregroundStyle(DS.Palette.text2)
                .textFieldStyle(.plain)
                .padding(.horizontal, DS.Spacing.control)
                .padding(.vertical, DS.Spacing.control)
                .background(DS.Palette.card3.opacity(0.5))
                .overlay(Rectangle().stroke(DS.Palette.separator, lineWidth: 1))
        }
    }

    // MARK: - 逻辑

    private var trimmedText: String {
        text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    // MARK: 保存按钮状态

    private var availableDestinations: [Destination] {
        importMode == .original ? [.note, .exam] : Destination.allCases
    }

    private var saveButtonTitle: String {
        if destination == .exam {
            if submitting { return "提交中… SUBMITTING" }
            return importMode == .original ? "提交原图 SUBMIT" : "提交待核 SUBMIT"
        }
        if importMode == .original { return "保存原件 SAVE" }
        return "确认保存 SAVE"
    }

    private var canSave: Bool {
        if destination == .exam { return canSubmitExam }
        if importMode == .original { return !picked.isEmpty }
        return !trimmedText.isEmpty
    }

    private var retryAction: (() -> Void)? {
        if destination == .exam {
            return emptyPoints.isEmpty ? { Task { await loadEmptyPoints(force: true) } } : nil
        }
        if importMode == .original {
            return picked.isEmpty ? nil : { save() }
        }
        return picked.isEmpty ? nil : { Task { await runOCR() } }
    }

    private var pickedSizeText: String {
        let bytes = picked.reduce(0) { $0 + ($1.data?.count ?? 0) }
        guard bytes > 0 else { return "—" }
        if bytes >= 1024 * 1024 {
            return String(format: "%.1f MB", Double(bytes) / 1_048_576)
        }
        return "\(max(1, bytes / 1024)) KB"
    }

    // MARK: 题库表单派生值

    private var examSubjects: [String] {
        var seen = Set<String>()
        var result: [String] = []
        for point in emptyPoints where !seen.contains(point.subject) {
            seen.insert(point.subject)
            result.append(point.subject)
        }
        return result
    }

    private func count(_ subject: String) -> Int {
        emptyPoints.filter { $0.subject == subject }.count
    }

    private var filteredPoints: [ExamEmptyPoint] {
        selectedSubject.isEmpty ? emptyPoints : emptyPoints.filter { $0.subject == selectedSubject }
    }

    private var selectedPoint: ExamEmptyPoint? {
        emptyPoints.first { $0.id == selectedPointID }
    }

    /// 选项一行一个，去掉开头的 A. / B、 前缀（与网页端 import.html 一致）。
    private var examOptions: [String] {
        optionsText.split(separator: "\n").compactMap { line in
            var value = String(line).trimmingCharacters(in: .whitespaces)
            if let range = value.range(of: #"^[A-Ha-h][.、．]\s*"#, options: .regularExpression) {
                value.removeSubrange(range)
            }
            value = value.trimmingCharacters(in: .whitespaces)
            return value.isEmpty ? nil : value
        }
    }

    private var canSubmitExam: Bool {
        guard !submitting, !selectedPointID.isEmpty else { return false }
        if importMode == .original {
            return !picked.isEmpty && picked.count <= 6
        }
        return !stem.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && !answer.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && !analysis.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    // MARK: - 逻辑

    private func seedStem() {
        let content = trimmedText
        guard !content.isEmpty,
              stem.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        stem = content
    }

    @MainActor
    private func loadEmptyPoints(force: Bool = false) async {
        if pointsLoading { return }
        if pointsLoaded && !force { return }
        guard let endpoint = await sync.examEndpoint() else {
            errorText = "没有连上服务：到「我的 → 设置」确认同步地址可达、电脑端服务已启动"
            return
        }
        pointsLoading = true
        errorText = nil
        defer { pointsLoading = false }
        do {
            let list = try await ExamImportService(baseURL: endpoint.baseURL,
                                                   user: endpoint.user,
                                                   token: endpoint.token)
                .fetchEmptyPoints()
            emptyPoints = list
            pointsLoaded = true
            if !selectedPointID.isEmpty && !list.contains(where: { $0.id == selectedPointID }) {
                selectedPointID = ""
            }
            if !selectedSubject.isEmpty && !list.contains(where: { $0.subject == selectedSubject }) {
                selectedSubject = ""
            }
        } catch {
            errorText = "空考点拉取失败：\(error.localizedDescription)"
        }
    }

    @MainActor
    private func submitExam() async {
        guard canSubmitExam else { return }
        guard let endpoint = await sync.examEndpoint() else {
            errorText = "没有连上服务：到「我的 → 设置」确认同步地址可达、电脑端服务已启动"
            return
        }

        let raw = importMode == .original
        var uploads: [ExamUploadImage] = []
        if raw {
            if picked.count > 6 {
                errorText = "一次最多上传 6 张图片，请先删掉多余的。"
                return
            }
            for item in picked {
                guard let data = item.data ?? item.image.jpegData(compressionQuality: 0.95),
                      !data.isEmpty else { continue }
                uploads.append(ExamUploadImage.original(data: data, name: item.name))
            }
            if uploads.isEmpty {
                errorText = "原版上传至少要有一张可读的图片。"
                return
            }
        } else if attachImage, let first = picked.first {
            if let data = first.data, data.count <= 5 * 1024 * 1024,
               ExamUploadImage.sniff(data) != nil {
                uploads = [ExamUploadImage.original(data: data, name: first.name)]
            } else if let jpeg = ExamImportService.compressedJPEG(first.image) {
                uploads = [ExamUploadImage(data: jpeg, name: "ocr.jpg")]
            }
        }

        submitting = true
        errorText = nil
        uploadStatus = "准备上传…"
        defer {
            submitting = false
            uploadStatus = nil
        }
        do {
            let receipt = try await ExamImportService(baseURL: endpoint.baseURL,
                                                      user: endpoint.user,
                                                      token: endpoint.token)
                .submit(pointId: selectedPointID,
                        type: raw ? "" : examType,
                        stem: raw ? "" : stem.trimmingCharacters(in: .whitespacesAndNewlines),
                        options: raw ? [] : examOptions,
                        answer: raw ? "" : answer.trimmingCharacters(in: .whitespacesAndNewlines),
                        analysis: raw ? "" : analysis.trimmingCharacters(in: .whitespacesAndNewlines),
                        images: uploads,
                        rawImage: raw,
                        onAttempt: { attempt, total in
                            Task { @MainActor in
                                uploadStatus = attempt > 1
                                    ? "网络不稳，正在重试（\(attempt)/\(total)）…"
                                    : "正在上传（\(attempt)/\(total)）…"
                            }
                        })
            var summary = "已进入待核队列：\(receipt.id) · \(receipt.pointId)"
            if raw {
                summary += " · \(receipt.images.count) 张原图已留档，标记「原图 · 题面待补」"
            } else if receipt.image != nil {
                summary += " · 原图已留档"
            }
            summary += "。来源为「用户导入 · 待核」，需在网页端 review.html 人工通过后才进题库。"
            alertTitle = "已提交待核"
            message = summary
        } catch {
            errorText = "提交失败：\(error.localizedDescription)"
        }
    }

    private func appendCamera(_ image: UIImage) {
        // 相机没有可导出的传感器原始文件；PNG 避免 JPEG 二次压缩损伤细字。
        let data = image.pngData()
        let name = "camera-\(Int(Date().timeIntervalSince1970)).png"
        picked.append(PickedImage(image: image, data: data, name: name))
    }

    private func appendScannedPages(_ pages: [UIImage]) {
        let limit = importMode == .original ? 9 : 5
        let room = limit - picked.count
        guard room > 0 else {
            errorText = "最多 \(limit) 张，先删掉一些再扫描。"
            return
        }
        let stamp = Int(Date().timeIntervalSince1970)
        for (index, image) in pages.prefix(room).enumerated() {
            picked.append(PickedImage(image: image,
                                      data: image.pngData(),
                                      name: "scan-\(stamp)-\(index + 1).png",
                                      isDocumentScan: true))
        }
        if pages.count > room { errorText = "已保留前 \(room) 页，超过数量的页未加入。" }
    }

    private func loadPickerItems(_ items: [PhotosPickerItem]) async {
        let limit = importMode == .original ? 9 : 5
        var loaded: [PickedImage] = []
        for item in items {
            guard let data = try? await item.loadTransferable(type: Data.self),
                  let image = UIImage(data: data) else { continue }
            let ext = item.supportedContentTypes.first?.preferredFilenameExtension ?? "jpg"
            let name = "IMG-\(UUID().uuidString.prefix(8)).\(ext)"
            loaded.append(PickedImage(image: image, data: data, name: name))
        }
        pickerItems = []
        guard !loaded.isEmpty else {
            errorText = "这些图片读不出来，换一张试试。"
            return
        }
        let room = limit - picked.count
        if room <= 0 {
            errorText = "最多 \(limit) 张，先删掉一些再添加。"
            return
        }
        picked.append(contentsOf: loaded.prefix(room))
        if importMode == .ocr {
            await runOCR()
        }
    }

    private var latestScanResult: RemoteScanResult? {
        for item in picked.reversed() {
            if let result = scanResults[item.id] { return result }
        }
        return nil
    }

    private var latestScanItem: PickedImage? {
        picked.reversed().first { scanResults[$0.id] != nil }
    }

    private func percentText(_ value: Double) -> String {
        "\(Int((max(0, min(1, value)) * 100).rounded()))%"
    }

    private var ocrButtonTitle: String {
        switch recognitionMode {
        case .original: return "识别原图 OCR"
        case .enhanced: return "透视矫正 + 本机增强"
        case .cleaned: return "电脑清理并识别"
        }
    }

    private func stageTitle(_ stage: String) -> String {
        switch stage {
        case "decode": return "读取原件…"
        case "geometry": return "矫正纸张…"
        case "enhance": return "增强 / 保守清理…"
        case "ocr": return "识别文字…"
        case "select": return "校验印刷内容…"
        case "images": return "生成预览…"
        default: return "识别中…"
        }
    }

    @MainActor
    private func runOCR() async {
        guard !picked.isEmpty, !busy else { return }
        busy = true
        errorText = nil
        scanWarnings = []
        scanStage = recognitionMode == .cleaned ? "decode" : "ocr"
        defer {
            busy = false
            scanStage = nil
        }
        let mode = recognitionMode
        do {
            var pages: [String] = []
            var warnings: [String] = []

            if mode == .cleaned {
                guard let endpoint = await sync.examEndpoint() else { throw RemoteScanError.noConnection }
                let service = RemoteScanService(baseURL: endpoint.baseURL,
                                                user: endpoint.user,
                                                token: endpoint.token)
                for item in picked {
                    let rects = eraseRectsByID[item.id] ?? []
                    let result = try await service.recognize(image: item.image,
                                                             originalData: item.data,
                                                             cleanInk: true,
                                                             removeColorInk: removeColorInk,
                                                             eraseRects: rects) { stage in
                        Task { @MainActor in scanStage = stage }
                    }
                    scanResults[item.id] = result
                    let page = result.text.trimmingCharacters(in: .whitespacesAndNewlines)
                    if !page.isEmpty { pages.append(page) }
                    warnings.append(contentsOf: result.warnings)
                }
                warnings.append("本模式不调用视觉大模型；彩色笔迹按颜色保守去除，黑笔 / 重叠字迹需框选，被遮住的印刷字无法还原。")
            } else {
                for item in picked {
                    var prepared = item.image
                    if mode == .enhanced, !item.isDocumentScan {
                        scanStage = "geometry"
                        if let rectified = await DocumentGeometry.rectifiedImage(from: item.image) {
                            prepared = rectified.image
                            warnings.append("已按纸张边缘做透视矫正；如果页边被裁掉，请以原件为准。")
                        }
                    }
                    scanStage = "ocr"
                    let quality = await ScanEnhancer.assessSharpnessAsync(prepared)
                    if let warning = quality.warning {
                        warnings.append(warning)
                    }
                    let lines: [String]
                    if mode == .original || quality.level == .blurred || quality.level == .empty {
                        lines = try await OCRService.recognizeOriginal(image: prepared)
                    } else {
                        lines = try await OCRService.recognize(image: prepared, preserveContrast: true)
                    }
                    let page = lines.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
                    if !page.isEmpty { pages.append(page) }
                }
            }

            var seen = Set<String>()
            scanWarnings = warnings.filter { warning in
                let value = warning.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !value.isEmpty, seen.insert(value).inserted else { return false }
                return true
            }

            let merged = pages.joined(separator: "\n\n")
            if merged.isEmpty {
                errorText = mode == .cleaned
                    ? "没有提取到可用文字。可换「本机增强」重试，或对照原图手动输入。"
                    : "没有识别到文字。图片可能太模糊或反光，重拍或手动输入都可以。"
            } else {
                text = merged
                seedStem()
            }
        } catch {
            errorText = "识别失败：\(error.localizedDescription)"
        }
    }

    private func save() {
        if destination == .exam {
            Task { await submitExam() }
            return
        }
        alertTitle = "已保存"

        if destination == .note && importMode == .original {
            saveOriginalNote()
            return
        }

        let content = trimmedText
        guard !content.isEmpty else { return }

        switch destination {
        case .note:
            if keepScanOriginals, !picked.isEmpty {
                saveRecognizedNote(content)
                return
            }
            store.mutate { root in
                var notes = root["ios.notes"] as? [[String: Any]] ?? []
                notes.insert([
                    "id": UUID().uuidString,
                    "text": content,
                    "source": "ocr",
                    "mode": "ocr",
                    "attachments": [],
                    "at": TaskDate.stampFormatter.string(from: Date())
                ], at: 0)
                if notes.count > 300 { notes.removeLast(notes.count - 300) }
                root["ios.notes"] = notes
            }
            message = "已保存为笔记（\(content.count) 字）。"

        case .task:
            let firstLine = content
                .split(separator: "\n")
                .map { $0.trimmingCharacters(in: .whitespaces) }
                .first(where: { !$0.isEmpty }) ?? "识图导入"
            let name = String(firstLine.prefix(40))
            store.addTask(date: TaskDate.taskKey(for: Date()),
                          slot: currentSlot(),
                          name: name,
                          type: "作业")
            message = "已加入今天的任务：\(name)"

        case .vocab:
            let words = content
                .split(separator: "\n")
                .map { $0.trimmingCharacters(in: .whitespaces) }
                .filter { !$0.isEmpty }
            store.mutate { root in
                var vocab = root["ios.vocab"] as? [String: Any] ?? ["version": 1]
                var dict = vocab["words"] as? [String: Any] ?? [:]
                for word in words {
                    if dict[word] == nil {
                        dict[word] = ["state": "new", "seen": 0]
                    }
                }
                vocab["words"] = dict
                root["ios.vocab"] = vocab
            }
            message = "已把 \(words.count) 条加入词汇本（新词）。"

        case .exam:
            return
        }

        Task { await ReminderScheduler.shared.reschedule(store: store) }
    }

    /// OCR 笔记：文字与高清扫描原件同时留存，后续可重跑识别。
    private func saveRecognizedNote(_ content: String) {
        alertTitle = "已保存"
        errorText = nil
        let noteId = UUID().uuidString
        var attachments: [[String: Any]] = []
        var savedFiles: [String] = []
        var totalBytes = 0
        do {
            for (index, item) in picked.enumerated() {
                let data = item.data ?? item.image.pngData() ?? Data()
                totalBytes += data.count
                if totalBytes > NoteAttachmentStore.maxTotalBytes { throw NoteAttachmentError.totalTooLarge }
                let meta = try NoteAttachmentStore.save(data: data,
                                                        noteId: noteId,
                                                        index: index,
                                                        name: item.name,
                                                        space: store.spaceFileToken)
                attachments.append(meta)
                if let file = meta["file"] as? String { savedFiles.append(file) }
            }
            store.mutate { root in
                var notes = root["ios.notes"] as? [[String: Any]] ?? []
                notes.insert([
                    "id": noteId,
                    "text": content,
                    "source": "ocr",
                    "mode": "mixed",
                    "attachments": attachments,
                    "at": TaskDate.stampFormatter.string(from: Date())
                ], at: 0)
                if notes.count > 300 { notes.removeLast(notes.count - 300) }
                root["ios.notes"] = notes
            }
            message = "已保存笔记（\(content.count) 字）及 \(attachments.count) 张高清原件。"
        } catch {
            for file in savedFiles {
                try? FileManager.default.removeItem(
                    at: NoteAttachmentStore.url(for: file, space: store.spaceFileToken)
                )
            }
            errorText = "笔记原件保存失败：\(error.localizedDescription)"
        }
    }

    /// 原版笔记：把原始字节写进本机 Documents，JSON 只存文件名与元信息。
    private func saveOriginalNote() {
        guard !picked.isEmpty else { return }
        alertTitle = "已保存原件"
        errorText = nil

        let noteId = UUID().uuidString
        var attachments: [[String: Any]] = []
        var savedFiles: [String] = []
        var totalBytes = 0
        do {
            for (index, item) in picked.enumerated() {
                let data = item.data ?? item.image.pngData() ?? Data()
                totalBytes += data.count
                if totalBytes > NoteAttachmentStore.maxTotalBytes {
                    throw NoteAttachmentError.totalTooLarge
                }
                let meta = try NoteAttachmentStore.save(data: data,
                                                        noteId: noteId,
                                                        index: index,
                                                        name: item.name,
                                                        space: store.spaceFileToken)
                attachments.append(meta)
                if let file = meta["file"] as? String { savedFiles.append(file) }
            }
            store.mutate { root in
                var notes = root["ios.notes"] as? [[String: Any]] ?? []
                notes.insert([
                    "id": noteId,
                    "text": "",
                    "source": "original",
                    "mode": "original",
                    "attachments": attachments,
                    "at": TaskDate.stampFormatter.string(from: Date())
                ], at: 0)
                if notes.count > 300 { notes.removeLast(notes.count - 300) }
                root["ios.notes"] = notes
            }
            message = "已保存 \(attachments.count) 张原件（未抽文字）。到「学习 → 笔记」可预览、补 OCR。"
        } catch {
            for file in savedFiles {
                try? FileManager.default.removeItem(
                    at: NoteAttachmentStore.url(for: file, space: store.spaceFileToken)
                )
            }
            errorText = "原件保存失败：\(error.localizedDescription)"
        }
    }

    private func currentSlot() -> String {
        let hour = Calendar.current.component(.hour, from: Date())
        switch hour {
        case 5..<12: return "上午"
        case 12..<18: return "下午"
        default: return "晚上"
        }
    }
}

// MARK: - 扫描预览 / 手写框选

private extension ScanEraseRect {
    var cgRect: CGRect {
        CGRect(x: CGFloat(x), y: CGFloat(y), width: CGFloat(w), height: CGFloat(h))
    }
}

private enum ScanPreviewKind: String, CaseIterable, Identifiable {
    case original, enhanced, rectified, cleaned, mask, eraseMask

    var id: String { rawValue }

    var title: String {
        switch self {
        case .original: return "原件"
        case .enhanced: return "增强"
        case .rectified: return "矫正"
        case .cleaned: return "清理"
        case .mask: return "色墨掩膜"
        case .eraseMask: return "框选掩膜"
        }
    }

    var serverKey: String? {
        switch self {
        case .original, .enhanced: return nil
        case .rectified: return "rectified"
        case .cleaned: return "cleaned"
        case .mask: return "mask"
        case .eraseMask: return "eraseMask"
        }
    }
}

private struct ScanPreviewSheet: View {
    let item: PickedImage
    let result: RemoteScanResult?
    @Binding var eraseRects: [ScanEraseRect]
    let allowsErase: Bool
    let busy: Bool
    let onRerun: () -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var kind: ScanPreviewKind
    @State private var displayImage: UIImage
    @State private var enhancedImage: UIImage?
    @State private var loading = false
    @State private var loadError: String?
    @State private var marking = false

    init(item: PickedImage,
         result: RemoteScanResult?,
         eraseRects: Binding<[ScanEraseRect]>,
         allowsErase: Bool,
         busy: Bool,
         onRerun: @escaping () -> Void) {
        self.item = item
        self.result = result
        self._eraseRects = eraseRects
        self.allowsErase = allowsErase
        self.busy = busy
        self.onRerun = onRerun
        let initial: ScanPreviewKind = result?.imageURL("cleaned") != nil ? .cleaned : .original
        _kind = State(initialValue: initial)
        _displayImage = State(initialValue: item.image)
    }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            VStack(spacing: 0) {
                topBar
                kindBar
                previewArea
                if allowsErase { eraseBar }
            }
        }
        .task(id: kind) { await load(kind) }
        .onChange(of: marking) { _, on in
            if on, result?.imageURL("rectified") != nil, kind != .rectified {
                kind = .rectified
            }
        }
    }

    private var topBar: some View {
        HStack(spacing: DS.Spacing.md) {
            VStack(alignment: .leading, spacing: DS.Spacing.xxs) {
                Text("扫描预览")
                    .font(DS.Typography.sectionTitle)
                    .foregroundStyle(DS.Palette.text1)
                Text(marking ? "框选模式 · 只框答案区" : "经典清理 · 不调用视觉大模型")
                    .font(DS.Typography.small)
                    .foregroundStyle(DS.Palette.text4)
            }
            Spacer()
            Button {
                dismiss()
            } label: {
                Image(systemName: "xmark")
                    .font(DS.Typography.caption.weight(.bold))
                    .foregroundStyle(.white)
                    .padding(DS.Spacing.md)
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, DS.Layout.gutter)
        .padding(.top, DS.Spacing.control)
    }

    private var availableKinds: [ScanPreviewKind] {
        ScanPreviewKind.allCases.filter { candidate in
            guard let key = candidate.serverKey else { return true }
            return result?.imageURL(key) != nil
        }
    }

    private var kindBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: DS.Spacing.tight) {
                ForEach(availableKinds) { candidate in
                    Button {
                        kind = candidate
                        if candidate != .rectified && candidate != .cleaned {
                            marking = false
                        }
                    } label: {
                        Text(candidate.title)
                            .font(DS.Typography.label)
                            .foregroundStyle(kind == candidate ? .white : DS.Palette.text3)
                            .padding(.horizontal, DS.Spacing.control)
                            .padding(.vertical, DS.Spacing.tight)
                            .background(kind == candidate ? DS.Palette.accentSoft : Color.white.opacity(0.02))
                            .overlay {
                                Rectangle().stroke(kind == candidate ? DS.Palette.accent : DS.Palette.separator,
                                                   lineWidth: 1)
                            }
                    }
                    .buttonStyle(.plain)
                }
                if allowsErase {
                    Text("\(eraseRects.count) 框")
                        .font(DS.Typography.small)
                        .foregroundStyle(DS.Palette.text4)
                        .padding(.horizontal, DS.Spacing.xs)
                }
            }
            .padding(.horizontal, DS.Layout.gutter)
            .padding(.vertical, DS.Spacing.sm)
        }
    }

    private var previewArea: some View {
        ZStack {
            if loading {
                ProgressView()
                    .tint(.white)
            } else if let loadError {
                VStack(spacing: DS.Spacing.control) {
                    Text(loadError)
                        .font(DS.Typography.small)
                        .foregroundStyle(DS.Palette.brass)
                        .multilineTextAlignment(.center)
                    Button("重试") {
                        Task { await load(kind) }
                    }
                    .buttonStyle(LSButtonStyle(compact: true))
                }
                .padding(DS.Spacing.airy)
            } else {
                EraseCanvas(image: displayImage,
                            rects: $eraseRects,
                            marking: marking && (kind == .rectified || kind == .cleaned),
                            showRects: allowsErase && (kind == .rectified || kind == .cleaned))
                    .padding(.horizontal, DS.Spacing.md)
                    .padding(.vertical, DS.Spacing.sm)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var eraseBar: some View {
        VStack(alignment: .leading, spacing: DS.Spacing.sm) {
            if marking {
                Text("在矫正图上拖出矩形。框内内容会被修复填充，被遮住的印刷字无法还原；只框答案，不要框题干。")
                    .font(DS.Typography.small)
                    .foregroundStyle(DS.Palette.brass)
                    .lineSpacing(2)
            } else if result?.imageURL("rectified") == nil {
                Text("先点「电脑清理并识别」生成矫正图，再回来框选黑笔答案区。")
                    .font(DS.Typography.small)
                    .foregroundStyle(DS.Palette.text4)
            }

            HStack(spacing: DS.Spacing.sm) {
                Button {
                    if marking {
                        marking = false
                        return
                    }
                    guard result?.imageURL("rectified") != nil || result?.imageURL("cleaned") != nil else {
                        loadError = "还没有矫正图，请先执行一次电脑清理。"
                        return
                    }
                    if kind != .rectified && result?.imageURL("rectified") != nil {
                        kind = .rectified
                    }
                    marking = true
                } label: {
                    Text(marking ? "完成框选" : "框选手写区")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(LSButtonStyle(kind: marking ? .ghost : .primary))
                .disabled(busy)

                if !eraseRects.isEmpty {
                    Button("清空") {
                        eraseRects = []
                    }
                    .buttonStyle(LSButtonStyle(kind: .ghost))
                }

                Button {
                    dismiss()
                    onRerun()
                } label: {
                    Text(eraseRects.isEmpty ? "重新识别" : "用框重识别")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(LSButtonStyle())
                .disabled(busy)
            }
        }
        .padding(.horizontal, DS.Layout.gutter)
        .padding(.top, DS.Spacing.sm)
        .padding(.bottom, DS.Spacing.md)
        .background(Color.black.opacity(0.92))
    }

    @MainActor
    private func load(_ target: ScanPreviewKind) async {
        if target == .original {
            displayImage = item.image
            loadError = nil
            loading = false
            return
        }
        if target == .enhanced {
            if let enhancedImage {
                displayImage = enhancedImage
                loadError = nil
                loading = false
                return
            }
            loading = true
            loadError = nil
            let enhanced = await ScanEnhancer.enhancedImageAsync(from: item.image)
            guard !Task.isCancelled, kind == target else { return }
            enhancedImage = enhanced
            displayImage = enhanced ?? item.image
            if enhanced == nil { loadError = "增强副本生成失败，可继续看原件。" }
            loading = false
            return
        }

        guard let key = target.serverKey, let url = result?.imageURL(key) else {
            loadError = "还没有「\(target.title)」预览。"
            loading = false
            return
        }
        loading = true
        loadError = nil
        do {
            let (data, response) = try await URLSession.shared.data(from: url)
            if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
                throw URLError(.badServerResponse)
            }
            guard let image = UIImage(data: data) else { throw URLError(.cannotDecodeContentData) }
            guard !Task.isCancelled, kind == target else { return }
            displayImage = image
            loading = false
        } catch {
            guard !Task.isCancelled, kind == target else { return }
            loadError = "预览图读取失败：\(error.localizedDescription)"
            loading = false
        }
    }
}

/// 按图片实际显示区域做归一化框选，避免把黑边算进坐标。
private struct EraseCanvas: View {
    let image: UIImage
    @Binding var rects: [ScanEraseRect]
    let marking: Bool
    let showRects: Bool

    @State private var draft: CGRect?

    var body: some View {
        GeometryReader { geometry in
            let frame = fittedRect(imageSize: image.size, in: geometry.size)
            ZStack(alignment: .topLeading) {
                Color.black
                Image(uiImage: image)
                    .resizable()
                    .scaledToFit()
                    .frame(width: geometry.size.width, height: geometry.size.height)
                if showRects {
                    ForEach(rects) { rect in
                        box(rect.cgRect, in: frame, color: DS.Palette.brass, lineWidth: 2)
                    }
                    if let draft {
                        box(draft, in: frame, color: .yellow, lineWidth: 2)
                    }
                }
            }
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        guard marking,
                              let start = normalizedPoint(value.startLocation, in: frame),
                              let current = normalizedPoint(value.location, in: frame, clamped: true) else {
                            return
                        }
                        draft = CGRect(x: min(start.x, current.x),
                                       y: min(start.y, current.y),
                                       width: abs(current.x - start.x),
                                       height: abs(current.y - start.y))
                    }
                    .onEnded { _ in
                        guard marking, let selection = draft else {
                            draft = nil
                            return
                        }
                        defer { draft = nil }
                        guard selection.width > 0.008, selection.height > 0.008 else { return }
                        var next = rects
                        if next.count >= 16 { next.removeFirst() }
                        next.append(ScanEraseRect(x: Double(selection.minX),
                                                  y: Double(selection.minY),
                                                  w: Double(selection.width),
                                                  h: Double(selection.height)))
                        rects = next
                    }
            )
            .overlay(alignment: .topLeading) {
                if marking {
                    Text("拖动框住黑笔答案区")
                        .font(DS.Typography.label)
                        .foregroundStyle(.black)
                        .padding(.horizontal, DS.Spacing.sm)
                        .padding(.vertical, DS.Spacing.xs)
                        .background(Color.yellow)
                        .padding(DS.Spacing.control)
                        .allowsHitTesting(false)
                }
            }
            .onChange(of: marking) { _, on in
                if !on { draft = nil }
            }
        }
    }

    private func fittedRect(imageSize: CGSize, in container: CGSize) -> CGRect {
        guard imageSize.width > 0, imageSize.height > 0,
              container.width > 0, container.height > 0 else { return .zero }
        let scale = min(container.width / imageSize.width, container.height / imageSize.height)
        let size = CGSize(width: imageSize.width * scale, height: imageSize.height * scale)
        return CGRect(x: (container.width - size.width) / 2,
                      y: (container.height - size.height) / 2,
                      width: size.width,
                      height: size.height)
    }

    private func normalizedPoint(_ point: CGPoint,
                                 in frame: CGRect,
                                 clamped: Bool = false) -> CGPoint? {
        guard frame.width > 0, frame.height > 0 else { return nil }
        if !clamped, !frame.contains(point) { return nil }
        let x = min(1, max(0, (point.x - frame.minX) / frame.width))
        let y = min(1, max(0, (point.y - frame.minY) / frame.height))
        return CGPoint(x: x, y: y)
    }

    private func box(_ rect: CGRect, in frame: CGRect, color: Color, lineWidth: CGFloat) -> some View {
        Rectangle()
            .stroke(color, lineWidth: lineWidth)
            .frame(width: max(1, rect.width * frame.width),
                   height: max(1, rect.height * frame.height))
            .position(x: frame.minX + (rect.minX + rect.width / 2) * frame.width,
                      y: frame.minY + (rect.minY + rect.height / 2) * frame.height)
            .allowsHitTesting(false)
    }
}

// MARK: - 相机

/// 系统相机取景界面，只用于拍照取图。
struct CameraPicker: UIViewControllerRepresentable {
    var onImage: (UIImage) -> Void

    @Environment(\.dismiss) private var dismiss

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let picker = UIImagePickerController()
        picker.sourceType = .camera
        picker.cameraCaptureMode = .photo
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ uiViewController: UIImagePickerController, context: Context) {}

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        private let parent: CameraPicker

        init(_ parent: CameraPicker) {
            self.parent = parent
        }

        func imagePickerController(_ picker: UIImagePickerController,
                                   didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            if let image = info[.originalImage] as? UIImage {
                parent.onImage(image)
            } else {
                parent.dismiss()
            }
        }

        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) {
            parent.dismiss()
        }
    }
}
