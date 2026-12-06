import SwiftUI

private enum EssayReportTab: String, CaseIterable {
    case overview = "总览"
    case issues = "改稿"
    case diff = "对比与原文"
}

/// Today OS 批改报告（v1.2 重构版）：紧凑分数头（离线显区间）+ 3 分段（总览 / 改稿 / 对比与原文）
struct EssayReportPage: View {
    let entry: EssayEntry
    var onSaveRevision: ((String, [String], [String]) -> Void)? = nil
    var onDelete: () -> Void

    @State private var activeTab: EssayReportTab = .overview
    @State private var confirmDelete = false
    @State private var draftRevision: String = ""
    @State private var acceptedIds: Set<String> = []
    @State private var rejectedIds: Set<String> = []

    var body: some View {
        NavigationStack {
            LSPage(no: "15", en: "REPORT", title: "批改报告",
                   subtitle: entry.title,
                   sideTop: entry.kindLabel, sideBottom: EssayDate.label(entry.createdAt)) {
                compactHeroHeader
                reportTabBar

                switch activeTab {
                case .overview:
                    overviewSection
                case .issues:
                    issuesSection
                case .diff:
                    diffAndOriginalSection
                }
            }
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        ShareLink(item: shareText) {
                            Label("分享报告", systemImage: "square.and.arrow.up")
                        }
                        Button(role: .destructive) {
                            confirmDelete = true
                        } label: {
                            Label("从本机删除", systemImage: "trash")
                        }
                    } label: {
                        Image(systemName: "ellipsis.circle")
                            .foregroundStyle(DS.Palette.text2)
                    }
                }
            }
            .onAppear {
                if draftRevision.isEmpty {
                    draftRevision = entry.revisions?.last?.text ?? entry.text
                }
            }
            .confirmationDialog("只从这台设备删除报告？", isPresented: $confirmDelete, titleVisibility: .visible) {
                Button("从本机删除", role: .destructive) { onDelete() }
                Button("取消", role: .cancel) { confirmDelete = false }
            }
        }
    }

    // MARK: - 紧凑分数头（离线显区间，扣分与个人基线直接并入头部）

    private var compactHeroHeader: some View {
        DSCard(padding: 14) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .firstTextBaseline) {
                    Text(entry.report.displayScoreText)
                        .font(DS.Typography.numericLarge)
                        .foregroundStyle(DS.Palette.text1)
                    Text("/ \(entry.report.maxScore)")
                        .font(DS.Typography.bodyStrong)
                        .foregroundStyle(DS.Palette.text4)
                    Spacer()
                    Text(sourceBadgeTitle)
                        .font(DS.Typography.tag)
                        .padding(.horizontal, 8).padding(.vertical, 4)
                        .foregroundStyle(entry.report.isOffline ? DS.Palette.brass : DS.Palette.success)
                        .background((entry.report.isOffline ? DS.Palette.brass : DS.Palette.success).opacity(0.12))
                        .overlay(Rectangle().stroke(entry.report.isOffline ? DS.Palette.brass : DS.Palette.success, lineWidth: 1))
                }

                HStack(spacing: 10) {
                    Text(entry.report.overallBand).font(DS.Typography.small.weight(.semibold)).foregroundStyle(DS.Palette.brass)
                    Text("·").foregroundStyle(DS.Palette.text4)
                    Text("\(entry.report.count)/\(entry.report.targetCount) \(entry.category.unit)").font(DS.Typography.small).foregroundStyle(DS.Palette.text3)
                    if entry.report.deduction > 0 {
                        Text("· 扣 \(entry.report.deduction) 分").font(DS.Typography.small).foregroundStyle(DS.Palette.danger)
                    }
                }

                Text(entry.report.summary)
                    .font(DS.Typography.body)
                    .foregroundStyle(DS.Palette.text2)
                    .lineSpacing(4)

                if let baseline = entry.report.personalBaseline, let note = baseline.note {
                    Text(note)
                        .font(DS.Typography.small)
                        .foregroundStyle(DS.Palette.success)
                        .padding(8)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(DS.Palette.success.opacity(0.08))
                }
            }
        }
    }

    private var sourceBadgeTitle: String {
        if entry.report.isOfflineDeep { return "离线深评 · 本地模型" }
        if entry.report.isOffline { return "离线快评 · 保形区间" }
        return "在线 AI 批改"
    }

    private var reportTabBar: some View {
        HStack(spacing: 6) {
            ForEach(EssayReportTab.allCases, id: \.self) { tab in
                Button {
                    activeTab = tab
                } label: {
                    let badge = tab == .issues ? " (\(entry.report.issues.count))" : ""
                    Text(tab.rawValue + badge)
                        .font(DS.Typography.small.weight(.semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 8)
                        .foregroundStyle(activeTab == tab ? DS.Palette.text1 : DS.Palette.text3)
                        .background(activeTab == tab ? DS.Palette.accentSoft : DS.Palette.card)
                        .overlay(Rectangle().stroke(activeTab == tab ? DS.Palette.accent : DS.Palette.separator, lineWidth: 1))
                }
                .buttonStyle(.plain)
            }
        }
    }

    // MARK: - Tab 1: 总览（合并维度卡 + L3 一致性 + 策略）

    private var overviewSection: some View {
        VStack(spacing: DS.Spacing.sm) {
            // 合并 3 维到一张紧凑维度卡（离线显示区间带）
            DSCard(padding: 12) {
                VStack(alignment: .leading, spacing: 12) {
                    LSCardHeader(kicker: "DIMENSIONS · 评分维度与依据", tag: "\(entry.report.dimensions.count) 维")
                    ForEach(Array(entry.report.dimensions.enumerated()), id: \.element.id) { idx, dim in
                        if idx > 0 { Rectangle().fill(DS.Palette.separator).frame(height: 1) }
                        VStack(alignment: .leading, spacing: 6) {
                            HStack {
                                Text(dim.title).font(DS.Typography.bodyStrong).foregroundStyle(DS.Palette.text1)
                                Text(dim.band).font(DS.Typography.tag).foregroundStyle(DS.Palette.brass)
                                Spacer()
                                let scoreTxt = (dim.scoreLow != nil && dim.scoreHigh != nil)
                                    ? "\(dim.scoreLow!)–\(dim.scoreHigh!) / \(dim.maxScore)"
                                    : "\(dim.score) / \(dim.maxScore)"
                                Text(scoreTxt).font(DS.Typography.numericSmall).foregroundStyle(DS.Palette.text2)
                            }
                            GeometryReader { geo in
                                ZStack(alignment: .leading) {
                                    Rectangle().fill(DS.Palette.card3)
                                    let loX = geo.size.width * dim.lowRatio
                                    let bandW = max(6, geo.size.width * (dim.highRatio - dim.lowRatio))
                                    Rectangle()
                                        .fill(DS.Palette.brass.opacity(0.38))
                                        .frame(width: bandW)
                                        .offset(x: loX)
                                    Rectangle()
                                        .fill(DS.Palette.text1)
                                        .frame(width: 3)
                                        .offset(x: max(0, geo.size.width * dim.ratio - 1.5))
                                }
                            }
                            .frame(height: 8)
                            if let tf = dim.topFeatures, !tf.isEmpty {
                                Text("依据：" + tf.joined(separator: " · "))
                                    .font(DS.Typography.tag)
                                    .foregroundStyle(DS.Palette.text4)
                            }
                            Text(dim.evidence)
                                .font(DS.Typography.small)
                                .foregroundStyle(DS.Palette.text3)
                                .lineSpacing(3)
                        }
                    }
                }
            }

            if let cons = entry.consistency, !cons.items.isEmpty {
                DSCard(padding: 12) {
                    VStack(alignment: .leading, spacing: 6) {
                        LSCardHeader(kicker: "L3 CONSISTENCY · 证据一致性核查", tag: "分歧 \(cons.items.count)")
                        ForEach(cons.items) { item in
                            Text("· \(item.detail)")
                                .font(DS.Typography.small)
                                .foregroundStyle(DS.Palette.danger)
                                .lineSpacing(3)
                        }
                    }
                }
            }

            DSCard(padding: 12) {
                VStack(alignment: .leading, spacing: 8) {
                    LSCardHeader(kicker: "NEXT · 改进动作与优点", tag: "ACTION")
                    ForEach(Array(entry.report.strategy.enumerated()), id: \.offset) { idx, item in
                        Text("\(idx + 1). \(item)")
                            .font(DS.Typography.body)
                            .foregroundStyle(DS.Palette.text2)
                            .lineSpacing(3)
                    }
                    if !entry.report.strengths.isEmpty {
                        Rectangle().fill(DS.Palette.separator).frame(height: 1)
                        ForEach(entry.report.strengths, id: \.self) { s in
                            Text("✓ \(s)").font(DS.Typography.small).foregroundStyle(DS.Palette.success)
                        }
                    }
                }
            }

            if !entry.report.warnings.isEmpty {
                DSCard(padding: 10) {
                    VStack(alignment: .leading, spacing: 4) {
                        ForEach(entry.report.warnings, id: \.self) { w in
                            Text("· \(w)").font(DS.Typography.small).foregroundStyle(DS.Palette.text4)
                        }
                    }
                }
            }
        }
    }

    // MARK: - Tab 2: 逐句改稿（采纳升格不覆盖原文）

    private var issuesSection: some View {
        VStack(spacing: DS.Spacing.sm) {
            ForEach(Array(entry.report.issues.enumerated()), id: \.element.id) { idx, issue in
                let isAcc = acceptedIds.contains(issue.id)
                let isRej = rejectedIds.contains(issue.id)
                DSCard(padding: 12) {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text(String(format: "%02d", idx + 1)).font(DS.Typography.tag).foregroundStyle(DS.Palette.accent)
                            Text("第 \(issue.sentenceIndex) 句 · \(issue.typeLabel)").font(DS.Typography.label).foregroundStyle(DS.Palette.text3)
                            Spacer()
                            Text(issue.severityLabel).font(DS.Typography.tag)
                                .foregroundStyle(issue.severity == "high" ? DS.Palette.danger : DS.Palette.warning)
                        }
                        Text(issue.title).font(DS.Typography.bodyStrong).foregroundStyle(DS.Palette.text1)
                        Text(issue.explanation).font(DS.Typography.small).foregroundStyle(DS.Palette.text3).lineSpacing(3)

                        Text(issue.quote)
                            .font(DS.Typography.small).foregroundStyle(DS.Palette.text2)
                            .padding(8).frame(maxWidth: .infinity, alignment: .leading)
                            .background(DS.Palette.card3)
                            .overlay(alignment: .leading) { Rectangle().fill(DS.Palette.danger.opacity(0.75)).frame(width: 2) }

                        Text(issue.upgraded)
                            .font(DS.Typography.small).foregroundStyle(DS.Palette.text1)
                            .padding(8).frame(maxWidth: .infinity, alignment: .leading)
                            .background(DS.Palette.success.opacity(0.08))
                            .overlay(alignment: .leading) { Rectangle().fill(DS.Palette.success.opacity(0.7)).frame(width: 2) }

                        if onSaveRevision != nil {
                            HStack(spacing: 8) {
                                Button {
                                    acceptedIds.insert(issue.id)
                                    rejectedIds.remove(issue.id)
                                    if !issue.quote.isEmpty && draftRevision.contains(issue.quote) {
                                        draftRevision = draftRevision.replacingOccurrences(of: issue.quote, with: issue.upgraded)
                                    }
                                } label: {
                                    Text(isAcc ? "已采纳到修改稿" : "采纳升格（不改原文）")
                                        .frame(maxWidth: .infinity)
                                }
                                .buttonStyle(LSButtonStyle(kind: isAcc ? .primary : .ghost, compact: true))

                                Button {
                                    rejectedIds.insert(issue.id)
                                    acceptedIds.remove(issue.id)
                                } label: {
                                    Text(isRej ? "已忽略" : "忽略")
                                }
                                .buttonStyle(LSButtonStyle(kind: .ghost, compact: true))
                            }
                        }
                    }
                    .opacity(isRej ? 0.55 : 1)
                }
            }

            if let onSaveRevision {
                DSCard(padding: 12) {
                    VStack(alignment: .leading, spacing: 8) {
                        LSCardHeader(kicker: "REVISION · 修改稿草稿（原文已冻结保留）", tag: "\(entry.category.count(in: draftRevision)) \(entry.category.unit)")
                        TextEditor(text: $draftRevision)
                            .font(DS.Typography.body)
                            .foregroundStyle(DS.Palette.text1)
                            .scrollContentBackground(.hidden)
                            .frame(minHeight: 140)
                            .padding(8)
                            .background(DS.Palette.card3)
                            .overlay(Rectangle().stroke(DS.Palette.separator, lineWidth: 1))
                        Button {
                            onSaveRevision(draftRevision, Array(acceptedIds), Array(rejectedIds))
                            activeTab = .diff
                        } label: {
                            Text("保存修改稿并本地复评").frame(maxWidth: .infinity)
                        }
                        .buttonStyle(LSButtonStyle())
                    }
                }
            }
        }
    }

    // MARK: - Tab 3: 原文与修改稿对比（Diff）

    private var diffAndOriginalSection: some View {
        VStack(spacing: DS.Spacing.sm) {
            if let revs = entry.revisions, !revs.isEmpty {
                DSCard(padding: 12) {
                    VStack(alignment: .leading, spacing: 8) {
                        LSCardHeader(kicker: "TRAJECTORY · 修改版本轨迹", tag: "\(revs.count) 版")
                        ForEach(revs) { rv in
                            HStack {
                                Text(rv.revId).font(DS.Typography.bodyStrong).foregroundStyle(DS.Palette.brass)
                                Text(EssayDate.label(rv.createdAt)).font(DS.Typography.tag).foregroundStyle(DS.Palette.text4)
                                Spacer()
                                if let rep = rv.localReport {
                                    Text("\(rep.displayScoreText)/\(rep.maxScore)")
                                        .font(DS.Typography.numericSmall)
                                        .foregroundStyle(DS.Palette.success)
                                }
                            }
                        }
                    }
                }

                if let latest = revs.last {
                    let origLines = entry.text.components(separatedBy: .newlines).filter { !$0.isEmpty }
                    let revLines = latest.text.components(separatedBy: .newlines).filter { !$0.isEmpty }
                    let removed = origLines.filter { !revLines.contains($0) }
                    let added = revLines.filter { !origLines.contains($0) }
                    DSCard(padding: 12) {
                        VStack(alignment: .leading, spacing: 6) {
                            LSCardHeader(kicker: "DIFF · 首稿 ↔ \(latest.revId) 改动对比", tag: "-\(removed.count) +\(added.count)")
                            ForEach(removed.prefix(5), id: \.self) { line in
                                Text("- " + line)
                                    .font(DS.Typography.small)
                                    .foregroundStyle(DS.Palette.danger)
                                    .strikethrough()
                            }
                            ForEach(added.prefix(5), id: \.self) { line in
                                Text("+ " + line)
                                    .font(DS.Typography.small)
                                    .foregroundStyle(DS.Palette.success)
                            }
                        }
                    }
                }
            }

            DSCard(padding: 12) {
                VStack(alignment: .leading, spacing: 8) {
                    LSCardHeader(kicker: "ORIGINAL · 首次提交原文（永久冻结）", tag: "\(entry.report.count)\(entry.category.unit)")
                    if !entry.prompt.isEmpty {
                        Text(entry.prompt)
                            .font(DS.Typography.small)
                            .foregroundStyle(DS.Palette.text4)
                        Rectangle().fill(DS.Palette.separator).frame(height: 1)
                    }
                    Text(entry.text)
                        .font(DS.Typography.body)
                        .foregroundStyle(DS.Palette.text2)
                        .lineSpacing(5)
                        .textSelection(.enabled)
                }
            }
        }
    }

    private var shareText: String {
        var text = "Today OS 作文批改（\(sourceBadgeTitle)）\n\(entry.kindLabel)：\(entry.report.displayScoreText)/\(entry.report.maxScore) 分\n\n"
        text += entry.report.summary + "\n\n"
        for d in entry.report.dimensions {
            text += "\(d.title)：\(d.score)/\(d.maxScore)\n\(d.evidence)\n"
        }
        text += "\n全国卷参考口径，不等同于正式阅卷结果。"
        return text
    }
}
