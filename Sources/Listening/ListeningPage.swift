import SwiftUI
import Combine
import UIKit

struct ListeningPage: View {
    var body: some View {
        ListeningPageContent()
    }
}

@MainActor
private struct ListeningPageContent: View {
    @EnvironmentObject private var local: LocalStore
    @EnvironmentObject private var sync: SyncEngine
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.openURL) private var openURL
    @StateObject private var listening = ListeningStore.shared
    @StateObject private var player = ListeningPlayer()
    @StateObject private var coach = PronunciationCoach()
    @StateObject private var offline = ListeningOfflineStore.shared

    @State private var bookID = "rjb1"
    @State private var materialIndex = 0
    @State private var visibleMaterialID = ""
    @State private var selectedSentence = 0
    @State private var slow = false
    @State private var showTranslation = false
    @State private var quizChoice: Int?
    @State private var quizResult: ListeningAnswerResult?
    @State private var wordSelection: ListeningWordSelection?
    @State private var repeatAnchor: Int?

    private let english = DS.Palette.subject("英语")

    private var material: ListeningMaterial? {
        listening.materials.indices.contains(materialIndex) ? listening.materials[materialIndex] : nil
    }

    private var sentences: [ListeningSentence] { material?.sentences ?? [] }
    private var currentSentence: ListeningSentence? {
        sentences.indices.contains(selectedSentence) ? sentences[selectedSentence] : sentences.first
    }

    var body: some View {
        interactionPage
    }

    private var timedPage: some View {
        selectionPage
            .onReceive(Timer.publish(every: 1, on: .main, in: .common).autoconnect()) { _ in
                Task { @MainActor in
                    guard scenePhase == .active else { return }
                    if player.playing {
                        listening.activeSecond()
                    } else if case .recording = coach.status {
                        listening.activeSecond()
                    }
                }
            }
            .onChange(of: listening.materials.map(\.id)) { _, ids in
                let visible = ids.firstIndex(of: visibleMaterialID)
                let savedID = listening.state.lastMaterialID
                let saved = savedID.isEmpty ? nil : ids.firstIndex(of: savedID)
                materialIndex = visible ?? saved ?? 0
            }
    }

    private var selectionPage: some View {
        trackedPage
            .onChange(of: player.currentIndex) { _, index in
                if sentences.indices.contains(index) { selectedSentence = index }
            }
            .onChange(of: material?.id) { _, id in
                guard let id else { return }
                visibleMaterialID = id
                listening.selectMaterial(id)
                resetForMaterial()
            }
    }

    private var interactionPage: some View {
        timedPage
            .onChange(of: selectedSentence) { _, _ in
                coach.prepare(for: currentSentence?.text ?? "")
            }
            .sheet(item: $wordSelection) { selection in
                ListeningWordSheet(selection: selection,
                                   onAdd: { listening.addWord(selection.token, sentence: selection.sentence) },
                                   onSpeak: {
                                       coach.cancel()
                                       player.stop()
                                       SpeechPlayer.shared.speak(selection.token.word, style: .word)
                                   })
            }
    }

    private var trackedPage: some View {
        lifecyclePage
            .onChange(of: scenePhase) { _, phase in
                // 后台继续播放（已开启 UIBackgroundModes audio）；只有彻底离开页面才停。
                guard phase != .active else { return }
                if phase == .background || coach.status != .preparing { coach.cancel() }
                listening.flushActivity()
            }
    }

    private var lifecyclePage: some View {
        basePage
            .onAppear {
                listening.prepare(store: local, sync: sync)
                bookID = listening.state.selectedBook
                let savedID = listening.state.lastMaterialID
                if !savedID.isEmpty,
                   let index = listening.materials.firstIndex(where: { $0.id == savedID }) {
                    materialIndex = index
                } else if let first = listening.materials.first {
                    materialIndex = 0
                    visibleMaterialID = first.id
                    listening.selectMaterial(first.id)
                    quizChoice = listening.state.answers[first.id]
                }
                coach.prepare(for: currentSentence?.text ?? "")
                player.onPassageFinished = { wholePassage in
                    guard wholePassage, !listening.state.lastMaterialID.isEmpty else { return }
                    listening.markHeard(listening.state.lastMaterialID)
                    showTranslation = true
                }
                Task { @MainActor in
                    if let endpoint = await sync.examEndpoint() {
                        SpeechPlayer.shared.configure(baseURL: endpoint.baseURL,
                                                       user: endpoint.user, token: endpoint.token)
                    }
                    await listening.load(book: bookID)
                }
            }
            .onDisappear {
                player.stop()
                coach.cancel()
                listening.flushActivity()
                Task { await listening.syncPending() }
            }
    }

    private var basePage: some View {
        LSPage(no: "21", en: "LISTENING", title: "英语精听",
               subtitle: "逐句听、点词查义，再跟读一遍。",
               sideTop: "10 MIN", sideBottom: "EN-US") {
            pageContent
        }
    }

    @ViewBuilder
    private var pageContent: some View {
        bookPicker
        dailyCard
        offlineCard

        if let material {
            materialSections(material)
        } else {
            emptyCard
        }

        if let error = listening.errorText {
            Text(error)
                .font(DS.Typography.small)
                .foregroundStyle(DS.Palette.warning)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    @ViewBuilder
    private func materialSections(_ item: ListeningMaterial) -> some View {
        materialCard(item)
        playbackCard(item)
        transcriptCard(item)
        translationCard(item)
        followCard(item)
        quizCard(item)
        nextButton(item)
    }

    private var bookPicker: some View {
        VStack(alignment: .leading, spacing: DS.Spacing.tight) {
            HStack {
                Text("教材")
                    .font(DS.Typography.label)
                    .foregroundStyle(DS.Palette.text4)
                Spacer()
                if listening.loading {
                    ProgressView().scaleEffect(0.65).tint(DS.Palette.text3)
                }
                Text(listening.sourceLabel)
                    .font(DS.Typography.small)
                    .foregroundStyle(DS.Palette.text4)
            }
            Picker("教材", selection: $bookID) {
                ForEach(listening.books) { book in
                    let count = listening.materialsCount(for: book.id)
                    Text("\(book.name) · \(count > 0 ? "\(count) 条" : "暂无素材")").tag(book.id)
                }
            }
            .pickerStyle(.menu)
            .tint(DS.Palette.text1)
            .padding(.horizontal, DS.Spacing.control)
            .frame(maxWidth: .infinity, minHeight: 42, alignment: .leading)
            .studyPanel(DS.Palette.card,radius:DS.Layout.tile)
            .onChange(of: bookID) { _, book in
                materialIndex = 0
                Task { await listening.load(book: book) }
            }
        }
    }

    private var dailyCard: some View {
        DSCard {
            VStack(alignment: .leading, spacing: DS.Spacing.control) {
                HStack(alignment: .firstTextBaseline) {
                    VStack(alignment: .leading, spacing: DS.Spacing.xxs) {
                        Text("今日精听")
                            .font(DS.Typography.cardTitle)
                            .foregroundStyle(DS.Palette.text1)
                        Text("只统计播放与跟读时间")
                            .font(DS.Typography.small)
                            .foregroundStyle(DS.Palette.text4)
                    }
                    Spacer()
                    Text(timeText(listening.todaySeconds))
                        .font(DS.Typography.numericSmall)
                        .foregroundStyle(english)
                    Text("/ 10:00")
                        .font(DS.Typography.label)
                        .foregroundStyle(DS.Palette.text4)
                }
                LSProgressBar(value: listening.todayProgress)
                HStack {
                    Text(listening.todaySeconds >= listening.targetSeconds ? "今天的目标已完成" : "还差 \(timeText(max(0, listening.targetSeconds - listening.todaySeconds)))")
                        .font(DS.Typography.small)
                        .foregroundStyle(DS.Palette.text3)
                    Spacer()
                    Text("连续 \(listening.streakDays) 天")
                        .font(DS.Typography.label)
                        .foregroundStyle(DS.Palette.text4)
                }
            }
        }
    }

    private func materialCard(_ item: ListeningMaterial) -> some View {
        DSCard {
            HStack(alignment: .top, spacing: DS.Spacing.control) {
                VStack(alignment: .leading, spacing: DS.Spacing.tight) {
                    Text(item.unit.uppercased())
                        .font(DS.Typography.label)
                        .tracking(1.1)
                        .foregroundStyle(english)
                        .fixedSize(horizontal: false, vertical: true)
                    Text("\(materialIndex + 1) / \(listening.materials.count)")
                        .font(DS.Typography.numericSmall)
                        .foregroundStyle(DS.Palette.text2)
                    Text("本册听过 \(listening.heardInBook) 条 · 累计 \(timeText(listening.totalSeconds))")
                        .font(DS.Typography.small)
                        .foregroundStyle(DS.Palette.text4)
                }
                Spacer()
                if item.heard {
                    Chip(text: "已听", tint: english)
                } else {
                    Chip(text: "未听", tint: DS.Palette.text3)
                }
            }
        }
    }

    private var offlineCard: some View {
        let packed = offline.isPacked(bookID)
        let total = ByteCountFormatter.string(fromByteCount: Int64(offline.totalBytes()), countStyle: .file)
        return DSCard {
            VStack(alignment: .leading, spacing: DS.Spacing.sm) {
                LSCardHeader(kicker: "OFFLINE / 离线精听", tag: packed ? offline.sizeText(bookID) : "未下载")
                Text("把当前教材的句子、释义、题目与答案存到本机；朗读由系统英语语音本机合成，飞行模式也能逐句播放。")
                    .font(DS.Typography.small)
                    .foregroundStyle(DS.Palette.text3)
                    .lineSpacing(2)
                HStack(spacing: DS.Spacing.sm) {
                    Button(packed ? "更新离线包" : "下载当前教材") {
                        offline.download(book: bookID, materials: listening.materials)
                    }
                    .buttonStyle(LSButtonStyle(kind: .ghost, compact: true))
                    .disabled(listening.materials.isEmpty)

                    if packed {
                        Button("删除离线包", role: .destructive) {
                            offline.delete(bookID)
                        }
                        .buttonStyle(LSButtonStyle(kind: .ghost, compact: true))
                    }
                    Spacer(minLength: 0)
                    Text("\(offline.sizes.count) 个包 · \(total)")
                        .font(DS.Typography.label)
                        .foregroundStyle(DS.Palette.text5)
                }
                if let error = offline.errorText {
                    Text(error)
                        .font(DS.Typography.small)
                        .foregroundStyle(DS.Palette.warning)
                }
            }
        }
    }

    private func playbackCard(_ item: ListeningMaterial) -> some View {
        DSCard(padding: DS.Layout.gutter) {
            VStack(spacing: DS.Spacing.md) {
                HStack {
                    Text(player.paused ? "已暂停" : (player.playing ? "正在播放" : "整段连播"))
                        .font(DS.Typography.label)
                        .foregroundStyle(player.playing ? english : DS.Palette.text4)
                    Spacer()
                    Text("\(min(player.currentIndex, sentences.count) + 1) / \(sentences.count) 句")
                        .font(DS.Typography.label)
                        .foregroundStyle(DS.Palette.text4)
                }
                LSProgressBar(value: player.progress)
                HStack(spacing: DS.Layout.section) {
                    controlButton(title: "上一句", icon: "backward.end") { moveSentence(-1) }
                    Button {
                        coach.cancel()
                        player.toggle(sentences: sentences.map(\.text),
                                      index: selectedSentence, continuous: true, slow: slow)
                    } label: {
                        Image(systemName: player.playing ? "pause.fill" : "play.fill")
                            .font(DS.Typography.display.weight(.semibold))
                            .foregroundStyle(DS.Palette.canvas)
                            .frame(width: 66, height: 66)
                            .background(Circle().fill(english))
                    }
                    .buttonStyle(.plain)
                    .disabled(sentences.isEmpty)
                    controlButton(title: "下一句", icon: "forward.end") { moveSentence(1) }
                }
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: DS.Spacing.sm) {
                    Menu {
                        ForEach([0.75, 1.0, 1.25, 1.5], id: \.self) { value in
                            Button(String(format: "%.2g×", value)) {
                                player.setSpeed(value)
                            }
                        }
                    } label: {
                        Label("倍速 \(player.speedText)", systemImage: "gauge.with.dots.needle.50percent")
                            .font(DS.Typography.small)
                            .foregroundStyle(DS.Palette.text3)
                            .padding(.horizontal, DS.Spacing.sm)
                            .padding(.vertical, DS.Spacing.tight)
                            .overlay(Rectangle().stroke(DS.Palette.separator, lineWidth: 1))
                    }
                    .buttonStyle(.plain)

                    Button {
                        if let anchor = repeatAnchor {
                            player.setRepeat(start: anchor, end: selectedSentence)
                            repeatAnchor = nil
                        } else {
                            repeatAnchor = selectedSentence
                            player.clearRepeat()
                        }
                    } label: {
                        Label(repeatAnchor == nil
                              ? (player.repeatRangeText ?? "A-B 复听")
                              : "A = \(repeatAnchor! + 1)，选 B",
                              systemImage: "repeat")
                            .font(DS.Typography.small)
                            .foregroundStyle(repeatAnchor != nil ? english : DS.Palette.text3)
                            .padding(.horizontal, DS.Spacing.sm)
                            .padding(.vertical, DS.Spacing.tight)
                            .overlay(Rectangle().stroke(repeatAnchor != nil ? english.opacity(0.45) : DS.Palette.separator,
                                                       lineWidth: 1))
                    }
                    .buttonStyle(.plain)

                    if player.repeatRangeText != nil {
                        Button {
                            player.clearRepeat()
                            repeatAnchor = nil
                        } label: {
                            Text("清除")
                                .font(DS.Typography.label)
                                .foregroundStyle(DS.Palette.text4)
                        }
                        .buttonStyle(.plain)
                    }

                    Menu {
                        Button("5 分钟") { player.startSleepTimer(minutes: 5) }
                        Button("10 分钟") { player.startSleepTimer(minutes: 10) }
                        Button("15 分钟") { player.startSleepTimer(minutes: 15) }
                        Button("30 分钟") { player.startSleepTimer(minutes: 30) }
                        Button("关闭定时") { player.cancelSleepTimer() }
                    } label: {
                        Label(player.sleepText ?? "睡眠", systemImage: "moon.zzz")
                            .font(DS.Typography.small)
                            .foregroundStyle(player.sleepText == nil ? DS.Palette.text3 : english)
                            .padding(.horizontal, DS.Spacing.sm)
                            .padding(.vertical, DS.Spacing.tight)
                            .overlay(Rectangle().stroke(DS.Palette.separator, lineWidth: 1))
                    }
                    .buttonStyle(.plain)

                    AirPlayRouteButton(tint: UIColor(DS.Palette.text3))
                        .frame(width: 30, height: 30)

                    Button {
                        coach.cancel()
                        player.stop()
                        player.speak(sentences: sentences.map(\.text), startingAt: selectedSentence,
                                     continuous: false, slow: slow)
                    } label: {
                        Label("重听本句", systemImage: "speaker.wave.2")
                            .font(DS.Typography.small)
                            .foregroundStyle(DS.Palette.text3)
                    }
                    .buttonStyle(.plain)
                    .disabled(currentSentence == nil)
                }
                }
                Text("锁屏和控制中心可暂停 / 上一句 / 下一句；后台播放已开启。")
                    .font(DS.Typography.label)
                    .foregroundStyle(DS.Palette.text5)
                if let failure = player.failure {
                    Text(failure)
                        .font(DS.Typography.small)
                        .foregroundStyle(DS.Palette.warning)
                }
            }
        }
    }

    private func transcriptCard(_ item: ListeningMaterial) -> some View {
        VStack(alignment: .leading, spacing: DS.Spacing.sm) {
            HStack {
                Text("句子轨道")
                    .font(DS.Typography.sectionTitle)
                    .foregroundStyle(DS.Palette.text2)
                Spacer()
                Text("点句子播放 · 点单词查义")
                    .font(DS.Typography.small)
                    .foregroundStyle(DS.Palette.text4)
            }
            ForEach(Array(sentences.enumerated()), id: \.offset) { index, sentence in
                ListeningSentenceRow(sentence: sentence,
                                     index: index,
                                     active: index == selectedSentence,
                                     accent: english) { wordIndex in
                    guard sentence.tokens.indices.contains(wordIndex) else { return }
                    wordSelection = ListeningWordSelection(token: sentence.tokens[wordIndex], sentence: sentence.text)
                } onPlay: {
                    coach.cancel()
                    player.stop()
                    selectedSentence = index
                    player.speak(sentences: sentences.map(\.text), startingAt: index,
                                 continuous: false, slow: slow)
                }
                .animation(.easeInOut(duration: 0.18), value: selectedSentence)
            }
        }
    }

    private func translationCard(_ item: ListeningMaterial) -> some View {
        DSCard {
            VStack(alignment: .leading, spacing: DS.Spacing.sm) {
                HStack {
                    Text("中文释义")
                        .font(DS.Typography.sectionTitle)
                        .foregroundStyle(DS.Palette.text2)
                    Spacer()
                    Button {
                        showTranslation.toggle()
                    } label: {
                        Text(showTranslation ? "收起" : "听完再展开")
                            .font(DS.Typography.small)
                            .foregroundStyle(english)
                    }
                    .buttonStyle(.plain)
                }
                if showTranslation {
                    Text(item.zh)
                        .font(DS.Typography.body)
                        .foregroundStyle(DS.Palette.text3)
                        .lineSpacing(5)
                        .fixedSize(horizontal: false, vertical: true)
                        .transition(.opacity)
                } else {
                    Text("先凭听力理解，读完一遍再对照中文。")
                        .font(DS.Typography.small)
                        .foregroundStyle(DS.Palette.text4)
                }
            }
        }
    }

    private func followCard(_ item: ListeningMaterial) -> some View {
        DSCard {
            VStack(alignment: .leading, spacing: DS.Spacing.control) {
                HStack {
                    Text("跟读当前句")
                        .font(DS.Typography.sectionTitle)
                        .foregroundStyle(DS.Palette.text2)
                    Spacer()
                    Text("第 \(min(selectedSentence + 1, sentences.count)) 句")
                        .font(DS.Typography.label)
                        .foregroundStyle(DS.Palette.text4)
                }
                Text(currentSentence?.text ?? "")
                    .font(.system(size: 13, design: .serif))
                    .foregroundStyle(DS.Palette.text3)
                    .lineSpacing(4)
                    .fixedSize(horizontal: false, vertical: true)
                followStatus
            }
        }
    }

    @ViewBuilder
    private var followStatus: some View {
        switch coach.status {
        case .idle:
            Text("读完点停止；识别优先在这台设备上完成，录音不会上传。")
                .font(DS.Typography.small)
                .foregroundStyle(DS.Palette.text4)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: DS.Spacing.sm) {
                Button {
                    player.stop()
                    coach.start()
                } label: {
                    Label("开始跟读", systemImage: "mic.fill")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(LSButtonStyle(kind: .primary))
                .disabled(currentSentence == nil)
                if coach.recordingURL != nil {
                    Button { coach.playMine() } label: {
                        Image(systemName: "waveform")
                    }
                    .buttonStyle(LSButtonStyle(kind: .ghost))
                }
            }
        case .preparing:
            HStack(spacing: DS.Spacing.sm) {
                ProgressView().scaleEffect(0.7).tint(english)
                Text("正在准备麦克风与语音识别…")
                    .font(DS.Typography.small)
                    .foregroundStyle(DS.Palette.text3)
            }
        case .recording:
            HStack(spacing: DS.Spacing.sm) {
                Circle().fill(DS.Palette.danger).frame(width: 8, height: 8)
                Text("正在录音，读完后停止")
                    .font(DS.Typography.small)
                    .foregroundStyle(DS.Palette.text3)
            }
            Button { coach.stop() } label: {
                Label("停止并判定", systemImage: "stop.fill").frame(maxWidth: .infinity)
            }
            .buttonStyle(LSButtonStyle(kind: .danger))
        case .recognizing:
            HStack(spacing: DS.Spacing.sm) {
                ProgressView().scaleEffect(0.7).tint(english)
                Text("正在识别你读的句子…")
                    .font(DS.Typography.small)
                    .foregroundStyle(DS.Palette.text3)
            }
        case .done(let verdict, let spoken):
            HStack(spacing: DS.Spacing.sm) {
                Chip(text: verdict.rawValue, tint: verdictColor(verdict))
                Text(spoken)
                    .font(DS.Typography.small)
                    .foregroundStyle(DS.Palette.text3)
                    .lineLimit(3)
            }
            Text(coach.usedOnDevice ? "本次使用设备端识别" : "本次使用联网识别")
                .font(DS.Typography.small)
                .foregroundStyle(DS.Palette.text4)
            HStack(spacing: DS.Spacing.sm) {
                Button {
                    player.stop()
                    player.speak(sentences: sentences.map(\.text), startingAt: selectedSentence,
                                 continuous: false, slow: true)
                } label: {
                    Label("听标准音", systemImage: "speaker.wave.2")
                }
                .buttonStyle(LSButtonStyle(kind: .ghost))
                Button { coach.retry() } label: {
                    Label("再读一次", systemImage: "arrow.clockwise")
                }
                .buttonStyle(LSButtonStyle(kind: .ghost))
                if coach.recordingURL != nil {
                    Button { coach.playMine() } label: {
                        Label("听我的", systemImage: "waveform")
                    }
                    .buttonStyle(LSButtonStyle(kind: .ghost))
                }
            }
        case .failed(let message):
            Text(message)
                .font(DS.Typography.small)
                .foregroundStyle(DS.Palette.warning)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: DS.Spacing.sm) {
                Button { coach.retry() } label: {
                    Label("再试一次", systemImage: "arrow.clockwise")
                }
                .buttonStyle(LSButtonStyle(kind: .ghost))
                Button {
                    if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                } label: {
                    Label("去设置", systemImage: "gear")
                }
                .buttonStyle(LSButtonStyle(kind: .ghost))
            }
        }
    }

    private func quizCard(_ item: ListeningMaterial) -> some View {
        DSCard {
            VStack(alignment: .leading, spacing: DS.Spacing.control) {
                HStack {
                    Text("听后检测")
                        .font(DS.Typography.sectionTitle)
                        .foregroundStyle(DS.Palette.text2)
                    Spacer()
                    if item.answered { Chip(text: "已作答", tint: DS.Palette.text3) }
                }
                if !item.q.isEmpty {
                    Text(item.q)
                        .font(DS.Typography.body)
                        .foregroundStyle(DS.Palette.text2)
                        .lineSpacing(4)
                        .fixedSize(horizontal: false, vertical: true)
                }
                ForEach(Array(item.opts.enumerated()), id: \.offset) { index, option in
                    Button {
                        guard quizChoice == nil, !listening.answering else { return }
                        quizChoice = index
                        Task {
                            quizResult = await listening.answer(item, choice: index)
                            if quizResult?.correct == true { showTranslation = true }
                        }
                    } label: {
                        HStack(alignment: .top, spacing: DS.Spacing.sm) {
                            Text(String(UnicodeScalar(65 + index)!))
                                .font(DS.Typography.label)
                                .foregroundStyle(optionColor(index, item))
                                .frame(width: 17)
                            Text(option)
                                .font(DS.Typography.body)
                                .foregroundStyle(DS.Palette.text2)
                                .fixedSize(horizontal: false, vertical: true)
                            Spacer(minLength: 0)
                        }
                        .padding(DS.Spacing.control)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(optionBackground(index, item))
                        .overlay(Rectangle().stroke(optionBorder(index, item), lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                    .disabled(quizChoice != nil || listening.answering)
                }
                if quizChoice != nil {
                    let correctness = quizResult?.correct ?? item.lastCorrect
                    let answer = item.ans ?? quizResult?.ans
                    if let correctness {
                        HStack(spacing: DS.Spacing.sm) {
                            Image(systemName: correctness ? "checkmark.circle.fill" : "xmark.circle.fill")
                                .foregroundStyle(correctness ? DS.Palette.success : DS.Palette.danger)
                            if correctness {
                                Text("理解正确")
                                    .font(DS.Typography.small)
                                    .foregroundStyle(DS.Palette.success)
                            } else if let answer {
                                Text("再听一遍：正确答案是 \(letter(answer))")
                                    .font(DS.Typography.small)
                                    .foregroundStyle(DS.Palette.warning)
                            } else {
                                Text("这道题还没同步到答案，联网后会补上判定。")
                                    .font(DS.Typography.small)
                                    .foregroundStyle(DS.Palette.warning)
                            }
                        }
                    } else {
                        Text("作答已保存在本机，联网补报后显示判定。")
                            .font(DS.Typography.small)
                            .foregroundStyle(DS.Palette.text4)
                    }
                }
            }
        }
    }

    private func nextButton(_ item: ListeningMaterial) -> some View {
        Button {
            advance()
        } label: {
            HStack {
                Text(materialIndex + 1 >= listening.materials.count ? "回到第一条" : "下一条")
                Spacer()
                Image(systemName: "arrow.right")
            }
            .font(DS.Typography.bodyStrong)
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(LSButtonStyle(kind: .ghost))
    }

    private var emptyCard: some View {
        DSCard {
            EmptyStateView(icon: "headphones",
                           title: "这套教材还没有素材",
                           message: "目前随包提供人教版 7 册、每册 10 条。切换教材即可开始。")
        }
    }

    private func controlButton(title: String, icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: DS.Spacing.xs) {
                Image(systemName: icon).font(DS.Typography.reading.weight(.medium))
                Text(title).font(DS.Typography.small)
            }
            .foregroundStyle(DS.Palette.text3)
            .frame(width: 62, height: 48)
        }
        .buttonStyle(.plain)
        .disabled(sentences.isEmpty)
    }

    private func moveSentence(_ delta: Int) {
        guard !sentences.isEmpty else { return }
        coach.cancel()
        player.stop()
        selectedSentence = max(0, min(sentences.count - 1, selectedSentence + delta))
    }

    private func advance() {
        guard !listening.materials.isEmpty else { return }
        coach.cancel()
        player.stop()
        materialIndex = (materialIndex + 1) % listening.materials.count
    }

    private func resetForMaterial() {
        player.stop()
        selectedSentence = 0
        showTranslation = false
        quizResult = nil
        repeatAnchor = nil
        player.clearRepeat()
        if let item = material {
            player.updateNowPlaying(title: item.unit.isEmpty ? "英语精听" : item.unit,
                                   artist: "\(bookID.uppercased()) · 学习助手")
        }
        if let id = material?.id { quizChoice = listening.state.answers[id] }
        else { quizChoice = nil }
        coach.prepare(for: currentSentence?.text ?? "")
    }

    private func optionBackground(_ index: Int, _ item: ListeningMaterial) -> Color {
        guard let choice = quizChoice, item.answered else { return DS.Palette.card3 }
        let answer = item.ans ?? quizResult?.ans
        guard let answer else { return choice == index ? DS.Palette.warning.opacity(0.08) : DS.Palette.card3 }
        if answer == index { return DS.Palette.success.opacity(0.12) }
        if choice == index { return DS.Palette.danger.opacity(0.12) }
        return DS.Palette.card3.opacity(0.55)
    }

    private func optionBorder(_ index: Int, _ item: ListeningMaterial) -> Color {
        guard let choice = quizChoice, item.answered else { return DS.Palette.separator }
        let answer = item.ans ?? quizResult?.ans
        guard let answer else { return choice == index ? DS.Palette.warning.opacity(0.4) : DS.Palette.separator }
        if answer == index { return DS.Palette.success.opacity(0.55) }
        if choice == index { return DS.Palette.danger.opacity(0.55) }
        return DS.Palette.separator
    }

    private func optionColor(_ index: Int, _ item: ListeningMaterial) -> Color {
        guard let choice = quizChoice, item.answered else { return DS.Palette.text4 }
        let answer = item.ans ?? quizResult?.ans
        guard let answer else { return choice == index ? DS.Palette.warning : DS.Palette.text4 }
        if answer == index { return DS.Palette.success }
        if choice == index { return DS.Palette.danger }
        return DS.Palette.text4
    }

    private func verdictColor(_ verdict: PronunciationCoach.Verdict) -> Color {
        switch verdict {
        case .correct: return DS.Palette.success
        case .close: return DS.Palette.warning
        case .retry: return DS.Palette.danger
        }
    }

    private func letter(_ index: Int) -> String {
        index >= 0 && index < 26 ? String(UnicodeScalar(65 + index)!) : String(index + 1)
    }

    private func timeText(_ seconds: Int) -> String {
        String(format: "%d:%02d", max(0, seconds) / 60, max(0, seconds) % 60)
    }
}

// MARK: - 句子轨道

private struct ListeningSentenceRow: View {
    let sentence: ListeningSentence
    let index: Int
    let active: Bool
    let accent: Color
    let onWord: (Int) -> Void
    let onPlay: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: DS.Spacing.control) {
            Button(action: onPlay) {
                Text(String(format: "%02d", index + 1))
                    .font(DS.Typography.label)
                    .foregroundStyle(active ? accent : DS.Palette.text4)
                    .frame(width: 25, height: 25)
                    .overlay(Rectangle().stroke(active ? accent.opacity(0.45) : DS.Palette.separator, lineWidth: 1))
            }
            .buttonStyle(.plain)

            Text(attributedText)
                .font(.system(size: active ? 21 : 14.5,
                              weight: active ? .medium : .regular,
                              design: active ? .serif : nil))
                .foregroundStyle(active ? DS.Palette.text1 : DS.Palette.text3)
                .lineSpacing(active ? 7 : 4)
                .fixedSize(horizontal: false, vertical: true)
                .environment(\.openURL, OpenURLAction { url in
                    if let index = wordIndex(from: url) { onWord(index) }
                    return .handled
                })
            Spacer(minLength: 0)
        }
        .padding(.horizontal, active ? 12 : 7)
        .padding(.vertical, active ? 15 : 11)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
            ZStack {
                CutCornerShape(cut: DS.Radius.cutSmall).fill(active ? DS.Palette.card3 : Color.clear)
                Rectangle()
                    .fill(accent)
                    .frame(width: active ? 3 : 0)
                    .opacity(active ? 1 : 0)
            }
        }
        .overlay {
            CutCornerShape(cut: DS.Radius.cutSmall)
                .stroke(active ? accent.opacity(0.25) : DS.Palette.separator, lineWidth: 1)
        }
        .clipShape(CutCornerShape(cut: DS.Radius.cutSmall))
    }

    private var attributedText: AttributedString {
        var result = AttributedString()
        for (index, token) in sentence.tokens.enumerated() {
            result.append(AttributedString(token.prefix))
            var word = AttributedString(token.word)
            word.link = URL(string: "studyhelper://word/\(index)")
            result.append(word)
            result.append(AttributedString(token.suffix))
        }
        return result
    }

    private func wordIndex(from url: URL) -> Int? {
        guard url.scheme == "studyhelper", url.host == "word" else { return nil }
        return Int(url.lastPathComponent)
    }
}

// MARK: - 点词详情

private struct ListeningWordSelection: Identifiable {
    let id = UUID()
    let token: ListeningWordToken
    let sentence: String
}

private struct ListeningWordSheet: View {
    @Environment(\.dismiss) private var dismiss
    @State private var message = ""
    let selection: ListeningWordSelection
    let onAdd: () -> Bool
    let onSpeak: () -> Void

    private var known: VocabWord? {
        VocabLibrary.group(VocabLibrary.groupKey(for: selection.token.key))
            .first { $0.id.lowercased() == selection.token.key || $0.word.lowercased() == selection.token.key }
    }

    var body: some View {
        LSPage(no: "W", en: "WORD", title: selection.token.word,
               subtitle: "来自当前精听句子", sideTop: "EN", sideBottom: "SHORT LIST") {
            DSCard {
                VStack(alignment: .leading, spacing: DS.Spacing.md) {
                    if let known {
                        if !known.phonetic.isEmpty {
                            Text(known.phonetic)
                                .font(.system(size: 17, design: .serif))
                                .foregroundStyle(DS.Palette.brass)
                        }
                        HStack(spacing: DS.Spacing.sm) {
                            if !known.pos.isEmpty { Chip(text: known.pos, tint: DS.Palette.cold) }
                            Text(known.cn)
                                .font(DS.Typography.body)
                                .foregroundStyle(DS.Palette.text2)
                        }
                        ForEach(known.examples, id: \.self) { example in
                            Text(example)
                                .font(.system(size: 13, design: .serif))
                                .foregroundStyle(DS.Palette.text3)
                                .lineSpacing(4)
                        }
                    } else {
                        Text("内置词库暂无这个词的完整释义。仍可加入短期词表，之后再补充中文与音标。")
                            .font(DS.Typography.body)
                            .foregroundStyle(DS.Palette.text3)
                            .lineSpacing(4)
                    }
                    Rectangle().fill(DS.Palette.separator).frame(height: 1)
                    Text("原句")
                        .font(DS.Typography.label)
                        .foregroundStyle(DS.Palette.text4)
                    Text(selection.sentence)
                        .font(.system(size: 15, design: .serif))
                        .foregroundStyle(DS.Palette.text2)
                        .lineSpacing(5)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            HStack(spacing: DS.Spacing.sm) {
                Button(action: onSpeak) {
                    Label("听发音", systemImage: "speaker.wave.2")
                }
                .buttonStyle(LSButtonStyle(kind: .ghost))
                Button {
                    message = onAdd() ? "已加入短期词表" : "这个词已经在短期词表里"
                } label: {
                    Label("加入短期词表", systemImage: "text.badge.plus")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(LSButtonStyle(kind: .primary))
            }
            if !message.isEmpty {
                Text(message)
                    .font(DS.Typography.small)
                    .foregroundStyle(DS.Palette.success)
            }
            Text("短期词表随主存档同步，不会改动完整高考词库。")
                .font(DS.Typography.small)
                .foregroundStyle(DS.Palette.text4)
            Button { dismiss() } label: {
                Text("继续精听").frame(maxWidth: .infinity)
            }
            .buttonStyle(LSButtonStyle(kind: .ghost))
        }
    }
}
