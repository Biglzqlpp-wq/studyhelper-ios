import AVFoundation
import Combine
import SwiftUI

// MARK: - 7 古诗文遮句背诵
//
// 复用 ReciteLibrary 的篇库，把每段拆成句子：
// 遮住整句只露首字 → 可提示下一个字 → 可播上一句 → 可用系统语音识别检查。
// 提示与判错都会记一次「卡顿」，下次优先复习卡顿最多的句子。

struct VerseLine: Identifiable, Hashable {
    let passageID: String
    let index: Int
    let text: String
    let previous: String?

    var id: String { "\(passageID)#\(index)" }
}

enum VerseSplitter {
    static func lines(for passage: RecitePassage) -> [VerseLine] {
        var raw: [String] = []
        for paragraph in passage.paragraphs {
            raw.append(contentsOf: split(paragraph))
        }
        return raw.enumerated().map { index, text in
            VerseLine(passageID: passage.id,
                      index: index,
                      text: text,
                      previous: index > 0 ? raw[index - 1] : nil)
        }
    }

    private static func split(_ paragraph: String) -> [String] {
        var chunks: [String] = []
        var buffer = ""
        for character in paragraph {
            buffer.append(character)
            if "。！？；".contains(character) {
                let trimmed = buffer.trimmingCharacters(in: .whitespacesAndNewlines)
                if !trimmed.isEmpty { chunks.append(trimmed) }
                buffer = ""
            }
        }
        let tail = buffer.trimmingCharacters(in: .whitespacesAndNewlines)
        if !tail.isEmpty { chunks.append(tail) }

        // 长句再按逗号切到 32 字以内，避免一句遮住半篇。
        var result: [String] = []
        for chunk in chunks {
            if chunk.count <= 40 {
                result.append(chunk)
                continue
            }
            var piece = ""
            for character in chunk {
                piece.append(character)
                if "，、：".contains(character) || piece.count >= 32 {
                    let trimmed = piece.trimmingCharacters(in: .whitespacesAndNewlines)
                    if !trimmed.isEmpty { result.append(trimmed) }
                    piece = ""
                }
            }
            let trimmed = piece.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty { result.append(trimmed) }
        }
        return result
    }
}

@MainActor
final class LFVoiceSpeaker: NSObject, ObservableObject, AVAudioPlayerDelegate {
    private let synthesizer = AVSpeechSynthesizer()
    private var player: AVAudioPlayer?
    private var task: Task<Void, Never>?
    private var token = UUID()
    @Published private(set) var speaking = false

    /// 三层取音：离线包/缓存 → 服务端 → 系统语音。
    func speak(_ text: String) {
        guard !text.isEmpty else { return }
        stop()
        let id = UUID()
        token = id
        speaking = true
        task = Task { [weak self] in
            let url = await VoiceAudioService.shared.resolve(text: text,
                                                             language: "zh-CN",
                                                             style: .sentence)
            guard let self, !Task.isCancelled, self.token == id else { return }
            if let url, let audio = try? AVAudioPlayer(contentsOf: url) {
                audio.delegate = self
                audio.prepareToPlay()
                self.player = audio
                if audio.play() { return }
            }
            self.speakSystem(text)
        }
    }

    private func speakSystem(_ text: String) {
        let utterance = AVSpeechUtterance(string: text)
        utterance.voice = AVSpeechSynthesisVoice(language: "zh-CN")
        // 中文按约 4 字/秒标定。
        utterance.rate = 0.44
        synthesizer.speak(utterance)
    }

    func stop() {
        token = UUID()
        task?.cancel()
        task = nil
        player?.stop()
        player = nil
        synthesizer.stopSpeaking(at: .immediate)
        speaking = false
    }

    func finish() { speaking = false }

    nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        Task { @MainActor [weak self] in
            guard let self, self.player === player else { return }
            self.player = nil
            self.speaking = false
        }
    }
}

struct VerseGapPage: View {
    @EnvironmentObject private var store: LocalStore
    @EnvironmentObject private var sync: SyncEngine

    @StateObject private var audio = LFAudioCapture(subdirectory: "verse")
    @StateObject private var speaker = LFVoiceSpeaker()

    @State private var passages: [RecitePassage] = ReciteLibrary.passages
    @State private var passageID = ReciteLibrary.passages.first?.id ?? ""
    @State private var index = 0
    @State private var revealCount = 1
    @State private var stalls: [String: Int] = [:]
    @State private var verdict: ReciteVerdict?
    @State private var heard = ""
    @State private var checking = false
    @State private var recordSeconds = 0
    @State private var loaded = false

    private let ticker = Timer.publish(every: 1, on: .main, in: .common).autoconnect()
    private let maxSeconds = 12

    private var passage: RecitePassage? {
        passages.first { $0.id == passageID }
    }

    private var lines: [VerseLine] {
        guard let passage else { return [] }
        return VerseSplitter.lines(for: passage)
    }

    private var line: VerseLine? {
        guard lines.indices.contains(index) else { return nil }
        return lines[index]
    }

    private var stallTotal: Int {
        lines.reduce(0) { $0 + (stalls[$1.id] ?? 0) }
    }

    private var reviewLines: [VerseLine] {
        lines.filter { (stalls[$0.id] ?? 0) > 0 }
            .sorted { (stalls[$0.id] ?? 0) > (stalls[$1.id] ?? 0) }
            .prefix(6)
            .map { $0 }
    }

    var body: some View {
        LSPage(no: "LF-07", en: "VERSE",
               title: "古诗文遮句",
               subtitle: "先遮后揭，卡住的句子下次先背。",
               sideTop: "\(index + 1)/\(max(1, lines.count))",
               sideBottom: "\(stallTotal) 次卡顿") {

            passagePicker

            if lines.isEmpty {
                EmptyStateView(icon: "text.book.closed",
                               title: "这篇没有可拆的句子",
                               message: "换一篇，或先在每日学习的背诵篇库里补充内容。")
            } else if let line {
                lineCard(line)
                controlCard(line)
                resultCard
            }

            if !reviewLines.isEmpty {
                reviewCard
            }

            DSCard {
                VStack(alignment: .leading, spacing: DS.Spacing.tight) {
                    Text("记录口径")
                        .font(DS.Typography.label)
                        .tracking(1.4)
                        .foregroundStyle(DS.Palette.text4)
                    Text("点「提示」、看整句、语音判错都会给当前句记一次卡顿。卡顿只存在本机主存档，不上传录音；系统语音识别优先走设备端。")
                        .font(DS.Typography.small)
                        .foregroundStyle(DS.Palette.text3)
                        .lineSpacing(3)
                }
            }
        }
        .onAppear {
            loadIfNeeded()
            Task { @MainActor in
                if let endpoint = await sync.examEndpoint() {
                    VoiceAudioService.shared.configure(baseURL: endpoint.baseURL,
                                                       user: endpoint.user,
                                                       token: endpoint.token)
                }
            }
        }
        .onReceive(ticker) { _ in
            guard checking, audio.phase == .recording else { return }
            recordSeconds = audio.recordedSeconds()
            if recordSeconds >= maxSeconds { finishCheck() }
        }
        .onDisappear {
            speaker.stop()
            audio.stopEverything()
        }
    }

    private var passagePicker: some View {
        DSCard {
            HStack(spacing: DS.Spacing.sm) {
                VStack(alignment: .leading, spacing: DS.Spacing.xs) {
                    Text("篇目")
                        .font(DS.Typography.label)
                        .foregroundStyle(DS.Palette.text4)
                    Menu {
                        ForEach(passages) { item in
                            Button("\(item.title) · \(item.author)") {
                                passageID = item.id
                                index = 0
                                revealCount = 1
                                verdict = nil
                                heard = ""
                            }
                        }
                    } label: {
                        HStack(spacing: DS.Spacing.xs) {
                            Text(passage?.title ?? "选择篇目")
                                .font(DS.Typography.cardTitle)
                                .foregroundStyle(DS.Palette.text1)
                            Image(systemName: "chevron.down")
                                .font(DS.Typography.micro.weight(.bold))
                                .foregroundStyle(DS.Palette.text4)
                        }
                    }
                }
                Spacer()
                if let passage {
                    Text(passage.subtitle)
                        .font(DS.Typography.label)
                        .foregroundStyle(DS.Palette.text5)
                }
            }
        }
    }

    private func lineCard(_ line: VerseLine) -> some View {
        DSCard {
            VStack(alignment: .leading, spacing: DS.Spacing.control) {
                LSCardHeader(kicker: "LINE \(index + 1) / \(lines.count)",
                             tag: (stalls[line.id] ?? 0) > 0 ? "卡顿 \(stalls[line.id] ?? 0)" : "本句")
                Text(masked(line.text))
                    .font(DS.Typography.headline.weight(.semibold))
                    .foregroundStyle(DS.Palette.text1)
                    .lineSpacing(8)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .textSelection(.enabled)
                if revealCount < line.text.count {
                    Text("已露 \(revealCount)/\(line.text.count) 字")
                        .font(DS.Typography.label)
                        .foregroundStyle(DS.Palette.text5)
                }
                LSProgressBar(value: Double(index + 1) / Double(max(1, lines.count)))
            }
        }
    }

    private func controlCard(_ line: VerseLine) -> some View {
        DSCard {
            VStack(alignment: .leading, spacing: DS.Spacing.sm) {
                HStack(spacing: DS.Spacing.tight) {
                    Button {
                        revealNext(line)
                    } label: {
                        Text("提示下一个字")
                    }
                    .buttonStyle(LSButtonStyle(kind: .ghost, compact: true))
                    .disabled(revealCount >= line.text.count)

                    Button {
                        revealCount = line.text.count
                        recordStall(line)
                    } label: {
                        Text("看整句")
                    }
                    .buttonStyle(LSButtonStyle(kind: .ghost, compact: true))

                    Button {
                        if let previous = line.previous { speaker.speak(previous) }
                    } label: {
                        Text("播上一句")
                    }
                    .buttonStyle(LSButtonStyle(kind: .ghost, compact: true))
                    .disabled(line.previous == nil)
                }

                HStack(spacing: DS.Spacing.tight) {
                    if checking && audio.phase == .recording {
                        Button {
                            finishCheck()
                        } label: {
                            Text("停止并判定 \(recordSeconds)s")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(LSButtonStyle())
                    } else {
                        Button {
                            startCheck(line)
                        } label: {
                            Text("语音检查（最长 12 秒）")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(LSButtonStyle())
                    }

                    Button {
                        nextLine()
                    } label: {
                        Text("下一句")
                    }
                    .buttonStyle(LSButtonStyle(kind: .dark, compact: true))
                }

                if let error = audio.lastError {
                    Text(error)
                        .font(DS.Typography.label)
                        .foregroundStyle(DS.Palette.warning)
                        .lineSpacing(2)
                }
                if audio.lastURL != nil && !checking {
                    Button {
                        if let url = audio.lastURL { audio.play(url) }
                    } label: {
                        Text("回放刚才的录音")
                            .font(DS.Typography.label)
                            .foregroundStyle(DS.Palette.accent)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private var resultCard: some View {
        Group {
            if let verdict {
                DSCard {
                    VStack(alignment: .leading, spacing: DS.Spacing.tight) {
                        LSCardHeader(kicker: "CHECK / 识别结果",
                                     tag: verdict.title)
                        Text(verdict.title)
                            .font(DS.Typography.cardTitle)
                            .foregroundStyle(verdict == .right ? DS.Palette.success
                                             : (verdict == .close ? DS.Palette.warning : DS.Palette.danger))
                        if !heard.isEmpty {
                            Text("识别到：\(heard)")
                                .font(DS.Typography.small)
                                .foregroundStyle(DS.Palette.text3)
                                .lineSpacing(3)
                        }
                        if let line {
                            Text("原句：\(line.text)")
                                .font(DS.Typography.small)
                                .foregroundStyle(DS.Palette.text4)
                                .lineSpacing(3)
                        }
                        Text(verdict == .right ? "这一句过了，直接下一句。" : "已记一次卡顿，稍后重点回看。")
                            .font(DS.Typography.label)
                            .foregroundStyle(DS.Palette.text5)
                    }
                }
            }
        }
    }

    private var reviewCard: some View {
        DSCard(padding: DS.Spacing.md) {
            VStack(alignment: .leading, spacing: 0) {
                LSCardHeader(kicker: "REVIEW / 优先复习", tag: "\(reviewLines.count)")
                    .padding(.bottom, DS.Spacing.tight)
                ForEach(reviewLines) { item in
                    Button {
                        index = item.index
                        revealCount = 1
                        verdict = nil
                        heard = ""
                    } label: {
                        HStack(alignment: .top, spacing: DS.Spacing.sm) {
                            Text("\(stalls[item.id] ?? 0)")
                                .font(DS.Typography.numericSmall)
                                .foregroundStyle(DS.Palette.accent)
                                .frame(width: 22)
                            Text(item.text)
                                .font(DS.Typography.small)
                                .foregroundStyle(DS.Palette.text2)
                                .lineLimit(2)
                                .multilineTextAlignment(.leading)
                            Spacer(minLength: 0)
                        }
                        .padding(.vertical, DS.Spacing.tight)
                        .contentShape(Rectangle())
                        .overlay(alignment: .bottom) {
                            Rectangle().fill(DS.Palette.separator).frame(height: 1)
                        }
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private func masked(_ text: String) -> String {
        let shown = min(max(1, revealCount), text.count)
        let prefix = String(text.prefix(shown))
        let remaining = text.count - shown
        if remaining <= 0 { return prefix }
        return prefix + String(repeating: "＿", count: min(remaining, 24))
            + (remaining > 24 ? "…" : "")
    }

    private func revealNext(_ line: VerseLine) {
        revealCount = min(line.text.count, revealCount + 1)
        recordStall(line)
    }

    private func nextLine() {
        guard !lines.isEmpty else { return }
        index = (index + 1) % lines.count
        revealCount = 1
        verdict = nil
        heard = ""
        speaker.stop()
    }

    private func startCheck(_ line: VerseLine) {
        verdict = nil
        heard = ""
        recordSeconds = 0
        checking = true
        let name = "\(line.passageID)-\(line.index)"
        Task {
            let ok = await audio.startRecording(name: name)
            if !ok { checking = false; recordSeconds = 0 }
        }
    }

    private func finishCheck() {
        guard checking else { return }
        checking = false
        guard let url = audio.stopRecording(), let line else { return }
        recordSeconds = 0
        Task {
            let text = await audio.transcribe(url, locale: "zh-CN")
            heard = text
            guard !text.isEmpty else { return }
            let result = ReciteGrader.grade(text, answer: line.text)
            verdict = result
            if result != .right { recordStall(line) }
        }
    }

    private func loadIfNeeded() {
        guard !loaded else { return }
        loaded = true
        stalls = LFStorage.value([String: Int].self, key: "ios.verse.stalls", store: store) ?? [:]
        if passages.isEmpty { passages = ReciteLibrary.passages }
        if passageID.isEmpty { passageID = passages.first?.id ?? "" }
    }

    private func recordStall(_ line: VerseLine) {
        stalls[line.id, default: 0] += 1
        LFStorage.save(stalls, key: "ios.verse.stalls", store: store)
    }
}