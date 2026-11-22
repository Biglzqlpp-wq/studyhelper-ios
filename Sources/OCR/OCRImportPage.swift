import PhotosUI
import SwiftUI
import UIKit
import Vision

/// 识图导入：相机/相册取图 → 端上 OCR → 可编辑确认 → 选择去向保存。
/// 图片不落远端，识别全部在本机完成。
struct OCRImportPage: View {
    @EnvironmentObject private var store: LocalStore
    @EnvironmentObject private var sync: SyncEngine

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

    @State private var images: [UIImage] = []
    @State private var text: String = ""
    @State private var destination: Destination = .note
    @State private var pickerItems: [PhotosPickerItem] = []
    @State private var showCamera = false
    @State private var busy = false
    @State private var message: String?
    @State private var alertTitle = "已保存"
    @State private var errorText: String?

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
               sideTop: images.isEmpty ? "NO IMAGE" : "\(images.count) IMG",
               sideBottom: "LOCAL OCR") {

            sourceCard
            resultCard
            destinationCard

            if destination == .exam {
                examCard
            }

            if let errorText {
                ErrorBanner(message: errorText, onRetry: retryAction)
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
                images.append(image)
                showCamera = false
                Task { await runOCR() }
            }
            .ignoresSafeArea()
        }
        .onChange(of: pickerItems) { _, items in
            guard !items.isEmpty else { return }
            Task { await loadPickerItems(items) }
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

    // MARK: - 取图

    private var sourceCard: some View {
        DSCard {
            VStack(alignment: .leading, spacing: 11) {
                LSCardHeader(kicker: "SOURCE / 取图", tag: busy ? "WORKING" : "LOCAL")

                HStack(spacing: 8) {
                    Button {
                        showCamera = true
                    } label: {
                        Label("拍照", systemImage: "camera")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(LSButtonStyle(kind: .ghost))

                    PhotosPicker(selection: $pickerItems, maxSelectionCount: 5, matching: .images) {
                        Label("相册", systemImage: "photo.on.rectangle")
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 10)
                            .foregroundStyle(DS.Palette.text1)
                            .background(Color.white.opacity(0.02))
                            .overlay(Rectangle().stroke(DS.Palette.separator, lineWidth: 1))
                    }
                }

                if !images.isEmpty {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            ForEach(images.indices, id: \.self) { index in
                                ZStack(alignment: .topTrailing) {
                                    Image(uiImage: images[index])
                                        .resizable()
                                        .scaledToFill()
                                        .frame(width: 64, height: 64)
                                        .clipped()
                                        .overlay(Rectangle().stroke(DS.Palette.separator, lineWidth: 1))
                                    Button {
                                        images.remove(at: index)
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
                }

                HStack(spacing: 8) {
                    Button {
                        Task { await runOCR() }
                    } label: {
                        Text(busy ? "识别中…" : "开始识别 OCR")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(LSButtonStyle())
                    .disabled(images.isEmpty || busy)
                    .opacity(images.isEmpty || busy ? 0.4 : 1)

                    Button {
                        images.removeAll()
                        text = ""
                        errorText = nil
                    } label: {
                        Text("清空")
                    }
                    .buttonStyle(LSButtonStyle(kind: .ghost))
                    .disabled(images.isEmpty)
                }

                Text("识别在本机完成，图片不上传；结果必须由你确认后才会写入数据。")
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
                    ForEach(Destination.allCases) { item in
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
                    typeSelector
                    examEditor("题干", "题目原文；默认已带入上面的识别结果", text: $stem, height: 96)
                    examEditor("选项", "一行一个，可带 A. / B. 前缀；无选项留空", text: $optionsText, height: 84)
                    examField("答案", "必填，如 A / 2 / 证明要点", text: $answer)
                    examEditor("解析", "必填，说明为什么是这个答案", text: $analysis, height: 84)

                    if images.isEmpty {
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

    private var saveButtonTitle: String {
        guard destination == .exam else { return "确认保存 SAVE" }
        return submitting ? "提交中… SUBMITTING" : "提交待核 SUBMIT"
    }

    private var canSave: Bool {
        destination == .exam ? canSubmitExam : !trimmedText.isEmpty
    }

    private var retryAction: (() -> Void)? {
        if destination == .exam {
            return { Task { await loadEmptyPoints(force: true) } }
        }
        return images.isEmpty ? nil : { Task { await runOCR() } }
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
        !submitting
            && !selectedPointID.isEmpty
            && !stem.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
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
        submitting = true
        errorText = nil
        defer { submitting = false }
        do {
            let receipt = try await ExamImportService(baseURL: endpoint.baseURL,
                                                      user: endpoint.user,
                                                      token: endpoint.token)
                .submit(pointId: selectedPointID,
                        type: examType,
                        stem: stem.trimmingCharacters(in: .whitespacesAndNewlines),
                        options: examOptions,
                        answer: answer.trimmingCharacters(in: .whitespacesAndNewlines),
                        analysis: analysis.trimmingCharacters(in: .whitespacesAndNewlines),
                        image: attachImage ? images.first : nil)
            var summary = "已进入待核队列：\(receipt.id) · \(receipt.pointId)"
            if receipt.image != nil { summary += " · 原图已留档" }
            summary += "。来源为「用户导入 · 待核」，需在网页端 review.html 人工通过后才进题库。"
            alertTitle = "已提交待核"
            message = summary
        } catch {
            errorText = "提交失败：\(error.localizedDescription)"
        }
    }

    private func loadPickerItems(_ items: [PhotosPickerItem]) async {
        var loaded: [UIImage] = []
        for item in items {
            guard let data = try? await item.loadTransferable(type: Data.self),
                  let image = UIImage(data: data) else { continue }
            loaded.append(image)
        }
        pickerItems = []
        guard !loaded.isEmpty else {
            errorText = "这些图片读不出来，换一张试试。"
            return
        }
        images.append(contentsOf: loaded)
        await runOCR()
    }

    private func runOCR() async {
        guard !images.isEmpty else { return }
        busy = true
        errorText = nil
        var lines: [String] = []
        do {
            for image in images {
                lines.append(contentsOf: try await OCRService.recognize(image: image))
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

        let content = trimmedText
        guard !content.isEmpty else { return }
        alertTitle = "已保存"

        switch destination {
        case .note:
            store.mutate { root in
                var notes = root["ios.notes"] as? [[String: Any]] ?? []
                notes.insert([
                    "id": UUID().uuidString,
                    "text": content,
                    "source": "ocr",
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
