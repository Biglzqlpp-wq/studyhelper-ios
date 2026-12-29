import SwiftUI

/// 「智能排」预览与确认页。只在确认后批量写入，生成项一律不排提醒。
struct AutoPlanSheet: View {
    @EnvironmentObject private var store: LocalStore
    @Environment(\.dismiss) private var dismiss

    var onSaved: (String) -> Void = { _ in }

    @State private var input = ""
    @State private var preview: AutoPlanPreview?
    @State private var parseError: String?
    @State private var isSaving = false
    @State private var insertedCount: Int?
    @State private var savedDataVersion: Int?

    init(onSaved: @escaping (String) -> Void = { _ in }) {
        self.onSaved = onSaved
    }

    var body: some View {
        ZStack {
            LSBackground()
            ScrollView {
                VStack(alignment: .leading, spacing: DS.Layout.gutter) {
                    header
                    inputCard
                    if let parseError { guidance(parseError, tint: DS.Palette.danger) }
                    if let preview {
                        previewSummary(preview)
                        previewBlocks(preview)
                        previewReasons(preview)
                        if !preview.conflicts.isEmpty { conflictCard(preview.conflicts) }
                        if !preview.warnings.isEmpty { guidanceCard("排程说明", lines: preview.warnings) }
                        if !preview.issues.isEmpty { guidanceCard("暂时无法写入", lines: preview.issues, danger: true) }
                    }
                    if let insertedCount { successCard(insertedCount) }
                    actions
                }
                .padding(.horizontal, DS.Layout.gutter)
                .padding(.top, DS.Spacing.sm)
                .padding(.bottom, 30)
            }
            .scrollIndicators(.hidden)
        }
        .studyToneColorScheme()
        .onChange(of: input) { _, _ in
            preview = nil
            parseError = nil
            insertedCount = nil
        }
        .onChange(of: store.dataVersion) { _, newValue in
            // 确认写入自身触发的版本变化不清除成功提示；其他改动会使旧预览失效。
            guard savedDataVersion != newValue else { return }
            guard !isSaving else { return }
            preview = nil
            parseError = "本地计划已变化，请重新生成预览。"
            insertedCount = nil
        }
    }

    // MARK: - 输入

    private var header: some View {
        VStack(alignment: .leading, spacing: DS.Spacing.control) {
            HStack {
                Button("取消") { dismiss() }
                    .font(DS.Typography.label)
                    .foregroundStyle(DS.Palette.text3)
                    .disabled(isSaving)
                Spacer()
                Text("LOCAL / AUTO PLAN")
                    .font(DS.Typography.label)
                    .tracking(1.6)
                    .foregroundStyle(DS.Palette.accent)
                Spacer()
                Text("本机")
                    .font(DS.Typography.label)
                    .foregroundStyle(DS.Palette.text4)
            }
            Text("智能排")
                .font(DS.Typography.display.weight(.bold))
                .foregroundStyle(DS.Palette.text1)
            Text("写下日期、时段和总时长。先看预览，再决定是否写入；原任务不会删除或移动。")
                .font(DS.Typography.caption)
                .foregroundStyle(DS.Palette.text3)
                .lineSpacing(3)
            Rectangle().fill(DS.Palette.separator).frame(height: 1)
        }
    }

    private var inputCard: some View {
        DSCard {
            VStack(alignment: .leading, spacing: DS.Spacing.control) {
                LSCardHeader(kicker: "INPUT / 自然语言", tag: "5–360 MIN")
                TextEditor(text: $input)
                    .font(DS.Typography.body)
                    .foregroundStyle(DS.Palette.text1)
                    .frame(minHeight: 88)
                    .padding(DS.Spacing.sm)
                    .studyPanel(DS.Palette.accentSoft)
                    .overlay(alignment: .topLeading) {
                        if input.isEmpty {
                            Text("例如：今晚 90 分钟")
                                .font(DS.Typography.body)
                                .foregroundStyle(DS.Palette.text4)
                                .padding(.horizontal, DS.Spacing.md)
                                .padding(.vertical, DS.Layout.gutter)
                                .allowsHitTesting(false)
                        }
                    }
                    .accessibilityLabel("排程要求")
                    .disabled(isSaving || insertedCount != nil)
                examples
                Text("支持今天 / 明天 / 后天 / MM.dd，上午 / 下午 / 晚上，以及可选的 7点 或 19:30。总时长包含休息。")
                    .font(DS.Typography.small)
                    .foregroundStyle(DS.Palette.text4)
                    .lineSpacing(3)
                if insertedCount == nil {
                    Button {
                        generatePreview()
                    } label: {
                        Text(preview == nil ? "生成预览" : "重新生成预览")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(LSButtonStyle(kind: preview == nil ? .primary : .ghost))
                    .disabled(input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || isSaving)
                    .opacity(input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? 0.45 : 1)
                }
            }
        }
    }

    private var examples: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: DS.Spacing.tight) {
                example("今晚 90 分钟")
                example("明晚7点开始 数学英语 2小时")
                example("明天下午 90 分钟")
            }
        }
        .disabled(isSaving || insertedCount != nil)
    }

    private func example(_ text: String) -> some View {
        Button {
            input = text
        } label: {
            Text(text)
                .font(DS.Typography.small)
                .foregroundStyle(DS.Palette.text3)
                .padding(.horizontal, DS.Spacing.sm)
                .padding(.vertical, DS.Spacing.tight)
                .overlay(Rectangle().stroke(DS.Palette.separator, lineWidth: 1))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("填入示例：\(text)")
    }

    // MARK: - 预览

    private func previewSummary(_ value: AutoPlanPreview) -> some View {
        DSCard {
            VStack(alignment: .leading, spacing: DS.Spacing.control) {
                LSCardHeader(kicker: "PREVIEW / 排程预览", tag: "不提醒")
                Text(dateLabel(value.request.date))
                    .font(DS.Typography.cardTitle)
                    .foregroundStyle(DS.Palette.text1)
                if let start = value.windowStart, let end = value.windowEnd {
                    Text("\(AutoPlanEngine.timeText(start))–\(AutoPlanEngine.timeText(end)) · 总窗口 \(value.request.totalMinutes) 分钟")
                        .font(DS.Typography.bodyStrong)
                        .foregroundStyle(DS.Palette.brass)
                }
                Text(value.sleepHours.map { "睡眠 \(AutoPlanEngine.formatHours($0)) 小时" } ?? "睡眠：暂无记录")
                    .font(DS.Typography.bodyStrong)
                    .foregroundStyle(DS.Palette.text2)
                Text(value.policy.reason)
                    .font(DS.Typography.small)
                    .foregroundStyle(DS.Palette.text3)
                    .lineSpacing(3)
                LSStatStrip(items: [
                    .init(value: "\(value.studyMinutes)", label: "学习分钟", hot: true),
                    .init(value: "\(value.restMinutes)", label: "休息分钟"),
                    .init(value: "\(max(0, value.request.totalMinutes - value.studyMinutes - value.restMinutes))", label: "未排分钟")
                ])
                if !value.sourceCounts.isEmpty {
                    sourceCounts(value.sourceCounts)
                }
                Text("全程离线解析；确认后一次性写入 \(value.blocks.count) 个时间块，不创建任何提醒。")
                    .font(DS.Typography.small)
                    .foregroundStyle(DS.Palette.text4)
                    .lineSpacing(3)
            }
        }
    }

    private func sourceCounts(_ counts: [AutoPlanSourceCount]) -> some View {
        VStack(alignment: .leading, spacing: DS.Spacing.tight) {
            Text("候选来源")
                .font(DS.Typography.label)
                .tracking(1)
                .foregroundStyle(DS.Palette.text4)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: DS.Spacing.tight) {
                    ForEach(counts) { count in
                        let title = AutoPlanCandidate.Source(rawValue: count.id)?.title ?? count.id
                        Chip(text: "\(title) \(count.count)", tint: DS.Palette.cold)
                    }
                }
            }
        }
    }

    private func previewBlocks(_ value: AutoPlanPreview) -> some View {
        VStack(alignment: .leading, spacing: DS.Spacing.control) {
            LSSection(index: "01", title: "时间块", trailing: "\(value.blocks.count) 项")
            ForEach(value.blocks) { block in
                previewBlock(block)
            }
        }
    }

    private func previewBlock(_ block: AutoPlanBlock) -> some View {
        DSCard(padding: DS.Spacing.control) {
            HStack(alignment: .top, spacing: DS.Spacing.control) {
                VStack(alignment: .leading, spacing: DS.Spacing.xs) {
                    Text(block.timeText)
                        .font(DS.Typography.numericSmall)
                        .foregroundStyle(block.isRest ? DS.Palette.text3 : DS.Palette.brass)
                    Text(block.slot)
                        .font(DS.Typography.label)
                        .foregroundStyle(DS.Palette.text4)
                }
                .frame(width: 54, alignment: .leading)
                VStack(alignment: .leading, spacing: DS.Spacing.tight) {
                    HStack(alignment: .top, spacing: DS.Spacing.tight) {
                        Text(block.name)
                            .font(DS.Typography.bodyStrong)
                            .foregroundStyle(block.isRest ? DS.Palette.text3 : DS.Palette.text1)
                            .fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 4)
                        LSTag(text: block.isRest ? "REST" : "STUDY", tone: block.isRest ? .ghost : .red)
                    }
                    Text(block.reason)
                        .font(DS.Typography.small)
                        .foregroundStyle(DS.Palette.text4)
                        .fixedSize(horizontal: false, vertical: true)
                        .lineSpacing(3)
                    Text("\(block.rangeText) · \(block.minutes) 分钟 · 不提醒")
                        .font(DS.Typography.label)
                        .foregroundStyle(DS.Palette.text3)
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(block.isRest ? "休息" : "学习")，\(block.rangeText)，\(block.name)，\(block.minutes) 分钟，不提醒")
        .accessibilityValue(block.reason)
    }

    private func previewReasons(_ value: AutoPlanPreview) -> some View {
        VStack(alignment: .leading, spacing: DS.Spacing.control) {
            LSSection(index: "02", title: "数据依据", trailing: "LOCAL")
            if value.candidateReasons.isEmpty {
                Text("没有可匹配的待办、到期错题、今日三题或薄弱知识点。")
                    .font(DS.Typography.small)
                    .foregroundStyle(DS.Palette.text4)
            } else {
                DSCard {
                    VStack(alignment: .leading, spacing: DS.Spacing.sm) {
                        ForEach(value.candidateReasons) { candidate in
                            VStack(alignment: .leading, spacing: DS.Spacing.xs) {
                                HStack(spacing: DS.Spacing.tight) {
                                    Rectangle().fill(DS.Palette.accent).frame(width: 3, height: 9)
                                    Text(candidate.source.title)
                                        .font(DS.Typography.label)
                                        .tracking(0.8)
                                        .foregroundStyle(DS.Palette.text3)
                                }
                                Text(candidate.reason)
                                    .font(DS.Typography.small)
                                    .foregroundStyle(DS.Palette.text2)
                                    .fixedSize(horizontal: false, vertical: true)
                                    .lineSpacing(3)
                            }
                        }
                    }
                }
            }
        }
    }

    private func conflictCard(_ conflicts: [String]) -> some View {
        guidanceCard("已跳过的冲突", lines: conflicts)
    }

    private func guidanceCard(_ title: String, lines: [String], danger: Bool = false) -> some View {
        DSCard {
            VStack(alignment: .leading, spacing: DS.Spacing.sm) {
                LSCardHeader(kicker: title, tag: "\(lines.count)")
                ForEach(lines.indices, id: \.self) { index in
                    Text(lines[index])
                        .font(DS.Typography.small)
                        .foregroundStyle(danger ? DS.Palette.danger : DS.Palette.text3)
                        .fixedSize(horizontal: false, vertical: true)
                        .lineSpacing(3)
                }
            }
        }
    }

    private func guidance(_ text: String, tint: Color) -> some View {
        Text(text)
            .font(DS.Typography.small)
            .foregroundStyle(tint)
            .fixedSize(horizontal: false, vertical: true)
            .lineSpacing(3)
            .padding(DS.Spacing.control)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(tint.opacity(0.07))
            .overlay(Rectangle().stroke(tint.opacity(0.3), lineWidth: 1))
    }

    // MARK: - 确认

    private func successCard(_ count: Int) -> some View {
        DSCard {
            VStack(alignment: .leading, spacing: DS.Spacing.tight) {
                LSCardHeader(kicker: "SAVED / 已写入计划", tag: "\(count) 项")
                Text(count == 0 ? "没有新增时间块，重复项已跳过。" : "已一次性写入 \(count) 个时间块。原任务保持不变，所有新块均不提醒。")
                    .font(DS.Typography.bodyStrong)
                    .foregroundStyle(DS.Palette.success)
                    .fixedSize(horizontal: false, vertical: true)
                    .lineSpacing(3)
            }
        }
        .accessibilityLabel(count == 0 ? "没有新增时间块" : "已写入 \(count) 个时间块")
    }

    @ViewBuilder
    private var actions: some View {
        if let insertedCount {
            Button {
                dismiss()
            } label: {
                Text("完成").frame(maxWidth: .infinity)
            }
            .buttonStyle(LSButtonStyle())
            .accessibilityLabel("完成，已写入 \(insertedCount) 个时间块")
        } else {
            HStack(spacing: DS.Spacing.sm) {
                Button {
                    dismiss()
                } label: {
                    Text("取消").frame(maxWidth: .infinity)
                }
                .buttonStyle(LSButtonStyle(kind: .ghost))
                .disabled(isSaving)

                Button {
                    save()
                } label: {
                    Text(isSaving ? "写入中…" : "确认写入 \(preview?.blocks.count ?? 0) 项")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(LSButtonStyle())
                .disabled(preview?.canConfirm != true || isSaving)
                .opacity(preview?.canConfirm == true && !isSaving ? 1 : 0.4)
                .accessibilityLabel("确认写入 \(preview?.blocks.count ?? 0) 个时间块")
            }
        }
    }

    private func generatePreview() {
        guard !isSaving else { return }
        do {
            let request = try AutoPlanParser.parse(input)
            preview = AutoPlanEngine.preview(request: request, store: store)
            parseError = nil
            insertedCount = nil
        } catch {
            preview = nil
            parseError = error.localizedDescription
        }
    }

    private func save() {
        guard !isSaving, insertedCount == nil, let preview, preview.canConfirm else { return }
        isSaving = true
        let count = store.addTasks(preview.tasks)
        savedDataVersion = store.dataVersion
        isSaving = false
        insertedCount = count
        onSaved(TaskDate.taskKey(for: preview.request.date))
    }

    private func dateLabel(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateFormat = "MM.dd EEEE"
        return formatter.string(from: date)
    }
}
