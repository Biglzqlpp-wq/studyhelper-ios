import SwiftUI

// MARK: - 10 知识覆盖率热力图
//
// 复用知识网格的考点清单与 /api/kb/mastery：
// 每个考点同时显示「学过 / 练过 / 掌握」三段状态，章节里只要全空就标成完全未覆盖。
// 推导口径全部来自现有数据，不在客户端另造掌握度：
// 学过 = mastery≥1 或看过绑定视频或错题本里有它；
// 练过 = mastery≥2 或错题本里有它；掌握 = mastery=3。

struct CoverageCell: Identifiable {
    let subject: String
    let point: KnowledgePoint
    let learned: Bool
    let practiced: Bool
    let mastered: Bool

    var id: String { subject + "|" + point.id }
    var uncovered: Bool { !learned && !practiced && !mastered }
    var touched: Bool { learned || practiced || mastered }
}

struct CoverageChapter: Identifiable {
    let subject: String
    let name: String
    let cells: [CoverageCell]

    var id: String { subject + "::" + name }
    var uncovered: Bool { cells.allSatisfy(\.uncovered) }
    var touchedCount: Int { cells.filter(\.touched).count }
    var masteryCount: Int { cells.filter(\.mastered).count }

    var chapterTitle: String { name.isEmpty ? "未分单元" : name }
}

struct CoverageSubject: Identifiable {
    let subject: String
    let chapters: [CoverageChapter]

    var id: String { subject }
    var cells: [CoverageCell] { chapters.flatMap(\.cells) }
    var touchedCount: Int { cells.filter(\.touched).count }
    var masteryCount: Int { cells.filter(\.mastered).count }
    var uncoveredChapterCount: Int { chapters.filter(\.uncovered).count }
    var coverage: Double {
        cells.isEmpty ? 0 : Double(touchedCount) / Double(cells.count)
    }
}

struct CoverageHeatmapPage: View {
    @EnvironmentObject private var store: LocalStore
    @EnvironmentObject private var sync: SyncEngine
    @StateObject private var knowledge = KnowledgeStore()

    @State private var expanded: Set<String> = []
    @State private var didAutoExpand = false

    private var subjects: [CoverageSubject] {
        knowledge.subjects.map { subject in
            let chapters = knowledge.units(for: subject).map { unit in
                let cells = unit.points.map { point -> CoverageCell in
                    let value = knowledge.masteryValue(subject: subject, point: point)
                    let mistake = knowledge.hasOpenMistake(subject: subject, pointName: point.name)
                    let watched = knowledge.totalSeconds(for: point) > 0
                    return CoverageCell(subject: subject,
                                        point: point,
                                        learned: value >= 1 || mistake || watched,
                                        practiced: value >= 2 || mistake,
                                        mastered: value >= 3)
                }
                return CoverageChapter(subject: subject, name: unit.name, cells: cells)
            }
            return CoverageSubject(subject: subject, chapters: chapters)
        }
    }

    private var allCells: [CoverageCell] { subjects.flatMap(\.cells) }

    private var totalPoints: Int { allCells.count }
    private var touchedPoints: Int { allCells.filter(\.touched).count }
    private var masteredPoints: Int { allCells.filter(\.mastered).count }
    private var uncoveredPoints: Int { allCells.filter(\.uncovered).count }
    private var uncoveredChapters: [CoverageChapter] {
        subjects.flatMap(\.chapters).filter(\.uncovered)
    }

    var body: some View {
        LSPage(no: "LF-10", en: "COVERAGE",
               title: "知识覆盖率",
               subtitle: "学过 / 练过 / 掌握三段同屏，先补完全空的章节。",
               sideTop: totalPoints == 0 ? "—" : "\(Int(coverage * 100))%",
               sideBottom: knowledge.refreshing ? "SYNC" : "NATIVE") {

            if totalPoints == 0 && (knowledge.refreshing || !knowledge.started) {
                DSCard {
                    HStack(spacing: DS.Spacing.control) {
                        ProgressView().tint(DS.Palette.accent)
                        Text("正在同步考点与掌握度…")
                            .font(DS.Typography.small)
                            .foregroundStyle(DS.Palette.text3)
                    }
                    .padding(.vertical, DS.Spacing.tight)
                }
            } else if totalPoints == 0 {
                EmptyStateView(icon: "square.grid.3x3",
                               title: "还没有考点数据",
                               message: "先连上家里电脑的服务同步一次；热力图只读现有的考点清单与掌握度。")
            } else {
                statsCard
                legendCard
                priorityCard
                subjectSections
            }

            if let error = knowledge.lastError {
                ErrorBanner(message: error, onRetry: {
                    Task { await knowledge.refresh(store: store, sync: sync) }
                })
            }

            footerCard
        }
        .task { await knowledge.prepare(store: store, sync: sync) }
        .onAppear { autoExpand() }
        .onChange(of: knowledge.totalPoints) { _, _ in autoExpand() }
    }

    private var coverage: Double {
        totalPoints == 0 ? 0 : Double(touchedPoints) / Double(totalPoints)
    }

    private var statsCard: some View {
        DSCard {
            VStack(alignment: .leading, spacing: DS.Spacing.control) {
                LSCardHeader(kicker: "COVERAGE / 覆盖率",
                             tag: knowledge.cachedAt.map { "缓存 \($0)" } ?? "LIVE")
                LSStatStrip(items: [
                    .init(value: "\(touchedPoints)/\(totalPoints)", label: "已触达", hot: true),
                    .init(value: "\(masteredPoints)", label: "已掌握"),
                    .init(value: "\(uncoveredChapters.count)", label: "完全未覆盖章节",
                          hot: uncoveredChapters.count > 0)
                ])
                LSProgressBar(value: coverage, tint: DS.Palette.success, height: 4)
                Text("触达 \(touchedPoints) 个考点，仍有 \(uncoveredPoints) 个从未学过 / 练过。")
                    .font(DS.Typography.small)
                    .foregroundStyle(DS.Palette.text4)
            }
        }
    }

    private var legendCard: some View {
        DSCard {
            VStack(alignment: .leading, spacing: DS.Spacing.sm) {
                LSCardHeader(kicker: "LEGEND / 三段状态")
                legendRow(color: DS.Palette.cold, title: "学过", detail: "看过讲解、视频，或掌握度 ≥ 薄弱")
                legendRow(color: DS.Palette.warning, title: "练过", detail: "作答记录推到「在做」，或错题本里仍有它")
                legendRow(color: DS.Palette.success, title: "掌握", detail: "掌握度 = 熟练（服务端口径）")
                HStack(spacing: DS.Spacing.tight) {
                    Rectangle()
                        .fill(DS.Palette.text5)
                        .frame(width: 14, height: 14)
                    Text("完全未覆盖：三段全灰，章节标题会标红")
                        .font(DS.Typography.label)
                        .foregroundStyle(DS.Palette.text4)
                }
            }
        }
    }

    private func legendRow(color: Color, title: String, detail: String) -> some View {
        HStack(alignment: .top, spacing: DS.Spacing.sm) {
            Rectangle()
                .fill(color)
                .frame(width: 14, height: 4)
                .padding(.top, DS.Spacing.xs)
            Text(title)
                .font(DS.Typography.bodyStrong)
                .foregroundStyle(color)
                .frame(width: 40, alignment: .leading)
            Text(detail)
                .font(DS.Typography.small)
                .foregroundStyle(DS.Palette.text4)
                .lineSpacing(2)
        }
    }

    private var priorityCard: some View {
        Group {
            if !uncoveredChapters.isEmpty {
                DSCard(padding: DS.Spacing.md) {
                    VStack(alignment: .leading, spacing: 0) {
                        HStack(spacing: DS.Spacing.tight) {
                            Image(systemName: "exclamationmark.triangle")
                                .font(DS.Typography.micro)
                                .foregroundStyle(DS.Palette.danger)
                            Text("优先补齐 · 完全未覆盖章节")
                                .font(DS.Typography.label)
                                .tracking(1.2)
                                .foregroundStyle(DS.Palette.danger)
                            Spacer()
                            Text("\(uncoveredChapters.count)")
                                .font(DS.Typography.label)
                                .foregroundStyle(DS.Palette.text4)
                        }
                        .padding(.bottom, DS.Spacing.xs)
                        ForEach(uncoveredChapters.prefix(6)) { chapter in
                            HStack(spacing: DS.Spacing.sm) {
                                Rectangle()
                                    .fill(DS.Palette.subject(chapter.subject))
                                    .frame(width: 2, height: 14)
                                Text(chapter.subject)
                                    .font(DS.Typography.label)
                                    .foregroundStyle(DS.Palette.text4)
                                Text(chapter.chapterTitle)
                                    .font(DS.Typography.small)
                                    .foregroundStyle(DS.Palette.text2)
                                    .lineLimit(1)
                                Spacer()
                                Text("\(chapter.cells.count) 考点")
                                    .font(DS.Typography.tag)
                                    .foregroundStyle(DS.Palette.text5)
                            }
                            .padding(.vertical, DS.Spacing.tight)
                            .overlay(alignment: .bottom) {
                                Rectangle().fill(DS.Palette.separator).frame(height: 1)
                            }
                        }
                    }
                }
            }
        }
    }

    private var subjectSections: some View {
        VStack(spacing: DS.Spacing.sm) {
            HStack {
                Spacer()
                Button {
                    if expanded.count == subjects.count {
                        expanded.removeAll()
                    } else {
                        expanded = Set(subjects.map(\.subject))
                    }
                } label: {
                    Text(expanded.count == subjects.count ? "全部收起" : "全部展开")
                        .font(DS.Typography.label)
                        .foregroundStyle(DS.Palette.accent)
                }
                .buttonStyle(.plain)
            }

            ForEach(subjects) { subject in
                subjectCard(subject)
            }
        }
    }

    private func subjectCard(_ subject: CoverageSubject) -> some View {
        let open = expanded.contains(subject.subject)
        return DSCard(padding: DS.Spacing.md) {
            VStack(alignment: .leading, spacing: 0) {
                Button {
                    withAnimation(.easeOut(duration: 0.18)) {
                        if open { expanded.remove(subject.subject) } else { expanded.insert(subject.subject) }
                    }
                } label: {
                    HStack(spacing: DS.Spacing.sm) {
                        Rectangle()
                            .fill(DS.Palette.subject(subject.subject))
                            .frame(width: 3, height: 18)
                        Text(subject.subject)
                            .font(DS.Typography.heroTitle)
                            .foregroundStyle(DS.Palette.text1)
                        Text("\(subject.touchedCount)/\(subject.cells.count)")
                            .font(DS.Typography.label)
                            .foregroundStyle(DS.Palette.text4)
                        if subject.uncoveredChapterCount > 0 {
                            Text("\(subject.uncoveredChapterCount) 章未覆盖")
                                .font(DS.Typography.tag)
                                .foregroundStyle(DS.Palette.danger)
                        }
                        Spacer(minLength: 4)
                        Text("\(Int(subject.coverage * 100))%")
                            .font(DS.Typography.numericSmall)
                            .foregroundStyle(subject.coverage >= 0.6 ? DS.Palette.success : DS.Palette.warning)
                        Image(systemName: open ? "chevron.up" : "chevron.down")
                            .font(DS.Typography.micro.weight(.bold))
                            .foregroundStyle(DS.Palette.text4)
                    }
                    .contentShape(Rectangle())
                    .padding(.bottom, open ? 8 : 0)
                }
                .buttonStyle(.plain)

                if open {
                    ForEach(subject.chapters) { chapter in
                        chapterRow(chapter)
                    }
                }
            }
        }
    }

    private func chapterRow(_ chapter: CoverageChapter) -> some View {
        VStack(alignment: .leading, spacing: DS.Spacing.tight) {
            HStack(spacing: DS.Spacing.tight) {
                Text(chapter.chapterTitle)
                    .font(DS.Typography.bodyStrong)
                    .foregroundStyle(chapter.uncovered ? DS.Palette.danger : DS.Palette.text2)
                    .lineLimit(1)
                if chapter.uncovered {
                    Text("完全未覆盖")
                        .font(DS.Typography.tag)
                        .foregroundStyle(.white)
                        .padding(.horizontal, DS.Spacing.xs)
                        .padding(.vertical, DS.Spacing.xxs)
                        .background(DS.Palette.danger)
                }
                Rectangle()
                    .fill(LinearGradient(colors: [DS.Palette.separator, .clear],
                                         startPoint: .leading, endPoint: .trailing))
                    .frame(height: 1)
                Text("\(chapter.touchedCount)/\(chapter.cells.count)")
                    .font(DS.Typography.label)
                    .foregroundStyle(DS.Palette.text5)
            }

            LazyVGrid(columns: [GridItem(.adaptive(minimum: 26), spacing: DS.Spacing.xs)], spacing: DS.Spacing.xs) {
                ForEach(chapter.cells) { cell in
                    NavigationLink {
                        KnowledgePointPage(subject: cell.subject,
                                           pointID: cell.point.id,
                                           knowledge: knowledge,
                                           fallback: cell.point)
                    } label: {
                        cellTile(cell)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.bottom, DS.Spacing.control)

            Rectangle().fill(DS.Palette.separator).frame(height: 1)
        }
    }

    private func cellTile(_ cell: CoverageCell) -> some View {
        VStack(spacing: 1) {
            Rectangle()
                .fill(cell.learned ? DS.Palette.cold : DS.Palette.text5)
                .frame(height: 4)
            Rectangle()
                .fill(cell.practiced ? DS.Palette.warning : DS.Palette.text5)
                .frame(height: 4)
            Rectangle()
                .fill(cell.mastered ? DS.Palette.success : DS.Palette.text5)
                .frame(height: 4)
        }
        .padding(DS.Spacing.xxs)
        .frame(width: 26, height: 26)
        .background(cell.uncovered ? DS.Palette.card3.opacity(0.5) : DS.Palette.card)
        .overlay {
            Rectangle()
                .stroke(cell.uncovered ? DS.Palette.danger.opacity(0.45) : DS.Palette.separator,
                        lineWidth: 1)
        }
        .accessibilityLabel("\(cell.point.name)：\(statusText(cell))")
    }

    private func statusText(_ cell: CoverageCell) -> String {
        if cell.mastered { return "已掌握" }
        if cell.practiced { return "练过" }
        if cell.learned { return "学过" }
        return "完全未覆盖"
    }

    private var footerCard: some View {
        DSCard {
            VStack(alignment: .leading, spacing: DS.Spacing.tight) {
                HStack(spacing: DS.Spacing.sm) {
                    LSTag(text: "READ ONLY", tone: .ghost)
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
                Text("三段状态由现有掌握度、错题本与本机观看时长推导；客户端不修改掌握度。点任意格子进入原考点详情。")
                    .font(DS.Typography.small)
                    .foregroundStyle(DS.Palette.text5)
                    .lineSpacing(3)
            }
        }
    }

    private func autoExpand() {
        guard !didAutoExpand, let first = knowledge.subjects.first else { return }
        didAutoExpand = true
        expanded.insert(first)
    }
}