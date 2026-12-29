import SwiftUI
import AVFoundation

struct StudyAnswerView: View {
    let text: String

    private func inline(_ value: String) -> Text {
        let options = AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        guard var content = try? AttributedString(markdown: value, options: options) else {
            return Text(verbatim: value)
        }
        // 只允许明确的网页链接。回答里的其他地址照常显示，不触发应用指令。
        let unsafe = content.runs.compactMap { run -> Range<AttributedString.Index>? in
            guard let target = run.link else { return nil }
            return ["http", "https"].contains(target.scheme?.lowercased() ?? "") ? nil : run.range
        }
        for range in unsafe { content[range].link = nil }
        return Text(content)
    }

    var body: some View {
        let blocks = AnswerContent.blocks(text)
        VStack(alignment: .leading, spacing: DS.Spacing.sm) {
            ForEach(blocks.indices, id: \.self) { i in
                block(blocks[i])
            }
        }
        .font(DS.Typography.body)
        .foregroundStyle(DS.Palette.text2)
        .lineSpacing(3)
        .textSelection(.enabled)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private func block(_ value: AnswerContent.Block) -> some View {
        switch value {
        case .title(let level, let title):
            inline(title).font(level <= 2 ? .headline : .subheadline.weight(.semibold))
                .foregroundStyle(DS.Palette.text1).accessibilityAddTraits(.isHeader)
        case .text(let body):
            inline(body).fixedSize(horizontal: false, vertical: true)
        case .item(let marker, let body):
            HStack(alignment: .firstTextBaseline, spacing: DS.Spacing.tight) {
                Text(verbatim: marker).font(.callout.monospacedDigit()).foregroundStyle(DS.Palette.brass)
                inline(body).fixedSize(horizontal: false, vertical: true)
            }
        case .quote(let body):
            inline(body).padding(.leading, DS.Spacing.control).foregroundStyle(DS.Palette.text3)
                .overlay(alignment: .leading) { Rectangle().fill(DS.Palette.brass).frame(width: 2) }
        case .code(let language, let code):
            VStack(alignment: .leading, spacing: DS.Spacing.xs) {
                if !language.isEmpty {
                    Text(verbatim: language).font(.caption2.monospaced()).foregroundStyle(DS.Palette.brass)
                }
                ScrollView(.horizontal) {
                    Text(verbatim: code).font(.footnote.monospaced()).fixedSize()
                }
            }.padding(DS.Spacing.control).background(DS.Palette.card3)
        case .rule:
            Divider()
        }
    }
}

@MainActor
final class AnswerReader: NSObject, ObservableObject, AVSpeechSynthesizerDelegate {
    private let synth = AVSpeechSynthesizer()
    private var current: AVSpeechUtterance?
    private var phrases = [String]()
    private var cursor = 0
    private var voice: AVSpeechSynthesisVoice?
    @Published private(set) var active: UUID?
    @Published private(set) var paused = false
    @Published private(set) var issue: String?
    @Published private(set) var failedID: UUID?
    @Published private(set) var speed = 1.0
    static let speeds: [Double] = [0.9, 1.0, 1.15, 1.25, 1.35]

    override init() {
        super.init()
        synth.delegate = self
        let saved = UserDefaults.standard.double(forKey: "study.ask.speed")
        if Self.speeds.contains(saved) { speed = saved }
    }

    private func bestVoice() -> AVSpeechSynthesisVoice? {
        let chinese = AVSpeechSynthesisVoice.speechVoices().filter {
            $0.language.hasPrefix("zh") && !$0.voiceTraits.contains(.isPersonalVoice)
        }
        func rank(_ v: AVSpeechSynthesisVoice) -> Int {
            let region = v.language == "zh-CN" ? 10 : (v.language == "zh-TW" ? 5 : 0)
            let quality = v.quality == .premium ? 2 : v.quality == .enhanced ? 1 : 0
            return region + quality
        }
        return chinese.max { rank($0) < rank($1) } ?? AVSpeechSynthesisVoice(language: "zh-CN")
    }

    func setSpeed(_ value: Double) {
        guard Self.speeds.contains(value), speed != value else { return }
        speed = value
        UserDefaults.standard.set(value, forKey: "study.ask.speed")
        if active != nil {
            current = nil
            synth.stopSpeaking(at: .immediate)
            if !paused { speakNext() }
        }
    }

    func toggle(_ id: UUID, text: String) {
        if active == id {
            if paused {
                if current == nil || !synth.continueSpeaking() { speakNext() }
                paused = false
            } else {
                paused = synth.pauseSpeaking(at: .immediate)
            }
            return
        }
        stop()
        phrases = AnswerContent.spoken(text)
        guard !phrases.isEmpty else {
            failedID = id
            issue = "这条回复没有可朗读的正文。"
            return
        }
        guard let selected = bestVoice() else {
            failedID = id
            issue = "请先在系统的辅助功能中下载中文朗读声音。"
            return
        }
        voice = selected
        active = id
        speakNext()
    }

    private func speakNext() {
        guard active != nil, cursor < phrases.count else { stop(); return }
        let utterance = AVSpeechUtterance(string: phrases[cursor])
        utterance.voice = voice
        utterance.rate = AVSpeechUtteranceDefaultSpeechRate * Float(speed)
        utterance.postUtteranceDelay = 0.08
        current = utterance
        synth.speak(utterance)
    }

    func stop() {
        current = nil
        active = nil
        paused = false
        issue = nil
        failedID = nil
        cursor = 0
        phrases.removeAll()
        voice = nil
        synth.stopSpeaking(at: .immediate)
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        let id = ObjectIdentifier(utterance)
        Task { @MainActor [weak self] in
            guard let self, let current = self.current, ObjectIdentifier(current) == id else { return }
            self.cursor += 1
            self.speakNext()
        }
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) {
        let id = ObjectIdentifier(utterance)
        Task { @MainActor [weak self] in
            guard let self, let current = self.current, ObjectIdentifier(current) == id else { return }
            self.stop()
        }
    }
}

struct AnswerPlayback: View {
    @ObservedObject var reader: AnswerReader
    let id: UUID
    let text: String

    var body: some View {
        let active = reader.active == id
        VStack(alignment: .leading, spacing: DS.Spacing.xxs) {
            HStack(spacing: DS.Spacing.md) {
                Button { reader.toggle(id, text: text) } label: {
                    Label(active ? (reader.paused ? "继续" : "暂停") : "朗读",
                          systemImage: active ? (reader.paused ? "play.fill" : "pause.fill") : "speaker.wave.2.fill")
                        .frame(minHeight: 38)
                }
                .foregroundStyle(DS.Palette.brass)
                if active {
                    Button { reader.stop() } label: {
                        Label("停止", systemImage: "stop.fill").frame(minHeight: 38)
                    }
                }
                Spacer(minLength: 0)
                Menu {
                    ForEach(AnswerReader.speeds, id: \.self) { speed in
                        Button { reader.setSpeed(speed) } label: {
                            if speed == reader.speed {
                                Label("\(speed.formatted())×", systemImage: "checkmark")
                            } else { Text("\(speed.formatted())×") }
                        }
                    }
                } label: {
                    Text("\(reader.speed.formatted())×").monospacedDigit()
                        .padding(.horizontal, DS.Spacing.tight).frame(minWidth: 44, minHeight: 38)
                }.accessibilityLabel("朗读语速 \(reader.speed.formatted()) 倍")
            }
            .font(.caption.weight(.semibold))
            .buttonStyle(.plain)
            .foregroundStyle(DS.Palette.text3)
            if reader.failedID == id, let issue = reader.issue {
                Text(issue).font(.caption).foregroundStyle(DS.Palette.warning)
            }
        }
    }
}
