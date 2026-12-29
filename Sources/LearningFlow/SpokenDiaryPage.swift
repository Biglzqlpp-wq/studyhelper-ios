import Combine
import SwiftUI

// MARK: - 8 英语口语日记
//
// 每天录 30 秒英文，系统 Speech 转写成文字；录音与文字只存在本机，
// 可回听、可跟读重录。索引写 Documents/StudyHelper/spoken-diary/index.json。

struct SpokenDiaryEntry: Codable, Identifiable, Hashable {
    var id: String = UUID().uuidString
    var day: String
    var file: String
    var seconds: Int
    var transcript: String
    var createdAt: String
}

@MainActor
final class SpokenDiaryStore: ObservableObject {
    @Published private(set) var entries: [SpokenDiaryEntry] = []

    private let directory = LFAudioCapture.documentsDirectory
        .appendingPathComponent("spoken-diary", isDirectory: true)
    private var indexURL: URL { directory.appendingPathComponent("index.json") }

    init() {
        load()
    }

    var todayEntry: SpokenDiaryEntry? {
        entries.first { $0.day == LFDate.dayKey() }
    }

    func url(_ file: String) -> URL {
        directory.appendingPathComponent(file)
    }

    func save(_ entry: SpokenDiaryEntry) {
        var rows = entries
        rows.removeAll { $0.id == entry.id }
        rows.insert(entry, at: 0)
        rows.sort { $0.day > $1.day }
        entries = rows
        persist()
    }

    /// 同一天重录：替换当天那条，旧文件删除。
    func replaceToday(_ entry: SpokenDiaryEntry) {
        if let old = todayEntry, old.id != entry.id {
            try? FileManager.default.removeItem(at: url(old.file))
        }
        var rows = entries.filter { $0.day != entry.day }
        rows.insert(entry, at: 0)
        rows.sort { $0.day > $1.day }
        entries = rows
        persist()
    }

    func updateTranscript(id: String, text: String) {
        guard let index = entries.firstIndex(where: { $0.id == id }) else { return }
        entries[index].transcript = text
        persist()
    }

    func delete(_ entry: SpokenDiaryEntry) {
        entries.removeAll { $0.id == entry.id }
        try? FileManager.default.removeItem(at: url(entry.file))
        persist()
    }

    private func load() {
        guard let data = try? Data(contentsOf: indexURL),
              let rows = try? JSONDecoder().decode([SpokenDiaryEntry].self, from: data) else { return }
        entries = rows.sorted { $0.day > $1.day }
    }

    private func persist() {
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            let data = try encoder.encode(entries)
            try data.write(to: indexURL, options: .atomic)
        } catch {
            // 写入失败时保留内存里的内容，下次操作继续尝试。
        }
    }
}

struct SpokenDiaryPage: View {
    @StateObject private var audio = LFAudioCapture(subdirectory: "spoken-diary")
    @StateObject private var diary = SpokenDiaryStore()

    @State private var elapsed = 0
    @State private var finishing = false
    @State private var draftTranscript = ""
    @State private var editingID: String?
    @State private var notice: String?

    private let ticker = Timer.publish(every: 1, on: .main, in: .common).autoconnect()
    private let maxSeconds = 30

    private var today: SpokenDiaryEntry? { diary.todayEntry }

    var body: some View {
        LSPage(no: "LF-08", en: "SPEAKING",
               title: "英语口语日记",
               subtitle: "每天 30 秒，录下来、转成文字、再跟读一遍。",
               sideTop: today == nil ? "TODAY" : "\(today?.seconds ?? 0)s",
               sideBottom: "EN") {

            todayCard
            transcriptCard

            if diary.entries.count > 1 {
                LSSection(index: "01", title: "往日录音", trailing: "\(diary.entries.count - 1)")
                ForEach(diary.entries.filter { $0.day != LFDate.dayKey() }.prefix(10)) { entry in
                    historyRow(entry)
                }
            }

            DSCard {
                VStack(alignment: .leading, spacing: DS.Spacing.tight) {
                    Text("提示")
                        .font(DS.Typography.label)
                        .tracking(1.4)
                        .foregroundStyle(DS.Palette.text4)
                    Text("先说今天做了什么，再说一句学到了什么。转写只用于自己回看；识别失败时可以直接改文字，录音仍然保留。")
                        .font(DS.Typography.small)
                        .foregroundStyle(DS.Palette.text3)
                        .lineSpacing(3)
                }
            }
        }
        .onReceive(ticker) { _ in
            guard audio.phase == .recording else { return }
            elapsed = audio.recordedSeconds()
            if elapsed >= maxSeconds { finishRecording() }
        }
        .onAppear {
            if let today {
                draftTranscript = today.transcript
                editingID = today.id
            }
        }
        .onDisappear { audio.stopEverything() }
        .onChange(of: today?.id) { _, _ in
            draftTranscript = today?.transcript ?? ""
            editingID = today?.id
        }
    }

    private var todayCard: some View {
        DSCard {
            VStack(alignment: .leading, spacing: DS.Spacing.control) {
                LSCardHeader(kicker: "TODAY / 今日",
                             tag: audio.phase == .recording ? "REC \(clock(elapsed))" : "30 SEC")
                HStack(alignment: .firstTextBaseline, spacing: DS.Spacing.xs) {
                    Text(clock(elapsed))
                        .font(DS.Typography.numeric)
                        .foregroundStyle(audio.phase == .recording ? DS.Palette.accent : DS.Palette.text1)
                    Text("/ 00:30")
                        .font(DS.Typography.label)
                        .foregroundStyle(DS.Palette.text5)
                    Spacer()
                    if audio.phase == .transcribing {
                        Text("转写中…")
                            .font(DS.Typography.label)
                            .foregroundStyle(DS.Palette.brass)
                    } else if today != nil {
                        Text(today?.day ?? "")
                            .font(DS.Typography.label)
                            .foregroundStyle(DS.Palette.text5)
                    }
                }
                LSProgressBar(value: Double(min(elapsed, maxSeconds)) / Double(maxSeconds))

                HStack(spacing: DS.Spacing.sm) {
                    if audio.phase == .recording {
                        Button {
                            finishRecording()
                        } label: {
                            Text("停止并转写")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(LSButtonStyle())
                    } else {
                        Button {
                            startRecording()
                        } label: {
                            Text(today == nil ? "开始录音" : "重新录今天的")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(LSButtonStyle())
                        .disabled(finishing || audio.phase == .transcribing)
                    }
                    if let today {
                        Button {
                            audio.play(diary.url(today.file))
                        } label: {
                            Text("回听")
                        }
                        .buttonStyle(LSButtonStyle(kind: .ghost, compact: true))
                    }
                }
                if let error = audio.lastError {
                    Text(error)
                        .font(DS.Typography.label)
                        .foregroundStyle(DS.Palette.warning)
                        .lineSpacing(2)
                }
                if let notice {
                    Text(notice)
                        .font(DS.Typography.label)
                        .foregroundStyle(DS.Palette.success)
                }
            }
        }
    }

    private var transcriptCard: some View {
        DSCard {
            VStack(alignment: .leading, spacing: DS.Spacing.sm) {
                LSCardHeader(kicker: "TEXT / 转写文字",
                             tag: today == nil ? "EMPTY" : "EDITABLE")
                if today == nil && draftTranscript.isEmpty {
                    Text("今天还没有录音。录完 30 秒后，这里会显示系统识别出的英文；识别不准可以直接改。")
                        .font(DS.Typography.small)
                        .foregroundStyle(DS.Palette.text4)
                        .lineSpacing(3)
                } else {
                    TextEditor(text: $draftTranscript)
                        .font(DS.Typography.body)
                        .foregroundStyle(DS.Palette.text1)
                        .scrollContentBackground(.hidden)
                        .frame(minHeight: 130)
                        .padding(DS.Spacing.sm)
                        .background(DS.Palette.card3.opacity(0.35))
                        .overlay(Rectangle().stroke(DS.Palette.separator, lineWidth: 1))
                    HStack(spacing: DS.Spacing.sm) {
                        Text("\(wordCount(draftTranscript)) words")
                            .font(DS.Typography.label)
                            .foregroundStyle(DS.Palette.text5)
                        Spacer()
                        Button {
                            guard let id = editingID ?? today?.id else { return }
                            diary.updateTranscript(id: id, text: draftTranscript)
                            notice = "文字已保存。"
                        } label: {
                            Text("保存文字")
                        }
                        .buttonStyle(LSButtonStyle(kind: .ghost, compact: true))
                        .disabled(editingID == nil && today == nil)
                    }
                }
            }
        }
    }

    private func historyRow(_ entry: SpokenDiaryEntry) -> some View {
        DSCard(padding: DS.Spacing.md) {
            VStack(alignment: .leading, spacing: DS.Spacing.tight) {
                HStack(spacing: DS.Spacing.tight) {
                    Text(entry.day)
                        .font(DS.Typography.bodyStrong)
                        .foregroundStyle(DS.Palette.text1)
                    Chip(text: "\(entry.seconds)s")
                    Spacer()
                    Button {
                        audio.play(diary.url(entry.file))
                    } label: {
                        Text("回听")
                            .font(DS.Typography.label)
                            .foregroundStyle(DS.Palette.accent)
                    }
                    .buttonStyle(.plain)
                    Button {
                        diary.delete(entry)
                    } label: {
                        Image(systemName: "trash")
                            .font(DS.Typography.micro)
                            .foregroundStyle(DS.Palette.text5)
                    }
                    .buttonStyle(.plain)
                }
                Text(entry.transcript.isEmpty ? "（没有转写文字）" : entry.transcript)
                    .font(DS.Typography.small)
                    .foregroundStyle(entry.transcript.isEmpty ? DS.Palette.text5 : DS.Palette.text2)
                    .lineSpacing(3)
                    .lineLimit(5)
            }
        }
    }

    private func startRecording() {
        elapsed = 0
        notice = nil
        draftTranscript = ""
        editingID = nil
        let name = "diary-" + LFDate.dayKey()
        Task {
            let ok = await audio.startRecording(name: name)
            if !ok { elapsed = 0 }
        }
    }

    private func finishRecording() {
        guard audio.phase == .recording, !finishing else { return }
        finishing = true
        let seconds = min(audio.recordedSeconds(), maxSeconds)
        guard let url = audio.stopRecording() else {
            finishing = false
            return
        }
        elapsed = seconds
        let entry = SpokenDiaryEntry(day: LFDate.dayKey(),
                                     file: url.lastPathComponent,
                                     seconds: seconds,
                                     transcript: "",
                                     createdAt: TaskDate.stampFormatter.string(from: Date()))
        diary.replaceToday(entry)
        editingID = entry.id
        draftTranscript = ""

        Task {
            let text = await audio.transcribe(url, locale: "en-US")
            if !text.isEmpty {
                diary.updateTranscript(id: entry.id, text: text)
                draftTranscript = text
                notice = "转写完成，可回听或重新录。"
            } else {
                notice = "录音已保存，但这次没转写出文字；可在上方手动补写。"
            }
            finishing = false
        }
    }

    private func clock(_ seconds: Int) -> String {
        String(format: "%02d:%02d", max(0, seconds) / 60, max(0, seconds) % 60)
    }

    private func wordCount(_ text: String) -> Int {
        text.split(whereSeparator: { $0 == " " || $0 == "\n" || $0 == "\t" }).count
    }
}