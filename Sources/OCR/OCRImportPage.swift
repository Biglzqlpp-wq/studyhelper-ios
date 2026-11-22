import PhotosUI
import SwiftUI
import UIKit
import Vision

/// 识图导入：相机/相册取图 → 端上 OCR → 可编辑确认 → 选择去向保存。
/// 图片不落远端，识别全部在本机完成。
struct OCRImportPage: View {
    @EnvironmentObject private var store: LocalStore

    enum Destination: String, CaseIterable, Identifiable {
        case note, task, vocab
        var id: String { rawValue }
        var title: String {
            switch self {
            case .note: return "笔记"
            case .task: return "任务"
            case .vocab: return "词汇本"
            }
        }
        var icon: String {
            switch self {
            case .note: return "note.text"
            case .task: return "checklist"
            case .vocab: return "character.book.closed"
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
    @State private var errorText: String?

    var body: some View {
        LSPage(no: "03", en: "SCAN", title: "识图导入",
               subtitle: "纸上的字，拍一下就能改、能存。",
               sideTop: images.isEmpty ? "NO IMAGE" : "\(images.count) IMG",
               sideBottom: "LOCAL OCR") {

            sourceCard
            resultCard
            destinationCard

            if let errorText {
                ErrorBanner(message: errorText, onRetry: { Task { await runOCR() } })
            }

            Button {
                save()
            } label: {
                Text("确认保存 SAVE")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(LSButtonStyle())
            .disabled(trimmedText.isEmpty)
            .opacity(trimmedText.isEmpty ? 0.4 : 1)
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
        .alert("已保存", isPresented: Binding(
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

    // MARK: - 逻辑

    private var trimmedText: String {
        text.trimmingCharacters(in: .whitespacesAndNewlines)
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
            }
        } catch {
            errorText = "识别失败：\(error.localizedDescription)"
        }
        busy = false
    }

    private func save() {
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
        }

        Task { await ReminderScheduler.shared.reschedule(tasks: store.allTasks()) }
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
