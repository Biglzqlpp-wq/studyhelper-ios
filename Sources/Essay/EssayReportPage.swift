import SwiftUI

/// 评分报告：先看总分与扣分，再核对每维原文证据，最后处理逐句升格建议。
struct EssayReportPage: View {
    let entry: EssayEntry
    var onDelete: () -> Void

    @State private var confirmDelete = false

    var body: some View {
        LSPage(no: "15", en: "REPORT", title: "批改报告",
               subtitle: entry.title,
               sideTop: entry.kindLabel, sideBottom: EssayDate.label(entry.createdAt)) {
            scoreCard
            dimensionSection
            issueSection
            strategyCard
            warningCard
            originalCard
            actionCard

            if entry.report.deduction > 0 {
                DSCard {
                    VStack(alignment: .leading, spacing: 6) {
                        LSCardHeader(kicker: "DEDUCTION / 字数扣分", tag: "-\(entry.report.deduction)")
                        Text("维度小计 \(entry.report.subtotal) 分，扣 \(entry.report.deduction) 分，最终 \(entry.report.total) 分。")
                            .font(DS.Typography.body)
                            .foregroundStyle(DS.Palette.text2)
                    }
                }
            }
        }
        .confirmationDialog("只从这台设备删除报告？服务端历史仍会保留。",
                            isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("从本机删除", role: .destructive) { onDelete() }
            Button("取消", role: .cancel) { confirmDelete = false }
        }
    }

    private var scoreCard: some View {
        DSCard {
            VStack(alignment: .leading, spacing: 12) {
                LSCardHeader(kicker: "RESULT / 练习估分", tag: entry.report.overallBand)
                HStack(alignment: .bottom, spacing: 10) {
                    Text("\(entry.report.total)")
                        .font(DS.Typography.numericLarge)
                        .foregroundStyle(DS.Palette.text1)
                        .contentTransition(.numericText())
                    Text("/ \(entry.report.maxScore)")
                        .font(DS.Typography.bodyStrong)
                        .foregroundStyle(DS.Palette.text4)
                        .padding(.bottom, 7)
                    Spacer()
                    Text(entry.report.countText)
                        .font(DS.Typography.label)
                        .foregroundStyle(DS.Palette.brass)
                        .padding(.bottom, 9)
                }
                ProgressView(value: entry.report.ratio)
                    .tint(DS.Palette.accent)
                    .scaleEffect(x: 1, y: 0.65, anchor: .center)
                Text(entry.report.summary)
                    .font(DS.Typography.body)
                    .foregroundStyle(DS.Palette.text2)
                    .lineSpacing(4)
                Text("全国卷参考口径 · 非官方阅卷结果")
                    .font(DS.Typography.small)
                    .foregroundStyle(DS.Palette.text4)
            }
        }
    }

    private var dimensionSection: some View {
        Group {
            LSSection(index: "01", title: "维度与证据", trailing: "\(entry.report.dimensions.count)")
            ForEach(entry.report.dimensions) { dimension in
                DSCard(padding: 12) {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text(dimension.title).font(DS.Typography.bodyStrong).foregroundStyle(DS.Palette.text1)
                            Text(dimension.band).font(DS.Typography.tag).foregroundStyle(DS.Palette.brass)
                            Spacer()
                            Text("\(dimension.score) / \(dimension.maxScore)")
                                .font(DS.Typography.numericSmall).foregroundStyle(DS.Palette.text2)
                        }
                        ProgressView(value: dimension.ratio)
                            .tint(dimension.ratio >= 0.75 ? DS.Palette.success : DS.Palette.warning)
                            .scaleEffect(x: 1, y: 0.55, anchor: .center)
                        Text(dimension.evidence)
                            .font(DS.Typography.small)
                            .foregroundStyle(DS.Palette.text3)
                            .lineSpacing(3)
                    }
                }
            }
        }
    }

    private var issueSection: some View {
        Group {
            LSSection(index: "02", title: "逐句问题与升格", trailing: "\(entry.report.issues.count)")
            ForEach(Array(entry.report.issues.enumerated()), id: \.element.id) { index, issue in
                issueCard(index: index + 1, issue: issue)
            }
        }
    }

    private func issueCard(index: Int, issue: EssayIssue) -> some View {
        DSCard(padding: 12) {
            VStack(alignment: .leading, spacing: 9) {
                HStack(spacing: 6) {
                    Text(String(format: "%02d", index))
                        .font(DS.Typography.tag).foregroundStyle(DS.Palette.accent)
                    Text("第 \(issue.sentenceIndex) 句 · \(issue.typeLabel)")
                        .font(DS.Typography.label).foregroundStyle(DS.Palette.text3)
                    Spacer()
                    Text(issue.severityLabel)
                        .font(DS.Typography.tag)
                        .foregroundStyle(issue.severity == "high" ? DS.Palette.danger : DS.Palette.warning)
                }
                Text(issue.title).font(DS.Typography.bodyStrong).foregroundStyle(DS.Palette.text1)
                Text(issue.explanation)
                    .font(DS.Typography.small).foregroundStyle(DS.Palette.text3).lineSpacing(3)

                VStack(alignment: .leading, spacing: 5) {
                    Text("原句").font(DS.Typography.tag).foregroundStyle(DS.Palette.text4)
                    Text(issue.sentence)
                        .font(DS.Typography.body).foregroundStyle(DS.Palette.text2).lineSpacing(4)
                        .textSelection(.enabled)
                }
                .padding(9)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(DS.Palette.card3)
                .overlay(alignment: .leading) {
                    Rectangle().fill(DS.Palette.danger.opacity(0.75)).frame(width: 2)
                }

                VStack(alignment: .leading, spacing: 5) {
                    Text("升格示例").font(DS.Typography.tag).foregroundStyle(DS.Palette.brass)
                    Text(issue.upgraded)
                        .font(DS.Typography.body).foregroundStyle(DS.Palette.text2).lineSpacing(4)
                        .textSelection(.enabled)
                }
                .padding(9)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(DS.Palette.brass.opacity(0.045))
                .overlay(alignment: .leading) {
                    Rectangle().fill(DS.Palette.brass.opacity(0.65)).frame(width: 2)
                }
            }
        }
    }

    private var strategyCard: some View {
        DSCard {
            VStack(alignment: .leading, spacing: 10) {
                LSCardHeader(kicker: "NEXT / 下一篇怎么改", tag: "ACTION")
                ForEach(Array(entry.report.strategy.enumerated()), id: \.offset) { index, item in
                    HStack(alignment: .top, spacing: 8) {
                        Text("\(index + 1).").font(DS.Typography.label).foregroundStyle(DS.Palette.accent)
                        Text(item).font(DS.Typography.body).foregroundStyle(DS.Palette.text2).lineSpacing(3)
                    }
                }
                if !entry.report.strengths.isEmpty {
                    Rectangle().fill(DS.Palette.separator).frame(height: 1)
                    Text("保留的优点").font(DS.Typography.label).foregroundStyle(DS.Palette.success)
                    ForEach(entry.report.strengths, id: \.self) { item in
                        Text("· " + item).font(DS.Typography.small).foregroundStyle(DS.Palette.text3)
                    }
                }
            }
        }
    }

    private var warningCard: some View {
        DSCard {
            VStack(alignment: .leading, spacing: 7) {
                LSCardHeader(kicker: "NOTICE / 判分边界", tag: "CHECK")
                ForEach(entry.report.warnings, id: \.self) { warning in
                    Text(warning).font(DS.Typography.small).foregroundStyle(DS.Palette.text3).lineSpacing(3)
                }
            }
        }
    }

    private var originalCard: some View {
        DisclosureGroup("查看题目与原文") {
            VStack(alignment: .leading, spacing: 10) {
                if !entry.prompt.isEmpty {
                    Text("题目材料").font(DS.Typography.label).foregroundStyle(DS.Palette.brass)
                    Text(entry.prompt).font(DS.Typography.small).foregroundStyle(DS.Palette.text3).lineSpacing(3)
                }
                Text("作文原文").font(DS.Typography.label).foregroundStyle(DS.Palette.brass)
                Text(entry.text).font(DS.Typography.body).foregroundStyle(DS.Palette.text2).lineSpacing(5)
                    .textSelection(.enabled)
            }
            .padding(.top, 10)
        }
        .font(DS.Typography.bodyStrong)
        .foregroundStyle(DS.Palette.text2)
        .padding(12)
        .background(DS.Palette.card)
        .overlay(Rectangle().stroke(DS.Palette.separator, lineWidth: 1))
    }

    private var actionCard: some View {
        HStack(spacing: 8) {
            ShareLink(item: shareText) {
                Label("分享报告", systemImage: "square.and.arrow.up").frame(maxWidth: .infinity)
            }
            .buttonStyle(LSButtonStyle(kind: .ghost))
            Button {
                confirmDelete = true
            } label: {
                Label("从本机删除", systemImage: "trash").frame(maxWidth: .infinity)
            }
            .buttonStyle(LSButtonStyle(kind: .danger, compact: true))
        }
    }

    private var shareText: String {
        var text = "StudyHelper 作文批改（练习估分）\n\(entry.kindLabel)：\(entry.report.total)/\(entry.report.maxScore) 分\n\n"
        text += entry.report.summary + "\n\n"
        for dimension in entry.report.dimensions {
            text += "\(dimension.title)：\(dimension.score)/\(dimension.maxScore)\n\(dimension.evidence)\n"
        }
        text += "\n优先改进：\n"
        for issue in entry.report.issues where issue.severity == "high" {
            text += "· \(issue.title)：\(issue.explanation)\n"
        }
        text += "\n全国卷参考口径，不等同于正式阅卷结果。"
        return text
    }
}

private extension EssayReport {
    var countText: String {
        "\(count) / \(targetCount) " + (maxScore == 60 ? "字" : "词")
    }
}
