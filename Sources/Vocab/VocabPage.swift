import SwiftUI
import AVFoundation

/// 英语词汇：每日新词 + 到期复习。
///
/// 短期提升口径：默认每天 10 个新词，先把到期复习清掉，再学新词；
/// 所有进度写进 `ios.vocab`，与桌面端共用同一份存档。
struct VocabPage: View {
    @EnvironmentObject private var store: LocalStore

    @State private var queue: [VocabWord] = []
    @State private var cursor = 0
    @State private var sessionStarted = false
    @State private var showSettings = false
    @State private var confirmReset = false

    private var today: String { VocabDate.key() }
    private var snapshot: VocabState { VocabState(raw: store.rawValue(forKey: "ios.vocab")) }
    private var dailyNew: Int {
        VocabSettings.dailyNewWords(from: store.rawValue(forKey: "ios.settings"))
    }

    private var current: VocabWord? {
        guard cursor >= 0, cursor < queue.count else { return nil }
        return queue[cursor]
    }

    private var dueCount: Int { snapshot.dueWords(today: today).count }
    private var todayRow: VocabDayRecord { snapshot.todayRecord(today) }
    private var knownCount: Int { snapshot.entries.values.filter { $0.state == "known" }.count }
    private var learnedCount: Int { snapshot.entries.count }

    var body: some View {
        LSPage(no: "15", en: "VOCABULARY", title: "英语词汇",
               subtitle: "每天 10 个词，先把到期的复习清掉。",
               sideTop: "DAILY \(dailyNew)",
               sideBottom: "STREAK \(snapshot.streak)") {

            LSStatStrip(items: [
                .init(value: "\(todayRow.newCount)/\(dailyNew)", label: "今日新词", hot: true),
                .init(value: "\(dueCount)", label: "待复习", hot: dueCount > 0),
                .init(value: "\(learnedCount)", label: "已学 / \(VocabLibrary.count)")
            ])

            if !sessionStarted {
                startCard
            } else if let word = current {
                wordCard(word)
                answerRow(word)
            } else {
                finishCard
            }

            LSSection(index: "01", title: "复习曲线", trailing: "最近 7 天")

            DSCard {
                VStack(alignment: .leading, spacing: 10) {
                    weeklyBars
                    Text("认识 → 间隔 3/6/12/24/45/90 天；模糊 → 次日再见；不认识 → 当天再出现一次，次日复习。")
                        .font(DS.Typography.small)
                        .foregroundStyle(DS.Palette.text5)
                        .lineSpacing(3)
                }
            }

            LSSection(index: "02", title: "今日明细", trailing: "来源：本机存档")

            DSCard {
                VStack(alignment: .leading, spacing: 0) {
                    kv("今日新词", "\(todayRow.newCount)")
                    kv("今日复习", "\(todayRow.reviewCount)")
                    kv("今日总数", "\(todayRow.doneCount)")
                    kv("掌握度", learnedCount == 0 ? "—" : "\(Int(Double(knownCount) / Double(learnedCount) * 100))%")
                    kv("连续天数", "\(snapshot.streak) 天", tint: snapshot.streak > 0 ? DS.Palette.success : DS.Palette.text3, last: true)
                }
            }

            HStack(spacing: 8) {
                Button {
                    showSettings = true
                } label: {
                    Text("每日词量").frame(maxWidth: .infinity)
                }
                .buttonStyle(LSButtonStyle(kind: .ghost))

                Button {
                    confirmReset = true
                } label: {
                    Text("重置词库").frame(maxWidth: .infinity)
                }
                .buttonStyle(LSButtonStyle(kind: .danger))
            }
        }
        .onAppear {
            if !sessionStarted { buildSession() }
        }
        .sheet(isPresented: $showSettings) {
            dailySettingsSheet
        }
        .alert("重置词库？", isPresented: $confirmReset) {
            Button("取消", role: .cancel) {}
            Button("确认重置", role: .destructive) { resetVocab() }
        } message: {
            Text("会清空本机的词汇进度与连续天数，词库本身不受影响。这个操作不会回滚。")
        }
    }

    // MARK: - 开始 / 结束

    private var startCard: some View {
        DSCard {
            VStack(alignment: .leading, spacing: 11) {
                LSCardHeader(kicker: "SESSION / 今日学习", tag: dueCount > 0 ? "先复习" : "新词")

                Text(dueCount > 0 ? "有 \(dueCount) 个词到期" : "今天还没有待复习的词")
                    .font(DS.Typography.cardTitle)
                    .foregroundStyle(DS.Palette.text1)

                Text(dueCount > 200
                     ? "积压超过 200 个，今天先清 20 个，别一次压垮。"
                     : "一次只做当前这一张卡，做完自动进入下一个。")
                    .font(DS.Typography.small)
                    .foregroundStyle(DS.Palette.text4)
                    .lineSpacing(3)

                Button {
                    buildSession()
                    sessionStarted = true
                } label: {
                    Text("开始今日词汇").frame(maxWidth: .infinity)
                }
                .buttonStyle(LSButtonStyle())
            }
        }
    }

    private var finishCard: some View {
        DSCard {
            VStack(alignment: .leading, spacing: 11) {
                LSCardHeader(kicker: "DONE / 今日完成", tag: "STREAK \(snapshot.streak)")
                Text("今天的词清完了")
                    .font(DS.Typography.cardTitle)
                    .foregroundStyle(DS.Palette.text1)
                Text("明天会先复习今天标记为「模糊 / 不认识」的词，再学新的 \(dailyNew) 个。")
                    .font(DS.Typography.small)
                    .foregroundStyle(DS.Palette.text4)
                    .lineSpacing(3)
                Button {
                    buildSession()
                    sessionStarted = !queue.isEmpty
                } label: {
                    Text(queue.isEmpty ? "今天没有更多词" : "再刷一轮")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(LSButtonStyle(kind: .ghost))
                .disabled(queue.isEmpty)
            }
        }
    }

    // MARK: - 单词卡

    private func wordCard(_ word: VocabWord) -> some View {
        DSCard {
            VStack(alignment: .leading, spacing: 10) {
                LSCardHeader(kicker: "CARD / 单词", tag: "\(min(cursor + 1, queue.count)) / \(queue.count)")

                HStack(alignment: .center, spacing: 10) {
                    Text(word.word)
                        .font(.system(size: 30, weight: .bold, design: .serif))
                        .foregroundStyle(DS.Palette.text1)
                        .minimumScaleFactor(0.6)
                        .lineLimit(1)
                    Spacer(minLength: 0)
                    Button {
                        SpeechPlayer.shared.speak(word.word)
                    } label: {
                        Image(systemName: "speaker.wave.2")
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(DS.Palette.text3)
                            .frame(width: 32, height: 32)
                            .background(DS.Palette.card3)
                            .overlay(Rectangle().stroke(DS.Palette.separator, lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                }

                HStack(spacing: 7) {
                    if !word.phonetic.isEmpty { Chip(text: word.phonetic) }
                    if !word.pos.isEmpty {
                        Chip(text: word.pos.uppercased(), tint: DS.Palette.brass)
                    }
                }

                Text(word.cn)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(DS.Palette.text1)

                VStack(alignment: .leading, spacing: 8) {
                    ForEach(word.examples.indices, id: \.self) { index in
                        HStack(alignment: .top, spacing: 8) {
                            Text("\(index + 1)")
                                .font(.system(size: 8, weight: .medium, design: .monospaced))
                                .foregroundStyle(DS.Palette.text5)
                                .padding(.top, 4)

                            highlighted(word.examples[index], word: word.word)
                                .font(DS.Typography.caption)
                                .lineSpacing(3)
                                .fixedSize(horizontal: false, vertical: true)

                            Spacer(minLength: 0)

                            Button {
                                SpeechPlayer.shared.speak(word.examples[index])
                            } label: {
                                Image(systemName: "play.circle")
                                    .font(.system(size: 15, weight: .regular))
                                    .foregroundStyle(DS.Palette.text4)
                                    .frame(width: 28, height: 28)
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("朗读例句 \(index + 1)")
                        }
                    }
                }
                .padding(.top, 2)

                LSProgressBar(value: queue.isEmpty ? 0 : Double(cursor) / Double(queue.count))
            }
        }
    }

    private func answerRow(_ word: VocabWord) -> some View {
        HStack(spacing: 8) {
            answerButton("不认识", tint: DS.Palette.danger) { answer(word, as: .unknown) }
            answerButton("模糊", tint: DS.Palette.warning) { answer(word, as: .fuzzy) }
            answerButton("认识", tint: DS.Palette.success) { answer(word, as: .known) }
        }
    }

    private func answerButton(_ title: String, tint: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(tint)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 11)
                .background(DS.Palette.card)
                .overlay(Rectangle().stroke(tint.opacity(0.42), lineWidth: 1))
        }
        .buttonStyle(.plain)
    }

    // MARK: - 行为

    private func buildSession() {
        let snap = snapshot
        let due = snap.dueWords(today: today)
        let reviews = due.count > 200 ? Array(due.prefix(20)) : due
        let remainingNew = max(0, dailyNew - snap.todayRecord(today).newCount)
        let fresh = Array(snap.freshWords().prefix(remainingNew))
        queue = reviews + fresh
        cursor = 0
    }

    private func answer(_ word: VocabWord, as kind: VocabAnswer) {
        var snap = snapshot
        snap.record(word, answer: kind)
        store.setRawValue(snap.payload, forKey: "ios.vocab")

        if kind == .unknown { queue.append(word) }
        withAnimation(.easeOut(duration: 0.2)) {
            cursor += 1
        }
    }

    private func resetVocab() {
        if let existing = store.rawValue(forKey: "ios.vocab") as? [String: Any] {
            var kept = existing
            kept["words"] = [:]
            kept["daily"] = [:]
            kept["streak"] = 0
            kept["lastDay"] = ""
            store.setRawValue(kept, forKey: "ios.vocab")
        } else {
            store.setRawValue(VocabState(raw: nil).payload, forKey: "ios.vocab")
        }
        queue = []
        cursor = 0
        sessionStarted = false
    }

    // MARK: - 周视图

    private var weeklyBars: some View {
        let days: [WeekBar] = (0..<7).reversed().map { offset in
            let key = VocabDate.days(-offset, from: today)
            return WeekBar(id: key, record: snapshot.daily[key] ?? VocabDayRecord())
        }
        let peak = max(1, days.map { $0.record.doneCount }.max() ?? 1)
        return HStack(alignment: .bottom, spacing: 6) {
            ForEach(days) { item in
                VStack(spacing: 5) {
                    Text("\(item.record.doneCount)")
                        .font(.system(size: 7, weight: .medium, design: .monospaced))
                        .foregroundStyle(item.record.doneCount > 0 ? DS.Palette.text3 : DS.Palette.text5)
                    GeometryReader { geo in
                        ZStack(alignment: .bottom) {
                            Rectangle().fill(Color.white.opacity(0.03))
                            Rectangle()
                                .fill(item.record.doneCount > 0 ? DS.Palette.accent : Color.white.opacity(0.06))
                                .frame(height: max(2, geo.size.height * Double(item.record.doneCount) / Double(peak)))
                        }
                    }
                    Text(dayLabel(item.id))
                        .font(.system(size: 7, weight: .medium, design: .monospaced))
                        .foregroundStyle(DS.Palette.text5)
                }
                .frame(maxWidth: .infinity)
            }
        }
        .frame(height: 96)
    }

    private func dayLabel(_ key: String) -> String {
        key.split(separator: "-").last.map(String.init) ?? key
    }

    // MARK: - 设置

    private var dailySettingsSheet: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("每日新词")
                .font(.system(size: 17, weight: .bold))
                .foregroundStyle(DS.Palette.text1)
            Text("范围 5–30。改小可以减轻压力，改大只在当天剩余额度里生效。")
                .font(DS.Typography.small)
                .foregroundStyle(DS.Palette.text4)
                .lineSpacing(3)

            HStack(spacing: 10) {
                Button {
                    updateDailyNew(dailyNew - 5)
                } label: {
                    Text("− 5").frame(maxWidth: .infinity)
                }
                .buttonStyle(LSButtonStyle(kind: .ghost))

                Text("\(dailyNew)")
                    .font(DS.Typography.numeric)
                    .foregroundStyle(DS.Palette.text1)
                    .frame(minWidth: 60)

                Button {
                    updateDailyNew(dailyNew + 5)
                } label: {
                    Text("+ 5").frame(maxWidth: .infinity)
                }
                .buttonStyle(LSButtonStyle(kind: .ghost))
            }

            Button {
                showSettings = false
            } label: {
                Text("完成").frame(maxWidth: .infinity)
            }
            .buttonStyle(LSButtonStyle())
            Spacer(minLength: 0)
        }
        .padding(20)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(DS.Palette.canvas)
        .presentationDetents([.height(260)])
        .preferredColorScheme(.dark)
    }

    private func updateDailyNew(_ value: Int) {
        let raw = store.rawValue(forKey: "ios.settings")
        store.setRawValue(VocabSettings.setDailyNewWords(value, raw: raw), forKey: "ios.settings")
    }

    private func kv(_ key: String, _ value: String,
                    tint: Color = DS.Palette.text2, last: Bool = false) -> some View {
        HStack {
            Text(key)
                .font(DS.Typography.label)
                .foregroundStyle(DS.Palette.text4)
            Spacer()
            Text(value)
                .font(DS.Typography.label)
                .foregroundStyle(tint)
        }
        .padding(.vertical, 6)
        .overlay(alignment: .bottom) {
            if !last {
                Rectangle().fill(DS.Palette.separator).frame(height: 1).opacity(0.5)
            }
        }
    }
}

/// 系统 TTS 朗读。前台可用；静音拨片打开时靠 `.playback` 分类照常出声。
/// 不做后台续播（未声明 audio 后台模式），退到后台会被系统暂停。
final class SpeechPlayer {
    static let shared = SpeechPlayer()
    private let synth = AVSpeechSynthesizer()
    private var sessionReady = false

    func speak(_ text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        configureSessionIfNeeded()

        let utterance = AVSpeechUtterance(string: trimmed)
        // en-US 优先，设备缺英文语音包时退回 en-GB，再退回系统默认语音。
        utterance.voice = AVSpeechSynthesisVoice(language: "en-US")
            ?? AVSpeechSynthesisVoice(language: "en-GB")
        utterance.rate = 0.45
        utterance.volume = 1.0

        synth.stopSpeaking(at: .immediate)
        synth.speak(utterance)
    }

    private func configureSessionIfNeeded() {
        guard !sessionReady else { return }
        let session = AVAudioSession.sharedInstance()
        // playback：忽略静音拨片；duckOthers/mixWithOthers：不粗暴打断别的音频。
        try? session.setCategory(.playback, mode: .spokenAudio, options: [.duckOthers, .mixWithOthers])
        try? session.setActive(true, options: [])
        synth.usesApplicationAudioSession = true
        sessionReady = true
    }
}

/// 例句里的目标词高亮：允许常见词形（-s/-es/-ed/-d/-ing/-ly）。
private func highlighted(_ sentence: String, word: String) -> Text {
    let base = DS.Palette.text3
    let accent = DS.Palette.accent
    let pattern = "(?i)\\b" + NSRegularExpression.escapedPattern(for: word) + "(?:s|es|ed|d|ing|ly)?\\b"
    guard let regex = try? NSRegularExpression(pattern: pattern) else {
        return Text(sentence).foregroundColor(base)
    }

    let ns = sentence as NSString
    let matches = regex.matches(in: sentence, range: NSRange(location: 0, length: ns.length))
    guard !matches.isEmpty else { return Text(sentence).foregroundColor(base) }

    var result = Text("")
    var cursor = 0
    for match in matches {
        let range = match.range
        if range.location > cursor {
            let plain = ns.substring(with: NSRange(location: cursor, length: range.location - cursor))
            result = result + Text(plain).foregroundColor(base)
        }
        result = result + Text(ns.substring(with: range))
            .foregroundColor(accent)
            .bold()
        cursor = range.location + range.length
    }
    if cursor < ns.length {
        result = result + Text(ns.substring(from: cursor)).foregroundColor(base)
    }
    return result
}

private struct WeekBar: Identifiable {
    let id: String
    let record: VocabDayRecord
}
