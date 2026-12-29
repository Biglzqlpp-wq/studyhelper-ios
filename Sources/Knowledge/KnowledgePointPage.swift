import SwiftUI

// MARK: - 考点详情（原生）
// 三层讲解 + 例题、BV 卡（绑定 / 打开 / 本机计时 / 看完标记）、笔记入口、拍照补题。
// 服务端没有讲解数据时明确显示「讲解待补」，不编造内容。

struct KnowledgePointPage: View {
    let subject: String
    let pointID: String
    @ObservedObject var knowledge: KnowledgeStore
    let fallback: KnowledgePoint

    @EnvironmentObject private var store: LocalStore
    @EnvironmentObject private var review: ReviewStore

    @State private var level: KnowledgeLesson.Level = .basic
    @State private var reviewAdded = false
    @State private var bvInput = ""
    @State private var bindMessage: String?
    private struct SelectedVideo: Identifiable {
        let id: String
        let space: String
    }
    @State private var video: SelectedVideo?

    init(subject: String, pointID: String,
         knowledge: KnowledgeStore, fallback: KnowledgePoint) {
        self.subject = subject
        self.pointID = pointID
        self._knowledge = ObservedObject(wrappedValue: knowledge)
        self.fallback = fallback
    }

    private var point: KnowledgePoint {
        knowledge.point(subject: subject, id: pointID) ?? fallback
    }

    private var masteryLevel: KnowledgeMasteryLevel {
        knowledge.masteryLevel(subject: subject, point: point)
    }

    private var selectedLesson: KnowledgeLesson? {
        point.lessons.first { $0.level == level }
    }

    private var bvList: [String] {
        knowledge.bvList(for: point)
    }

    var body: some View {
        LSPage(no: "05.1", en: "POINT", title: point.name,
               subtitle: "\(subject) · \(point.chapterName.isEmpty ? "未分单元" : point.chapterName)",
               sideTop: "\(point.count) 题",
               sideBottom: masteryLevel.code) {

            summaryCard
            lessonCard
            bvCard
            actionsCard
        }
        .fullScreenCover(item: $video) { selection in
            BiliPlayer(space: selection.space, start: BiliLink.player(selection.id), lessonBV: selection.id) { duration in
                knowledge.recordPageTime(bv: selection.id, seconds: duration, owner: selection.space, store: store)
            }
            .studyToneColorScheme()
        }
        .onChange(of: store.spaceID) { _, _ in video = nil }
    }

    // MARK: - 概览

    private var summaryCard: some View {
        DSCard {
            VStack(alignment: .leading, spacing: DS.Spacing.control) {
                LSCardHeader(kicker: "OVERVIEW / 概览",
                             tag: point.isPendingQuestions ? "题目待补" : "\(point.count) 题")

                HStack(spacing: DS.Spacing.sm) {
                    HStack(spacing: DS.Spacing.xs) {
                        Rectangle()
                            .fill(masteryLevel.color)
                            .frame(width: 4, height: 12)
                        Text(masteryLevel.title)
                            .font(DS.Typography.bodyStrong)
                            .foregroundStyle(masteryLevel.color)
                    }
                    if point.isPendingQuestions {
                        Chip(text: "题目待补", tint: DS.Palette.brass)
                    }
                    Spacer(minLength: 4)
                    Text(point.id)
                        .font(DS.Typography.label)
                        .foregroundStyle(DS.Palette.text5)
                        .lineLimit(1)
                }

                if knowledge.hasOpenMistake(subject: subject, pointName: point.name) {
                    Text("错题本还有未解决错题：这个考点最高只计「在做」，错题解决后自动恢复。")
                        .font(DS.Typography.small)
                        .foregroundStyle(DS.Palette.brass)
                        .lineSpacing(3)
                } else if masteryLevel == .unlearned {
                    Text("还没有作答记录，掌握度显示「未学」；做几道题后会按作答记录更新。")
                        .font(DS.Typography.small)
                        .foregroundStyle(DS.Palette.text5)
                        .lineSpacing(3)
                }
            }
        }
    }

    // MARK: - 三层讲解

    private var lessonCard: some View {
        DSCard {
            VStack(alignment: .leading, spacing: DS.Spacing.control) {
                HStack {
                    LSCardHeader(kicker: "LESSON / 三层讲解",
                                 tag: selectedLesson == nil ? "待补" : level.code)
                    Spacer()
                }

                levelPicker

                if let lesson = selectedLesson {
                    if !lesson.title.isEmpty {
                        Text(lesson.title)
                            .font(DS.Typography.reading.weight(.semibold))
                            .foregroundStyle(DS.Palette.text1)
                            .lineSpacing(4)
                    }
                    Text(lesson.body)
                        .font(DS.Typography.body)
                        .foregroundStyle(DS.Palette.text2)
                        .lineSpacing(7)
                        .textSelection(.enabled)

                    if !lesson.examples.isEmpty {
                        VStack(alignment: .leading, spacing: DS.Spacing.sm) {
                            Text("例题 · \(lesson.examples.count) 道")
                                .font(DS.Typography.label)
                                .tracking(1.2)
                                .foregroundStyle(DS.Palette.text4)
                            ForEach(Array(lesson.examples.enumerated()), id: \.element.id) { index, example in
                                exampleCard(index: index, example: example)
                            }
                        }
                    }
                } else {
                    EmptyStateView(icon: "text.book.closed",
                                   title: "\(level.title)讲解待补",
                                   message: "这一层讲解还没有入库。可以先用下面的「拍照补题」或「笔记」记下老师讲的要点。")
                }
            }
        }
    }

    private var levelPicker: some View {
        HStack(spacing: DS.Spacing.tight) {
            ForEach(KnowledgeLesson.Level.allCases) { item in
                Button {
                    withAnimation(.easeOut(duration: 0.16)) { level = item }
                } label: {
                    VStack(spacing: DS.Spacing.xs) {
                        Text(item.title)
                            .font(DS.Typography.bodyStrong)
                        Text(item.code)
                            .font(DS.Typography.tag)
                            .tracking(1)
                    }
                    .foregroundStyle(level == item ? .white : DS.Palette.text3)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, DS.Spacing.sm)
                    .background(level == item ? DS.Palette.accentSoft : Color.white.opacity(0.015))
                    .overlay {
                        Rectangle().stroke(level == item ? DS.Palette.accent : DS.Palette.separator,
                                           lineWidth: 1)
                    }
                }
                .buttonStyle(.plain)
            }
        }
    }

    private func exampleCard(index: Int, example: KnowledgeExample) -> some View {
        VStack(alignment: .leading, spacing: DS.Spacing.tight) {
            Text("EXAMPLE \(index + 1)")
                .font(DS.Typography.label)
                .tracking(1.2)
                .foregroundStyle(DS.Palette.accent)
            Text(example.stem)
                .font(DS.Typography.body)
                .foregroundStyle(DS.Palette.text2)
                .lineSpacing(5)
            if !example.solution.isEmpty {
                HStack(alignment: .top, spacing: DS.Spacing.tight) {
                    Text("解析")
                        .font(DS.Typography.tag)
                        .foregroundStyle(DS.Palette.brass)
                        .padding(.top, DS.Spacing.xxs)
                    Text(example.solution)
                        .font(DS.Typography.body)
                        .foregroundStyle(DS.Palette.text3)
                        .lineSpacing(5)
                }
            }
        }
        .padding(DS.Spacing.control)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(DS.Palette.card3.opacity(0.45))
        .overlay(Rectangle().stroke(DS.Palette.separator, lineWidth: 1))
    }

    // MARK: - BV 卡

    private var bvCard: some View {
        DSCard {
            VStack(alignment: .leading, spacing: DS.Spacing.control) {
                HStack(spacing: DS.Spacing.sm) {
                    LSCardHeader(kicker: "BILIBILI / 视频",
                                 tag: bvList.isEmpty ? "未绑定" : "\(bvList.count) 个")
                    Spacer()
                    if knowledge.totalSeconds(for: point) > 0 {
                        Text("累计 \(KnowledgeBV.durationText(knowledge.totalSeconds(for: point)))")
                            .font(DS.Typography.label)
                            .foregroundStyle(DS.Palette.brass)
                    }
                }

                if bvList.isEmpty {
                    Text("粘贴 BV 号或视频链接，绑定后在这里播放。")
                        .font(DS.Typography.small)
                        .foregroundStyle(DS.Palette.text4)
                        .lineSpacing(3)
                } else {
                    VStack(spacing: DS.Spacing.sm) {
                        ForEach(bvList, id: \.self) { bv in
                            bvRow(bv)
                        }
                    }
                }

                bindEditor

                if let note = knowledge.lastReturnNote {
                    Text(note)
                        .font(DS.Typography.small)
                        .foregroundStyle(DS.Palette.success)
                }

                Text("只统计该视频页在前台的停留时间，单次最多 4 小时。看完后手动标记。")
                    .font(DS.Typography.small)
                    .foregroundStyle(DS.Palette.text5)
                    .lineSpacing(3)
            }
        }
    }

    private func bvRow(_ bv: String) -> some View {
        let record = knowledge.record(of: bv)
        let isLocalBinding = knowledge.binding(for: point.id) == bv

        return VStack(alignment: .leading, spacing: DS.Spacing.sm) {
            HStack(spacing: DS.Spacing.sm) {
                VStack(alignment: .leading, spacing: DS.Spacing.xs) {
                    Text(bv)
                        .font(DS.Typography.small.monospaced().weight(.semibold))
                        .foregroundStyle(DS.Palette.text1)
                    HStack(spacing: DS.Spacing.tight) {
                        Text(record.map { "本机计时 " + KnowledgeBV.durationText($0.seconds) } ?? "尚未计时")
                            .font(DS.Typography.label)
                            .foregroundStyle(DS.Palette.text4)
                        if record?.watched == true {
                            Text("已看完")
                                .font(DS.Typography.tag)
                                .foregroundStyle(DS.Palette.success)
                        }
                    }
                }
                Spacer(minLength: 4)
                Button {
                    knowledge.clearReturnNote()
                video = SelectedVideo(id: bv, space: store.spaceID)
                } label: {
                    Text("播放")
                }
                .buttonStyle(LSButtonStyle(compact: true))
            }

            HStack(spacing: DS.Spacing.control) {
                Button {
                    knowledge.toggleWatched(bv: bv, store: store)
                } label: {
                    Text(record?.watched == true ? "取消看完" : "标记看完")
                        .font(DS.Typography.label)
                        .foregroundStyle(record?.watched == true ? DS.Palette.success : DS.Palette.text3)
                }
                .buttonStyle(.plain)

                if isLocalBinding {
                    Button {
                        knowledge.unbind(pointID: point.id, store: store)
                        bindMessage = "已解绑 \(bv)"
                    } label: {
                        Text("解绑")
                            .font(DS.Typography.label)
                            .foregroundStyle(DS.Palette.danger)
                    }
                    .buttonStyle(.plain)
                }

                Spacer()
            }
        }
        .padding(DS.Spacing.control)
        .background(DS.Palette.card3.opacity(0.45))
        .overlay(Rectangle().stroke(DS.Palette.separator, lineWidth: 1))
    }

    private var bindEditor: some View {
        VStack(alignment: .leading, spacing: DS.Spacing.tight) {
            HStack(spacing: DS.Spacing.sm) {
                TextField("粘贴 BV 号或 bilibili 视频链接", text: $bvInput)
                    .font(DS.Typography.body)
                    .foregroundStyle(DS.Palette.text1)
                    .textFieldStyle(.plain)
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
                    .padding(.horizontal, DS.Spacing.control)
                    .padding(.vertical, DS.Spacing.control)
                    .background(DS.Palette.card3.opacity(0.5))
                    .overlay(Rectangle().stroke(DS.Palette.separator, lineWidth: 1))

                Button {
                    bind()
                } label: {
                    Text("绑定")
                }
                .buttonStyle(LSButtonStyle(compact: true))
                .disabled(KnowledgeBV.normalize(bvInput) == nil)
                .opacity(KnowledgeBV.normalize(bvInput) == nil ? 0.4 : 1)
            }
            if let bindMessage {
                Text(bindMessage)
                    .font(DS.Typography.small)
                    .foregroundStyle(DS.Palette.text4)
            }
        }
    }

    // MARK: - 入口

    private var actionsCard: some View {
        DSCard(padding: DS.Spacing.md) {
            VStack(spacing: 0) {
                Button {
                    review.prepare(store: store)
                    review.add(points: [point], subject: subject,
                               autoSchedule: review.doc.settings.defaultMode == "auto")
                    reviewAdded = true
                } label: {
                    HStack(spacing: DS.Spacing.sm) {
                        Image(systemName: "arrow.triangle.2.circlepath")
                            .font(DS.Typography.caption)
                            .foregroundStyle(DS.Palette.accent)
                            .frame(width: 22)
                        VStack(alignment: .leading, spacing: DS.Spacing.xxs) {
                            Text("加入考点复习")
                                .font(DS.Typography.bodyStrong)
                                .foregroundStyle(DS.Palette.text1)
                            Text(reviewAdded ? "已加入，可在「考点复习」里自测" : "按遗忘曲线排每日复习与检测")
                                .font(DS.Typography.small)
                                .foregroundStyle(DS.Palette.text5)
                        }
                        Spacer(minLength: 4)
                        Text(reviewAdded ? "已加入" : "ADD")
                            .font(DS.Typography.tag)
                            .foregroundStyle(reviewAdded ? DS.Palette.success : DS.Palette.text4)
                    }
                    .padding(.vertical, DS.Spacing.control)
                    .contentShape(Rectangle())
                    .overlay(alignment: .bottom) {
                        Rectangle().fill(DS.Palette.separator).frame(height: 1)
                    }
                }
                .buttonStyle(.plain)

                LSNavRow(icon: "note.text", title: "笔记",
                         subtitle: "记下这个考点的要点与易错", trailing: "LOCAL") {
                    PrivacyGate { NotesPage() }
                }
                LSNavRow(icon: "doc.text.viewfinder", title: "拍照补题",
                         subtitle: point.isPendingQuestions ? "该考点暂无题目，拍一张补进题库" : "拍下题目，进待核队列",
                         trailing: "OCR") {
                    OCRImportPage()
                }
            }
        }
    }

    // MARK: - 动作

    private func bind() {
        guard let bv = knowledge.bind(raw: bvInput, to: point, store: store) else {
            bindMessage = "没识别出 BV 号，格式应类似 BV1xx411c7mD。"
            return
        }
        bindMessage = "已绑定 \(bv)"
        bvInput = ""
    }
}
