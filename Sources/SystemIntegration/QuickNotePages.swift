import AVFoundation
import Speech
import SwiftUI

// MARK: - 收集箱数据

@MainActor
enum InboxStore {
    static let key = "ios.inbox"

    struct Item: Identifiable, Equatable {
        let id: String
        var text: String
        var at: String
        var source: String
        var original: String
    }

    static func items(store: LocalStore) -> [Item] {
        let rows = store.rawValue(forKey: key) as? [[String: Any]] ?? []
        return rows.compactMap { row in
            guard let id = row["id"] as? String else { return nil }
            let text = (row["text"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty else { return nil }
            return Item(id: id,
                        text: text,
                        at: row["at"] as? String ?? "",
                        source: row["source"] as? String ?? "voice",
                        original: row["original"] as? String ?? "")
        }
    }

    static func add(text: String, source: String, original: String = "", store: LocalStore) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        let row: [String: Any] = [
            "id": UUID().uuidString,
            "text": trimmed,
            "original": original,
            "source": source,
            "status": "pending",
            "at": TaskDate.stampFormatter.string(from: Date())
        ]
        store.mutate { root in
            var rows = root[key] as? [[String: Any]] ?? []
            rows.insert(row, at: 0)
            if rows.count > 300 { rows.removeLast(rows.count - 300) }
            root[key] = rows
        }
    }

    static func remove(id: String, store: LocalStore) {
        store.mutate { root in
            var rows = root[key] as? [[String: Any]] ?? []
            rows.removeAll { ($0["id"] as? String) == id }
            root[key] = rows
        }
    }
}

// MARK: - 语音转写

@MainActor
final class VoiceNoteRecorder: ObservableObject {
    @Published private(set) var transcript = ""
    @Published private(set) var isRecording = false
    @Published private(set) var status = "点一下开始说"
    @Published private(set) var errorText: String?

    private let recognizer = SFSpeechRecognizer(locale: Locale(identifier: "zh-CN"))
    private let audioEngine = AVAudioEngine()
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var task: SFSpeechRecognitionTask?
    private var tapInstalled = false

    func start() async {
        guard !isRecording else { return }
        errorText = nil
        status = "准备麦克风…"
        guard await requestMicrophone() else {
            errorText = "麦克风权限没开：到「设置 → 学习助手 → 麦克风」打开。"
            status = "无法录音"
            return
        }
        guard await requestSpeech() else {
            errorText = "语音识别权限没开：到「设置 → 学习助手 → 语音识别」打开。"
            status = "无法转写"
            return
        }
        guard let recognizer else {
            errorText = "这台设备没有中文语音识别器。"
            status = "无法转写"
            return
        }
        guard recognizer.isAvailable || recognizer.supportsOnDeviceRecognition else {
            errorText = "语音识别暂不可用，请检查网络后再试。"
            status = "无法转写"
            return
        }

        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.record, mode: .measurement, options: [.duckOthers])
            try session.setActive(true, options: .notifyOthersOnDeactivation)

            let request = SFSpeechAudioBufferRecognitionRequest()
            request.shouldReportPartialResults = true
            request.requiresOnDeviceRecognition = recognizer.supportsOnDeviceRecognition
            self.request = request

            let input = audioEngine.inputNode
            let format = input.outputFormat(forBus: 0)
            input.installTap(onBus: 0, bufferSize: 1024, format: format) { buffer, _ in
                request.append(buffer)
            }
            tapInstalled = true
            audioEngine.prepare()
            try audioEngine.start()

            transcript = ""
            isRecording = true
            status = "正在听…说完点停止"
            task = recognizer.recognitionTask(with: request) { [weak self] result, error in
                Task { @MainActor in
                    guard let self else { return }
                    if let result {
                        self.transcript = result.bestTranscription.formattedString
                    }
                    if error != nil {
                        self.stop()
                    }
                }
            }
        } catch {
            errorText = "录音启动失败：\(error.localizedDescription)"
            status = "无法录音"
            cleanup()
        }
    }

    func stop() {
        guard isRecording else { return }
        isRecording = false
        audioEngine.stop()
        if tapInstalled {
            audioEngine.inputNode.removeTap(onBus: 0)
            tapInstalled = false
        }
        request?.endAudio()
        request = nil
        task?.cancel()
        task = nil
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        status = transcript.isEmpty ? "没有听清，再说一次" : "已转成文字，可以保存"
    }

    func cancel() {
        if isRecording { stop() }
        cleanup()
        transcript = ""
        status = "点一下开始说"
    }

    private func cleanup() {
        audioEngine.stop()
        if tapInstalled {
            audioEngine.inputNode.removeTap(onBus: 0)
            tapInstalled = false
        }
        request = nil
        task?.cancel()
        task = nil
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    private func requestMicrophone() async -> Bool {
        if AVAudioApplication.shared.recordPermission == .granted { return true }
        return await withCheckedContinuation { cont in
            AVAudioApplication.requestRecordPermission { granted in
                cont.resume(returning: granted)
            }
        }
    }

    private func requestSpeech() async -> Bool {
        switch SFSpeechRecognizer.authorizationStatus() {
        case .authorized:
            return true
        case .denied, .restricted:
            return false
        default:
            return await withCheckedContinuation { cont in
                SFSpeechRecognizer.requestAuthorization { status in
                    cont.resume(returning: status == .authorized)
                }
            }
        }
    }
}

// MARK: - 语音速记页

struct VoiceNotePage: View {
    @EnvironmentObject private var store: LocalStore
    @StateObject private var recorder = VoiceNoteRecorder()
    @State private var saved = false

    var body: some View {
        LSPage(no: "16", en: "VOICE", title: "语音速记",
               subtitle: "说一句，自动转成文字进收集箱，再决定归到哪。",
               sideTop: "LOCAL", sideBottom: "OFFLINE OK") {

            DSCard {
                VStack(alignment: .leading, spacing: DS.Spacing.md) {
                    LSCardHeader(kicker: "VOICE / 一句话", tag: recorder.isRecording ? "LISTEN" : "READY")

                    Button {
                        Task {
                            if recorder.isRecording {
                                recorder.stop()
                                // 停止后自动落进收集箱；再分类由收集箱完成。
                                if !recorder.transcript.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                                    InboxStore.add(text: recorder.transcript, source: "voice", store: store)
                                    saved = true
                                }
                            } else {
                                saved = false
                                await recorder.start()
                            }
                        }
                    } label: {
                        HStack(spacing: DS.Spacing.control) {
                            Image(systemName: recorder.isRecording ? "stop.fill" : "mic.fill")
                                .font(DS.Typography.reading.weight(.semibold))
                            Text(recorder.isRecording ? "停止并转写" : "开始说话")
                                .font(DS.Typography.body.weight(.bold))
                            Spacer()
                            if recorder.isRecording {
                                Text("REC")
                                    .font(DS.Typography.label)
                                    .foregroundStyle(DS.Palette.danger)
                            }
                        }
                        .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(LSButtonStyle(kind: recorder.isRecording ? .danger : .primary))

                    Text(recorder.status)
                        .font(DS.Typography.small)
                        .foregroundStyle(DS.Palette.text4)

                    if let error = recorder.errorText {
                        Text(error)
                            .font(DS.Typography.small)
                            .foregroundStyle(DS.Palette.warning)
                            .lineSpacing(3)
                    }
                }
            }

            if !recorder.transcript.isEmpty {
                DSCard {
                    VStack(alignment: .leading, spacing: DS.Spacing.control) {
                        LSCardHeader(kicker: "TRANSCRIPT / 转写结果")
                        Text(recorder.transcript)
                            .font(DS.Typography.body)
                            .foregroundStyle(DS.Palette.text2)
                            .lineSpacing(4)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(DS.Spacing.control)
                            .background(Color.white.opacity(0.025))
                            .overlay(Rectangle().stroke(DS.Palette.separator, lineWidth: 1))

                        HStack(spacing: DS.Spacing.sm) {
                            Button {
                                InboxStore.add(text: recorder.transcript, source: "voice", store: store)
                                saved = true
                                recorder.cancel()
                            } label: {
                                Text(saved ? "已进收集箱" : "保存到收集箱").frame(maxWidth: .infinity)
                            }
                            .buttonStyle(LSButtonStyle())
                            .disabled(saved)

                            Button {
                                recorder.cancel()
                                saved = false
                            } label: {
                                Text("收起").frame(maxWidth: .infinity)
                            }
                            .buttonStyle(LSButtonStyle(kind: .ghost))
                        }
                    }
                }
            }

            LSSection(index: "01", title: "收集箱", trailing: "\(InboxStore.items(store: store).count) 条")

            NavigationLink {
                InboxPage()
            } label: {
                HStack {
                    VStack(alignment: .leading, spacing: DS.Spacing.xs) {
                        Text("去分类")
                            .font(DS.Typography.bodyStrong)
                            .foregroundStyle(DS.Palette.text1)
                        Text("把速记归到笔记 / 错题 / 计划")
                            .font(DS.Typography.small)
                            .foregroundStyle(DS.Palette.text4)
                    }
                    Spacer()
                    Text("\(InboxStore.items(store: store).count)")
                        .font(DS.Typography.numericSmall)
                        .foregroundStyle(DS.Palette.accent)
                }
                .padding(DS.Spacing.md)
                .studyPanel(DS.Palette.card,radius:DS.Layout.tile)
            }
            .buttonStyle(.plain)

            Text("转写优先走设备端；设备没有离线模型时会用系统在线识别。原始录音不落盘，只保留文字。")
                .font(DS.Typography.small)
                .foregroundStyle(DS.Palette.text5)
                .lineSpacing(3)
                .padding(.horizontal, DS.Spacing.xxs)
        }
        .onDisappear { recorder.cancel() }
    }
}

// MARK: - 收集箱页

struct InboxPage: View {
    @EnvironmentObject private var store: LocalStore
    @State private var items: [InboxStore.Item] = []
    @State private var message: String?

    var body: some View {
        LSPage(no: "16", en: "INBOX", title: "收集箱",
               subtitle: "先把想法接住，再决定它属于哪里。",
               sideTop: "\(items.count) PENDING", sideBottom: "LOCAL") {

            if items.isEmpty {
                EmptyStateView(icon: "tray",
                               title: "收集箱是空的",
                               message: "用「语音速记」或控制中心的「快速速记」说一句，内容会先落到这里。")
            } else {
                ForEach(items) { item in
                    DSCard {
                        VStack(alignment: .leading, spacing: DS.Spacing.sm) {
                            HStack(spacing: DS.Spacing.tight) {
                                Chip(text: item.source == "voice" ? "语音" : "速记",
                                     tint: DS.Palette.cold)
                                Spacer()
                                Text(item.at)
                                    .font(DS.Typography.label)
                                    .foregroundStyle(DS.Palette.text5)
                            }
                            Text(item.text)
                                .font(DS.Typography.body)
                                .foregroundStyle(DS.Palette.text2)
                                .lineSpacing(4)

                            if !item.original.isEmpty, item.original != item.text {
                                Text("原稿：\(item.original)")
                                    .font(DS.Typography.small)
                                    .foregroundStyle(DS.Palette.text5)
                                    .lineLimit(2)
                            }

                            HStack(spacing: DS.Spacing.tight) {
                                classifyButton("笔记", icon: "note.text") { toNote(item) }
                                classifyButton("错题", icon: "exclamationmark.bubble") { toMistake(item) }
                                classifyButton("计划", icon: "checklist") { toPlan(item) }
                                Spacer(minLength: 0)
                                Button {
                                    InboxStore.remove(id: item.id, store: store)
                                    reload()
                                } label: {
                                    Image(systemName: "trash")
                                        .font(DS.Typography.micro)
                                        .foregroundStyle(DS.Palette.danger)
                                        .padding(DS.Spacing.tight)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }
            }

            if let message {
                Text(message)
                    .font(DS.Typography.small)
                    .foregroundStyle(DS.Palette.success)
                    .padding(.horizontal, DS.Spacing.xxs)
            }
        }
        .onAppear { reload() }
        .onChange(of: store.dataVersion) { _, _ in reload() }
    }

    private func classifyButton(_ title: String, icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: DS.Spacing.xs) {
                Image(systemName: icon).font(DS.Typography.micro.weight(.medium))
                Text(title)
            }
            .font(DS.Typography.micro.weight(.semibold))
            .foregroundStyle(DS.Palette.text2)
            .padding(.horizontal, DS.Spacing.sm)
            .padding(.vertical, DS.Spacing.tight)
            .background(DS.Palette.card3.opacity(0.6))
            .overlay(Rectangle().stroke(DS.Palette.separator, lineWidth: 1))
        }
        .buttonStyle(.plain)
    }

    private func reload() {
        items = InboxStore.items(store: store)
    }

    private func toNote(_ item: InboxStore.Item) {
        store.mutate { root in
            var rows = root["ios.notes"] as? [[String: Any]] ?? []
            rows.insert([
                "id": UUID().uuidString,
                "text": item.text,
                "original": item.original,
                "mode": "text",
                "source": "inbox",
                "at": TaskDate.stampFormatter.string(from: Date())
            ], at: 0)
            root["ios.notes"] = rows
        }
        InboxStore.remove(id: item.id, store: store)
        message = "已转到笔记。"
        reload()
    }

    private func toMistake(_ item: InboxStore.Item) {
        let stamp = TaskDate.stampFormatter.string(from: Date())
        let record = ExamMistakeRecord(subject: "未分类",
                                       point: "速记",
                                       type: "solve",
                                       source: "photo",
                                       reason: "语音速记",
                                       stem: item.text,
                                       firstWrongAt: stamp,
                                       lastWrongAt: stamp)
        ExamMistakeStore.update(record, in: store)
        InboxStore.remove(id: item.id, store: store)
        message = "已转到错题本，可到错题详情补科目与答案。"
        reload()
    }

    private func toPlan(_ item: InboxStore.Item) {
        store.addTask(date: TaskDate.taskKey(for: Date()),
                      slot: "晚上",
                      name: item.text,
                      type: "速记",
                      minutes: 15)
        InboxStore.remove(id: item.id, store: store)
        message = "已加到今天的计划（晚上）。"
        reload()
    }
}

// MARK: - 快速速记（控制中心 / Siri 入口）

struct QuickNoteComposer: View {
    @EnvironmentObject private var store: LocalStore
    @Environment(\.dismiss) private var dismiss

    @State private var text = ""
    @State private var firstDraft = ""
    @State private var savedMessage: String?

    var body: some View {
        LSPage(no: "16", en: "QUICK", title: "快速速记",
               subtitle: "先写下来，再决定去向；写作工具可用系统润色、缩写、改写。",
               sideTop: "CONTROL", sideBottom: "WRITING TOOLS") {

            DSCard {
                VStack(alignment: .leading, spacing: DS.Spacing.control) {
                    LSCardHeader(kicker: "NOTE / 一句话")
                    TextEditor(text: $text)
                        .font(DS.Typography.body)
                        .foregroundStyle(DS.Palette.text2)
                        .scrollContentBackground(.hidden)
                        .frame(minHeight: 180)
                        .padding(DS.Spacing.sm)
                        .background(Color.white.opacity(0.025))
                        .overlay(Rectangle().stroke(DS.Palette.separator, lineWidth: 1))
                        .writingToolsBehavior(.complete)
                        .onChange(of: text) { _, value in
                            if firstDraft.isEmpty, !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                                firstDraft = value
                            }
                        }
                    Text("选中文字后长按可用系统写作工具润色 / 缩写 / 改写；保存时原稿会一起保留。")
                        .font(DS.Typography.small)
                        .foregroundStyle(DS.Palette.text5)
                        .lineSpacing(3)
                    if !firstDraft.isEmpty, firstDraft != text {
                        Text("原稿已保留（\(firstDraft.count) 字）")
                            .font(DS.Typography.label)
                            .foregroundStyle(DS.Palette.brass)
                    }
                }
            }

            HStack(spacing: DS.Spacing.sm) {
                Button {
                    InboxStore.add(text: text, source: "quick", original: firstDraft, store: store)
                    savedMessage = "已进收集箱；可以继续记下一条。"
                    text = ""
                    firstDraft = ""
                } label: {
                    Text("存到收集箱").frame(maxWidth: .infinity)
                }
                .buttonStyle(LSButtonStyle(kind: .ghost))
                .disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)

                Button {
                    saveAsNote()
                } label: {
                    Text("直接存成笔记").frame(maxWidth: .infinity)
                }
                .buttonStyle(LSButtonStyle())
                .disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }

            if let savedMessage {
                Text(savedMessage)
                    .font(DS.Typography.small)
                    .foregroundStyle(DS.Palette.success)
            }

            Button {
                dismiss()
            } label: {
                Text("关闭").frame(maxWidth: .infinity)
            }
            .buttonStyle(LSButtonStyle(kind: .dark))
        }
    }

    private func saveAsNote() {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        store.mutate { root in
            var rows = root["ios.notes"] as? [[String: Any]] ?? []
            rows.insert([
                "id": UUID().uuidString,
                "text": trimmed,
                "original": firstDraft,
                "mode": "text",
                "source": "quick",
                "at": TaskDate.stampFormatter.string(from: Date())
            ], at: 0)
            root["ios.notes"] = rows
        }
        savedMessage = "已存成笔记，原稿一并保留。"
        text = ""
        firstDraft = ""
    }
}

// MARK: - 笔记写作工具

struct NoteWritingSheet: View {
    @EnvironmentObject private var store: LocalStore
    @Environment(\.dismiss) private var dismiss

    let noteID: String
    let initialText: String
    let initialOriginal: String

    @State private var text: String
    @State private var original: String

    init(noteID: String, initialText: String, initialOriginal: String) {
        self.noteID = noteID
        self.initialText = initialText
        self.initialOriginal = initialOriginal
        _text = State(initialValue: initialText)
        _original = State(initialValue: initialOriginal.isEmpty ? initialText : initialOriginal)
    }

    var body: some View {
        LSPage(no: "02", en: "WRITE", title: "写作工具",
               subtitle: "用系统写作工具润色、缩写、改写；原稿单独保留。",
               sideTop: "LOCAL", sideBottom: "ORIGINAL KEPT") {

            DSCard {
                VStack(alignment: .leading, spacing: DS.Spacing.control) {
                    LSCardHeader(kicker: "EDIT / 正文")
                    TextEditor(text: $text)
                        .font(DS.Typography.body)
                        .foregroundStyle(DS.Palette.text2)
                        .scrollContentBackground(.hidden)
                        .frame(minHeight: 240)
                        .padding(DS.Spacing.sm)
                        .background(Color.white.opacity(0.025))
                        .overlay(Rectangle().stroke(DS.Palette.separator, lineWidth: 1))
                        .writingToolsBehavior(.complete)
                    Text("选中文字后使用系统写作工具；保存时会把原文追加进版本记录。")
                        .font(DS.Typography.small)
                        .foregroundStyle(DS.Palette.text5)
                        .lineSpacing(3)
                }
            }

            if original != text {
                DSCard(padding: DS.Spacing.md) {
                    VStack(alignment: .leading, spacing: DS.Spacing.tight) {
                        LSCardHeader(kicker: "ORIGINAL / 原稿")
                        Text(original)
                            .font(DS.Typography.small)
                            .foregroundStyle(DS.Palette.text4)
                            .lineLimit(5)
                            .lineSpacing(3)
                    }
                }
            }

            HStack(spacing: DS.Spacing.sm) {
                Button {
                    save()
                } label: {
                    Text("保存修改").frame(maxWidth: .infinity)
                }
                .buttonStyle(LSButtonStyle())

                Button {
                    dismiss()
                } label: {
                    Text("取消").frame(maxWidth: .infinity)
                }
                .buttonStyle(LSButtonStyle(kind: .ghost))
            }
        }
    }

    private func save() {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        store.mutate { root in
            var rows = root["ios.notes"] as? [[String: Any]] ?? []
            guard let index = rows.firstIndex(where: { ($0["id"] as? String) == noteID }) else { return }
            if (rows[index]["original"] as? String ?? "").isEmpty {
                rows[index]["original"] = original
            }
            var history = rows[index]["writingHistory"] as? [[String: Any]] ?? []
            history.insert([
                "text": rows[index]["text"] as? String ?? "",
                "at": TaskDate.stampFormatter.string(from: Date())
            ], at: 0)
            if history.count > 10 { history.removeLast(history.count - 10) }
            rows[index]["writingHistory"] = history
            rows[index]["text"] = trimmed
            root["ios.notes"] = rows
        }
        dismiss()
    }
}