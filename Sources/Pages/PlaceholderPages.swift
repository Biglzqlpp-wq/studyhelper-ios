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

// MARK: - 04 试卷工坊

struct ExamWorkshopPage: View {
    var body: some View {
        LSPage(no: "04", en: "EXAM", title: "试卷工坊",
               subtitle: "组卷、作答、判分，留在同一条流水线上。",
               sideTop: "PAPER 07", sideBottom: "进行中") {

            DSCard {
                ZStack(alignment: .topTrailing) {
                    Text("07")
                        .font(.system(size: 26, weight: .semibold, design: .monospaced))
                        .foregroundStyle(Color.white.opacity(0.06))
                    VStack(alignment: .leading, spacing: 10) {
                        LSCardHeader(kicker: "ACTIVE PAPER / 当前卷")
                        Text("数学 · 函数与导数专项")
                            .font(.system(size: 17, weight: .bold))
                            .foregroundStyle(DS.Palette.text1)
                        HStack(spacing: 5) {
                            Chip(text: "12 题")
                            Chip(text: "45 分钟")
                            Chip(text: "已答 7", tint: DS.Palette.accent)
                        }
                        VStack(spacing: 6) {
                            LSProgressBar(value: 0.58)
                            LSProgressMeta(left: "作答进度", right: "7 / 12 · 58%")
                        }
                        HStack(spacing: 8) {
                            Button {
                                // 进入作答：原型阶段仅演示
                            } label: {
                                Text("继续作答 RESUME").frame(maxWidth: .infinity)
                            }
                            .buttonStyle(LSButtonStyle())
                            Button {
                                // 新建组卷：原型阶段仅演示
                            } label: {
                                Text("组新卷")
                            }
                            .buttonStyle(LSButtonStyle(kind: .ghost))
                        }
                    }
                }
            }

            LSStatStrip(items: [
                .init(value: "118", label: "平均分"),
                .init(value: "1", label: "待完成", hot: true),
                .init(value: "7", label: "历史卷")
            ])

            LSSection(index: "01", title: "历史记录", trailing: "近 30 天")

            DSCard(padding: 12) {
                VStack(spacing: 0) {
                    paperRow("数学 · 函数与导数专项", "11-20 · 45 分钟", "118", "/150")
                    paperRow("英语 · 必修三 Unit 4–5", "11-18 · 30 分钟", "96", "/120")
                    paperRow("物理 · 静电场综合", "11-16 · 生成失败", "—", "")
                    paperRow("化学 · 有机推断基础", "11-14 · 40 分钟", "待批", "")
                }
            }

            ErrorBanner(message: "物理卷生成失败：题库缺少「电容器」标签", onRetry: {})
        }
    }

    private func paperRow(_ title: String, _ meta: String, _ score: String, _ total: String) -> some View {
        HStack(alignment: .center, spacing: 8) {
            VStack(alignment: .leading, spacing: 5) {
                Text(title)
                    .font(DS.Typography.body)
                    .foregroundStyle(DS.Palette.text1)
                Text(meta)
                    .font(DS.Typography.label)
                    .foregroundStyle(DS.Palette.text4)
            }
            Spacer()
            HStack(alignment: .firstTextBaseline, spacing: 2) {
                Text(score)
                    .font(DS.Typography.numericSmall)
                    .foregroundStyle(score == "—" ? DS.Palette.text4 : DS.Palette.success)
                Text(total)
                    .font(DS.Typography.label)
                    .foregroundStyle(DS.Palette.text5)
            }
        }
        .padding(.vertical, 9)
        .overlay(alignment: .bottom) {
            Rectangle().fill(DS.Palette.separator).frame(height: 1)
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
    @State private var draft = ""
    @State private var messages: [(Bool, String)] = [
        (true, "导数压轴题总在第二问卡住，先补哪一块？"),
        (false, "先补「极值点偏移」的三个判定，再回到第二问。建议顺序：\n① 用 f′(x)=0 找驻点并画符号表；\n② 构造 g(x)=f(x)−f(2x₀−x) 判单调；\n③ 只在最后一步用不等式放缩。"),
        (true, "给我一道同类型的练习题，别太难。"),
        (false, "正在检索错题库与讲义…")
    ]

    var body: some View {
        LSPage(no: "11", en: "ASK", title: "问 AI",
               subtitle: "问具体的问题，拿可执行的答案。",
               sideTop: "CONTEXT", sideBottom: "3 轮") {

            HStack(spacing: 6) {
                Chip(text: "今日任务")
                Chip(text: "数学", tint: DS.Palette.accent)
                Chip(text: "错题本")
                Chip(text: "计划")
            }

            ForEach(messages.indices, id: \.self) { i in
                bubble(messages[i].1, mine: messages[i].0, index: i)
            }

            HStack(spacing: 6) {
                Chip(text: "换一道更基础的")
                Chip(text: "只要答案")
                Chip(text: "加入错题本")
            }

            HStack(spacing: 7) {
                TextField("继续追问…", text: $draft)
                    .font(DS.Typography.body)
                    .foregroundStyle(DS.Palette.text1)
                    .padding(10)
                    .background(DS.Palette.card)
                    .overlay(Rectangle().stroke(DS.Palette.separator, lineWidth: 1))

                Button {
                    guard !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
                    messages.append((true, draft))
                    draft = ""
                } label: {
                    Image(systemName: "arrow.right")
                        .font(.system(size: 13, weight: .semibold))
                        .frame(width: 38, height: 38)
                        .foregroundStyle(draft.isEmpty ? DS.Palette.text5 : .white)
                        .background(draft.isEmpty ? Color(hex: 0x20242B) : DS.Palette.accent)
                }
                .buttonStyle(.plain)
                .disabled(draft.isEmpty)
            }
        }
    }

    private func bubble(_ text: String, mine: Bool, index: Int) -> some View {
        HStack {
            if mine { Spacer(minLength: 30) }
            VStack(alignment: .leading, spacing: 5) {
                Text(mine ? "YOU / 09:3\(index)" : "PRTS ASSIST / 09:3\(index)")
                    .font(.system(size: 7, weight: .semibold, design: .monospaced))
                    .tracking(1.4)
                    .foregroundStyle(DS.Palette.text5)
                Text(text)
                    .font(DS.Typography.body)
                    .foregroundStyle(mine ? DS.Palette.text1 : DS.Palette.text2)
                    .lineSpacing(3)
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
}

// MARK: - 12 对接 AI

struct BriefAIPage: View {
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

            Button {
                // 新建对接：原型阶段仅演示
            } label: {
                Text("新建对接 NEW BRIEF").frame(maxWidth: .infinity)
            }
            .buttonStyle(LSButtonStyle())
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
                        // 重试：原型阶段仅演示
                    } label: {
                        Text("重试")
                    }
                    .buttonStyle(LSButtonStyle(kind: .ghost, compact: true))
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
