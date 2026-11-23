import PhotosUI
import SwiftUI
import UIKit
import UniformTypeIdentifiers
import Vision

/// 一张待导入的图片：同时保留可显示的 UIImage 与原始字节（原版上传用）。
struct PickedImage: Identifiable {
    let id = UUID()
    let image: UIImage
    let data: Data?
    let name: String
}

/// 识图导入：相机/相册取图 → 原版留存或端上 OCR → 可编辑确认 → 选择去向保存。
/// OCR 全部在本机完成；原版模式不抽文字、不改画质。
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
                return "在本机识别成文字，可编辑后存笔记、任务、词汇或题库；原图不上传。"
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
    @State private var text: String = ""
    @State private var destination: Destination = .note
    @State private var pickerItems: [PhotosPickerItem] = []
    @State private var showCamera = false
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
               sideBottom: importMode == .original ? "ORIGINAL" : "LOCAL OCR") {

            modeCard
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
            VStack(alignment: .leading, spacing: 10) {
                LSCardHeader(kicker: "MODE / 导入方式",
                             tag: importMode == .original ? "ORIGINAL" : "OCR")
                HStack(spacing: 6) {
                    ForEach(ImportMode.allCases) { mode in
                        Button {
                            withAnimation(.easeOut(duration: 0.18)) { importMode = mode }
                        } label: {
                            VStack(spacing: 4) {
                                Image(systemName: mode.icon)
                                    .font(.system(size: 13, weight: .medium))
                                Text(mode.title)
                                    .font(DS.Typography.label)
                            }
                            .foregroundStyle(importMode == mode ? .white : DS.Palette.text3)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 10)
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

    // MARK: - 取图

    private var sourceCard: some View {
        DSCard {
            VStack(alignment: .leading, spacing: 11) {
                LSCardHeader(kicker: "SOURCE / 取图",
                             tag: busy ? "WORKING" : (importMode == .original ? "ORIGINAL" : "LOCAL"))

                HStack(spacing: 8) {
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
                            .padding(.vertical, 10)
                            .foregroundStyle(DS.Palette.text1)
                            .background(Color.white.opacity(0.02))
                            .overlay(Rectangle().stroke(DS.Palette.separator, lineWidth: 1))
                    }
                }

                if !picked.isEmpty {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            ForEach(picked) { item in
                                ZStack(alignment: .topTrailing) {
                                    Image(uiImage: item.image)
                                        .resizable()
                                        .scaledToFill()
                                        .frame(width: 64, height: 64)
                                        .clipped()
                                        .overlay(Rectangle().stroke(DS.Palette.separator, lineWidth: 1))
                                    Button {
                                        picked.removeAll { $0.id == item.id }
                                    } label: {
                                        Image(systemName: "xmark")
                                            .font(.system(size: 7, weight: .bold))
                                            .foregroundStyle(.white)
                                            .padding(3)
                                            .background(Color.black.opacity(0.75))
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                    }
                    Text("\(picked.count) 张 · \(pickedSizeText)\(importMode == .original ? "（原字节，不改画质）" : "")")
                        .font(DS.Typography.small)
                        .foregroundStyle(DS.Palette.text5)
                }

                HStack(spacing: 8) {
                    if importMode == .ocr {
                        Button {
                            Task { await runOCR() }
                        } label: {
                            Text(busy ? "识别中…" : "开始识别 OCR")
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
                    } label: {
                        Text("清空")
                            .frame(maxWidth: importMode == .original ? .infinity : nil)
                    }
                    .buttonStyle(LSButtonStyle(kind: .ghost))
                    .disabled(picked.isEmpty || busy)
                }

                Text(importMode == .original
                     ? "原版模式不抽文字：笔记存原件，题库只交图片与考点；可在「笔记」里对原件补 OCR。"
                     : "识别在本机完成，图片不上传；结果必须由你确认后才会写入数据。")
                    .font(DS.Typography.small)
                    .foregroundStyle(DS.Palette.text5)
                    .lineSpacing(3)
            }
        }
    }

    // MARK: - 结果

    private var resultCard: some View {
        DSCard {
            VStack(alignment: .leading, spacing: 9) {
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
                            .padding(.horizontal, 12)
                            .padding(.vertical, 12)
                    }
                    TextEditor(text: $text)
                        .font(DS.Typography.body)
                        .foregroundStyle(DS.Palette.text2)
                        .scrollContentBackground(.hidden)
                        .frame(height: 170)
                        .padding(6)
                }
                .background(DS.Palette.card3.opacity(0.5))
                .overlay(Rectangle().stroke(DS.Palette.separator, lineWidth: 1))
            }
        }
    }

    // MARK: - 去向

    private var destinationCard: some View {
        DSCard {
            VStack(alignment: .leading, spacing: 9) {
                LSCardHeader(kicker: "SAVE TO / 去向")
                HStack(spacing: 6) {
                    ForEach(availableDestinations) { item in
                        Button {
                            withAnimation(.easeOut(duration: 0.18)) { destination = item }
                        } label: {
                            HStack(spacing: 5) {
                                Image(systemName: item.icon)
                                    .font(.system(size: 10, weight: .medium))
                                Text(item.title)
                                    .font(DS.Typography.label)
                            }
                            .foregroundStyle(destination == item ? .white : DS.Palette.text3)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 9)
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
            VStack(alignment: .leading, spacing: 11) {
                LSCardHeader(kicker: "EXAM / 题库补题",
                             tag: pointsLoading ? "LOADING" : "\(emptyPoints.count) 空考点")
                Text("只收当前空考点。提交后进入待核队列（来源：用户导入 · 待核），在网页端 review.html 人工通过后才进题库。")
                    .font(DS.Typography.small)
                    .foregroundStyle(DS.Palette.text4)
                    .lineSpacing(3)

                if pointsLoading && emptyPoints.isEmpty {
                    HStack(spacing: 8) {
                        ProgressView().tint(DS.Palette.accent)
                        Text("正在拉取空考点…")
                            .font(DS.Typography.small)
                            .foregroundStyle(DS.Palette.text3)
                    }
                    .padding(.vertical, 6)
                } else if emptyPoints.isEmpty {
                    HStack(spacing: 8) {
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
            HStack(spacing: 6) {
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
                .padding(.horizontal, 8)
                .padding(.vertical, 6)
                .foregroundStyle(selected ? .white : DS.Palette.text3)
                .background(selected ? DS.Palette.accentSoft : Color.white.opacity(0.015))
                .overlay {
                    Rectangle().stroke(selected ? DS.Palette.accent : DS.Palette.separator, lineWidth: 1)
                }
        }
        .buttonStyle(.plain)
    }

    private var pointMenu: some View {
        VStack(alignment: .leading, spacing: 6) {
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
                HStack(spacing: 8) {
                    Text(selectedPoint?.display ?? "选择空考点…")
                        .font(DS.Typography.body)
                        .foregroundStyle(selectedPoint == nil ? DS.Palette.text5 : DS.Palette.text2)
                        .lineLimit(1)
                    Spacer()
                    Image(systemName: "chevron.up.chevron.down")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(DS.Palette.text4)
                }
                .padding(.horizontal, 11)
                .padding(.vertical, 11)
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
        VStack(alignment: .leading, spacing: 6) {
            fieldLabel("题型", note: nil)
            HStack(spacing: 6) {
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
                .padding(.vertical, 8)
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
        HStack(spacing: 6) {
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
        VStack(alignment: .leading, spacing: 6) {
            fieldLabel(title, note: nil)
            ZStack(alignment: .topLeading) {
                if text.wrappedValue.isEmpty {
                    Text(placeholder)
                        .font(DS.Typography.small)
                        .foregroundStyle(DS.Palette.text5)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 9)
                }
                TextEditor(text: text)
                    .font(DS.Typography.body)
                    .foregroundStyle(DS.Palette.text2)
                    .scrollContentBackground(.hidden)
                    .frame(height: height)
                    .padding(2)
            }
            .background(DS.Palette.card3.opacity(0.5))
            .overlay(Rectangle().stroke(DS.Palette.separator, lineWidth: 1))
        }
    }

    private func examField(_ title: String, _ placeholder: String, text: Binding<String>) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            fieldLabel(title, note: "必填")
            TextField(placeholder, text: text)
                .font(DS.Typography.body)
                .foregroundStyle(DS.Palette.text2)
                .textFieldStyle(.plain)
                .padding(.horizontal, 10)
                .padding(.vertical, 11)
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
        } else if attachImage, let first = picked.first,
                  let jpeg = ExamImportService.compressedJPEG(first.image) {
            uploads = [ExamUploadImage(data: jpeg, name: "ocr.jpg")]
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
        let data = image.jpegData(compressionQuality: 0.9)
        let name = "camera-\(Int(Date().timeIntervalSince1970)).jpg"
        picked.append(PickedImage(image: image, data: data, name: name))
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

    private func runOCR() async {
        guard !picked.isEmpty else { return }
        busy = true
        errorText = nil
        var lines: [String] = []
        do {
            for item in picked {
                lines.append(contentsOf: try await OCRService.recognize(image: item.image))
            }
            let merged = lines
                .map { $0.trimmingCharacters(in: .whitespaces) }
                .filter { !$0.isEmpty }
                .joined(separator: "\n")
            if merged.isEmpty {
                errorText = "没有识别到文字。图片可能太模糊或反光，重拍或手动输入都可以。"
            } else {
                text = merged
                seedStem()
            }
        } catch {
            errorText = "识别失败：\(error.localizedDescription)"
        }
        busy = false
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
                let data = item.data ?? item.image.jpegData(compressionQuality: 0.9) ?? Data()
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

// MARK: - Vision OCR

enum OCRServiceError: LocalizedError {
    case invalidImage

    var errorDescription: String? {
        switch self {
        case .invalidImage: return "图片无法解析"
        }
    }
}

enum OCRService {
    static func recognize(image: UIImage) async throws -> [String] {
        guard let cgImage = image.cgImage else { throw OCRServiceError.invalidImage }

        return try await withCheckedThrowingContinuation { continuation in
            let request = VNRecognizeTextRequest { request, error in
                if let error {
                    continuation.resume(throwing: error)
                    return
                }
                let lines = (request.results as? [VNRecognizedTextObservation])?
                    .compactMap { $0.topCandidates(1).first?.string } ?? []
                continuation.resume(returning: lines)
            }
            request.recognitionLevel = .accurate
            request.usesLanguageCorrection = true
            request.recognitionLanguages = ["zh-Hans", "en-US"]

            DispatchQueue.global(qos: .userInitiated).async {
                do {
                    let handler = VNImageRequestHandler(cgImage: cgImage, orientation: .up, options: [:])
                    try handler.perform([request])
                } catch {
                    continuation.resume(throwing: error)
                }
            }
        }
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
