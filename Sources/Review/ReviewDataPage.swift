import SwiftUI

// MARK: - 复习数据页

struct ReviewDataPage: View {
    @EnvironmentObject private var store: LocalStore
    @EnvironmentObject private var review: ReviewStore

    var body: some View {
        LSPage(no: "15.4", en: "REVIEW DATA", title: "复习数据",
               subtitle: "记忆强度、保持率、各科状态与检测记录。",
               sideTop: "\(review.doc.targets.count) POINTS",
               sideBottom: "SM-2") {
            ReviewDataContent()
        }
        .onAppear { review.prepare(store: store) }
    }
}

struct ReviewDataContent: View {
    @EnvironmentObject private var review: ReviewStore
    @EnvironmentObject private var placement: PlacementStore

    private var today: String { ReviewDate.key() }

    var body: some View {
        VStack(alignment: .leading, spacing: DS.Spacing.md) {
            HStack(spacing: DS.Spacing.sm) {
                LSKPI(label: "STRENGTH / 平均强度", value: "\(review.averageStrength)", hot: true)
                LSKPI(label: "DUE / 今日到期", value: "\(ReviewEngine.todayDueCount(review.doc, today: today))")
                LSKPI(label: "DONE / 今日完成", value: "\(review.todayDone)")
            }

            ReviewRetentionCard()

            LSSection(index: "01", title: "各科记忆强度", trailing: "\(review.subjectStats().count) 科")
            DSCard {
                VStack(alignment: .leading, spacing: DS.Spacing.control) {
                    if review.subjectStats().isEmpty {
                        Text("还没有复习目标。去知识网格选几个考点。")
                            .font(DS.Typography.small)
                            .foregroundStyle(DS.Palette.text4)
                    } else {
                        ForEach(review.subjectStats()) { stat in
                            HStack(spacing: DS.Spacing.sm) {
                                Text(stat.subject)
                                    .font(DS.Typography.bodyStrong)
                                    .foregroundStyle(DS.Palette.subject(stat.subject))
                                    .frame(width: 34, alignment: .leading)
                                LSProgressBar(value: Double(stat.averageStrength) / 100,
                                              tint: DS.Palette.subject(stat.subject), height: 4)
                                Text("\(stat.averageStrength)")
                                    .font(DS.Typography.label)
                                    .foregroundStyle(DS.Palette.text2)
                                    .frame(width: 26, alignment: .trailing)
                                Text("到期 \(stat.due)")
                                    .font(DS.Typography.label)
                                    .foregroundStyle(stat.due > 0 ? DS.Palette.danger : DS.Palette.text4)
                                    .frame(width: 48, alignment: .trailing)
                            }
                        }
                    }
                }
            }

            LSSection(index: "02", title: "成绩档案", trailing: placement.canGenerateAdvice ? "可出攻略" : "\(placement.completedSubjects.count)/7")
            DSCard(padding: DS.Spacing.md) {
                if placement.hasAny {
                    VStack(alignment: .leading, spacing: DS.Spacing.sm) {
                        ForEach(KnowledgeSubject.allCases) { subject in
                            if let record = placement.latest(for: subject.rawValue) {
                                HStack(spacing: DS.Spacing.sm) {
                                    Text(subject.rawValue)
                                        .font(DS.Typography.body)
                                        .foregroundStyle(DS.Palette.subject(subject.rawValue))
                                        .frame(width: 34, alignment: .leading)
                                    Text("\(Int(record.score)) / \(Int(record.fullScore))")
                                        .font(DS.Typography.numericSmall)
                                        .foregroundStyle(DS.Palette.text1)
                                    Spacer()
                                    Text(record.examName.isEmpty ? (record.examDate.isEmpty ? "未填日期" : record.examDate) : record.examName)
                                        .font(DS.Typography.label)
                                        .foregroundStyle(DS.Palette.text4)
                                        .lineLimit(1)
                                    if record.image != nil {
                                        Image(systemName: "photo")
                                            .font(DS.Typography.micro)
                                            .foregroundStyle(DS.Palette.brass)
                                    }
                                }
                                .padding(.vertical, DS.Spacing.xs)
                                .overlay(alignment: .bottom) {
                                    Rectangle().fill(DS.Palette.separator).frame(height: 1)
                                }
                            }
                        }
                        Text("攻略按 成绩 45% · 错题 25% · 记忆强度 20% · 停学天数 10% 排序，结论带具体数字。")
                            .font(DS.Typography.small)
                            .foregroundStyle(DS.Palette.text5)
                            .lineSpacing(3)
                    }
                } else {
                    Text("还没有填报成绩。填 3 科、且包含语文/数学/英语之一，就能生成攻略。")
                        .font(DS.Typography.small)
                        .foregroundStyle(DS.Palette.text4)
                        .lineSpacing(3)
                }
            }

            LSSection(index: "03", title: "历史检测", trailing: "\(review.doc.logs.count)")
            DSCard(padding: DS.Spacing.md) {
                VStack(spacing: 0) {
                    if review.doc.logs.isEmpty {
                        Text("还没有检测记录。")
                            .font(DS.Typography.small)
                            .foregroundStyle(DS.Palette.text4)
                    } else {
                        ForEach(review.recentLogs(limit: 20)) { log in
                            logRow(log)
                        }
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func logRow(_ log: ReviewLog) -> some View {
        let target = review.doc.targets[log.key]
        let grade = ReviewGrade(rawValue: log.grade) ?? .hard
        return HStack(alignment: .top, spacing: DS.Spacing.sm) {
            Rectangle()
                .fill(grade.tint)
                .frame(width: 3, height: 26)
            VStack(alignment: .leading, spacing: DS.Spacing.xs) {
                Text(target?.name ?? log.key)
                    .font(DS.Typography.body)
                    .foregroundStyle(DS.Palette.text1)
                    .lineLimit(1)
                Text("\(log.date) · \(grade.title) · \(log.minutes) 分钟 · 答对 \(Int(log.accuracy * 100))%")
                    .font(DS.Typography.small)
                    .foregroundStyle(DS.Palette.text5)
            }
            Spacer(minLength: 4)
            Text("\(log.beforeStrength)→\(log.afterStrength)")
                .font(DS.Typography.label)
                .foregroundStyle(DS.Palette.text3)
        }
        .padding(.vertical, DS.Spacing.tight)
        .overlay(alignment: .bottom) {
            Rectangle().fill(DS.Palette.separator).frame(height: 1)
        }
    }
}

// MARK: - 保持率曲线

struct ReviewRetentionCard: View {
    @EnvironmentObject private var review: ReviewStore

    private var values: [Double] {
        review.aggregateRetention(days: 14)
    }

    var body: some View {
        DSCard {
            VStack(alignment: .leading, spacing: DS.Spacing.control) {
                LSCardHeader(kicker: "RETENTION / 未来 14 天聚合保持率",
                             tag: values.isEmpty ? "无目标" : "\(Int(average * 100))%")
                if values.isEmpty {
                    Text("加入考点后，这里会按 τ = 间隔 / −ln(0.9) 预测整体记忆保持率。")
                        .font(DS.Typography.small)
                        .foregroundStyle(DS.Palette.text4)
                        .lineSpacing(3)
                } else {
                    ReviewSparkline(values: values)
                    HStack {
                        Text("今天")
                        Spacer()
                        Text("7 天后")
                        Spacer()
                        Text("14 天后")
                    }
                    .font(DS.Typography.label)
                    .foregroundStyle(DS.Palette.text5)
                    Text("曲线按每个考点的计划复习日 R=0.9 推算；低于 60% 的考点会进入衰退列表。")
                        .font(DS.Typography.small)
                        .foregroundStyle(DS.Palette.text5)
                        .lineSpacing(3)
                }
            }
        }
    }

    private var average: Double {
        guard !values.isEmpty else { return 0 }
        return values.reduce(0, +) / Double(values.count)
    }
}

struct ReviewSparkline: View {
    let values: [Double]
    var height: CGFloat = 66
    var tint: Color = DS.Palette.accent

    var body: some View {
        GeometryReader { geo in
            let width = geo.size.width
            let h = geo.size.height
            ZStack {
                ForEach(0..<4, id: \.self) { index in
                    Path { path in
                        let y = h * CGFloat(index) / 3
                        path.move(to: CGPoint(x: 0, y: y))
                        path.addLine(to: CGPoint(x: width, y: y))
                    }
                    .stroke(DS.Palette.separator, lineWidth: 1)
                }
                linePath(width: width, height: h)
                    .stroke(tint, style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
                ForEach(Array(values.enumerated()), id: \.offset) { index, value in
                    Circle()
                        .fill(tint)
                        .frame(width: 3.5, height: 3.5)
                        .position(point(index: index, value: value, width: width, height: h))
                }
            }
        }
        .frame(height: height)
        .overlay(alignment: .topTrailing) {
            Text("目标 90%")
                .font(DS.Typography.tag)
                .foregroundStyle(DS.Palette.text5)
        }
    }

    private func linePath(width: CGFloat, height: CGFloat) -> Path {
        var path = Path()
        for (index, value) in values.enumerated() {
            let p = point(index: index, value: value, width: width, height: height)
            if index == 0 { path.move(to: p) } else { path.addLine(to: p) }
        }
        return path
    }

    private func point(index: Int, value: Double, width: CGFloat, height: CGFloat) -> CGPoint {
        let x = values.count > 1 ? width * CGFloat(index) / CGFloat(values.count - 1) : width / 2
        let clamped = max(0, min(1, value))
        let y = height - height * CGFloat(clamped)
        return CGPoint(x: x, y: y)
    }
}
