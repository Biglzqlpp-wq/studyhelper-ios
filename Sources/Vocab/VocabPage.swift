import SwiftUI
import AVFoundation
import UIKit
import CryptoKit

/// 每日学习：英语单词（高考篇目 + 短期词表）与语文篇目背诵合并在同一页。
///
/// 英语侧拆成两条词线，各自有每日新词额度；语文侧按日期轮换已选篇目，
/// 英语范文由用户自行录入，也进入每日背诵清单。
/// 所有进度写进 `ios.vocab` / `ios.vocabShort` / `ios.recite`，不改动原有词库格式。
struct VocabPage: View {
    @EnvironmentObject private var store: LocalStore
    @EnvironmentObject private var sync: SyncEngine
    @Environment(\.openURL) private var openURL
    @StateObject private var coach = PronunciationCoach()

    @State private var queue: [VocabWord] = []
    @State private var cursor = 0
    @State private var sessionStarted = false
    @State private var activeSheet: VocabSheet?
    @State private var confirmReset = false
    @State private var tab: StudyTab = .words
    @State private var recite = ReciteStore(raw: nil)
    @State private var reciteLoaded = false

    private enum StudyTab { case words, recite }

    private enum VocabSheet: String, Identifiable {
        case settings
        case shortWords
        var id: String { rawValue }
    }

    private var today: String { VocabDate.key() }
    private var snapshot: VocabState { VocabState(raw: store.rawValue(forKey: "ios.vocab")) }
    private var dailyNew: Int {
        VocabSettings.dailyNewWords(from: store.rawValue(forKey: "ios.settings"))
    }
    private var dailyNewShort: Int {
        VocabSettings.dailyNewShortWords(from: store.rawValue(forKey: "ios.settings"))
    }
    private var shortWords: [VocabWord] {
        ShortVocabStore.load(from: store.rawValue(forKey: "ios.vocabShort"))
    }

    private var current: VocabWord? {
        guard cursor >= 0, cursor < queue.count else { return nil }
        return queue[cursor]
    }

    private var dueCount: Int {
        snapshot.dueWords(today: today).count + snapshot.due(from: shortWords, today: today).count
    }
    private var todayRow: VocabDayRecord { snapshot.todayRecord(today) }
    private var knownCount: Int { snapshot.entries.values.filter { $0.state == "known" }.count }
    private var learnedCount: Int { snapshot.entries.count }

    var body: some View {
        LSPage(no: "15", en: "VOCAB & RECITE", title: "每日学习",
               subtitle: "高考单词、短期词表、语文篇目与英语范文，一页完成。",
               sideTop: "DAILY \(dailyNew)+\(dailyNewShort)",
               sideBottom: "STREAK \(snapshot.streak)") {

            tabBar
            if tab == .words {
                wordsContent
            } else {
                RecitePanel(recite: $recite)
            }
        }
        .onAppear {
            if !reciteLoaded {
                recite = ReciteStore(raw: store.rawValue(forKey: "ios.recite"))
                reciteLoaded = true
            }
            if !sessionStarted { buildSession() }
            if let word = current { coach.prepare(for: word.word) }
            // 云端 TTS：拿当前可用通道配置朗读；失败时 SpeechPlayer 自动退回系统语音。
            Task { @MainActor in
                if let endpoint = await sync.examEndpoint() {
                    SpeechPlayer.shared.configure(baseURL: endpoint.baseURL,
                                                  user: endpoint.user,
                                                  token: endpoint.token)
                }
            }
        }
        .onChange(of: cursor) { _, _ in
            if let word = current { coach.prepare(for: word.word) }
        }
        .onChange(of: recite) { _, value in
            guard reciteLoaded else { return }
            store.setRawValue(value.payload, forKey: "ios.recite")
        }
        .onDisappear {
            coach.cancel()
            SpeechPlayer.shared.stop()
        }
        .sheet(item: $activeSheet) { sheet in
            switch sheet {
            case .settings:
                dailySettingsSheet
            case .shortWords:
                ShortVocabSheet(words: shortWords) { updated in
                    store.setRawValue(ShortVocabStore.payload(updated), forKey: "ios.vocabShort")
                    buildSession()
                }
            }
        }
        .alert("重置词库？", isPresented: $confirmReset) {
            Button("取消", role: .cancel) {}
            Button("确认重置", role: .destructive) { resetVocab() }
        } message: {
            Text("会清空本机的词汇进度与连续天数，词库本身与短期词表不受影响。这个操作不会回滚。")
        }
    }

    // MARK: - 页签

    private var tabBar: some View {
        HStack(spacing: 0) {
            tabButton(title: "英语单词", sub: "高考 · 短期", kind: .words)
            tabButton(title: "每日背诵", sub: "语文 · 范文", kind: .recite)
        }
        .padding(DS.Spacing.xxs)
        .studyPanel(DS.Palette.card,radius:DS.Layout.tile)
    }

    private func tabButton(title: String, sub: String, kind: StudyTab) -> some View {
        let selected = tab == kind
        return Button {
            withAnimation(.easeOut(duration: 0.18)) { tab = kind }
        } label: {
            VStack(spacing: DS.Spacing.xxs) {
                Text(title)
                    .font(DS.Typography.caption.weight(.semibold))
                    .foregroundStyle(selected ? DS.Palette.text1 : DS.Palette.text4)
                Text(sub)
                    .font(DS.Typography.micro.monospaced().weight(.medium))
                    .tracking(0.8)
                    .foregroundStyle(selected ? DS.Palette.accent : DS.Palette.text5)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, DS.Spacing.sm)
            .background(selected ? DS.Palette.card3 : Color.clear)
            .overlay(alignment: .bottom) {
                Rectangle()
                    .fill(selected ? DS.Palette.accent : Color.clear)
                    .frame(height: 2)
            }
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder
    private var wordsContent: some View {
        NavigationLink {
            TextbookVocabLabView()
                .environmentObject(store)
        } label: {
            HStack(spacing: DS.Spacing.control) {
                Image(systemName: "books.vertical.fill")
                    .font(DS.Typography.reading.weight(.bold))
                    .foregroundStyle(DS.Palette.brass)
                    .frame(width: 34, height: 34)
                    .background(DS.Palette.brass.opacity(0.14))
                    .clipShape(RoundedRectangle(cornerRadius: DS.Layout.control))
                VStack(alignment: .leading, spacing: DS.Spacing.xxs) {
                    Text("教材单元背词 · 心理学四阶检验")
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(DS.Palette.text1)
                    Text("选人教/外研/译林册次与单元 · 辨认 → JOL校准 → 拼写耗时 → +3重测")
                        .font(DS.Typography.micro)
                        .foregroundStyle(DS.Palette.text3)
                        .lineLimit(1)
                }
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.caption.bold())
                    .foregroundStyle(DS.Palette.brass)
            }
            .padding(DS.Spacing.md)
            .background(DS.Palette.card)
            .overlay(RoundedRectangle(cornerRadius: DS.Layout.control).stroke(DS.Palette.brass.opacity(0.38), lineWidth: 1))
            .clipShape(RoundedRectangle(cornerRadius: DS.Layout.control))
        }
        .buttonStyle(.plain)

        LSStatStrip(items: [
            .init(value: "\(todayRow.newCount)/\(dailyNew)", label: "高考新词", hot: true),
            .init(value: "\(todayRow.shortNewCount)/\(dailyNewShort)", label: "短期新词", hot: dailyNewShort > 0),
            .init(value: "\(dueCount)", label: "待复习", hot: dueCount > 0),
            .init(value: "\(learnedCount)", label: "已学")
        ])

        HStack(spacing: DS.Spacing.sm) {
            poolCard(title: "高考篇目单词",
                     tint: DS.Palette.accent,
                     used: todayRow.newCount,
                     limit: dailyNew,
                     due: snapshot.dueWords(today: today).count)
            poolCard(title: "短期要求背的单词",
                     tint: DS.Palette.brass,
                     used: todayRow.shortNewCount,
                     limit: dailyNewShort,
                     due: snapshot.due(from: shortWords, today: today).count)
        }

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
            VStack(alignment: .leading, spacing: DS.Spacing.control) {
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
                kv("高考篇目新词", "\(todayRow.newCount) / \(dailyNew)")
                kv("短期词表新词", "\(todayRow.shortNewCount) / \(dailyNewShort)")
                kv("今日复习", "\(todayRow.reviewCount)")
                kv("今日总数", "\(todayRow.doneCount)")
                kv("掌握度", learnedCount == 0 ? "—" : "\(Int(Double(knownCount) / Double(learnedCount) * 100))%")
                kv("连续天数", "\(snapshot.streak) 天", tint: snapshot.streak > 0 ? DS.Palette.success : DS.Palette.text3, last: true)
            }
        }

        HStack(spacing: DS.Spacing.sm) {
            Button {
                activeSheet = .settings
            } label: {
                Text("每日词量").frame(maxWidth: .infinity)
            }
            .buttonStyle(LSButtonStyle(kind: .ghost))

            Button {
                activeSheet = .shortWords
            } label: {
                Text("短期词表").frame(maxWidth: .infinity)
            }
            .buttonStyle(LSButtonStyle(kind: .ghost))
        }

        Button {
            confirmReset = true
        } label: {
            Text("重置词汇进度").frame(maxWidth: .infinity)
        }
        .buttonStyle(LSButtonStyle(kind: .danger))
    }

    // MARK: - 开始 / 结束

    private func poolCard(title: String, tint: Color, used: Int, limit: Int, due: Int) -> some View {
        Button {
            activeSheet = .settings
        } label: {
            VStack(alignment: .leading, spacing: DS.Spacing.tight) {
                Text(title)
                    .font(DS.Typography.micro.monospaced().weight(.semibold))
                    .foregroundStyle(tint)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
                HStack(alignment: .firstTextBaseline, spacing: DS.Spacing.xxs) {
                    Text("\(used)/\(limit)")
                        .font(DS.Typography.headline.monospaced().weight(.bold))
                        .foregroundStyle(DS.Palette.text1)
                    Text("今日")
                        .font(.system(size: 8, weight: .medium, design: .monospaced))
                        .foregroundStyle(DS.Palette.text5)
                }
                Text("待复习 \(due) 个 · 点此改数量")
                    .font(.system(size: 8.5, weight: .medium, design: .monospaced))
                    .foregroundStyle(DS.Palette.text5)
            }
            .frame(maxWidth: .infinity, minHeight: 74, alignment: .topLeading)
            .padding(DS.Spacing.control)
            .background(DS.Palette.card)
            .overlay(Rectangle().stroke(tint.opacity(0.32), lineWidth: 1))
        }
        .buttonStyle(.plain)
    }

    private var startCard: some View {
        DSCard {
            VStack(alignment: .leading, spacing: DS.Spacing.control) {
                LSCardHeader(kicker: "SESSION / 今日学习", tag: dueCount > 0 ? "先复习" : "新词")

                Text(dueCount > 0 ? "有 \(dueCount) 个词到期" : "今天还没有待复习的词")
                    .font(DS.Typography.cardTitle)
                    .foregroundStyle(DS.Palette.text1)

                Text("先清到期复习，再学新的 \(dailyNew) 个高考篇目词 + \(dailyNewShort) 个短期词；两个额度互不占用。")
                    .font(DS.Typography.small)
                    .foregroundStyle(DS.Palette.text4)
                    .lineSpacing(3)

                Button {
                    buildSession()
                    sessionStarted = true
                } label: {
                    Text("开始今日单词").frame(maxWidth: .infinity)
                }
                .buttonStyle(LSButtonStyle())
            }
        }
    }

    private var finishCard: some View {
        DSCard {
            VStack(alignment: .leading, spacing: DS.Spacing.control) {
                LSCardHeader(kicker: "DONE / 今日完成", tag: "STREAK \(snapshot.streak)")
                Text("今天的词清完了")
                    .font(DS.Typography.cardTitle)
                    .foregroundStyle(DS.Palette.text1)
                Text("明天会先复习今天标记为「模糊 / 不认识」的词，再学新的 \(dailyNew) 个高考词 + \(dailyNewShort) 个短期词。")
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
            VStack(alignment: .leading, spacing: DS.Spacing.control) {
                LSCardHeader(kicker: "CARD / 单词", tag: "\(min(cursor + 1, queue.count)) / \(queue.count)")

                HStack(alignment: .center, spacing: DS.Spacing.control) {
                    Text(word.word)
                        .font(.system(size: 30, weight: .bold, design: .serif))
                        .foregroundStyle(DS.Palette.text1)
                        .minimumScaleFactor(0.6)
                        .lineLimit(1)
                    Spacer(minLength: 0)
                    Button {
                        SpeechPlayer.shared.speak(word.word, style: .word)
                    } label: {
                        Image(systemName: "speaker.wave.2")
                            .font(DS.Typography.caption.weight(.medium))
                            .foregroundStyle(DS.Palette.text3)
                            .frame(width: 32, height: 32)
                            .studyPanel(DS.Palette.card3)
                    }
                    .buttonStyle(.plain)
                }

                HStack(spacing: DS.Spacing.tight) {
                    Chip(text: pool(of: word) == .short ? "短期词表" : "高考篇目",
                         tint: pool(of: word) == .short ? DS.Palette.brass : DS.Palette.text3)
                    if !word.phonetic.isEmpty { Chip(text: word.phonetic) }
                    if !word.pos.isEmpty {
                        Chip(text: word.pos.uppercased(), tint: DS.Palette.brass)
                    }
                }

                Text(word.cn)
                    .font(DS.Typography.body.weight(.semibold))
                    .foregroundStyle(DS.Palette.text1)

                VStack(alignment: .leading, spacing: DS.Spacing.sm) {
                    if word.examples.isEmpty {
                        Text("例句整理中：这个词暂时没有例句。")
                            .font(DS.Typography.small)
                            .foregroundStyle(DS.Palette.text5)
                    }
                    ForEach(word.examples.indices, id: \.self) { index in
                        HStack(alignment: .top, spacing: DS.Spacing.sm) {
                            Text("\(index + 1)")
                                .font(.system(size: 8, weight: .medium, design: .monospaced))
                                .foregroundStyle(DS.Palette.text5)
                                .padding(.top, DS.Spacing.xs)

                            highlighted(word.examples[index], word: word.word)
                                .font(DS.Typography.caption)
                                .lineSpacing(3)
                                .fixedSize(horizontal: false, vertical: true)

                            Spacer(minLength: 0)

                            Button {
                                SpeechPlayer.shared.speak(word.examples[index], style: .sentence)
                            } label: {
                                Image(systemName: "play.circle")
                                    .font(DS.Typography.body.weight(.regular))
                                    .foregroundStyle(DS.Palette.text4)
                                    .frame(width: 28, height: 28)
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("朗读例句 \(index + 1)")
                        }
                    }
                }
                .padding(.top, DS.Spacing.xxs)

                pronunciationBlock(word)

                LSProgressBar(value: queue.isEmpty ? 0 : Double(cursor) / Double(queue.count))
            }
        }
    }

    // MARK: - 跟读打分

    private func pronunciationBlock(_ word: VocabWord) -> some View {
        VStack(alignment: .leading, spacing: DS.Spacing.sm) {
            Rectangle()
                .fill(DS.Palette.separator)
                .frame(height: 1)
                .opacity(0.6)

            HStack(spacing: DS.Spacing.sm) {
                Text("跟读打分")
                    .font(DS.Typography.label)
                    .foregroundStyle(DS.Palette.text3)
                Spacer(minLength: 0)
                if let last = coach.lastVerdict(for: word.word) {
                    Chip(text: "上次 \(last.rawValue)", tint: verdictTint(last))
                }
            }

            switch coach.status {
            case .idle:
                Text("读完点停止，系统会认出你读的词再和目标词比对。录音只留在本机。")
                    .font(DS.Typography.small)
                    .foregroundStyle(DS.Palette.text5)
                    .fixedSize(horizontal: false, vertical: true)

                HStack(spacing: DS.Spacing.sm) {
                    actionButton("开始录音", icon: "mic.fill", tint: DS.Palette.accent) {
                        coach.start()
                    }
                    if coach.recordingURL != nil {
                        actionButton("听我的", icon: "waveform", tint: DS.Palette.text3) {
                            coach.playMine()
                        }
                    }
                }

            case .preparing:
                HStack(spacing: DS.Spacing.sm) {
                    ProgressView()
                        .scaleEffect(0.7)
                        .tint(DS.Palette.text3)
                    Text("正在准备麦克风与语音识别…")
                        .font(DS.Typography.small)
                        .foregroundStyle(DS.Palette.text3)
                }

            case .recording:
                HStack(spacing: DS.Spacing.tight) {
                    Circle()
                        .fill(DS.Palette.danger)
                        .frame(width: 8, height: 8)
                    Text("正在录音，读完后点停止")
                        .font(DS.Typography.small)
                        .foregroundStyle(DS.Palette.text3)
                }

                actionButton("停止并判定", icon: "stop.fill", tint: DS.Palette.danger) {
                    coach.stop()
                }

            case .recognizing:
                HStack(spacing: DS.Spacing.sm) {
                    ProgressView()
                        .scaleEffect(0.7)
                        .tint(DS.Palette.text3)
                    Text("正在识别…")
                        .font(DS.Typography.small)
                        .foregroundStyle(DS.Palette.text3)
                }

            case .done(let verdict, let spoken):
                HStack(spacing: DS.Spacing.sm) {
                    Chip(text: verdict.rawValue, tint: verdictTint(verdict))
                    Text(spoken)
                        .font(DS.Typography.small)
                        .foregroundStyle(DS.Palette.text4)
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Text(verdictHint(verdict))
                    .font(DS.Typography.small)
                    .foregroundStyle(DS.Palette.text5)
                Text(coach.usedOnDevice ? "本次：设备端识别" : "本次：联网识别")
                    .font(DS.Typography.micro.monospaced().weight(.medium))
                    .foregroundStyle(DS.Palette.text5)

                HStack(spacing: DS.Spacing.sm) {
                    actionButton("听标准音", icon: "speaker.wave.2", tint: DS.Palette.text3) {
                        SpeechPlayer.shared.speak(word.word, style: .word)
                    }
                    if coach.recordingURL != nil {
                        actionButton("听我的", icon: "waveform", tint: DS.Palette.text3) {
                            coach.playMine()
                        }
                    }
                    actionButton("再试", icon: "arrow.clockwise", tint: DS.Palette.accent) {
                        coach.retry()
                    }
                }

            case .failed(let message):
                Text(message)
                    .font(DS.Typography.small)
                    .foregroundStyle(DS.Palette.warning)
                    .lineSpacing(3)
                    .fixedSize(horizontal: false, vertical: true)

                HStack(spacing: DS.Spacing.sm) {
                    actionButton("再试一次", icon: "arrow.clockwise", tint: DS.Palette.accent) {
                        coach.retry()
                    }
                    actionButton("去设置", icon: "gear", tint: DS.Palette.text3) {
                        if let url = URL(string: UIApplication.openSettingsURLString) {
                            openURL(url)
                        }
                    }
                }
            }
        }
        .padding(.top, DS.Spacing.xxs)
    }

    private func actionButton(_ title: String, icon: String, tint: Color,
                              action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: DS.Spacing.xs) {
                Image(systemName: icon)
                    .font(DS.Typography.micro.weight(.medium))
                Text(title)
                    .font(DS.Typography.micro.weight(.semibold))
            }
            .foregroundStyle(tint)
            .padding(.horizontal, DS.Spacing.control)
            .padding(.vertical, DS.Spacing.sm)
            .frame(maxWidth: .infinity)
            .background(DS.Palette.card)
            .overlay(Rectangle().stroke(tint.opacity(0.4), lineWidth: 1))
        }
        .buttonStyle(.plain)
    }

    private func verdictTint(_ verdict: PronunciationCoach.Verdict) -> Color {
        switch verdict {
        case .correct: return DS.Palette.success
        case .close: return DS.Palette.warning
        case .retry: return DS.Palette.danger
        }
    }

    private func verdictHint(_ verdict: PronunciationCoach.Verdict) -> String {
        switch verdict {
        case .correct:
            return "和标准读音一致，可以过。"
        case .close:
            return "基本对，个别音差一点，可以再读一遍对照。"
        case .retry:
            return "和目标词对不上，靠近麦克风、放慢一点再读一次。"
        }
    }

    private func answerRow(_ word: VocabWord) -> some View {
        HStack(spacing: DS.Spacing.sm) {
            answerButton("不认识", tint: DS.Palette.danger) { answer(word, as: .unknown) }
            answerButton("模糊", tint: DS.Palette.warning) { answer(word, as: .fuzzy) }
            answerButton("认识", tint: DS.Palette.success) { answer(word, as: .known) }
        }
    }

    private func answerButton(_ title: String, tint: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(DS.Typography.small.weight(.semibold))
                .foregroundStyle(tint)
                .frame(maxWidth: .infinity)
                .padding(.vertical, DS.Spacing.control)
                .background(DS.Palette.card)
                .overlay(Rectangle().stroke(tint.opacity(0.42), lineWidth: 1))
        }
        .buttonStyle(.plain)
    }

    // MARK: - 行为

    private func buildSession() {
        let snap = snapshot
        let short = shortWords
        let dueGaokao = snap.dueWords(today: today)
        let dueShort = snap.due(from: short, today: today)
        let due = (dueGaokao + dueShort).sorted {
            (snap.entries[$0.id]?.nextDue ?? "") < (snap.entries[$1.id]?.nextDue ?? "")
        }
        let reviews = due.count > 200 ? Array(due.prefix(20)) : due
        let row = snap.todayRecord(today)
        let remainingGaokao = max(0, dailyNew - row.newCount)
        let remainingShort = max(0, dailyNewShort - row.shortNewCount)
        let freshGaokao = Array(snap.freshWords().prefix(remainingGaokao))
        let freshShort = Array(snap.fresh(from: short).prefix(remainingShort))
        queue = reviews + freshGaokao + freshShort
        cursor = 0
    }

    private func pool(of word: VocabWord) -> VocabPool {
        word.id.hasPrefix(ShortVocabStore.prefix) ? .short : .gaokao
    }

    private func answer(_ word: VocabWord, as kind: VocabAnswer) {
        var snap = snapshot
        snap.record(word, answer: kind, pool: pool(of: word))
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
        return HStack(alignment: .bottom, spacing: DS.Spacing.tight) {
            ForEach(days) { item in
                VStack(spacing: DS.Spacing.xs) {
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
        VStack(alignment: .leading, spacing: DS.Spacing.md) {
            Text("每日词量")
                .font(DS.Typography.reading.weight(.bold))
                .foregroundStyle(DS.Palette.text1)
            Text("两条词线各自计数、互不占用；只影响之后的新词，已排进队列的不会撤回。")
                .font(DS.Typography.small)
                .foregroundStyle(DS.Palette.text4)
                .lineSpacing(3)

            counterBlock(title: "高考篇目单词",
                         note: "范围 5–30",
                         value: dailyNew,
                         step: 5,
                         range: 5...30) { updateDailyNew($0) }

            counterBlock(title: "短期要求背的单词",
                         note: "范围 0–30，0 = 暂停新词、只复习",
                         value: dailyNewShort,
                         step: 5,
                         range: 0...30) { updateDailyNewShort($0) }

            Button {
                activeSheet = nil
            } label: {
                Text("完成").frame(maxWidth: .infinity)
            }
            .buttonStyle(LSButtonStyle())
            Spacer(minLength: 0)
        }
        .padding(DS.Spacing.airy)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(DS.Palette.canvas)
        .presentationDetents([.height(430)])
        .studyToneColorScheme()
    }

    private func counterBlock(title: String, note: String, value: Int, step: Int,
                              range: ClosedRange<Int>, update: @escaping (Int) -> Void) -> some View {
        VStack(alignment: .leading, spacing: DS.Spacing.tight) {
            HStack {
                Text(title)
                    .font(DS.Typography.label)
                    .foregroundStyle(DS.Palette.text3)
                Spacer()
                Text(note)
                    .font(DS.Typography.micro.monospaced().weight(.medium))
                    .foregroundStyle(DS.Palette.text5)
            }
            HStack(spacing: DS.Spacing.control) {
                Button { update(value - step) } label: {
                    Text("− \(step)").frame(maxWidth: .infinity)
                }
                .buttonStyle(LSButtonStyle(kind: .ghost))
                .disabled(value <= range.lowerBound)

                Text("\(value)")
                    .font(DS.Typography.numeric)
                    .foregroundStyle(DS.Palette.text1)
                    .frame(minWidth: 60)

                Button { update(value + step) } label: {
                    Text("+ \(step)").frame(maxWidth: .infinity)
                }
                .buttonStyle(LSButtonStyle(kind: .ghost))
                .disabled(value >= range.upperBound)
            }
        }
        .padding(DS.Spacing.md)
        .studyPanel(DS.Palette.card,radius:DS.Layout.tile)
    }

    private func updateDailyNew(_ value: Int) {
        let raw = store.rawValue(forKey: "ios.settings")
        store.setRawValue(VocabSettings.setDailyNewWords(value, raw: raw), forKey: "ios.settings")
    }

    private func updateDailyNewShort(_ value: Int) {
        let raw = store.rawValue(forKey: "ios.settings")
        store.setRawValue(VocabSettings.setDailyNewShortWords(value, raw: raw), forKey: "ios.settings")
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
        .padding(.vertical, DS.Spacing.tight)
        .overlay(alignment: .bottom) {
            if !last {
                Rectangle().fill(DS.Palette.separator).frame(height: 1).opacity(0.5)
            }
        }
    }
}

/// 三层朗读：服务端神经语音（本地缓存）→ 随包/热更新离线语音包 → 系统语音。
///
/// - 在线时以服务端 `/api/tts/config` 的音色与语速为准；参数一改，缓存键随之变化，
///   下一次播放自然切到新音频。
/// - 无网或服务端失败时读离线语音包；连包内也没有才退回系统语音。
/// - 古诗文按段逐段播放，段间留一点呼吸，长文不会一口气念完。
@MainActor
final class SpeechPlayer: NSObject, AVAudioPlayerDelegate {
    enum Style {
        case word
        case sentence
        case passage

        var voiceStyle: VoiceStyle {
            switch self {
            case .word: return .word
            case .sentence: return .sentence
            case .passage: return .passage
            }
        }
    }

    static let shared = SpeechPlayer()
    private let synth = AVSpeechSynthesizer()
    private var sessionReady = false
    private var voiceCache: [String: AVSpeechSynthesisVoice] = [:]

    private var player: AVAudioPlayer?
    private var playTask: Task<Void, Never>?
    private var requestID = UUID()

    private var queue: [String] = []
    private var queueIndex = 0
    private var queueLanguage = "en-US"
    private var queueStyle: Style = .sentence

    private override init() {
        super.init()
    }

    /// 进入朗读页面时调用；没有可用通道时离线包与系统语音仍可工作。
    func configure(baseURL: URL, user: String, token: String) {
        VoiceAudioService.shared.configure(baseURL: baseURL, user: user, token: token)
    }

    /// 三层解析：缓存/离线包 → 服务端 → 离线包兜底 → 系统语音。
    func speak(_ text: String, language: String = "en-US", style: Style = .sentence) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        configureSessionIfNeeded()
        // 录音会把会话停掉（setActive(false)），这里每次发音都重新激活，
        // 否则跟读一次之后标准音就哑了。
        try? AVAudioSession.sharedInstance().setActive(true, options: [])

        stop()
        requestID = UUID()
        queue = VoiceAudioCatalog.segments(trimmed, style: style.voiceStyle)
        queueIndex = 0
        queueLanguage = language
        queueStyle = style
        guard !queue.isEmpty else { return }
        playCurrentSegment()
    }

    /// 跟读录音前把标准音停掉，避免两路声音叠在一起。
    func stop() {
        requestID = UUID()
        playTask?.cancel()
        playTask = nil
        queue = []
        queueIndex = 0
        player?.stop()
        player = nil
        synth.stopSpeaking(at: .immediate)
    }

    // MARK: - 逐段播放

    private func playCurrentSegment() {
        guard queue.indices.contains(queueIndex) else { return }
        let text = queue[queueIndex]
        let id = requestID
        let language = queueLanguage
        let style = queueStyle

        if let local = VoiceAudioService.shared.localClip(text: text,
                                                          language: language,
                                                          style: style.voiceStyle),
           play(file: local) {
            return
        }

        playTask?.cancel()
        playTask = Task { [weak self] in
            let url = await VoiceAudioService.shared.resolve(text: text,
                                                             language: language,
                                                             style: style.voiceStyle)
            guard let self, !Task.isCancelled, self.requestID == id else { return }
            if let url, self.play(file: url) { return }
            self.speakSystemRemaining(from: self.queueIndex)
        }
    }

    nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        Task { @MainActor [weak self] in
            guard let self, self.player === player else { return }
            let id = self.requestID
            self.player = nil
            self.queueIndex += 1
            guard self.queueIndex < self.queue.count else { return }
            try? await Task.sleep(nanoseconds: 100_000_000)
            guard !Task.isCancelled, self.requestID == id else { return }
            self.playCurrentSegment()
        }
    }

    @discardableResult
    private func play(file: URL) -> Bool {
        synth.stopSpeaking(at: .immediate)
        do {
            let audio = try AVAudioPlayer(contentsOf: file)
            audio.delegate = self
            audio.prepareToPlay()
            player = audio
            return audio.play()
        } catch {
            // 缓存文件损坏：删掉，下次重新解析。
            try? FileManager.default.removeItem(at: file)
            return false
        }
    }

    // MARK: - 语音参数（系统语音兜底）

    /// 系统语音标定：英文 0.45 约 140 词/分，中文 0.44 约 4 字/秒。
    private func rate(for style: Style, isChinese: Bool) -> Float {
        switch style {
        case .word: return isChinese ? 0.43 : 0.44
        case .sentence: return isChinese ? 0.44 : 0.45
        case .passage: return isChinese ? 0.44 : 0.45
        }
    }

    private func pitch(for style: Style, isChinese: Bool) -> Float {
        if isChinese { return 1.0 }
        return style == .word ? 1.02 : 1.0
    }

    /// 系统语音兜底：从当前段开始把剩余段落一次念完。
    private func speakSystemRemaining(from index: Int) {
        guard queue.indices.contains(index) else { return }
        let isChinese = queueLanguage.hasPrefix("zh")
        let voice = bestVoice(for: queueLanguage)
        let parts = Array(queue[index...])

        synth.stopSpeaking(at: .immediate)
        for (offset, part) in parts.enumerated() {
            let utterance = AVSpeechUtterance(string: part)
            utterance.voice = voice
            utterance.rate = rate(for: queueStyle, isChinese: isChinese)
            utterance.pitchMultiplier = pitch(for: queueStyle, isChinese: isChinese)
            utterance.volume = 1.0
            utterance.preUtteranceDelay = offset == 0 ? 0.04 : 0.14
            utterance.postUtteranceDelay = 0.05
            synth.speak(utterance)
        }
        queueIndex = queue.count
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

    // MARK: - 语音与语速

    private func bestVoice(for language: String) -> AVSpeechSynthesisVoice? {
        let key = language.hasPrefix("zh") ? "zh-CN" : language
        if let cached = voiceCache[key] { return cached }

        let candidates = AVSpeechSynthesisVoice.speechVoices().filter { voice in
            if language.hasPrefix("zh") { return voice.language.hasPrefix("zh") }
            return voice.language == key
        }
        let selected = candidates.max { score($0, key: key) < score($1, key: key) }
            ?? AVSpeechSynthesisVoice(language: key)
        if let selected { voiceCache[key] = selected }
        return selected
    }

    private func score(_ voice: AVSpeechSynthesisVoice, key: String) -> Int {
        var value = 0
        switch voice.quality {
        case .premium: value += 40
        case .enhanced: value += 25
        default: value += 5
        }
        if voice.language == key { value += 6 }
        if preferredNames(for: key).contains(voice.name) { value += 10 }
        if noveltyNames.contains(voice.name.lowercased()) { value -= 100 }
        return value
    }

    private func preferredNames(for key: String) -> Set<String> {
        if key.hasPrefix("zh") {
            // 中文里 Tingting 最接近日常朗读；其余作为设备差异时的备选。
            return ["Tingting", "Ting-Ting", "Li-mu", "Yu-shu", "Mei-jia", "Sin-ji", "Tingting (Enhanced)"]
        }
        if key == "en-GB" {
            return ["Serena", "Daniel", "Kate", "Oliver", "Martha", "Arthur", "Stephanie"]
        }
        return ["Ava", "Samantha", "Zoe", "Evan", "Nathan", "Allison", "Susan", "Tom", "Nicky"]
    }

    private var noveltyNames: Set<String> {
        ["albert", "bad news", "bahh", "bells", "boing", "bubbles", "cellos",
         "good news", "jester", "organ", "superstar", "trinoids", "whisper", "wobble", "zarvox"]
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
