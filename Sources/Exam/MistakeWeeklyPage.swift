import SwiftUI

struct MistakeWeeklyPage: View {
    @EnvironmentObject private var store: LocalStore
    @State private var detail: ExamMistakeRecord?

    private var records: [ExamMistakeRecord] { ExamMistakeStore.records(from: store) }
    private var summary: MistakeWeeklySummary { MistakeWeeklySummary.build(records: records) }

    private var weekRecords: [ExamMistakeRecord] {
        let keys = Set(StudyPrintBuilder.weekRange().keys)
        return records.filter { record in
            let raw = record.lastWrongAt.isEmpty ? record.firstWrongAt : record.lastWrongAt
            guard let date = MistakeDate.parse(raw) else { return false }
            return keys.contains(TaskDate.dayFormatter.string(from: date))
        }
        .sorted { $0.lastWrongAt > $1.lastWrongAt }
    }

    var body: some View {
        LSPage(no: "WK", en: "ERROR LOOP", title: "错因周报",
               subtitle: "最近 7 天最常犯的三类错误，以及下一周怎么改。",
               sideTop: "\(summary.total) 次", sideBottom: "WEEK") {

            if summary.isEmpty {
                EmptyStateView(icon: "checkmark.seal",
                               title: "这周还没有错题",
                               message: "交卷或每日三题判错后，会按五类错因自动汇总到这里。")
            } else {
                topCard
                subjectCard
                adviceCard
                mistakesCard
            }

            DSCard {
                VStack(alignment: .leading, spacing: DS.Spacing.tight) {
                    Text("闭环怎么走")
                        .font(DS.Typography.label)
                        .foregroundStyle(DS.Palette.text4)
                    Text("判错 → 选错因 → 做同考点变式 → 二次复盘 → 每周看 Top3。全部用规则与现有题库，不生成新题、不调用生成式 AI。")
                        .font(DS.Typography.small)
                        .foregroundStyle(DS.Palette.text3)
                        .lineSpacing(3)
                }
            }
        }
        .sheet(item: $detail) { record in
            MistakeDetailSheet(record: record)
        }
    }

    private var topCard: some View {
        DSCard {
            VStack(alignment: .leading, spacing: DS.Spacing.control) {
                LSCardHeader(kicker: "TOP 3 / 最常犯", tag: "\(summary.start) ~ \(summary.end)")
                ForEach(Array(summary.top.enumerated()), id: \.element.id) { index, item in
                    HStack(spacing: DS.Spacing.control) {
                        Text("0\(index + 1)")
                            .font(DS.Typography.numericSmall)
                            .foregroundStyle(item.tag.color)
                            .frame(width: 30, alignment: .leading)
                        VStack(alignment: .leading, spacing: DS.Spacing.xxs) {
                            HStack(spacing: DS.Spacing.tight) {
                                Image(systemName: item.tag.icon)
                                    .font(DS.Typography.micro.weight(.semibold))
                                    .foregroundStyle(item.tag.color)
                                Text(item.tag.title)
                                    .font(DS.Typography.bodyStrong)
                                    .foregroundStyle(DS.Palette.text1)
                            }
                            Text("本周 \(item.count) 次")
                                .font(DS.Typography.small)
                                .foregroundStyle(DS.Palette.text4)
                        }
                        Spacer(minLength: 4)
                        LSProgressBar(value: Double(item.count) / Double(max(1, summary.top.first?.count ?? 1)))
                            .frame(width: 92)
                    }
                    .padding(.vertical, DS.Spacing.tight)
                    if index < summary.top.count - 1 {
                        Rectangle().fill(DS.Palette.separator).frame(height: 1)
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var subjectCard: some View {
        if !summary.subjectCounts.isEmpty {
            DSCard {
                VStack(alignment: .leading, spacing: DS.Spacing.sm) {
                    LSCardHeader(kicker: "SUBJECT / 科目分布", tag: "\(summary.subjectCounts.count) 科")
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: DS.Spacing.tight) {
                            ForEach(Array(summary.subjectCounts.sorted { $0.value > $1.value }.enumerated()), id: \.offset) { _, pair in
                                Chip(text: "\(pair.key) \(pair.value)", tint: DS.Palette.subject(pair.key))
                            }
                        }
                    }
                }
            }
        }
    }

    private var adviceCard: some View {
        DSCard {
            VStack(alignment: .leading, spacing: DS.Spacing.sm) {
                LSCardHeader(kicker: "NEXT / 下周怎么改", tag: "RULE-BASED")
                ForEach(summary.top) { item in
                    VStack(alignment: .leading, spacing: DS.Spacing.xxs) {
                        Text(item.tag.title)
                            .font(DS.Typography.bodyStrong)
                            .foregroundStyle(item.tag.color)
                        Text(item.tag.advice)
                            .font(DS.Typography.small)
                            .foregroundStyle(DS.Palette.text3)
                            .lineSpacing(3)
                    }
                    .padding(.vertical, DS.Spacing.xs)
                }
            }
        }
    }

    private var mistakesCard: some View {
        VStack(alignment: .leading, spacing: DS.Spacing.sm) {
            LSSection(index: "01", title: "本周错题", trailing: "\(weekRecords.count)")
            ForEach(weekRecords.prefix(12)) { record in
                Button {
                    detail = record
                } label: {
                    DSCard(padding: DS.Spacing.md) {
                        VStack(alignment: .leading, spacing: DS.Spacing.tight) {
                            HStack(spacing: DS.Spacing.tight) {
                                Chip(text: record.subjectText, tint: DS.Palette.subject(record.subjectText))
                                Chip(text: MistakeReasonTag.resolve(record.reasonTag).title,
                                     tint: MistakeReasonTag.resolve(record.reasonTag).color)
                                Spacer(minLength: 0)
                                Text(MistakeDate.short(record.lastWrongAt))
                                    .font(DS.Typography.label)
                                    .foregroundStyle(DS.Palette.text5)
                            }
                            Text(record.stem)
                                .font(DS.Typography.small)
                                .foregroundStyle(DS.Palette.text2)
                                .lineLimit(2)
                                .multilineTextAlignment(.leading)
                            Text("点开可改错因，或进入变式二刷")
                                .font(DS.Typography.label)
                                .foregroundStyle(DS.Palette.text5)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                .buttonStyle(.plain)
            }
        }
    }
}