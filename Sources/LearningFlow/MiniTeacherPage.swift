import Combine
import SwiftUI

// MARK: - 4 三分钟小老师
//
// 随机抽一个考点，用 60–180 秒把它讲清楚并录音；
// 讲完按「概念 / 例子 / 常见错误」三项自评，记录最容易漏的一项。

struct MiniTeacherSession: Codable, Identifiable, Hashable {
    var id: String = UUID().uuidString
    var day: String
    var topic: String
    var subject: String
    var concept: Int
    var example: Int
    var pitfalls: Int
    var note: String
    var audioFile: String
    var seconds: Int
    var createdAt: String

    var total: Int { concept + example + pitfalls }

    var weakest: String {
        let pairs = [("概念", concept), ("例子", example), ("常见错误", pitfalls)]
        return pairs.min { $0.1 < $1.1 }?.0 ?? "概念"
    }
}

struct LFTopic: Identifiable, Hashable {
    let subject: String
    let name: String
    let chapter: String

    var id: String { subject + "|" + name }
}

@MainActor
enum MiniTeacherTopics {
    static let sessionsKey = "ios.teacher.sessions"
    static let audioDirectory = "mini-teacher"

    static func all(store: LocalStore) -> [LFTopic] {
        var topics: [LFTopic] = []
        var seen: Set<String> = []

        func append(_ topic: LFTopic) {
            guard seen.insert(topic.id).inserted else { return }
            topics.append(topic)
        }

        if let cache = LFStorage.value(KnowledgeCachePayload.self,
                                       key: "ios.knowledge.points",
                                       store: store) {
            for subject in cache.subjects.keys.sorted() {
                for point in cache.subjects[subject] ?? [] {
                    append(LFTopic(subject: subject,
                                   name: point.name,
                                   chapter: point.chapterName))
                }
            }
        }

        // 错题里出现过的考点也是真实数据，缓存为空时还能抽到题。
        for record in ExamMistakeStore.records(from: store) where !record.point.isEmpty {
            append(LFTopic(subject: record.subject,
                           name: record.point,
                           chapter: "错题本"))
        }
        return topics
    }

    static func sessions(store: LocalStore) -> [MiniTeacherSession] {
        LFStorage.value([MiniTeacherSession].self, key: sessionsKey, store: store) ?? []
    }

    static func save(_ session: MiniTeacherSession, store: LocalStore) {
        var rows = sessions(store: store)
        rows.insert(session, at: 0)
        if rows.count > 100 { rows = Array(rows.prefix(100)) }
        LFStorage.save(rows, key: sessionsKey, store: store)
    }
}

struct MiniTeacherPage: View {
    @EnvironmentObject private var store: LocalStore
    @StateObject private var audio = LFAudioCapture(subdirectory: MiniTeacherTopics.audioDirectory)

    @State private var topics: [LFTopic] = []
    @State private var topic: LFTopic?
    @State private var customTopic = ""
    @State private var showCustom = false
    @State private var elapsed = 0
    @State private var savedSession: MiniTeacherSession?
    @State private var isSaving = false
    @State private var history: [MiniTeacherSession] = []
    @State private var loaded = false

    @State private var concept: Int?
    @State private var example: Int?
    @State private var pitfalls: Int?
    @State private var note = ""

    private let ticker = Timer.publish(every: 1, on: .main, in: .common).autoconnect()
    private let maxSeconds = 180

    var body: some View {
        LSPage(no: "LF-04", en: "MINI TEACHER",
               title: "三分钟小老师",
               subtitle: "抽一个考点，讲清楚，再按三项自评。",
               sideTop: topic?.subject ?? "—",
               sideBottom: audio.phase == .recording ? clock(elapsed) : "3 MIN") {

            topicCard
            recorderCard
            ratingCard
            historySection

            DSCard {
                VStack(alignment: .leading, spacing: DS.Spacing.tight) {
                    Text("为什么讲一遍比看十遍有用")
                        .font(DS.Typography.label)
                        .tracking(1.4)
                        .foregroundStyle(DS.Palette.text4)
                    Text("讲不出来，通常不是「没记住」，而是概念、例子或常见错误缺了一块。三项自评里最低的那项，下一次优先补。")
                        .font(DS.Typography.small)
                        .foregroundStyle(DS.Palette.text3)
                        .lineSpacing(3)
                }
            }
        }
        .onAppear { loadIfNeeded() }
        .onReceive(ticker) { _ in
            guard audio.phase == .recording else { return }
            elapsed = audio.recordedSeconds()
            if elapsed >= maxSeconds { finishRecording() }
        }
        .onDisappear { audio.stopEverything() }
    }

    private var topicCard: some View {
        DSCard {
            VStack(alignment: .leading, spacing: DS.Spacing.sm) {
                LSCardHeader(kicker: "TOPIC / 抽题", tag: topics.isEmpty ? "LOCAL" : "\(topics.count) 个")
                if let topic {
                    Text(topic.name)
                        .font(DS.Typography.heroTitle)
                        .foregroundStyle(DS.Palette.text1)
                    Text("\(topic.subject) · \(topic.chapter)")
                        .font(DS.Typography.label)
                        .foregroundStyle(DS.Palette.text4)
                } else {
                    Text("还没有可抽的考点。可以先连服务同步知识网格，或在下面自己写一个主题。")
                        .font(DS.Typography.small)
                        .foregroundStyle(DS.Palette.text4)
                        .lineSpacing(3)
                }
                HStack(spacing: DS.Spacing.sm) {
                    Button {
                        drawTopic()
                    } label: {
                        Text("换一个考点")
                    }
                    .buttonStyle(LSButtonStyle(kind: .ghost, compact: true))
                    .disabled(topics.isEmpty)

                    Button {
                        showCustom.toggle()
                    } label: {
                        Text(showCustom ? "收起自定义" : "自定义主题")
                    }
                    .buttonStyle(LSButtonStyle(kind: .ghost, compact: true))
                }
                if showCustom {
                    HStack(spacing: DS.Spacing.tight) {
                        TextField("例如：楞次定律的三个方向", text: $customTopic)
                            .textFieldStyle(.plain)
                            .font(DS.Typography.small)
                            .padding(DS.Spacing.sm)
                            .background(DS.Palette.card3.opacity(0.4))
                            .overlay(Rectangle().stroke(DS.Palette.separator, lineWidth: 1))
                        Button {
                            useCustomTopic()
                        } label: {
                            Text("用这个")
                        }
                        .buttonStyle(LSButtonStyle(kind: .primary, compact: true))
                        .disabled(customTopic.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                }
            }
        }
    }

    private var recorderCard: some View {
        DSCard {
            VStack(alignment: .leading, spacing: DS.Spacing.control) {
                LSCardHeader(kicker: "RECORD / 讲解录音",
                             tag: audio.phase == .recording
                                ? "REC \(clock(elapsed))"
                                : (audio.phase == .transcribing ? "..." : "READY"))
                HStack(alignment: .firstTextBaseline, spacing: DS.Spacing.xs) {
                    Text(clock(elapsed))
                        .font(DS.Typography.numeric)
                        .foregroundStyle(audio.phase == .recording ? DS.Palette.accent : DS.Palette.text1)
                    Text("/ 03:00")
                        .font(DS.Typography.label)
                        .foregroundStyle(DS.Palette.text5)
                    Spacer()
                    if audio.phase == .recording {
                        Text("正在录")
                            .font(DS.Typography.tag)
                            .foregroundStyle(DS.Palette.danger)
                    }
                }
                LSProgressBar(value: Double(min(elapsed, maxSeconds)) / Double(maxSeconds),
                              tint: elapsed >= maxSeconds ? DS.Palette.danger : DS.Palette.accent)
                HStack(spacing: DS.Spacing.sm) {
                    if audio.phase == .recording {
                        Button {
                            finishRecording()
                        } label: {
                            Text("停止并自评")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(LSButtonStyle())
                    } else {
                        Button {
                            startRecording()
                        } label: {
                            Text(elapsed == 0 ? "开始录音" : "重新录")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(LSButtonStyle())
                        .disabled(topic == nil)
                    }
                    if let url = audio.lastURL, audio.phase != .recording {
                        Button {
                            audio.play(url)
                        } label: {
                            Text("回放")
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
            }
        }
    }

    private var ratingCard: some View {
        DSCard {
            VStack(alignment: .leading, spacing: DS.Spacing.control) {
                LSCardHeader(kicker: "REVIEW / 三项自评", tag: "0 未做到 · 2 做到")
                ratingRow("概念", detail: "定义与条件讲对了没有", value: $concept)
                ratingRow("例子", detail: "能不能举一个具体例子", value: $example)
                ratingRow("常见错误", detail: "有没有说出一个易错点", value: $pitfalls)
                TextField("一句复盘（可空）", text: $note, axis: .vertical)
                    .textFieldStyle(.plain)
                    .font(DS.Typography.small)
                    .lineLimit(1...3)
                    .padding(DS.Spacing.sm)
                    .background(DS.Palette.card3.opacity(0.4))
                    .overlay(Rectangle().stroke(DS.Palette.separator, lineWidth: 1))
                Button {
                    saveSession()
                } label: {
                    Text(isSaving ? "保存中…" : "保存这次讲解")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(LSButtonStyle())
                .disabled(!canSave)
                if audio.lastURL == nil && audio.lastError == nil {
                    Text("先录一段讲解，再自评保存。")
                        .font(DS.Typography.label)
                        .foregroundStyle(DS.Palette.text5)
                }
            }
        }
    }

    private func ratingRow(_ title: String, detail: String, value: Binding<Int?>) -> some View {
        VStack(alignment: .leading, spacing: DS.Spacing.xs) {
            HStack {
                Text(title)
                    .font(DS.Typography.bodyStrong)
                    .foregroundStyle(DS.Palette.text2)
                Spacer()
                Text(detail)
                    .font(DS.Typography.tag)
                    .foregroundStyle(DS.Palette.text5)
            }
            HStack(spacing: DS.Spacing.tight) {
                ForEach(0...2, id: \.self) { score in
                    let active = value.wrappedValue == score
                    Button {
                        value.wrappedValue = score
                    } label: {
                        Text(["未做到", "一般", "做到"][score])
                            .font(DS.Typography.micro.weight(.semibold))
                            .foregroundStyle(active ? .white : DS.Palette.text3)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, DS.Spacing.tight)
                            .background(active ? DS.Palette.accent : DS.Palette.card3.opacity(0.4))
                            .overlay(Rectangle().stroke(active ? DS.Palette.accent : DS.Palette.separator,
                                                        lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private var historySection: some View {
        VStack(alignment: .leading, spacing: DS.Spacing.sm) {
            LSSection(index: "01", title: "讲解记录", trailing: "\(history.count)")
            if history.isEmpty {
                LFHint(icon: "mic", title: "还没有讲解记录",
                       message: "录完第一次，这里会按日期和三项得分排好。")
            } else {
                ForEach(history.prefix(10)) { session in
                    historyRow(session)
                }
            }
        }
    }

    private func historyRow(_ session: MiniTeacherSession) -> some View {
        DSCard(padding: DS.Spacing.md) {
            VStack(alignment: .leading, spacing: DS.Spacing.tight) {
                HStack(spacing: DS.Spacing.tight) {
                    Text(session.topic)
                        .font(DS.Typography.bodyStrong)
                        .foregroundStyle(DS.Palette.text1)
                        .lineLimit(2)
                    Spacer(minLength: 0)
                    Text("\(session.total)/6")
                        .font(DS.Typography.numericSmall)
                        .foregroundStyle(session.total >= 5 ? DS.Palette.success : DS.Palette.warning)
                }
                HStack(spacing: DS.Spacing.tight) {
                    Chip(text: session.subject)
                    Chip(text: "概念 \(session.concept)")
                    Chip(text: "例子 \(session.example)")
                    Chip(text: "错误 \(session.pitfalls)")
                }
                HStack(spacing: DS.Spacing.tight) {
                    Text("\(session.day) · 最弱：\(session.weakest)")
                        .font(DS.Typography.label)
                        .foregroundStyle(DS.Palette.text5)
                    Spacer()
                    if !session.audioFile.isEmpty {
                        Button {
                            audio.play(audioURL(session.audioFile))
                        } label: {
                            Text("回放")
                                .font(DS.Typography.label)
                                .foregroundStyle(DS.Palette.accent)
                        }
                        .buttonStyle(.plain)
                    }
                }
                if !session.note.isEmpty {
                    Text(session.note)
                        .font(DS.Typography.small)
                        .foregroundStyle(DS.Palette.text4)
                        .lineSpacing(2)
                }
            }
        }
    }

    private var canSave: Bool {
        topic != nil && audio.lastURL != nil
            && concept != nil && example != nil && pitfalls != nil
    }

    private func loadIfNeeded() {
        guard !loaded else { return }
        loaded = true
        topics = MiniTeacherTopics.all(store: store)
        history = MiniTeacherTopics.sessions(store: store)
        drawTopic()
    }

    private func drawTopic() {
        guard !topics.isEmpty else { return }
        var next = topics.randomElement()
        if topics.count > 1 {
            while next?.id == topic?.id {
                next = topics.randomElement()
            }
        }
        topic = next
        resetRecording()
    }

    private func useCustomTopic() {
        let text = customTopic.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        topic = LFTopic(subject: "自定义", name: text, chapter: "自选")
        showCustom = false
        resetRecording()
    }

    private func resetRecording() {
        audio.cancelRecording()
        audio.stopPlayback()
        elapsed = 0
        concept = nil
        example = nil
        pitfalls = nil
        note = ""
        savedSession = nil
    }

    private func startRecording() {
        guard let topic else { return }
        elapsed = 0
        let name = topic.name.filter { $0.isLetter || $0.isNumber }
        Task {
            let ok = await audio.startRecording(name: name.isEmpty ? "topic" : name)
            if !ok { elapsed = 0 }
        }
    }

    private func finishRecording() {
        guard audio.phase == .recording else { return }
        elapsed = min(audio.recordedSeconds(), maxSeconds)
        audio.stopRecording()
    }

    private func saveSession() {
        guard let topic,
              let concept, let example, let pitfalls,
              let url = audio.lastURL else { return }
        isSaving = true
        let session = MiniTeacherSession(
            day: LFDate.dayKey(),
            topic: topic.name,
            subject: topic.subject,
            concept: concept,
            example: example,
            pitfalls: pitfalls,
            note: note.trimmingCharacters(in: .whitespacesAndNewlines),
            audioFile: url.lastPathComponent,
            seconds: elapsed,
            createdAt: TaskDate.stampFormatter.string(from: Date())
        )
        MiniTeacherTopics.save(session, store: store)
        history = MiniTeacherTopics.sessions(store: store)
        savedSession = session
        isSaving = false
        resetRecording()
    }

    private func audioURL(_ file: String) -> URL {
        LFAudioCapture.documentsDirectory
            .appendingPathComponent(MiniTeacherTopics.audioDirectory, isDirectory: true)
            .appendingPathComponent(file)
    }

    private func clock(_ seconds: Int) -> String {
        String(format: "%02d:%02d", max(0, seconds) / 60, max(0, seconds) % 60)
    }
}