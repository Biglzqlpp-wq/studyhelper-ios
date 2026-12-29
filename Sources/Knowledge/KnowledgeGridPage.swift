import SwiftUI

// MARK: - 知识网格（原生）
// 科目 → 单元 → 考点：科目与单元可折叠，考点两列网格。
// 每个考点显示题量、掌握度色阶；count = 0 的标「题目待补」。

struct KnowledgeGridPage: View {
    @EnvironmentObject private var store: LocalStore
    @EnvironmentObject private var sync: SyncEngine
    @StateObject private var knowledge = KnowledgeStore()

    @State private var query = ""
    @State private var expandedSubjects: Set<String> = []
    @State private var expandedUnits: Set<String> = []
    @State private var didAutoExpand = false

    private let columns = [
        GridItem(.flexible(), spacing: DS.Spacing.sm),
        GridItem(.flexible(), spacing: DS.Spacing.sm)
    ]

    var body: some View {
        LSPage(no: "05", en: "KNOWLEDGE", title: "知识网格",
               subtitle: "科目 → 单元 → 考点，原生树视图，断网可查缓存。",
               sideTop: "\(knowledge.totalPoints) 考点",
               sideBottom: knowledge.refreshing ? "SYNC" : "NATIVE") {

            searchCard

            if knowledge.totalPoints == 0 && (knowledge.refreshing || !knowledge.started) {
                loadingCard
            } else if knowledge.totalPoints == 0 {
                EmptyStateView(icon: "point.3.connected.trianglepath.dotted",
                               title: "还没有考点数据",
                               message: "先连上家里电脑的服务同步一次；同步成功后自动保留离线缓存。")
            } else if !trimmedQuery.isEmpty {
                searchResults
            } else {
                statsCard
                tree
            }

            if let error = knowledge.lastError {
                ErrorBanner(message: error, onRetry: {
                    Task { await knowledge.refresh(store: store, sync: sync) }
                })
            }

            footerCard
        }
        .task { await knowledge.prepare(store: store, sync: sync) }
        .onChange(of: knowledge.dataVersion) { _, _ in autoExpandIfNeeded() }
        .onAppear { autoExpandIfNeeded() }
    }

    // MARK: - 顶部搜索

    private var trimmedQuery: String {
        query.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var hits: [KnowledgeHit] {
        knowledge.search(trimmedQuery)
    }

    private var searchCard: some View {
        DSCard {
            VStack(alignment: .leading, spacing: DS.Spacing.sm) {
                HStack(spacing: DS.Spacing.sm) {
                    Image(systemName: "magnifyingglass")
                        .font(DS.Typography.small.weight(.medium))
                        .foregroundStyle(DS.Palette.text4)
                    TextField("搜索考点 / 单元 / 考点 ID", text: $query)
                        .font(DS.Typography.body)
                        .foregroundStyle(DS.Palette.text1)
                        .textFieldStyle(.plain)
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.never)
                    if !query.isEmpty {
                        Button {
                            query = ""
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .font(DS.Typography.small)
                                .foregroundStyle(DS.Palette.text4)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, DS.Spacing.control)
                .padding(.vertical, DS.Spacing.control)
                .background(DS.Palette.card3.opacity(0.5))
                .overlay(Rectangle().stroke(DS.Palette.separator, lineWidth: 1))

                HStack(spacing: DS.Spacing.tight) {
                    Text(trimmedQuery.isEmpty ? "六个科目，按单元折叠" : "命中 \(hits.count) 个考点")
                        .font(DS.Typography.small)
                        .foregroundStyle(DS.Palette.text5)
                    Spacer()
                    if knowledge.refreshing {
                        Text("同步中…")
                            .font(DS.Typography.label)
                            .foregroundStyle(DS.Palette.brass)
                    }
                }
            }
        }
    }

    private var loadingCard: some View {
        DSCard {
            HStack(spacing: DS.Spacing.control) {
                ProgressView().tint(DS.Palette.accent)
                Text("正在同步考点清单…")
                    .font(DS.Typography.small)
                    .foregroundStyle(DS.Palette.text3)
            }
            .padding(.vertical, DS.Spacing.tight)
        }
    }

    // MARK: - 统计

    private var statsCard: some View {
        DSCard(padding: 0) {
            LSStatStrip(items: [
                .init(value: "\(knowledge.totalPoints)", label: "TOTAL 考点"),
                .init(value: "\(knowledge.emptyPoints)", label: "EMPTY 待补", hot: knowledge.emptyPoints > 0),
                .init(value: "\(knowledge.boundCount)", label: "BV 已绑")
            ])
        }
    }

    // MARK: - 树

    private var tree: some View {
        VStack(spacing: DS.Spacing.sm) {
            ForEach(knowledge.subjects, id: \.self) { subject in
                subjectSection(subject)
            }
        }
    }

    private func subjectSection(_ subject: String) -> some View {
        let rows = knowledge.points(for: subject)
        let emptyCount = rows.filter(\.isPendingQuestions).count
        let expanded = expandedSubjects.contains(subject)

        return DSCard(padding: DS.Spacing.md) {
            VStack(alignment: .leading, spacing: 0) {
                Button {
                    withAnimation(.easeOut(duration: 0.18)) {
                        if expandedSubjects.contains(subject) {
                            expandedSubjects.remove(subject)
                        } else {
                            expandedSubjects.insert(subject)
                        }
                    }
                } label: {
                    HStack(spacing: DS.Spacing.sm) {
                        Rectangle()
                            .fill(DS.Palette.subject(subject))
                            .frame(width: 3, height: 16)
                        Text(subject)
                            .font(DS.Typography.heroTitle)
                            .foregroundStyle(DS.Palette.text1)
                        Text("\(rows.count) 考点" + (emptyCount > 0 ? " · \(emptyCount) 待补" : ""))
                            .font(DS.Typography.label)
                            .foregroundStyle(emptyCount > 0 ? DS.Palette.brass : DS.Palette.text5)
                        Spacer(minLength: 4)
                        Image(systemName: expanded ? "chevron.up" : "chevron.down")
                            .font(DS.Typography.micro.weight(.bold))
                            .foregroundStyle(DS.Palette.text4)
                    }
                    .contentShape(Rectangle())
                    .padding(.bottom, expanded ? 6 : 0)
                }
                .buttonStyle(.plain)

                if expanded {
                    ForEach(knowledge.units(for: subject)) { unit in
                        unitSection(subject: subject, unit: unit)
                    }
                }
            }
        }
    }

    private func unitSection(subject: String, unit: KnowledgeUnit) -> some View {
        let key = unitKey(subject, unit.name)
        let expanded = expandedUnits.contains(key)

        return VStack(alignment: .leading, spacing: 0) {
            Button {
                withAnimation(.easeOut(duration: 0.18)) {
                    if expandedUnits.contains(key) {
                        expandedUnits.remove(key)
                    } else {
                        expandedUnits.insert(key)
                    }
                }
            } label: {
                HStack(spacing: DS.Spacing.tight) {
                    Image(systemName: expanded ? "minus" : "plus")
                        .font(.system(size: 8, weight: .bold))
                        .foregroundStyle(DS.Palette.text4)
                    Text(unit.name)
                        .font(DS.Typography.bodyStrong)
                        .foregroundStyle(DS.Palette.text2)
                        .lineLimit(1)
                    Rectangle()
                        .fill(LinearGradient(colors: [DS.Palette.separator, .clear],
                                             startPoint: .leading, endPoint: .trailing))
                        .frame(height: 1)
                    Text("\(unit.points.count)")
                        .font(DS.Typography.label)
                        .foregroundStyle(DS.Palette.text4)
                }
                .padding(.vertical, DS.Spacing.sm)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if expanded {
                LazyVGrid(columns: columns, spacing: DS.Spacing.sm) {
                    ForEach(unit.points) { point in
                        pointCard(subject: subject, point: point)
                    }
                }
                .padding(.bottom, DS.Spacing.control)
            }

            Rectangle().fill(DS.Palette.separator).frame(height: 1)
        }
    }

    private func pointCard(subject: String, point: KnowledgePoint) -> some View {
        let level = knowledge.masteryLevel(subject: subject, point: point)

        return NavigationLink {
            KnowledgePointPage(subject: subject, pointID: point.id,
                               knowledge: knowledge, fallback: point)
        } label: {
            VStack(alignment: .leading, spacing: DS.Spacing.tight) {
                HStack(alignment: .top, spacing: DS.Spacing.tight) {
                    Circle()
                        .fill(level.color)
                        .frame(width: 5, height: 5)
                        .padding(.top, DS.Spacing.xs)
                    Text(point.name)
                        .font(DS.Typography.bodyStrong)
                        .foregroundStyle(DS.Palette.text1)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }

                Spacer(minLength: 0)

                HStack(spacing: DS.Spacing.xs) {
                    Text("\(point.count) 题")
                        .font(DS.Typography.label)
                        .foregroundStyle(DS.Palette.text4)
                    Spacer(minLength: 2)
                    if point.isPendingQuestions {
                        Text("题目待补")
                            .font(DS.Typography.tag)
                            .foregroundStyle(DS.Palette.brass)
                    } else {
                        Text(level.title)
                            .font(DS.Typography.tag)
                            .foregroundStyle(level.color)
                    }
                }

                Rectangle()
                    .fill(level.color.opacity(0.8))
                    .frame(height: 2)
            }
            .padding(DS.Spacing.sm)
            .frame(maxWidth: .infinity, minHeight: 74, alignment: .topLeading)
            .background(DS.Palette.card3.opacity(0.45))
            .overlay(Rectangle().stroke(DS.Palette.separator, lineWidth: 1))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    // MARK: - 搜索结果

    private var searchResults: some View {
        DSCard(padding: DS.Spacing.md) {
            VStack(alignment: .leading, spacing: 0) {
                if hits.isEmpty {
                    Text("没有匹配的考点。换个关键词，或清空搜索回到树视图。")
                        .font(DS.Typography.small)
                        .foregroundStyle(DS.Palette.text4)
                        .padding(.vertical, DS.Spacing.sm)
                } else {
                    ForEach(hits) { hit in
                        NavigationLink {
                            KnowledgePointPage(subject: hit.subject, pointID: hit.point.id,
                                               knowledge: knowledge, fallback: hit.point)
                        } label: {
                            hitRow(hit)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }

    private func hitRow(_ hit: KnowledgeHit) -> some View {
        let level = knowledge.masteryLevel(subject: hit.subject, point: hit.point)

        return HStack(spacing: DS.Spacing.sm) {
            Circle().fill(level.color).frame(width: 5, height: 5)
            VStack(alignment: .leading, spacing: DS.Spacing.xxs) {
                Text(hit.point.name)
                    .font(DS.Typography.bodyStrong)
                    .foregroundStyle(DS.Palette.text1)
                    .lineLimit(2)
                Text("\(hit.subject) · \(hit.point.chapterName.isEmpty ? "未分单元" : hit.point.chapterName)")
                    .font(DS.Typography.small)
                    .foregroundStyle(DS.Palette.text5)
                    .lineLimit(1)
            }
            Spacer(minLength: 4)
            VStack(alignment: .trailing, spacing: DS.Spacing.xxs) {
                Text(hit.point.isPendingQuestions ? "题目待补" : "\(hit.point.count) 题")
                    .font(DS.Typography.label)
                    .foregroundStyle(hit.point.isPendingQuestions ? DS.Palette.brass : DS.Palette.text4)
                Text(level.title)
                    .font(DS.Typography.tag)
                    .foregroundStyle(level.color)
            }
            Text("›")
                .font(DS.Typography.caption)
                .foregroundStyle(DS.Palette.text5)
        }
        .padding(.vertical, DS.Spacing.sm)
        .contentShape(Rectangle())
        .overlay(alignment: .bottom) {
            Rectangle().fill(DS.Palette.separator).frame(height: 1)
        }
    }

    // MARK: - 页脚

    private var footerCard: some View {
        DSCard {
            VStack(alignment: .leading, spacing: DS.Spacing.tight) {
                HStack(spacing: DS.Spacing.sm) {
                    LSTag(text: "LOCAL CACHE", tone: .ghost)
                    Spacer()
                    Button {
                        Task { await knowledge.refresh(store: store, sync: sync) }
                    } label: {
                        Text(knowledge.refreshing ? "同步中…" : "刷新")
                            .font(DS.Typography.label)
                            .foregroundStyle(DS.Palette.accent)
                    }
                    .buttonStyle(.plain)
                    .disabled(knowledge.refreshing)
                }
                Text(knowledge.cachedAt.map { "考点清单缓存于 \($0)" } ?? "还没有缓存，连上服务后自动写入。")
                    .font(DS.Typography.small)
                    .foregroundStyle(DS.Palette.text5)
                Text("掌握度读服务端作答记录，并叠加本机错题本：有未解决错题的考点最高只计「在做」，错题解决后自动恢复。")
                    .font(DS.Typography.small)
                    .foregroundStyle(DS.Palette.text4)
                    .lineSpacing(3)
            }
        }
    }

    // MARK: - 折叠

    private func unitKey(_ subject: String, _ unit: String) -> String {
        subject + "::" + unit
    }

    private func autoExpandIfNeeded() {
        guard !didAutoExpand, let first = knowledge.subjects.first else { return }
        didAutoExpand = true
        expandedSubjects.insert(first)
        if let unit = knowledge.units(for: first).first {
            expandedUnits.insert(unitKey(first, unit.name))
        }
    }
}

// MARK: - 掌握度色阶

extension KnowledgeMasteryLevel {
    var color: Color {
        switch self {
        case .unlearned: return DS.Palette.text5
        case .weak: return DS.Palette.danger
        case .doing: return DS.Palette.warning
        case .skilled: return DS.Palette.success
        }
    }
}
