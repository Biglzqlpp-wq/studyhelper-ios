import SwiftUI

// MARK: - 双端同口径 8 视图可切换学情坐标引擎（iOS 主页卡片 + 全屏叠加对比）

enum StudyCurveMetric: String, CaseIterable, Identifiable {
    case roiQuadrant = "roi_quadrant"
    case score = "score"
    case rank = "rank"
    case homeworkTime = "homework_time"
    case accuracy = "accuracy"
    case mastery = "mastery"
    case energyEfficiency = "energy_efficiency"
    case reasons = "reasons"

    var id: String { rawValue }

    var label: String {
        switch self {
        case .roiQuadrant: return "提分四象限"
        case .score: return "成绩曲线"
        case .rank: return "年级位次"
        case .homeworkTime: return "作业耗时"
        case .accuracy: return "独立正确率"
        case .mastery: return "四阶掌握"
        case .energyEfficiency: return "精力×效率"
        case .reasons: return "失因排行"
        }
    }
}

struct CurveDataPoint: Identifiable {
    let id = UUID()
    let label: String
    let value: Double
}

struct CurveSeries: Identifiable {
    let id = UUID()
    let name: String
    let color: Color
    let dashed: Bool
    let points: [CurveDataPoint]
}

struct ScatterROIPoint: Identifiable {
    let id = UUID()
    let label: String
    let xDifficulty: Double // 0..100
    let yLossWeight: Double // 0..100
    let color: Color
}

/// 独立大气的 8 视图可切换坐标大卡（支持放入主页第 5 层，也支持全屏放大与多曲线叠加）
struct StudyCurvesCardView: View {
    @ObservedObject private var slipStore = ScoreSlipStore.shared
    @ObservedObject private var pacer = HomeworkPacerStore.shared
    @ObservedObject private var reviewStore = ExamReviewV3Store.shared
    @ObservedObject private var eventStore = LearningEventStore.shared

    var allowFullScreenLink: Bool = true
    var chartHeight: CGFloat = 195

    @State private var selectedMetric: StudyCurveMetric = .roiQuadrant
    @State private var selectedSubject: String = "总分"
    @State private var overlayAccuracy: Bool = false

    private let scoreSubjects = ["总分", "数学", "物理", "化学", "英语", "语文", "生物"]

    var body: some View {
        DSCard(padding: DS.Layout.gutter) {
            VStack(alignment: .leading, spacing: DS.Spacing.md) {
                HStack(alignment: .center) {
                    HStack(spacing: DS.Spacing.sm) {
                        FourPointStarShape()
                            .fill(DS.Palette.brass)
                            .frame(width: 11, height: 11)
                        VStack(alignment: .leading, spacing: DS.Spacing.xxs) {
                            Text("星轨学情坐标 · \(selectedMetric.label)")
                                .font(DS.Typography.cardTitle)
                                .foregroundStyle(DS.Palette.text1)
                            Text("8 维度精准学情追踪 · 轻滑切换视角")
                                .font(DS.Typography.small)
                                .foregroundStyle(DS.Palette.text3)
                        }
                    }
                    Spacer()
                    if allowFullScreenLink {
                        NavigationLink {
                            StudyCurvesFullPage()
                        } label: {
                            Text("全屏对比 ›")
                                .font(DS.Typography.small.weight(.bold))
                                .foregroundStyle(DS.Palette.brass)
                                .padding(.horizontal, DS.Spacing.sm).padding(.vertical, DS.Spacing.xs)
                                .background(DS.Palette.brass.opacity(0.14))
                                .clipShape(Capsule())
                        }
                        .buttonStyle(.plain)
                    }
                }

                // 8 视图圆润星轨胶囊切换条
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: DS.Spacing.tight) {
                        ForEach(StudyCurveMetric.allCases) { m in
                            let on = selectedMetric == m
                            Button(m.label) {
                                DSHaptics.tap()
                                withAnimation(.spring(response: 0.25, dampingFraction: 0.82)) {
                                    selectedMetric = m
                                }
                            }
                            .font(.system(size: 11.5, weight: on ? .bold : .medium))
                            .foregroundStyle(on ? Color.black : DS.Palette.text2)
                            .padding(.horizontal, DS.Spacing.control)
                            .padding(.vertical, DS.Spacing.tight)
                            .background(on ? DS.Palette.brass : DS.Palette.card3)
                            .clipShape(Capsule())
                            .overlay(Capsule().stroke(on ? DS.Palette.brass : DS.Palette.separator, lineWidth: 1))
                        }
                    }
                }

                // 成绩曲线专属单科切换 + 叠加选项
                if selectedMetric == .score {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: DS.Spacing.tight) {
                            ForEach(scoreSubjects, id: \.self) { sub in
                                Button(sub) {
                                    DSHaptics.tap()
                                    selectedSubject = sub
                                }
                                .font(.system(size: 11, weight: selectedSubject == sub ? .bold : .regular))
                                .foregroundStyle(selectedSubject == sub ? Color.white : DS.Palette.text3)
                                .padding(.horizontal, DS.Spacing.sm)
                                .padding(.vertical, DS.Spacing.xs)
                                .background(selectedSubject == sub ? DS.Palette.accent : DS.Palette.canvas)
                                .overlay(Rectangle().stroke(DS.Palette.separator, lineWidth: 1))
                            }
                            if !allowFullScreenLink {
                                Button(overlayAccuracy ? "✓ 已叠加正确率" : "+ 叠加正确率") {
                                    overlayAccuracy.toggle()
                                }
                                .font(DS.Typography.micro.weight(.semibold))
                                .foregroundStyle(overlayAccuracy ? DS.Palette.success : DS.Palette.text3)
                                .padding(.horizontal, DS.Spacing.sm)
                                .padding(.vertical, DS.Spacing.xs)
                                .background(DS.Palette.canvas)
                                .overlay(Rectangle().stroke(overlayAccuracy ? DS.Palette.success : DS.Palette.separator, lineWidth: 1))
                            }
                        }
                    }
                }

                // 星轨坐标图主体绘制区（微妙星象同心圆弧 + 高对比冰银网格）
                chartBody
                    .frame(height: chartHeight)
                    .padding(DS.Spacing.md)
                    .background {
                        ZStack {
                            DS.Palette.canvas.opacity(0.92)
                            Circle()
                                .stroke(DS.Palette.cold.opacity(0.10), lineWidth: 0.8)
                                .frame(width: 240, height: 240)
                                .offset(x: 90, y: -40)
                            Circle()
                                .stroke(DS.Palette.brass.opacity(0.08), lineWidth: 0.8)
                                .frame(width: 150, height: 150)
                                .offset(x: 90, y: -40)
                        }
                        .clipped()
                    }
                    .clipShape(RoundedRectangle(cornerRadius: DS.Layout.control))
                    .overlay(RoundedRectangle(cornerRadius: DS.Layout.control).stroke(DS.Palette.cold.opacity(0.24), lineWidth: 1))

                // 底部行动入口（清晰单一，不杂乱）
                HStack {
                    NavigationLink {
                        ScoreSlipScanPage()
                    } label: {
                        Label("拍成绩条记新分", systemImage: "camera")
                            .font(DS.Typography.small.weight(.semibold))
                            .foregroundStyle(DS.Palette.brass)
                    }
                    .buttonStyle(.plain)

                    Spacer()

                    NavigationLink {
                        ExamCountdownPlannerPage()
                    } label: {
                        Text("考前倒推排期 ›")
                            .font(DS.Typography.small)
                            .foregroundStyle(DS.Palette.text3)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    @ViewBuilder
    private var chartBody: some View {
        switch selectedMetric {
        case .roiQuadrant:
            roiScatterCanvas
        case .reasons:
            barChartCanvas(points: buildReasonBars(), barColor: DS.Palette.warning, unit: "次")
        case .mastery:
            barChartCanvas(points: buildMasteryBars(), barColor: DS.Palette.success, unit: "题")
        case .rank:
            lineChartCanvas(series: buildRankSeries(), invertY: true, unit: "名")
        case .homeworkTime:
            lineChartCanvas(series: buildHomeworkSeries(), invertY: false, unit: "分")
        case .accuracy:
            lineChartCanvas(series: buildAccuracySeries(), invertY: false, unit: "%")
        case .energyEfficiency:
            lineChartCanvas(series: buildEnergyEfficiencySeries(), invertY: false, unit: "%")
        case .score:
            let base = buildScoreSeries()
            let all = overlayAccuracy ? (base + buildAccuracySeries()) : base
            lineChartCanvas(series: all, invertY: false, unit: "%")
        }
    }

    // MARK: - 1. 提分性价比四象限散点图

    private var roiScatterCanvas: some View {
        let pts = buildROIPoints()
        let isSample = reviewStore.sessions.isEmpty
        return GeometryReader { geo in
            let w = geo.size.width
            let h = geo.size.height
            let padL: CGFloat = 24
            let padB: CGFloat = 20
            let pw = max(10, w - padL - 10)
            let ph = max(10, h - padB - 14)

            ZStack(alignment: .topLeading) {
                // 左上黄金提分区柔和渐变光晕
                LinearGradient(
                    colors: [DS.Palette.success.opacity(0.14), DS.Palette.success.opacity(0.03)],
                    startPoint: .topLeading, endPoint: .bottomTrailing
                )
                .frame(width: pw * 0.5, height: ph * 0.5)
                .offset(x: padL, y: 10)

                // 中轴星轨虚线 + 坐标轴
                Path { p in
                    p.move(to: CGPoint(x: padL, y: 10 + ph * 0.5))
                    p.addLine(to: CGPoint(x: padL + pw, y: 10 + ph * 0.5))
                    p.move(to: CGPoint(x: padL + pw * 0.5, y: 10))
                    p.addLine(to: CGPoint(x: padL + pw * 0.5, y: 10 + ph))
                }
                .stroke(DS.Palette.cold.opacity(0.32), style: StrokeStyle(lineWidth: 0.9, dash: [4, 4]))

                Path { p in
                    p.move(to: CGPoint(x: padL, y: 10))
                    p.addLine(to: CGPoint(x: padL, y: 10 + ph))
                    p.addLine(to: CGPoint(x: padL + pw, y: 10 + ph))
                }
                .stroke(DS.Palette.cold.opacity(0.55), lineWidth: 1.1)

                HStack(spacing: DS.Spacing.xs) {
                    Circle().fill(DS.Palette.success).frame(width: 6, height: 6)
                    Text("黄金提分区（优先补）")
                        .font(DS.Typography.micro.weight(.bold))
                        .foregroundStyle(DS.Palette.success)
                }
                .offset(x: padL + 6, y: 14)

                HStack(spacing: DS.Spacing.xs) {
                    Circle().fill(DS.Palette.brass).frame(width: 6, height: 6)
                    Text("重点攻坚区")
                        .font(DS.Typography.micro.weight(.bold))
                        .foregroundStyle(DS.Palette.brass)
                }
                .offset(x: padL + pw * 0.5 + 6, y: 14)

                Text(isSample ? "示例（录复盘后自动替换为个人真实坐标）" : "好补 ──▶ 难补")
                    .font(DS.Typography.micro)
                    .foregroundStyle(DS.Palette.text4)
                    .offset(x: padL + 4, y: 10 + ph + 4)

                ForEach(pts) { pt in
                    let cx = padL + (pt.xDifficulty / 100.0) * pw
                    let cy = 10 + (1.0 - pt.yLossWeight / 100.0) * ph
                    HStack(spacing: DS.Spacing.xxs) {
                        Circle().fill(pt.color).frame(width: 9, height: 9)
                        Text(pt.label)
                            .font(DS.Typography.micro.weight(.semibold))
                            .foregroundStyle(DS.Palette.text1)
                            .lineLimit(1)
                    }
                    .position(x: min(w - 46, max(padL + 36, cx)), y: min(10 + ph - 10, max(26, cy)))
                }
            }
        }
    }

    // MARK: - 2. 折线坐标图（支持多曲线叠加 + 年级位次 Y 轴反转）

    private func lineChartCanvas(series: [CurveSeries], invertY: Bool, unit: String) -> some View {
        let nonEmpty = series.filter { !$0.points.isEmpty }
        guard let first = nonEmpty.first, !first.points.isEmpty else {
            return AnyView(emptyCurveNotice)
        }

        let allVals = nonEmpty.flatMap { $0.points.map(\.value) }
        let rawMin = allVals.min() ?? 0
        let rawMax = allVals.max() ?? 100
        let minV = rawMin == rawMax ? max(0, rawMin - 10) : max(0, rawMin - (rawMax - rawMin) * 0.15)
        let maxV = rawMin == rawMax ? rawMax + 10 : rawMax + (rawMax - rawMin) * 0.15
        let calcY: (Double, CGFloat, CGFloat) -> CGFloat = { v, padT, ph in
            let ratio = (v - minV) / max(0.001, maxV - minV)
            return invertY ? (padT + ratio * ph) : (padT + (1.0 - ratio) * ph)
        }

        return AnyView(
            VStack(spacing: DS.Spacing.xs) {
                GeometryReader { geo in
                    let padL: CGFloat = 32
                    let padR: CGFloat = 12
                    let padT: CGFloat = 12
                    let padB: CGFloat = 22
                    let pw = max(10, geo.size.width - padL - padR)
                    let ph = max(10, geo.size.height - padT - padB)

                    ZStack(alignment: .topLeading) {
                        // 网格线与 Y 刻度
                        ForEach(0..<4, id: \.self) { i in
                            let val = minV + (maxV - minV) * Double(i) / 3.0
                            let y = calcY(val, padT, ph)
                            Path { p in
                                p.move(to: CGPoint(x: padL, y: y))
                                p.addLine(to: CGPoint(x: padL + pw, y: y))
                            }
                            .stroke(DS.Palette.separator, lineWidth: 0.8)

                            Text("\(Int(round(val)))")
                                .font(DS.Typography.micro.monospaced())
                                .foregroundStyle(DS.Palette.text4)
                                .position(x: 15, y: y)
                        }

                        // 绘制每一条曲线
                        ForEach(nonEmpty) { s in
                            let pts = s.points
                            Path { p in
                                for (idx, pt) in pts.enumerated() {
                                    let x = padL + (pts.count > 1 ? CGFloat(idx) / CGFloat(pts.count - 1) * pw : pw * 0.5)
                                    let y = calcY(pt.value, padT, ph)
                                    if idx == 0 { p.move(to: CGPoint(x: x, y: y)) }
                                    else { p.addLine(to: CGPoint(x: x, y: y)) }
                                }
                            }
                            .stroke(s.color, style: StrokeStyle(lineWidth: 2.2, lineCap: .round, lineJoin: .round, dash: s.dashed ? [5, 4] : []))

                            ForEach(Array(pts.enumerated()), id: \.offset) { idx, pt in
                                let x = padL + (pts.count > 1 ? CGFloat(idx) / CGFloat(pts.count - 1) * pw : pw * 0.5)
                                let y = calcY(pt.value, padT, ph)
                                Circle()
                                    .fill(s.color)
                                    .frame(width: 6.5, height: 6.5)
                                    .position(x: x, y: y)
                            }
                        }

                        // X 轴标签
                        ForEach(Array(first.points.enumerated()), id: \.offset) { idx, pt in
                            let x = padL + (first.points.count > 1 ? CGFloat(idx) / CGFloat(first.points.count - 1) * pw : pw * 0.5)
                            Text(String(pt.label.prefix(5)))
                                .font(DS.Typography.micro)
                                .foregroundStyle(DS.Palette.text3)
                                .position(x: x, y: padT + ph + 11)
                        }
                    }
                }

                HStack(spacing: DS.Spacing.md) {
                    ForEach(nonEmpty) { s in
                        HStack(spacing: DS.Spacing.xs) {
                            Rectangle().fill(s.color).frame(width: 10, height: 2.5)
                            Text("\(s.name)\(s.points.last.map { " \(Int(round($0.value)))\(unit)" } ?? "")")
                                .font(DS.Typography.micro)
                                .foregroundStyle(DS.Palette.text2)
                        }
                    }
                    Spacer()
                }
            }
        )
    }

    // MARK: - 3. 柱状坐标图（失因排行 / 四阶掌握）

    private func barChartCanvas(points: [CurveDataPoint], barColor: Color, unit: String) -> some View {
        let total = points.reduce(0.0) { $0 + $1.value }
        guard total > 0 else { return AnyView(emptyCurveNotice) }
        let maxV = max(1.0, points.map(\.value).max() ?? 1.0)
        return AnyView(
            HStack(alignment: .bottom, spacing: DS.Spacing.sm) {
                ForEach(points) { pt in
                    VStack(spacing: DS.Spacing.xs) {
                        Text("\(Int(pt.value))\(unit)")
                            .font(DS.Typography.micro.monospaced().weight(.bold))
                            .foregroundStyle(DS.Palette.text2)
                        GeometryReader { g in
                            let h = max(4, CGFloat(pt.value / maxV) * g.size.height)
                            VStack {
                                Spacer(minLength: 0)
                                RoundedRectangle(cornerRadius: 2)
                                    .fill(barColor)
                                    .frame(height: h)
                            }
                        }
                        Text(String(pt.label.prefix(4)))
                            .font(DS.Typography.micro)
                            .foregroundStyle(DS.Palette.text3)
                            .lineLimit(1)
                    }
                    .frame(maxWidth: .infinity)
                }
            }
            .padding(.top, DS.Spacing.tight)
        )
    }

    private var emptyCurveNotice: some View {
        VStack(spacing: DS.Spacing.tight) {
            Spacer()
            Text("该维度暂无足够真实数据（绝不伪造曲线）")
                .font(DS.Typography.caption.weight(.semibold))
                .foregroundStyle(DS.Palette.text2)
            Text("拍下成绩条、开启晚自习作业计时或完成 1 次考后复盘后，这里会自动画出来。")
                .font(DS.Typography.small)
                .foregroundStyle(DS.Palette.text4)
                .multilineTextAlignment(.center)
            Spacer()
        }
        .frame(maxWidth: .infinity)
    }

    // MARK: - 8 维度真实数据构建

    private func buildROIPoints() -> [ScatterROIPoint] {
        var bucket: [String: (loss: Int, easy: Int, hard: Int)] = [:]
        for s in reviewStore.sessions {
            for e in s.entries {
                let k = "\(s.subject)·\(e.knowledgeTag)"
                var cur = bucket[k] ?? (0, 0, 0)
                cur.loss += 1
                let easyHit = e.reasons.contains(.reading) || e.reasons.contains(.calculation) || e.reasons.contains(.concept)
                if easyHit { cur.easy += 1 } else { cur.hard += 1 }
                bucket[k] = cur
            }
        }
        if bucket.isEmpty {
            return [
                ScatterROIPoint(label: "物理·基础选择", xDifficulty: 28, yLossWeight: 78, color: DS.Palette.success),
                ScatterROIPoint(label: "数学·导数单调", xDifficulty: 64, yLossWeight: 72, color: DS.Palette.brass),
                ScatterROIPoint(label: "语文·古诗易错", xDifficulty: 24, yLossWeight: 32, color: DS.Palette.cold),
                ScatterROIPoint(label: "数学·压轴(3)", xDifficulty: 84, yLossWeight: 26, color: DS.Palette.text4)
            ]
        }
        return bucket.prefix(8).map { key, v in
            let diff = max(14.0, min(90.0, Double(50 + v.hard * 16 - v.easy * 12)))
            let loss = max(18.0, min(92.0, Double(v.loss * 24 + 14)))
            let col: Color = (loss >= 50 && diff <= 55) ? DS.Palette.success : (loss >= 50 ? DS.Palette.brass : DS.Palette.cold)
            return ScatterROIPoint(label: key, xDifficulty: diff, yLossWeight: loss, color: col)
        }
    }

    private func buildScoreSeries() -> [CurveSeries] {
        let pts: [CurveDataPoint] = slipStore.records.suffix(8).compactMap { rec in
            guard let r = rec.rate(for: selectedSubject) else { return nil }
            return CurveDataPoint(label: rec.examName, value: r)
        }
        return [CurveSeries(name: "\(selectedSubject)得分率", color: Color(hex: 0x5BA4E6), dashed: false, points: pts)]
    }

    private func buildRankSeries() -> [CurveSeries] {
        let pts: [CurveDataPoint] = slipStore.records.suffix(8).compactMap { rec in
            guard let rk = rec.rank, rk > 0 else { return nil }
            return CurveDataPoint(label: rec.examName, value: Double(rk))
        }
        return [CurveSeries(name: "年级位次(越上越前)", color: DS.Palette.brass, dashed: false, points: pts)]
    }

    private func buildHomeworkSeries() -> [CurveSeries] {
        let hist = pacer.dailyHistory.suffix(8)
        let actual = hist.map { CurveDataPoint(label: $0.dateKey, value: Double($0.actualMinutes)) }
        let planned = hist.map { CurveDataPoint(label: $0.dateKey, value: Double($0.plannedMinutes)) }
        return [
            CurveSeries(name: "实际耗时", color: DS.Palette.accent, dashed: false, points: actual),
            CurveSeries(name: "计划预算", color: DS.Palette.brass, dashed: true, points: planned)
        ]
    }

    private func buildAccuracySeries() -> [CurveSeries] {
        var byDay: [String: (ok: Int, total: Int)] = [:]
        for ev in eventStore.events where ev.isIndependentAnswerEvidence {
            let day = String(ev.timestamp.prefix(10).suffix(5))
            var cur = byDay[day] ?? (0, 0)
            cur.total += 1
            if ev.result == "correct" { cur.ok += 1 }
            byDay[day] = cur
        }
        let sorted = byDay.keys.sorted().suffix(8)
        let pts = sorted.map { day -> CurveDataPoint in
            let v = byDay[day]!
            return CurveDataPoint(label: day, value: Double(v.ok) / Double(max(1, v.total)) * 100.0)
        }
        return [CurveSeries(name: "独立正确率", color: DS.Palette.success, dashed: false, points: pts)]
    }

    private func buildEnergyEfficiencySeries() -> [CurveSeries] {
        let acc = buildAccuracySeries()
        guard let first = acc.first, !first.points.isEmpty else { return [] }
        let energyVal: Double = {
            switch LocalPlannerV3Store.shared.energy {
            case .low: return 45
            case .medium: return 75
            case .high: return 95
            }
        }()
        let energyPts = first.points.map { CurveDataPoint(label: $0.label, value: energyVal) }
        return [
            CurveSeries(name: "独立效率%", color: Color(hex: 0x5BA4E6), dashed: false, points: first.points),
            CurveSeries(name: "精力基线", color: DS.Palette.brass, dashed: true, points: energyPts)
        ]
    }

    private func buildMasteryBars() -> [CurveDataPoint] {
        var counts: [MasteryEvidenceStage: Int] = [.unverified: 0, .corrected: 0, .independentOnce: 0, .spacedMastered: 0]
        for pack in reviewStore.generatedPacks {
            for item in pack.items {
                counts[item.mastery, default: 0] += 1
            }
        }
        return MasteryEvidenceStage.allCases.map { st in
            CurveDataPoint(label: st.label, value: Double(counts[st] ?? 0))
        }
    }

    private func buildReasonBars() -> [CurveDataPoint] {
        var counts: [ReviewReasonTag: Int] = [:]
        for s in reviewStore.sessions {
            for e in s.entries {
                for r in e.reasons { counts[r, default: 0] += 1 }
            }
        }
        return ReviewReasonTag.allCases.map { r in
            CurveDataPoint(label: r.rawValue, value: Double(counts[r] ?? 0))
        }
    }
}

struct StudyCurvesFullPage: View {
    var body: some View {
        LSPage(no: "CHART", en: "ANALYTICS", title: "全维度学情坐标中心",
               subtitle: "8 种真实数据曲线一键切换与叠加对比，所有图形与电脑端 FocusLock 同口径。",
               sideTop: "8 VIEWS", sideBottom: "REAL", back: true) {
            StudyCurvesCardView(allowFullScreenLink: false, chartHeight: 280)
        }
    }
}
