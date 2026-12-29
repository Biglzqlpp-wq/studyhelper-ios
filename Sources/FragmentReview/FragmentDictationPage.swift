import Combine
import SwiftUI

// MARK: - 1 听写与背诵
//
// 三种模式共用一份内容池：
// - 看中文想英文：英语单词 / 短语；
// - 挖空默写：单词例句、古诗文情景默写、政史地大题要点；
// - 语音朗读：中英文都走三层取音，适合睡前或坐车。
// 每次随机抽 14 条，10 分钟倒计时，完成情况只记本机主存档。

enum FragmentDictationMode: String, CaseIterable, Identifiable, Hashable {
    case cnToEn = "看中文想英文"
    case gapFill = "挖空默写"
    case listen = "语音朗读"

    var id: String { rawValue }

    var icon: String {
        switch self {
        case .cnToEn: return "character.book.closed"
        case .gapFill: return "square.and.pencil"
        case .listen: return "speaker.wave.2"
        }
    }

    var kinds: [FragmentStudyKind] {
        switch self {
        case .cnToEn: return [.englishWord, .englishPhrase]
        case .gapFill, .listen: return FragmentStudyKind.allCases
        }
    }
}

struct FragmentDrillState: Codable {
    var day: String = ""
    var answered: Int = 0
    var right: Int = 0
    var stuck: [String: Int] = [:]
    var secondsByDay: [String: Int] = [:]
    var sessionsByDay: [String: Int] = [:]

    func seconds(on day: String) -> Int { secondsByDay[day] ?? 0 }
    func sessions(on day: String) -> Int { sessionsByDay[day] ?? 0 }
}

struct FragmentDictationPage: View {
    @EnvironmentObject private var store: LocalStore
    @EnvironmentObject private var sync: SyncEngine

    @StateObject private var voice = FragmentVoice()

    @State private var mode: FragmentDictationMode = .cnToEn
    @State private var kindFilter: FragmentStudyKind?
    @State private var session: [FragmentStudyItem] = []
    @State private var index = 0
    @State private var showAnswer = false
    @State private var showHint = false
    @State private var remaining = 600
    @State private var sessionSeconds = 0
    @State private var sessionActive = false
    @State private var completed = false
    @State private var stats = FragmentDrillState()
    @State private var loaded = false

    private static let statsKey = "ios.fragment.drill.v1"
    private static let sessionSecondsLimit = 600

    private let ticker = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    private var availableKinds: [FragmentStudyKind] { mode.kinds }

    private var pool: [FragmentStudyItem] {
        let all = FragmentStudyBuilder.all().filter { mode.kinds.contains($0.kind) }
        guard let kindFilter else { return all }
        return all.filter { $0.kind == kindFilter }
    }

    private var current: FragmentStudyItem? {
        session.indices.contains(index) ? session[index] : nil
    }

    private var today: String { FragmentDay.key() }

    private var accuracyText: String {
        guard stats.answered > 0 else { return "—" }
        return "\(Int(Double(stats.right) / Double(stats.answered) * 100))%"
    }

    var body: some View {
        LSPage(no: "FR-01", en: "DICTATION",
               title: "听写与背诵",
               subtitle: "看中文想英文、挖空默写、语音朗读，三种都只占十分钟。",
               sideTop: sessionActive ? timeText : "今日 \(stats.answered) 题",
               sideBottom: "正确率 \(accuracyText)") {

            modeCard
            filterCard

            if let item = current {
                itemCard(item)
                actionCard(item)
            } else {
                EmptyStateView(icon: "ear.badge.waveform",
                               title: "还没有可刷的条目",
                               message: "换一个模式或科目；英语与古诗文来自随包词库，政史地要点已内置。")
                Button {
                    startSession()
                } label: {
                    Text("重新抽一组").frame(maxWidth: .infinity)
                }
                .buttonStyle(LSButtonStyle())
            }

            if completed {
                resultCard
            }

            statsCard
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
        .onDisappear {
            voice.stop()
            flushSession()
        }
        .onReceive(ticker) { _ in
            guard sessionActive else { return }
            if remaining > 0 {
                remaining -= 1
                sessionSeconds += 1
            } else {
                finishSession()
            }
        }
        .onChange(of: mode) { _, _ in
            kindFilter = nil
            startSession()
        }
        .onChange(of: kindFilter) { _, _ in
            startSession()
        }
    }

    // MARK: - 顶部

    private var modeCard: some View {
        DSCard {
            VStack(alignment: .leading, spacing: DS.Spacing.control) {
                LSCardHeader(kicker: "MODE / 模式", tag: mode.icon)
                LFSegmented(items: FragmentDictationMode.allCases,
                            title: { $0.rawValue },
                            selection: $mode)
                Text(modeHint)
                    .font(DS.Typography.small)
                    .foregroundStyle(DS.Palette.text4)
                    .lineSpacing(2)
            }
        }
    }

    private var modeHint: String {
        switch mode {
        case .cnToEn:
            return "先看中文释义，在心里拼出英文，再点「看答案」核对；不会就点「模糊 / 不会」，下次优先出现。"
        case .gapFill:
            return "题干里挖掉关键词，先默写再核对；古诗文按高考情景默写口径，标点不影响判定。"
        case .listen:
            return "点播放听一遍，再跟读一遍。英文走词表发音，中文走文言文 / 要点朗读，断网自动退回系统语音。"
        }
    }

    private var filterCard: some View {
        VStack(alignment: .leading, spacing: DS.Spacing.tight) {
            HStack {
                Text("内容")
                    .font(DS.Typography.label)
                    .foregroundStyle(DS.Palette.text4)
                Spacer()
                Text("\(pool.count) 条")
                    .font(DS.Typography.label)
                    .foregroundStyle(DS.Palette.text5)
            }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: DS.Spacing.tight) {
                    filterChip(title: "全部", value: nil)
                    ForEach(availableKinds) { kind in
                        filterChip(title: kind.rawValue, value: kind)
                    }
                }
            }
        }
    }

    private func filterChip(title: String, value: FragmentStudyKind?) -> some View {
        let active = kindFilter == value
        return Button {
            kindFilter = value
        } label: {
            Text(title)
                .font(DS.Typography.micro.weight(.medium))
                .foregroundStyle(active ? DS.Palette.text1 : DS.Palette.text4)
                .padding(.horizontal, DS.Spacing.sm)
                .padding(.vertical, DS.Spacing.tight)
                .background {
                    Rectangle().fill(active ? DS.Palette.accentSoft : DS.Palette.card3)
                }
                .overlay {
                    Rectangle().stroke(active ? DS.Palette.accent.opacity(0.5) : DS.Palette.separator,
                                       lineWidth: 1)
                }
        }
        .buttonStyle(.plain)
    }

    // MARK: - 条目

    private func itemCard(_ item: FragmentStudyItem) -> some View {
        DSCard {
            VStack(alignment: .leading, spacing: DS.Spacing.control) {
                HStack(spacing: DS.Spacing.tight) {
                    Chip(text: item.kind.rawValue, tint: DS.Palette.accent)
                    Spacer()
                    Text("\(index + 1)/\(session.count)")
                        .font(DS.Typography.label)
                        .foregroundStyle(DS.Palette.text4)
                    Text(timeText)
                        .font(DS.Typography.micro.monospaced().weight(.semibold))
                        .foregroundStyle(sessionActive ? DS.Palette.accent : DS.Palette.text4)
                }

                Text(promptText(item))
                    .font(DS.Typography.bodyStrong)
                    .foregroundStyle(DS.Palette.text1)
                    .lineSpacing(5)
                    .textSelection(.enabled)

                if showHint, !item.hint.isEmpty {
                    Text("提示：\(item.hint)")
                        .font(DS.Typography.small)
                        .foregroundStyle(DS.Palette.warning)
                        .lineSpacing(3)
                }

                if showAnswer || mode == .listen {
                    VStack(alignment: .leading, spacing: DS.Spacing.tight) {
                        Text(mode == .listen ? "朗读原文" : "参考答案")
                            .font(DS.Typography.label)
                            .tracking(1.2)
                            .foregroundStyle(DS.Palette.text4)
                        Text(answerText(item))
                            .font(DS.Typography.body)
                            .foregroundStyle(DS.Palette.text2)
                            .lineSpacing(5)
                            .textSelection(.enabled)
                    }
                    .padding(DS.Spacing.control)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(DS.Palette.card3.opacity(0.35))
                    .overlay(Rectangle().stroke(DS.Palette.separator, lineWidth: 1))
                }

                if !item.note.isEmpty, item.note != item.answer {
                    Text(item.note)
                        .font(DS.Typography.small)
                        .foregroundStyle(DS.Palette.text5)
                        .lineSpacing(2)
                }
            }
        }
    }

    private func promptText(_ item: FragmentStudyItem) -> String {
        switch mode {
        case .cnToEn:
            return item.prompt
        case .gapFill:
            return item.gapPrompt.isEmpty ? item.prompt : item.gapPrompt
        case .listen:
            return item.kind == .englishWord ? item.answer : item.gapPrompt
        }
    }

    private func answerText(_ item: FragmentStudyItem) -> String {
        mode == .listen ? item.audioText : item.answer
    }

    private func actionCard(_ item: FragmentStudyItem) -> some View {
        DSCard {
            VStack(spacing: DS.Spacing.sm) {
                HStack(spacing: DS.Spacing.sm) {
                    Button {
                        showHint.toggle()
                    } label: {
                        Text(showHint ? "收起提示" : "提示").frame(maxWidth: .infinity)
                    }
                    .buttonStyle(LSButtonStyle(kind: .ghost))

                    Button {
                        showAnswer.toggle()
                    } label: {
                        Text(showAnswer ? "收起答案" : "看答案").frame(maxWidth: .infinity)
                    }
                    .buttonStyle(LSButtonStyle(kind: .ghost))

                    Button {
                        speak(item)
                    } label: {
                        Label(voice.speaking ? "朗读中" : "朗读", systemImage: "speaker.wave.2")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(LSButtonStyle(kind: .ghost))
                }

                HStack(spacing: DS.Spacing.sm) {
                    gradeButton("会了", icon: "checkmark", tint: DS.Palette.success) {
                        grade(item, right: true)
                    }
                    gradeButton("模糊", icon: "questionmark", tint: DS.Palette.warning) {
                        grade(item, right: false)
                    }
                    gradeButton("不会", icon: "xmark", tint: DS.Palette.danger) {
                        grade(item, right: false)
                    }
                }
            }
        }
    }

    private func gradeButton(_ title: String, icon: String, tint: Color,
                             action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: icon)
                .font(DS.Typography.micro.weight(.semibold))
                .foregroundStyle(tint)
                .frame(maxWidth: .infinity)
                .padding(.vertical, DS.Spacing.control)
                .background(tint.opacity(0.10))
                .overlay(Rectangle().stroke(tint.opacity(0.35), lineWidth: 1))
        }
        .buttonStyle(.plain)
    }

    // MARK: - 完成与统计

    private var resultCard: some View {
        DSCard {
            VStack(alignment: .leading, spacing: DS.Spacing.sm) {
                LSCardHeader(kicker: "DONE / 本轮完成", tag: "\(session.count) 条")
                Text("这一轮用时 \(sessionSeconds / 60) 分 \(sessionSeconds % 60) 秒，答对 \(stats.right)/\(stats.answered)。卡住的条目下次会更早出现。")
                    .font(DS.Typography.small)
                    .foregroundStyle(DS.Palette.text3)
                    .lineSpacing(3)
                Button {
                    startSession()
                } label: {
                    Text("再抽一组").frame(maxWidth: .infinity)
                }
                .buttonStyle(LSButtonStyle())
            }
        }
    }

    private var statsCard: some View {
        DSCard {
            VStack(alignment: .leading, spacing: DS.Spacing.sm) {
                LSCardHeader(kicker: "TODAY / 今日", tag: "\(stats.sessions(on: today)) 轮")
                HStack(spacing: DS.Spacing.sm) {
                    statCell(value: "\(stats.answered)", label: "已答")
                    statCell(value: accuracyText, label: "正确率")
                    statCell(value: "\(stats.seconds(on: today) / 60) 分", label: "累计")
                }
                Text("记录只写本机主存档 `\(Self.statsKey)`；不保存录音，也不上传作答。")
                    .font(DS.Typography.small)
                    .foregroundStyle(DS.Palette.text5)
            }
        }
    }

    private func statCell(value: String, label: String) -> some View {
        VStack(alignment: .leading, spacing: DS.Spacing.xxs) {
            Text(value)
                .font(.system(size: 16, weight: .bold, design: .rounded))
                .foregroundStyle(DS.Palette.text1)
            Text(label)
                .font(DS.Typography.label)
                .foregroundStyle(DS.Palette.text4)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: - 逻辑

    private var timeText: String {
        String(format: "%02d:%02d", remaining / 60, remaining % 60)
    }

    private func loadIfNeeded() {
        guard !loaded else { return }
        loaded = true
        stats = LFStorage.value(FragmentDrillState.self, key: Self.statsKey, store: store)
            ?? FragmentDrillState()
        if stats.day != today {
            stats.day = today
            stats.answered = 0
            stats.right = 0
        }
        startSession()
    }

    private func startSession() {
        flushSession()
        let items = pool
        session = items.shuffled().prefix(14).map { $0 }
        index = 0
        showAnswer = false
        showHint = false
        remaining = Self.sessionSecondsLimit
        sessionSeconds = 0
        sessionActive = !session.isEmpty
        completed = session.isEmpty
        if mode == .listen {
            speakCurrent()
        }
    }

    private func grade(_ item: FragmentStudyItem, right: Bool) {
        if stats.day != today {
            stats.day = today
            stats.answered = 0
            stats.right = 0
        }
        stats.answered += 1
        if right {
            stats.right += 1
        } else {
            stats.stuck[item.id, default: 0] += 1
            if stats.stuck.count > 300 {
                var trimmed: [String: Int] = [:]
                for pair in stats.stuck.sorted(by: { $0.value > $1.value }).prefix(200) {
                    trimmed[pair.key] = pair.value
                }
                stats.stuck = trimmed
            }
        }
        saveStats()
        advance()
    }

    private func advance() {
        showAnswer = false
        showHint = false
        if index + 1 < session.count {
            index += 1
            if mode == .listen { speakCurrent() }
        } else {
            finishSession()
        }
    }

    private func finishSession() {
        guard sessionActive || sessionSeconds > 0 else {
            completed = session.isEmpty ? false : true
            return
        }
        sessionActive = false
        completed = true
        flushSession()
        voice.stop()
    }

    private func flushSession() {
        guard sessionSeconds > 0 else { return }
        stats.secondsByDay[today, default: 0] += sessionSeconds
        stats.sessionsByDay[today, default: 0] += 1
        let cutoff = VocabDate.days(-90, from: today)
        stats.secondsByDay = stats.secondsByDay.filter { $0.key >= cutoff }
        stats.sessionsByDay = stats.sessionsByDay.filter { $0.key >= cutoff }
        sessionSeconds = 0
        saveStats()
    }

    private func saveStats() {
        LFStorage.save(stats, key: Self.statsKey, store: store)
    }

    private func speak(_ item: FragmentStudyItem) {
        showAnswer = true
        voice.speak(item.audioText, language: item.language, style: item.style)
    }

    private func speakCurrent() {
        guard let item = current else { return }
        voice.speak(item.audioText, language: item.language, style: item.style)
    }
}