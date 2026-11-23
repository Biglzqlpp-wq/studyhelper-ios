import SwiftUI

// MARK: - 09 每日问卷

struct SurveyPage: View {
    @State private var selected: Int = 1
    @State private var note: String = ""

    private let options = [
        "睡眠不足，注意力涣散",
        "任务排太满，一直赶进度",
        "某科卡住，情绪受影响",
        "状态不错，按计划推进"
    ]

    var body: some View {
        LSPage(no: "09", en: "SURVEY", title: "每日问卷",
               subtitle: "一分钟，把今天收个尾。",
               sideTop: "02 / 05", sideBottom: "2 分钟") {

            HStack(spacing: 4) {
                ForEach(0..<5, id: \.self) { i in
                    Rectangle()
                        .fill(i < 2 ? DS.Palette.accent : Color.white.opacity(0.09))
                        .frame(height: 2)
                        .shadow(color: i < 2 ? DS.Palette.accent.opacity(0.5) : .clear, radius: 4)
                }
            }

            DSCard {
                VStack(alignment: .leading, spacing: 11) {
                    LSCardHeader(kicker: "QUESTION 02 / 单选题")
                    Text("今天最影响你状态的是？")
                        .font(.system(size: 15, weight: .bold))
                        .foregroundStyle(DS.Palette.text1)
                    Text("如实选就好，结果只用于生成明天的计划建议。")
                        .font(DS.Typography.small)
                        .foregroundStyle(DS.Palette.text5)

                    ForEach(options.indices, id: \.self) { i in
                        Button {
                            withAnimation(.easeOut(duration: 0.18)) { selected = i }
                        } label: {
                            HStack(spacing: 9) {
                                ZStack {
                                    Rectangle()
                                        .fill(selected == i ? DS.Palette.accent : .clear)
                                        .overlay(Rectangle().stroke(
                                            selected == i ? DS.Palette.accent : DS.Palette.hairline,
                                            lineWidth: 1))
                                    if selected == i {
                                        Image(systemName: "checkmark")
                                            .font(.system(size: 7, weight: .bold))
                                            .foregroundStyle(.white)
                                    }
                                }
                                .frame(width: 14, height: 14)

                                Text(options[i])
                                    .font(DS.Typography.body)
                                    .foregroundStyle(selected == i ? DS.Palette.text1 : DS.Palette.text2)
                                Spacer()
                            }
                            .padding(11)
                            .background(selected == i ? DS.Palette.accentSoft : Color.white.opacity(0.015))
                            .overlay {
                                Rectangle().stroke(selected == i ? DS.Palette.accent : DS.Palette.separator,
                                                   lineWidth: 1)
                            }
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            DSCard {
                VStack(alignment: .leading, spacing: 9) {
                    LSCardHeader(kicker: "补充说明 / 选填")
                    ZStack(alignment: .topLeading) {
                        if note.isEmpty {
                            Text("例：数学导数部分还是不稳，明天想先做基础题。")
                                .font(DS.Typography.small)
                                .foregroundStyle(DS.Palette.text5)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 12)
                        }
                        TextEditor(text: $note)
                            .font(DS.Typography.body)
                            .foregroundStyle(DS.Palette.text2)
                            .scrollContentBackground(.hidden)
                            .frame(height: 66)
                            .padding(6)
                    }
                    .background(DS.Palette.card3.opacity(0.5))
                    .overlay(Rectangle().stroke(DS.Palette.accent.opacity(0.5), lineWidth: 1))

                    HStack {
                        Text("已输入 \(note.count) 字")
                        Spacer()
                        Text("最多 200 字")
                    }
                    .font(DS.Typography.label)
                    .foregroundStyle(DS.Palette.text5)
                }
            }

            HStack(spacing: 8) {
                Button {
                    // 上一题：原型阶段仅演示
                } label: {
                    Text("上一题").frame(maxWidth: .infinity)
                }
                .buttonStyle(LSButtonStyle(kind: .ghost))

                Button {
                    // 下一题：原型阶段仅演示
                } label: {
                    Text("下一题 NEXT · 03").frame(maxWidth: .infinity)
                }
                .buttonStyle(LSButtonStyle())
            }
        }
    }
}

// MARK: - 05 错题本

struct MistakeBookPage: View {
    @State private var filter = 1

    var body: some View {
        LSPage(no: "05", en: "MISTAKE", title: "错题本",
               subtitle: "错因比答案重要。先归类，再重做。",
               sideTop: "TO REVIEW", sideBottom: "12") {

            HStack(spacing: 6) {
                filterChip("全部 41", 0)
                filterChip("未掌握 12", 1)
                filterChip("已重做 21", 2)
                filterChip("已归档 8", 3)
            }

            LSStatStrip(items: [
                .init(value: "9", label: "本周新增", hot: true),
                .init(value: "21", label: "已消灭"),
                .init(value: "12", label: "待复习")
            ])

            LSSection(index: "01", title: "数学", trailing: "03")

            mistakeCard(subject: "数学",
                        title: "已知 f(x)=x³−3x，求极值点与单调区间",
                        reason: "求导后未讨论定义域端点，直接写了单调递增。",
                        tag: "计算失误", date: "11-20", done: false)
            mistakeCard(subject: "数学",
                        title: "数列 aₙ 满足 a₁=2，aₙ₊₁=2aₙ+1，求通项",
                        reason: "未识别为等比数列平移，尝试硬算前四项。",
                        tag: "思路缺失", date: "11-19", done: false)
            mistakeCard(subject: "数学",
                        title: "三角函数化简：sin²x + cos²x 的最值",
                        reason: "重做正确，已从待复习移出。",
                        tag: "已重做", date: "11-17", done: true)

            LSSection(index: "02", title: "物理", trailing: "02")

            mistakeCard(subject: "物理",
                        title: "带电粒子在匀强电场中的偏转距离",
                        reason: "把类平抛当成圆周运动，漏掉竖直方向初速度为零。",
                        tag: "模型混淆", date: "11-18", done: false)

            EmptyStateView(icon: "checkmark.seal",
                           title: "地理暂无未掌握错题",
                           message: "该科目最近 14 天没有新增错题记录。")
        }
    }

    private func filterChip(_ title: String, _ index: Int) -> some View {
        Button {
            withAnimation(.easeOut(duration: 0.18)) { filter = index }
        } label: {
            Text(title)
                .font(DS.Typography.label)
                .tracking(0.6)
                .foregroundStyle(filter == index ? .white : DS.Palette.text3)
                .padding(.horizontal, 7)
                .padding(.vertical, 5)
                .background(filter == index ? DS.Palette.accentSoft : .clear)
                .overlay {
                    Rectangle().stroke(filter == index ? DS.Palette.accent : DS.Palette.separator,
                                       lineWidth: 1)
                }
        }
        .buttonStyle(.plain)
    }

    private func mistakeCard(subject: String, title: String, reason: String,
                             tag: String, date: String, done: Bool) -> some View {
        DSCard(padding: 12) {
            VStack(alignment: .leading, spacing: 7) {
                Text(title)
                    .font(DS.Typography.body)
                    .foregroundStyle(done ? DS.Palette.text4 : DS.Palette.text1)
                    .lineLimit(2)
                HStack(spacing: 5) {
                    Chip(text: subject, tint: DS.Palette.subject(subject))
                    Chip(text: tag, tint: done ? DS.Palette.text4 : DS.Palette.warning)
                    Chip(text: date)
                }
                Text("错因：" + reason)
                    .font(DS.Typography.small)
                    .foregroundStyle(DS.Palette.text4)
                    .lineLimit(2)
                if !done {
                    HStack(spacing: 7) {
                        Button {
                            // 重做：原型阶段仅演示
                        } label: {
                            Text("重做")
                        }
                        .buttonStyle(LSButtonStyle(compact: true))
                        Button {
                            // 查看解析：原型阶段仅演示
                        } label: {
                            Text("查看解析")
                        }
                        .buttonStyle(LSButtonStyle(kind: .ghost, compact: true))
                    }
                }
            }
        }
        .overlay(alignment: .leading) {
            Rectangle()
                .fill(done ? DS.Palette.text5 : DS.Palette.accent)
                .frame(width: 2)
        }
        .opacity(done ? 0.68 : 1)
    }
}

// MARK: - 06 英语默写

struct DictationPage: View {
    var body: some View {
        LSPage(no: "06", en: "DICT", title: "英语默写",
               subtitle: "先过易错词，再开始整单元听写。",
               sideTop: "UNIT 05", sideBottom: "32 词") {

            DSCard {
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 8) {
                        LSCardHeader(kicker: "UNIT 05 / 词汇表")
                        Text("Great Scientists")
                            .font(.system(size: 16, weight: .bold))
                            .foregroundStyle(DS.Palette.text1)
                    }
                    Spacer()
                    LSTag(text: "24 / 32")
                }
                VStack(spacing: 6) {
                    LSProgressBar(value: 0.75)
                    LSProgressMeta(left: "已掌握 24 · 待复习 5 · 易错 3", right: "75%")
                }
                .padding(.top, 10)
            }

            LSSection(index: "01", title: "易错词", trailing: "置顶")

            DSCard(padding: 12) {
                VStack(spacing: 0) {
                    wordRow("characteristic", "n. 特征；adj. 典型的", "易错 ×3", DS.Palette.accent)
                    wordRow("conclude", "v. 得出结论；推断", "易错 ×2", DS.Palette.accent)
                    wordRow("analysis", "n. 分析（复数 analyses）", "易错 ×2", DS.Palette.accent)
                }
            }

            LSSection(index: "02", title: "全部词条", trailing: "32")

            DSCard(padding: 12) {
                VStack(spacing: 0) {
                    wordRow("defeat", "v. 打败；n. 失败", "已掌握", DS.Palette.success)
                    wordRow("attend", "v. 出席；照料", "已掌握", DS.Palette.success)
                    wordRow("expose", "v. 暴露；使接触", "待复习", DS.Palette.warning)
                    wordRow("suspect", "v. 怀疑；n. 嫌疑人", "待复习", DS.Palette.warning)
                    wordRow("blame", "v. 责备；n. 责任", "已掌握", DS.Palette.success)
                }
            }

            Button {
                // 听写：原型阶段仅演示
            } label: {
                Text("开始听写 START · 32 词").frame(maxWidth: .infinity)
            }
            .buttonStyle(LSButtonStyle())
        }
    }

    private func wordRow(_ word: String, _ meaning: String, _ state: String, _ tint: Color) -> some View {
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 4) {
                Text(word)
                    .font(.system(size: 12, weight: .medium, design: .monospaced))
                    .foregroundStyle(DS.Palette.text1)
                Text(meaning)
                    .font(DS.Typography.small)
                    .foregroundStyle(DS.Palette.text4)
            }
            Spacer()
            Chip(text: state, tint: tint)
        }
        .padding(.vertical, 9)
        .overlay(alignment: .bottom) {
            Rectangle().fill(DS.Palette.separator).frame(height: 1)
        }
    }
}

// MARK: - 07 单元讲评

struct UnitReviewPage: View {
    var body: some View {
        LSPage(no: "07", en: "UNIT", title: "单元讲评",
               subtitle: "按单元回看：讲了什么，还差什么。",
               sideTop: "GEO · B3", sideBottom: "9.2 进行中") {

            HStack(spacing: 6) {
                Chip(text: "地理", tint: DS.Palette.accent)
                Chip(text: "物理")
                Chip(text: "化学")
            }

            LSSection(index: "01", title: "必修三", trailing: "03 单元")

            DSCard(padding: 12) {
                VStack(spacing: 0) {
                    unitRow("9.1 电场 电场强度", "已讲评", 0.82, true, false)
                    unitRow("9.2 电场 电场线", "进行中", 0.61, false, true)
                    unitRow("9.3 电势 电势差", "未开始", 0, false, false, locked: true)
                }
            }

            LSSection(index: "02", title: "9.2 知识点", trailing: "04")

            DSCard {
                VStack(spacing: 0) {
                    LSCardHeader(kicker: "KNOWLEDGE POINTS", tag: "掌握度")
                        .padding(.bottom, 12)
                    knowledgeBar("电场线的画法", 0.78, DS.Palette.cold)
                    knowledgeBar("匀强电场的判定", 0.64, DS.Palette.cold)
                    knowledgeBar("点电荷场强叠加", 0.41, DS.Palette.rust)
                    knowledgeBar("电场线与轨迹的关系", 0.22, DS.Palette.rust)
                }
                HStack(spacing: 6) {
                    LSTag(text: "重点")
                    LSTag(text: "易错", tone: .rust)
                    LSTag(text: "已讲", tone: .cold)
                }
                .padding(.top, 12)
            }

            DSCard {
                VStack(alignment: .leading, spacing: 7) {
                    Text("TEACHER NOTE / 讲评备注")
                        .font(DS.Typography.label)
                        .tracking(1.6)
                        .foregroundStyle(DS.Palette.text4)
                    Text("电场线不是运动轨迹。下一轮先做 3 道「轨迹判断」再回到叠加计算。")
                        .font(DS.Typography.small)
                        .foregroundStyle(DS.Palette.text3)
                        .lineSpacing(3)
                }
            }
        }
    }

    private func unitRow(_ title: String, _ state: String, _ progress: Double,
                         _ done: Bool, _ active: Bool, locked: Bool = false) -> some View {
        HStack(spacing: 9) {
            LSTaskTick(state: done ? .done : (active ? .running : .locked))
            VStack(alignment: .leading, spacing: 6) {
                Text(title)
                    .font(DS.Typography.body)
                    .foregroundStyle(locked ? DS.Palette.text4 : DS.Palette.text1)
                HStack(spacing: 6) {
                    Chip(text: state, tint: done ? DS.Palette.success : (active ? DS.Palette.accent : DS.Palette.text4))
                    if progress > 0 {
                        Text("\(Int(progress * 100))%")
                            .font(DS.Typography.label)
                            .foregroundStyle(DS.Palette.text4)
                    }
                }
            }
            Spacer()
            if active {
                Text("›").font(.system(size: 13)).foregroundStyle(DS.Palette.text5)
            }
        }
        .padding(.vertical, 9)
        .opacity(locked ? 0.5 : 1)
        .overlay(alignment: .bottom) {
            Rectangle().fill(DS.Palette.separator).frame(height: 1)
        }
    }

    private func knowledgeBar(_ title: String, _ progress: Double, _ tint: Color) -> some View {
        VStack(spacing: 5) {
            HStack {
                Text(title)
                    .font(DS.Typography.small)
                    .foregroundStyle(DS.Palette.text2)
                Spacer()
                Text("\(Int(progress * 100))%")
                    .font(DS.Typography.label)
                    .foregroundStyle(DS.Palette.text4)
            }
            LSProgressBar(value: progress, tint: tint)
        }
        .padding(.bottom, 10)
    }
}

// MARK: - 11 问 AI

struct AskAIPage: View {
    @EnvironmentObject private var sync: SyncEngine
    @State private var draft = ""
    @State private var messages: [AIChatMessage] = []
    @State private var model = "deepseek-flash"
    @State private var streaming = false
    @State private var thinking = false
    @State private var errorText: String?
    @State private var job: Task<Void, Never>?

    private let starters = [
        "导数压轴题第二问怎么起手？",
        "帮我把今天的错题排个优先级",
        "英语读后续写开头怎么写"
    ]

    var body: some View {
        LSPage(no: "11", en: "ASK", title: "问 AI",
               subtitle: "问具体的问题，拿可执行的答案。",
               sideTop: "DEEPSEEK", sideBottom: messages.isEmpty ? "新对话" : "\(userTurns) 轮") {

            HStack(spacing: 6) {
                modelChip("deepseek-flash", label: "快速")
                modelChip("deepseek-v4-pro", label: "深度")
                Spacer()
                if !messages.isEmpty {
                    Button("清空") { reset() }
                        .font(DS.Typography.label)
                        .foregroundStyle(DS.Palette.text5)
                        .buttonStyle(.plain)
                }
            }

            if messages.isEmpty {
                DSCard {
                    VStack(alignment: .leading, spacing: 8) {
                        LSCardHeader(kicker: "START / 新对话", tag: "LIVE")
                        Text("直接问，能连续追问。回答由电脑端转发 DeepSeek，多轮上下文一起带上。")
                            .font(DS.Typography.body)
                            .foregroundStyle(DS.Palette.text3)
                            .lineSpacing(3)
                        ForEach(starters, id: \.self) { question in
                            Button { send(question) } label: {
                                HStack(spacing: 6) {
                                    Text("›").font(DS.Typography.label).foregroundStyle(DS.Palette.accent)
                                    Text(question)
                                        .font(DS.Typography.small)
                                        .foregroundStyle(DS.Palette.text2)
                                    Spacer(minLength: 0)
                                }
                                .padding(.vertical, 6)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }

            ForEach(messages) { message in
                bubble(message)
            }

            if streaming && thinking {
                HStack(spacing: 7) {
                    ProgressView().scaleEffect(0.6).tint(DS.Palette.accent)
                    Text("PRTS 正在组织答案…")
                        .font(DS.Typography.label)
                        .foregroundStyle(DS.Palette.text4)
                    Spacer()
                }
                .padding(.vertical, 2)
            }

            if let errorText {
                HStack(alignment: .top, spacing: 7) {
                    Rectangle().fill(DS.Palette.warning).frame(width: 2)
                    Text(errorText)
                        .font(DS.Typography.small)
                        .foregroundStyle(DS.Palette.text2)
                        .lineSpacing(2)
                    Spacer(minLength: 0)
                }
                .padding(9)
                .background(DS.Palette.card)
                .overlay { Rectangle().stroke(DS.Palette.separator, lineWidth: 1) }
            }

            HStack(spacing: 7) {
                TextField("继续追问…", text: $draft)
                    .font(DS.Typography.body)
                    .foregroundStyle(DS.Palette.text1)
                    .submitLabel(.send)
                    .onSubmit { send() }
                    .padding(10)
                    .background(DS.Palette.card)
                    .overlay(Rectangle().stroke(DS.Palette.separator, lineWidth: 1))

                Button { send() } label: {
                    Image(systemName: streaming ? "hourglass" : "arrow.right")
                        .font(.system(size: 13, weight: .semibold))
                        .frame(width: 38, height: 38)
                        .foregroundStyle(canSend ? .white : DS.Palette.text5)
                        .background(canSend ? DS.Palette.accent : Color(hex: 0x20242B))
                }
                .buttonStyle(.plain)
                .disabled(!canSend)
            }
            .padding(.top, 2)
        }
        .onDisappear { job?.cancel() }
    }

    private var canSend: Bool {
        !streaming && !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var userTurns: Int {
        messages.filter { $0.role == .user }.count
    }

    private func modelChip(_ id: String, label: String) -> some View {
        let active = model == id
        return Button { model = id } label: {
            Text(label)
                .font(DS.Typography.label)
                .foregroundStyle(active ? Color.white : DS.Palette.text3)
                .padding(.horizontal, 9)
                .padding(.vertical, 5)
                .background(active ? DS.Palette.accent : DS.Palette.card)
                .overlay(Rectangle().stroke(active ? Color.clear : DS.Palette.separator, lineWidth: 1))
        }
        .buttonStyle(.plain)
    }

    private func bubble(_ message: AIChatMessage) -> some View {
        let mine = message.role == .user
        return HStack {
            if mine { Spacer(minLength: 30) }
            VStack(alignment: .leading, spacing: 5) {
                Text(mine ? "YOU" : "PRTS ASSIST")
                    .font(.system(size: 7, weight: .semibold, design: .monospaced))
                    .tracking(1.4)
                    .foregroundStyle(DS.Palette.text5)
                if message.text.isEmpty && !mine {
                    Text("…")
                        .font(DS.Typography.body)
                        .foregroundStyle(DS.Palette.text4)
                } else {
                    Text(message.text)
                        .font(DS.Typography.body)
                        .foregroundStyle(mine ? DS.Palette.text1 : DS.Palette.text2)
                        .lineSpacing(3)
                        .textSelection(.enabled)
                }
            }
            .padding(11)
            .background(mine ? DS.Palette.raised : DS.Palette.card)
            .overlay(alignment: .leading) {
                if !mine {
                    Rectangle().fill(DS.Palette.accent).frame(width: 2)
                }
            }
            .overlay {
                Rectangle().stroke(DS.Palette.separator, lineWidth: 1)
            }
            if !mine { Spacer(minLength: 30) }
        }
    }

    private func reset() {
        job?.cancel()
        job = nil
        messages.removeAll()
        errorText = nil
        streaming = false
        thinking = false
    }

    private func send(_ raw: String? = nil) {
        let text = (raw ?? draft).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !streaming else { return }
        if raw == nil { draft = "" }
        errorText = nil
        messages.append(AIChatMessage(role: .user, text: text))
        let reply = AIChatMessage(role: .assistant, text: "")
        messages.append(reply)
        let history = messages.dropLast().map { $0 }
        let chosenModel = model
        streaming = true
        thinking = true

        job = Task { @MainActor in
            do {
                guard let endpoint = await sync.chatEndpoint() else {
                    throw AIChatError.offline
                }
                var client = AIChatClient(baseURL: endpoint.baseURL, user: endpoint.user, token: endpoint.token)
                client.model = chosenModel
                for try await delta in client.stream(messages: history) {
                    thinking = false
                    if let index = messages.firstIndex(where: { $0.id == reply.id }) {
                        messages[index].text += delta
                    }
                }
                if let index = messages.firstIndex(where: { $0.id == reply.id }), messages[index].text.isEmpty {
                    messages.remove(at: index)
                    errorText = "模型这次没给出正文，换个问法或切到「快速」再试。"
                }
            } catch is CancellationError {
                // 页面关闭或用户清空：静默结束
            } catch {
                if let index = messages.firstIndex(where: { $0.id == reply.id }) {
                    if messages[index].text.isEmpty { messages.remove(at: index) }
                }
                errorText = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
            }
            streaming = false
            thinking = false
            job = nil
        }
    }
}

// MARK: - 12 对接 AI

struct BriefAIPage: View {
    @State private var refreshing = false
    @State private var refreshStamp: String?
    var body: some View {
        LSPage(no: "12", en: "BRIEF", title: "对接 AI",
               subtitle: "把重活丢给电脑端，手机只看结果。",
               sideTop: "QUEUE", sideBottom: "1 进行中") {

            DSCard {
                VStack(alignment: .leading, spacing: 0) {
                    LSCardHeader(kicker: "CHANNEL / 通道", tag: "LOCAL")
                        .padding(.bottom, 8)
                    kv("模型", "gpt-5 / 本地代理")
                    kv("产物目录", "outputs/ai-brief")
                    kv("回调", "已连接", tint: DS.Palette.success, last: true)
                }
            }

            LSSection(index: "01", title: "任务简报", trailing: "04")

            briefCard("整理物理静电场错题并生成讲评", state: "进行中",
                      tint: DS.Palette.warning, meta: "11-22 09:30 · 预计 6 分钟",
                      progress: 0.46)
            briefCard("生成英语 Unit 5 听写音频", state: "已完成",
                      tint: DS.Palette.success, meta: "11-21 21:10 · 耗时 3:12")
            briefCard("按本周错题重排明日计划", state: "已完成",
                      tint: DS.Palette.success, meta: "11-21 20:02 · 耗时 1:40")
            briefCard("导出六科提高答题记录", state: "失败",
                      tint: DS.Palette.danger, meta: "11-20 22:15 · 目录不可写", failed: true)
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            LSToolbar {
                LSToolbarInfo(text: "QUEUE · 1 进行中",
                              note: refreshStamp.map { "刷新于 \($0)" },
                              hot: true)
            } actions: {
                LSToolbarIconButton(icon: "arrow.clockwise",
                                    title: "刷新",
                                    disabled: refreshing) {
                    refresh()
                }
                Button {
                    // 新建对接：原型阶段仅演示
                } label: {
                    Text("新建对接")
                }
                .buttonStyle(LSToolbarPrimaryButtonStyle())
            }
        }
    }

    /// 原型阶段：本地模拟一次刷新，回填时间戳，不做网络请求。
    private func refresh() {
        guard !refreshing else { return }
        refreshing = true
        Task {
            try? await Task.sleep(nanoseconds: 600_000_000)
            let formatter = DateFormatter()
            formatter.dateFormat = "HH:mm"
            refreshStamp = formatter.string(from: Date())
            refreshing = false
        }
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

    private func briefCard(_ title: String, state: String, tint: Color,
                           meta: String, progress: Double? = nil,
                           failed: Bool = false) -> some View {
        DSCard(padding: 12) {
            VStack(alignment: .leading, spacing: 7) {
                HStack(spacing: 7) {
                    Text(title)
                        .font(DS.Typography.body)
                        .foregroundStyle(DS.Palette.text1)
                        .lineLimit(2)
                    Spacer(minLength: 4)
                    Chip(text: state, tint: tint)
                }
                Text(meta)
                    .font(DS.Typography.label)
                    .foregroundStyle(DS.Palette.text4)
                if let progress {
                    VStack(spacing: 5) {
                        LSProgressBar(value: progress)
                        LSProgressMeta(left: "已运行 2:48", right: "\(Int(progress * 100))%")
                    }
                }
                if failed {
                    Button {
                        refresh()
                    } label: {
                        Text("重试")
                            .frame(maxWidth: .infinity, minHeight: 22)
                    }
                    .buttonStyle(LSButtonStyle(kind: .ghost))
                }
            }
        }
        .overlay {
            if failed {
                Rectangle().stroke(DS.Palette.danger.opacity(0.34), lineWidth: 1)
            }
        }
    }
}
