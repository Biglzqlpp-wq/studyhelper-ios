import SwiftUI

// =========================================================================
// 1.1.0 按用户意图整合后的四大聚合大厅（彻底消除跨 Tab 重复入口）
// - LearningHub (学习)：理解知识、阅读讲解、整理资料
// - PracticeHub (训练)：检索记忆、做题判分、错题复习
// - GrowthHub   (成长)：成绩证据、计划日历、统一 AI 助手、Today OS 中枢
// - MePage      (我的)：专注工作台、健康与自评、备份、设置与系统集成
// =========================================================================

// MARK: - 学习 Tab（Today OS 学习中枢：今日态势 + 学科直通 + 高频直达 + 完整资料工作台）

struct LearningHub: View {
    @EnvironmentObject private var store: LocalStore
    @EnvironmentObject private var sync: SyncEngine
    @EnvironmentObject private var auth: AuthStore
    @State private var activeBand: String = "all"

    private var mathServerURL: String {
        let addr = sync.activeAddress.trimmingCharacters(in: .whitespacesAndNewlines)
        return addr.isEmpty ? (sync.candidates.first ?? "http://127.0.0.1:8000") : addr
    }

    private var todayList: [PlanTask] { store.todayTasks() }
    private var doneCount: Int {
        todayList.filter { store.status(for: $0.id) == "done" }.count
    }
    private var progress: Double {
        todayList.isEmpty ? 0 : Double(doneCount) / Double(todayList.count)
    }

    var body: some View {
        LSPage(no: "02", en: "STUDY", title: "学习",

               sideTop: todayList.isEmpty ? "READY" : "\(doneCount)/\(todayList.count)",
               sideBottom: "STUDY", back: false) {

            SectionTopBar(
                scopeKey: "learning_hub",
                items: [
                    SectionTopBarItem(id: "all", title: "全部", icon: "square.grid.2x2.fill"),
                    SectionTopBarItem(id: "drill", title: "刷题错题", icon: "exclamationmark.bubble.fill"),
                    SectionTopBarItem(id: "knowledge", title: "知识专题", icon: "book.closed.fill"),
                    SectionTopBarItem(id: "language", title: "语言学习", icon: "character.book.closed.fill"),
                    SectionTopBarItem(id: "materials", title: "资料工具", icon: "folder.fill")
                ],
                selectedID: $activeBand
            )

            todayHeroCard
            subjectQuickRail

            if activeBand == "all" || activeBand == "drill" {
                LSSection(index: "00", title: "专项刷题与错题闭环", trailing: "DRILL")
                HStack(spacing: DS.Spacing.sm) {
                    LSEntryTile(icon: "doc.text.magnifyingglass", title: "试卷与冲刺") {
                        ExamAndSprintWorkbench()
                    }
                    LSEntryTile(icon: "exclamationmark.bubble", title: "错题与复习") {
                        MistakeAndReviewWorkbench()
                    }
                }
            }

            if activeBand == "all" || activeBand == "knowledge" {
                LSSection(index: "01", title: "知识与专题", trailing: "05")
                knowledgeSection
            }

            if activeBand == "all" || activeBand == "language" {
                LSSection(index: "02", title: "语言学习", trailing: "02")
                languageSection
            }

            if activeBand == "all" || activeBand == "materials" {
                LSSection(index: "03", title: "资料与工具", trailing: "ALL")
                materialsSection
            }
        }
    }

    private var todayHeroCard: some View {
        DSCard(padding: 14) {
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .center) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("今日学习")
                            .font(DS.Typography.tag)
                            .foregroundStyle(DS.Palette.brass)
                        Text(todayList.isEmpty ? "选一科开始" : "已完成 \(doneCount) / \(todayList.count) 项")
                            .font(DS.Typography.cardTitle)
                            .foregroundStyle(DS.Palette.text1)
                    }
                    Spacer()
                    if !todayList.isEmpty {
                        Text("\(Int(progress * 100))%")
                            .font(.system(size: 13, weight: .bold, design: .monospaced))
                            .foregroundStyle(DS.Palette.brass)
                    }
                }

                if !todayList.isEmpty {
                    LSProgressBar(value: progress, tint: DS.Palette.brass, height: 4)
                }

                HStack(spacing: 8) {
                    quickPill(icon: "play.rectangle.on.rectangle.fill", title: "微课与公式", tint: DS.Palette.accent) {
                        LessonDirectory()
                    }
                    quickPill(icon: "sparkles.rectangle.stack", title: "旧卷洗白/黑板", tint: DS.Palette.brass) {
                        PaperWashCleanPage()
                    }
                    quickPill(icon: "rectangle.and.pencil.and.ellipsis", title: "拍书挖空", tint: DS.Palette.success) {
                        ClozeRecitePage()
                    }
                }

                HStack(spacing: 8) {
                    quickPill(icon: "character.book.closed", title: "真题生词", tint: DS.Palette.success) {
                        RealExamVocabPage()
                    }
                    quickPill(icon: "text.quote", title: "古诗易错字", tint: DS.Palette.warning) {
                        PoetryTrapDrillPage()
                    }
                    quickPill(icon: "waveform.path.ecg", title: "薄弱知识点", tint: DS.Palette.cold) {
                        LiveKnowledgeStatusPage()
                    }
                }
            }
        }
    }

    private var subjectQuickRail: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                subjectChip(code: "语", name: "语文提高", color: Color(hex: 0xE0A33E)) { BoostPage() }
                subjectChip(code: "数", name: "数学专题", color: Color(hex: 0x5BA4E6)) {
                    MathModuleView(serverBaseURL: mathServerURL, user: auth.effectiveUser, token: auth.effectiveToken ?? "")
                }
                subjectChip(code: "英", name: "英语精听", color: Color(hex: 0x62C88B)) { ListeningPage() }
                subjectChip(code: "物", name: "物理公式", color: Color(hex: 0xC878E8)) { FormulaCardPage() }
                subjectChip(code: "化", name: "化学热力", color: Color(hex: 0xE67E5B)) { CoverageHeatmapPage() }
                subjectChip(code: "地", name: "地理 3D", color: Color(hex: 0x4ECDC4)) { GeoMapPage() }
            }
            .padding(.vertical, 2)
        }
    }

    private var knowledgeSection: some View {
        VStack(spacing: DS.Spacing.sm) {
            HStack(alignment: .top, spacing: DS.Spacing.sm) {
                LSEntryTile(icon: "point.3.connected.trianglepath.dotted", title: "知识图谱台") {
                    KnowledgeWorkbench()
                }
                LSEntryTile(icon: "books.vertical", title: "提高与讲评") {
                    BoostAndUnitWorkbench()
                }
            }

            DSCard(padding: 12) {
                VStack(spacing: 0) {
                    LSNavRow(icon: "function", title: "数学专题") {
                        MathModuleView(serverBaseURL: mathServerURL, user: auth.effectiveUser, token: auth.effectiveToken ?? "")
                    }
                    LSNavRow(icon: "globe.asia.australia", title: "地理 3D 地图") {
                        GeoMapPage()
                    }
                    LSNavRow(icon: "arrow.triangle.branch", title: "学习流程合集") {
                        LearningFlowHub()
                    }
                }
            }
        }
    }

    private var languageSection: some View {
        HStack(alignment: .top, spacing: DS.Spacing.sm) {
            LSEntryTile(icon: "character.book.closed", title: "词汇与背诵") {
                VocabPage()
            }
            LSEntryTile(icon: "headphones", title: "英语精听") {
                ListeningPage()
            }
        }
    }

    private var materialsSection: some View {
        VStack(spacing: DS.Spacing.sm) {
            LazyVGrid(columns: [GridItem(.flexible(), spacing: DS.Spacing.sm), GridItem(.flexible(), spacing: DS.Spacing.sm)], spacing: DS.Spacing.sm) {
                compactToolCell(icon: "doc.text.viewfinder", title: "识图 OCR", sub: "拍照入错题/笔记") { OCRImportPage() }
                compactToolCell(icon: "doc.viewfinder", title: "扫描多页", sub: "找边校正导 PDF") { ScanPage() }
                compactToolCell(icon: "mic", title: "语音速记", sub: "开口转文字入箱") { VoiceNotePage() }
                compactToolCell(icon: "note.text", title: "本地笔记", sub: "原件与文本分离") { PrivacyGate { NotesPage() } }
            }

            DSCard(padding: 12) {
                LSNavRow(icon: "folder.badge.plus", title: "资料、云盘与打印") {
                    StudyMaterialsWorkbench()
                }
            }
        }
    }

    private func quickPill<Dest: View>(icon: String, title: String, tint: Color, @ViewBuilder dest: () -> Dest) -> some View {
        NavigationLink(destination: dest()) {
            HStack(spacing: 5) {
                Image(systemName: icon)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(tint)
                Text(title)
                    .font(DS.Typography.small.weight(.medium))
                    .foregroundStyle(DS.Palette.text1)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 9)
            .background(DS.Palette.card3)
            .overlay(Rectangle().stroke(DS.Palette.separator, lineWidth: 1))
        }
        .buttonStyle(.plain)
    }

    private func subjectChip<Dest: View>(code: String, name: String, color: Color, @ViewBuilder dest: () -> Dest) -> some View {
        NavigationLink(destination: dest()) {
            HStack(spacing: 7) {
                Text(code)
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(color)
                    .frame(width: 22, height: 22)
                    .background(color.opacity(0.14))
                    .overlay(Rectangle().stroke(color.opacity(0.45), lineWidth: 1))
                Text(name)
                    .font(DS.Typography.small.weight(.medium))
                    .foregroundStyle(DS.Palette.text1)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .background(DS.Palette.card)
            .overlay(Rectangle().stroke(DS.Palette.separator, lineWidth: 1))
        }
        .buttonStyle(.plain)
    }

    private func compactToolCell<Dest: View>(icon: String, title: String, sub: String, @ViewBuilder dest: () -> Dest) -> some View {
        NavigationLink(destination: dest()) {
            HStack(spacing: 10) {
                Image(systemName: icon)
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(DS.Palette.brass)
                    .frame(width: 30, height: 30)
                    .background(DS.Palette.card3)
                    .overlay(Rectangle().stroke(DS.Palette.separator, lineWidth: 1))
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(DS.Typography.bodyStrong)
                        .foregroundStyle(DS.Palette.text1)
                        .lineLimit(1)
                    Text(sub)
                        .font(DS.Typography.tag)
                        .foregroundStyle(DS.Palette.text4)
                        .lineLimit(1)
                }
                Spacer(minLength: 0)
            }
            .padding(10)
            .background(DS.Palette.card)
            .overlay(Rectangle().stroke(DS.Palette.separator, lineWidth: 1))
        }
        .buttonStyle(.plain)
    }
}

// MARK: - 训练 Tab（扁平化重构：快启卡 + 4 核心训练 + 复盘直达）

struct PracticeHub: View {
    var body: some View {
        LSPage(no: "03", en: "DRILL", title: "训练",

               sideTop: "DRILL", sideBottom: "LOOP", back: false) {

            drillHeroCard

            LSSection(index: "01", title: "专项训练", trailing: "04")

            VStack(spacing: DS.Spacing.sm) {
                HStack(alignment: .top, spacing: DS.Spacing.sm) {
                    LSEntryTile(icon: "doc.text.magnifyingglass", title: "试卷与冲刺") {
                        ExamAndSprintWorkbench()
                    }
                    LSEntryTile(icon: "exclamationmark.bubble", title: "错题与复习") {
                        MistakeAndReviewWorkbench()
                    }
                }
                HStack(alignment: .top, spacing: DS.Spacing.sm) {
                    LSEntryTile(icon: "pencil.and.outline", title: "作文工坊") {
                        EssayPage()
                    }
                    LSEntryTile(icon: "square.stack.3d.up.fill", title: "默写与记忆") {
                        DictationAndFragmentWorkbench()
                    }
                }
            }

            LSSection(index: "02", title: "复习工具", trailing: "03")

            DSCard(padding: 12) {
                VStack(spacing: 0) {
                    LSNavRow(icon: "chart.bar.doc.horizontal", title: "错因周报") {
                        MistakeWeeklyPage()
                    }
                    LSNavRow(icon: "sparkles.rectangle.stack", title: "碎片复习大厅") {
                        FragmentReviewHub()
                    }
                    LSNavRow(icon: "person.wave.2", title: "三分钟小老师") {
                        MiniTeacherPage()
                    }
                }
            }
        }
    }

    private var drillHeroCard: some View {
        VStack(spacing: DS.Spacing.sm) {
            // Today OS 实用提分四大核心闭环（全人话、一步直达）
            DSCard(padding: 14) {
                VStack(alignment: .leading, spacing: 10) {
                    LSCardHeader(kicker: "常用训练", tag: "04")
                    NavigationLink {
                        SocraticTutorPage()
                    } label: {
                        flowBannerRow(
                            icon: "lightbulb.fill",
                            title: "分步提示",
                            subtitle: "看思路或检查草稿",
                            tint: DS.Palette.brass
                        )
                    }
                    .buttonStyle(.plain)

                    NavigationLink {
                        QuickAnswerSheetGraderPage()
                    } label: {
                        flowBannerRow(
                            icon: "checkmark.square.fill",
                            title: "对答案",
                            subtitle: "涂卡判分，复盘错题",
                            tint: DS.Palette.success
                        )
                    }
                    .buttonStyle(.plain)

                    NavigationLink {
                        ExamReviewV3Page()
                    } label: {
                        flowBannerRow(
                            icon: "doc.text.magnifyingglass",
                            title: "考后复盘",
                            subtitle: "拍卷生成 18 分钟巩固练习",
                            tint: DS.Palette.accent
                        )
                    }
                    .buttonStyle(.plain)

                    NavigationLink {
                        EssayUpgradeSheet()
                    } label: {
                        flowBannerRow(
                            icon: "wand.and.stars",
                            title: "作文修改",
                            subtitle: "对照改句，积累事例",
                            tint: Color(hex: 0x5BA4E6)
                        )
                    }
                    .buttonStyle(.plain)

                    HStack(spacing: 8) {
                        NavigationLink {
                            PaperExamSimPage()
                        } label: {
                            Label("纸笔限时考场", systemImage: "stopwatch")
                                .font(DS.Typography.caption.weight(.semibold))
                                .foregroundStyle(DS.Palette.text1)
                                .frame(maxWidth: .infinity, minHeight: 40)
                                .background(DS.Palette.card3)
                                .overlay(Rectangle().stroke(DS.Palette.separator, lineWidth: 1))
                        }
                        .buttonStyle(.plain)

                        Button {
                            DSHaptics.tap()
                            AppFlowCoordinator.shared.activeSheet = .examEmergency
                        } label: {
                            Label("考前 10 分钟急救", systemImage: "cross.case.fill")
                                .font(DS.Typography.caption.weight(.semibold))
                                .foregroundStyle(DS.Palette.warning)
                                .frame(maxWidth: .infinity, minHeight: 40)
                                .background(DS.Palette.card3)
                                .overlay(Rectangle().stroke(DS.Palette.warning.opacity(0.45), lineWidth: 1))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            DSCard(padding: 12) {
                HStack(spacing: 8) {
                    drillPill(icon: "exclamationmark.bubble", title: "错题重做", tint: DS.Palette.accent) { MistakeBookPage() }
                    drillPill(icon: "arrow.triangle.2.circlepath", title: "考点 SM-2", tint: DS.Palette.brass) { ReviewPage() }
                    drillPill(icon: "character.book.closed", title: "英语默写", tint: DS.Palette.text1) { DictationPage() }
                }
            }
        }
    }

    private func flowBannerRow(icon: String, title: String, subtitle: String, tint: Color) -> some View {
        HStack(spacing: 10) {
            Image(systemName: icon)
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(tint)
                .frame(width: 34, height: 34)
                .background(tint.opacity(0.14))
                .overlay(Rectangle().stroke(tint.opacity(0.45), lineWidth: 1))
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(DS.Typography.bodyStrong)
                    .foregroundStyle(DS.Palette.text1)
                Text(subtitle)
                    .font(DS.Typography.small)
                    .foregroundStyle(DS.Palette.text3)
                    .lineLimit(2)
            }
            Spacer(minLength: 4)
            Image(systemName: "chevron.right")
                .font(.system(size: 11, weight: .bold))
                .foregroundStyle(DS.Palette.text4)
        }
        .padding(10)
        .background(DS.Palette.canvas)
        .overlay(Rectangle().stroke(DS.Palette.separator, lineWidth: 1))
    }

    private func drillPill<Dest: View>(icon: String, title: String, tint: Color, @ViewBuilder dest: () -> Dest) -> some View {
        NavigationLink(destination: dest()) {
            HStack(spacing: 5) {
                Image(systemName: icon)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(tint)
                Text(title)
                    .font(DS.Typography.small.weight(.medium))
                    .foregroundStyle(DS.Palette.text1)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 9)
            .background(DS.Palette.card3)
            .overlay(Rectangle().stroke(DS.Palette.separator, lineWidth: 1))
        }
        .buttonStyle(.plain)
    }
}

// MARK: - 成长 Tab（成绩证据、计划日历与统一 AI）

struct GrowthHub: View {
    @State private var showWeeklyPoster = false
    @State private var growthBand: String = "all"

    var body: some View {
        LSPage(no: "04", en: "GROW", title: "数据与成长",

               sideTop: "8 CHARTS", sideBottom: "GROW", back: false) {

            SectionTopBar(
                scopeKey: "growth_hub",
                items: [
                    SectionTopBarItem(id: "all", title: "全景坐标", icon: "chart.xyaxis.line"),
                    SectionTopBarItem(id: "exam", title: "成绩备考", icon: "camera.viewfinder"),
                    SectionTopBarItem(id: "sports", title: "运动", icon: "figure.run", isExternal: true),
                    SectionTopBarItem(id: "report", title: "每周周报", icon: "doc.text.magnifyingglass", isExternal: true)
                ],
                selectedID: Binding(
                    get: { growthBand },
                    set: { val in
                        if val == "sports" {
                            IndustrialNavState.shared.sidebarRoute = .doSports
                        } else if val == "report" {
                            showWeeklyPoster = true
                        } else {
                            growthBand = val
                        }
                    }
                )
            )

            if growthBand == "all" {
                StudyCurvesCardView(allowFullScreenLink: true, chartHeight: 220)
            }

            LSSection(index: "01", title: "成绩与备考", trailing: "03")

            VStack(spacing: DS.Spacing.sm) {
                HStack(alignment: .top, spacing: DS.Spacing.sm) {
                    LSEntryTile(icon: "camera.viewfinder", title: "拍成绩条建档") {
                        ScoreSlipScanPage()
                    }
                    LSEntryTile(icon: "calendar.badge.clock", title: "考前倒推排期") {
                        ExamCountdownPlannerPage()
                    }
                }
                Button {
                    DSHaptics.tap()
                    showWeeklyPoster = true
                } label: {
                    HStack(spacing: 10) {
                        Image(systemName: "photo.badge.arrow.down")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(DS.Palette.success)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("生成本周学习报告")
                                .font(DS.Typography.bodyStrong)
                                .foregroundStyle(DS.Palette.text1)
                            Text("保存长图，默认隐藏分数")
                                .font(DS.Typography.small)
                                .foregroundStyle(DS.Palette.text3)
                        }
                        Spacer()
                        Image(systemName: "chevron.right")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundStyle(DS.Palette.text4)
                    }
                    .padding(12)
                    .background(DS.Palette.card)
                    .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(DS.Palette.separator, lineWidth: 1))
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                }
                .buttonStyle(.plain)
            }

            LSSection(index: "02", title: "档案与日常记录", trailing: "04")

            VStack(spacing: DS.Spacing.sm) {
                HStack(alignment: .top, spacing: DS.Spacing.sm) {
                    LSEntryTile(icon: "chart.bar.doc.horizontal", title: "成绩与诊断") {
                        ScoreAndDataWorkbench()
                    }
                    LSEntryTile(icon: "bubble.left.and.bubble.right", title: "学习助手") {
                        UnifiedAIWorkbench()
                    }
                }
                HStack(alignment: .top, spacing: DS.Spacing.sm) {
                    LSEntryTile(icon: "calendar", title: "计划与日历") {
                        PlanAndCalendarWorkbench()
                    }
                    LSEntryTile(icon: "heart.text.square.fill", title: "身体状况与健康") {
                        HealthView()
                    }
                }
            }
        }
        .sheet(isPresented: $showWeeklyPoster) {
            WeeklyEvidencePosterSheet()
        }
    }
}

/// 兼容旧引用别名
typealias BoostHub = GrowthHub

// MARK: - 我的 Tab（直接呈现朋友圈样式；设备/同步/护眼/桌宠/设置收纳进右上角设置工作台）

struct MePage: View {
    @State private var meTab: String = "moments"
    var body: some View {
        MomentsFeedPage(embeddedInMeTab: true)
            .safeAreaInset(edge: .top, spacing: 0) {
                SectionTopBar(
                    scopeKey: "me_hub",
                    items: [
                        SectionTopBarItem(id: "moments", title: "朋友圈", icon: "person.2.fill"),
                        SectionTopBarItem(id: "ledger", title: "记账本", icon: "yensign.circle.fill", isExternal: true),
                        SectionTopBarItem(id: "sports", title: "运动", icon: "figure.run", isExternal: true),
                        SectionTopBarItem(id: "bookshelf", title: "电子书/漫画", icon: "books.vertical.fill", isExternal: true),
                        SectionTopBarItem(id: "settings", title: "设置", icon: "gearshape.fill", isExternal: true)
                    ],
                    selectedID: Binding(
                        get: { meTab },
                        set: { val in
                            switch val {
                            case "ledger": IndustrialNavState.shared.sidebarRoute = .ledger
                            case "sports": IndustrialNavState.shared.sidebarRoute = .doSports
                            case "bookshelf": IndustrialNavState.shared.sidebarRoute = .bookshelf
                            case "settings": IndustrialNavState.shared.sidebarRoute = .settings
                            default: meTab = "moments"
                            }
                        }
                    )
                )
                .padding(.horizontal, 16)
                .padding(.vertical, 6)
                .background(DS.Palette.canvas.opacity(0.96))
            }
    }
}

/// 我的设置与设备工作台（保留全部原有同步、护眼、桌宠、外观与系统配置，零功能丢失）
struct MeSettingsAndDevicePage: View {
    @EnvironmentObject private var store: LocalStore
    @EnvironmentObject private var sync: SyncEngine
    @EnvironmentObject private var auth: AuthStore
    @ObservedObject private var core = TodayOSCoreMonitor.shared
    @ObservedObject private var appearance = TodayOSAppearanceStore.shared
    @ObservedObject private var pet = GeminiPetStore.shared

    var body: some View {
        LSPage(no: "05S", en: "SETTINGS", title: "设置与设备",
               sideTop: "v\(appVersion)", sideBottom: "LOCAL") {

            identityCard

            DSCard(padding: 12) {
                LSRouteRow(title: "我的记账本", icon: "wallet.pass.fill") {
                    PersonalLedgerPage()
                }
            }

            // 明确可验证的离线能力与双机互联卡片
            DSCard(padding: 14) {
                VStack(alignment: .leading, spacing: 8) {
                    LSCardHeader(kicker: "设备与同步", tag: core.status.badgeText)
                    kv("当前通道", sync.channelText)
                    kv("本机存档版本", "rev \(store.rev)")

                    kv("待同步变更", store.isDirty ? "有未同步改动" : "已对齐",
                       tint: store.isDirty ? DS.Palette.warning : DS.Palette.success, last: true)
                    HStack(spacing: 8) {
                        Button {
                            DSHaptics.tap()
                            AppFlowCoordinator.shared.activeSheet = .qrPair
                        } label: {
                            Label("扫码连电脑", systemImage: "qrcode.viewfinder")
                                .font(DS.Typography.caption.weight(.semibold))
                                .frame(maxWidth: .infinity, minHeight: 42)
                        }
                        .buttonStyle(LSButtonStyle(kind: .primary))

                        Button {
                            DSHaptics.tap()
                            Task { _ = await core.discoverLanCore(sync: sync) }
                        } label: {
                            Label(core.isDiscoveringLan ? "寻机中…" : "3 秒自动寻机", systemImage: "wifi.router")
                                .font(DS.Typography.caption.weight(.semibold))
                                .frame(maxWidth: .infinity, minHeight: 42)
                        }
                        .buttonStyle(LSButtonStyle(kind: .ghost))
                        .disabled(core.isDiscoveringLan)
                    }
                    .padding(.top, 4)

                    Button {
                        DSHaptics.tap()
                        Task {
                            await sync.syncNow(reason: "me")
                            await core.refreshCoreStatus(sync: sync)
                        }
                    } label: {
                        Text("立即同步 SYNC NOW")
                            .frame(maxWidth: .infinity, minHeight: 40)
                    }
                    .buttonStyle(LSButtonStyle(kind: .ghost))
                }
            }

            // Today OS 3.0 单手护眼与桌宠温和护栏总控
            DSCard(padding: 14) {
                VStack(alignment: .leading, spacing: 10) {
                    LSCardHeader(kicker: "IOS 3.0 · 护眼与单手操作", tag: appearance.isOLEDNightActive ? "OLED" : "STD")
                    Toggle("深夜 OLED 纯黑低蓝光（22:00 自动）", isOn: $appearance.oledAutoNight)
                        .font(DS.Typography.caption)
                        .tint(DS.Palette.brass)
                    Toggle("右下角单手拇指快捷浮钮", isOn: $appearance.showThumbDock)
                        .font(DS.Typography.caption)
                        .tint(DS.Palette.brass)
                    Toggle("App 内摇一摇秒唤闪电收件箱", isOn: $appearance.shakeToInboxEnabled)
                        .font(DS.Typography.caption)
                        .tint(DS.Palette.brass)
                    Toggle("桌宠学习温和联动（专注静音 / 180s 冷却）", isOn: $pet.linkageEnabled)
                        .font(DS.Typography.caption)
                        .tint(DS.Palette.success)
                    Toggle("摸大猫线性马达呼噜触觉", isOn: $pet.purrHapticsEnabled)
                        .font(DS.Typography.caption)
                        .tint(DS.Palette.success)
                }
            }

            LSSection(index: "01", title: "我的工作台", trailing: "05")

            DSCard(padding: 12) {
                VStack(spacing: 0) {
                    LSRouteRow(title: "伴学桌宠",
                               value: "PET", icon: "sparkles") {
                        GeminiPetHubPage()
                    }
                    LSRouteRow(title: "账号与加密同步",
                               value: "E2EE", icon: "key.fill") {
                        E2EEKeySettingsPage()
                    }
                    LSRouteRow(title: "专注与健康",
                               value: "FOCUS", icon: "lock.shield") {
                        FocusAndHealthWorkbench()
                    }
                    LSRouteRow(title: "外观与背景图",
                               value: "BG", icon: "photo.on.rectangle.angled") {
                        WallpaperSettingsPage()
                    }
                    LSRouteRow(title: "设置与系统",
                               value: "v\(appVersion)", icon: "gearshape") {
                        SettingsAndSystemWorkbench()
                    }
                }
            }
        }
    }

    private var identityCard: some View {
        DSCard(padding: 14) {
            HStack(spacing: 12) {
                AvatarButton(size: 50)
                VStack(alignment: .leading, spacing: 3) {
                    Text(auth.accountName.isEmpty ? "本机离线用户" : auth.accountName)
                        .font(DS.Typography.cardTitle)
                        .foregroundStyle(DS.Palette.text1)
                    Text("Today OS \(appVersion) · 端到端加密同步")
                        .font(DS.Typography.caption)
                        .foregroundStyle(DS.Palette.text3)
                }
                Spacer()
            }
        }
    }

    private var appVersion: String {
        let v = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.1.0"
        let b = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "81"
        return "\(v) (\(b))"
    }

    private func kv(_ k: String, _ v: String, tint: Color = DS.Palette.text2, last: Bool = false) -> some View {
        HStack {
            Text(k).font(DS.Typography.caption).foregroundStyle(DS.Palette.text3)
            Spacer()
            Text(v).font(DS.Typography.caption.weight(.medium)).foregroundStyle(tint).multilineTextAlignment(.trailing)
        }
        .padding(.vertical, 4)
        .overlay(alignment: .bottom) {
            if !last { Rectangle().fill(DS.Palette.separator).frame(height: 1) }
        }
    }
}

// =========================================================================
// 聚合工作台（将同类分散页面收纳在同一入口，零重复、零丢失）
// =========================================================================

private struct KnowledgeWorkbench: View {
    var body: some View {
        LSPage(no: "02A", en: "KNOWLEDGE", title: "知识图谱台", subtitle: "节点星图、覆盖热力与数理化公式卡。") {
            DSCard(padding: 12) {
                VStack(spacing: 0) {
                    LSNavRow(icon: "point.3.connected.trianglepath.dotted", title: "知识网格", subtitle: "科目 → 单元 → 考点详情", trailing: "GRID") { KnowledgeGridPage() }
                    LSNavRow(icon: "square.grid.3x3", title: "知识覆盖率热力图", subtitle: "学过 / 练过 / 掌握，突出未覆盖章节", trailing: "HEAT") { CoverageHeatmapPage() }
                    LSNavRow(icon: "function", title: "公式卡与单位校验", subtitle: "物理化学公式，本地数值计算", trailing: "SI") { FormulaCardPage() }
                }
            }
        }
    }
}

private struct BoostAndUnitWorkbench: View {
    var body: some View {
        LSPage(no: "02B", en: "BOOST & UNIT", title: "提高与讲评", subtitle: "六科提高模组、单元讲评与学习讲义。") {
            DSCard(padding: 12) {
                VStack(spacing: 0) {
                    LSNavRow(icon: "books.vertical", title: "六科提高专区", subtitle: "六科独立交互导学页", trailing: "6 SUBJ") { BoostPage() }
                    LSNavRow(icon: "text.book.closed", title: "单元讲评", subtitle: "按教材单元生成讲解与重点", trailing: "UNIT") { UnitReviewPage() }
                    LSNavRow(icon: "doc.richtext", title: "学习文档与讲义", subtitle: "AI 讲义 · PDF / Word 预览", trailing: "DOCS") { DocsPage() }
                }
            }
        }
    }
}

private struct EnglishInputWorkbench: View {
    var body: some View {
        LSPage(no: "02C", en: "ENGLISH", title: "英语输入与背诵", subtitle: "词汇积累、精听跟读与范文背诵。") {
            DSCard(padding: 12) {
                VStack(spacing: 0) {
                    LSNavRow(icon: "character.book.closed", title: "每日词汇与背诵", subtitle: "3500 词 · 古诗文 · 范文", trailing: "DAILY") { VocabPage() }
                    LSNavRow(icon: "headphones", title: "英语精听", subtitle: "逐句播放 · 点词入库 · 断网可用", trailing: "70") { ListeningPage() }
                }
            }
        }
    }
}

private struct StudyMaterialsWorkbench: View {
    var body: some View {
        LSPage(no: "02D", en: "MATERIALS", title: "统一资料工作台", subtitle: "采集、扫描、笔记、批注、云盘与打印。") {
            DSCard(padding: 12) {
                VStack(spacing: 0) {
                    LSCardGroupLabel(text: "采集与速记")
                    LSNavRow(icon: "doc.text.viewfinder", title: "识图导入", subtitle: "原版直传 / 本机 OCR，四个去向", trailing: "OCR") { OCRImportPage() }
                    LSNavRow(icon: "doc.viewfinder", title: "扫描多页", subtitle: "连拍多页、找边校正，导出 PDF", trailing: "SCAN") { ScanPage() }
                    LSNavRow(icon: "mic", title: "语音速记", subtitle: "说一句转文字，进收集箱再分类", trailing: "VOICE") { VoiceNotePage() }
                    LSNavRow(icon: "tray", title: "收集箱", subtitle: "速记 → 笔记 / 错题 / 计划", trailing: "INBOX") { InboxPage() }
                    LSCardGroupLabel(text: "阅读、批注与输出")
                    LSNavRow(icon: "note.text", title: "本地笔记", subtitle: "原件与识别文本分开存", trailing: "LOCAL") { PrivacyGate { NotesPage() } }
                    LSNavRow(icon: "pencil.tip.crop.circle", title: "手写批注", subtitle: "Apple Pencil 圈画 · 导出 PDF", trailing: "INK") { InkLibraryPage() }
                    LSNavRow(icon: "externaldrive.connected.to.line.below", title: "云盘资料", subtitle: "上传资料，在线阅读与分享", trailing: "CLOUD") { DrivePage() }
                    LSNavRow(icon: "printer", title: "打印与导出", subtitle: "错题册 / 公式 / 背诵稿 / 周任务表", trailing: "A4") { PrintCenterPage() }
                }
            }
        }
    }
}

private struct ExamAndSprintWorkbench: View {
    var body: some View {
        LSPage(no: "03A", en: "EXAM", title: "试卷与冲刺", subtitle: "在线/离线组卷作答、判分与考前冲刺。") {
            DSCard(padding: 12) {
                VStack(spacing: 0) {
                    LSNavRow(icon: "doc.text.magnifyingglass", title: "试卷工坊", subtitle: "组卷、答题与自动判分", trailing: "EXAM") { ExamWorkshopPage() }
                    LSNavRow(icon: "wifi.slash", title: "考前离线包", subtitle: "整卷 / 科目 / 单元 · 断网作答", trailing: "OFFLINE") { OfflineExamPackPage() }
                    LSNavRow(icon: "flag.checkered", title: "考试冲刺", subtitle: "范围速览、循环补弱与收尾小结", trailing: "SPRINT") { SprintPage() }
                }
            }
        }
    }
}

private struct MistakeAndReviewWorkbench: View {
    var body: some View {
        LSPage(no: "03B", en: "MISTAKE & SM-2", title: "错题与复习闭环", subtitle: "错题独立重做、遗忘曲线复习与错因周报。") {
            DSCard(padding: 12) {
                VStack(spacing: 0) {
                    LSNavRow(icon: "exclamationmark.bubble", title: "错题本", subtitle: "按学科/错因筛选与重做", trailing: "BOOK") { MistakeBookPage() }
                    LSNavRow(icon: "arrow.triangle.2.circlepath", title: "考点复习", subtitle: "三档自测 · SM-2 遗忘曲线", trailing: "SM-2") { ReviewPage() }
                    LSNavRow(icon: "chart.bar.doc.horizontal", title: "错因周报", subtitle: "五类错因 Top3 · 变式二刷", trailing: "WEEK") { MistakeWeeklyPage() }
                }
            }
        }
    }
}

private struct DictationAndFragmentWorkbench: View {
    var body: some View {
        LSPage(no: "03C", en: "MEMORY DRILL", title: "默写与碎片记忆", subtitle: "英语默写、碎片快闪与三分钟小老师。") {
            DSCard(padding: 12) {
                VStack(spacing: 0) {
                    LSNavRow(icon: "character.book.closed", title: "英语默写", subtitle: "教材词表、听写与错词排期", trailing: "DICT") { DictationPage() }
                    LSNavRow(icon: "square.stack.3d.up.fill", title: "碎片复习大厅", subtitle: "快闪 · 离线音频 · 周末看板", trailing: "FR") { FragmentReviewHub() }
                    LSNavRow(icon: "person.wave.2", title: "三分钟小老师", subtitle: "随机抽考点，录音讲解并自评", trailing: "TEACH") { MiniTeacherPage() }
                }
            }
        }
    }
}

private struct ScoreAndDataWorkbench: View {
    var body: some View {
        LSPage(no: "04A", en: "EVIDENCE", title: "成绩与考试诊断", subtitle: "真实成绩档案、学习时长与考后策略分析。") {
            DSCard(padding: 12) {
                VStack(spacing: 0) {
                    LSNavRow(icon: "chart.bar.doc.horizontal", title: "成绩档案与目标", subtitle: "多科分数 / 校次 / 攻略", trailing: "SCORE") { PlacementPage() }
                    LSNavRow(icon: "chart.bar.xaxis", title: "学习时长与分布", subtitle: "专注时长与六科投入证据", trailing: "DATA") { DataPage() }
                    LSNavRow(icon: "chart.xyaxis.line", title: "考试策略诊断", subtitle: "逐题用时 · 跳过 · 改答案复盘", trailing: "POST") { ExamStrategyPage() }
                }
            }
        }
    }
}

private struct UnifiedAIWorkbench: View {
    var body: some View {
        LSPage(no: "04B", en: "UNIFIED AI", title: "统一 AI 助手", subtitle: "问答、交接包与本机 DeepSeek 直连参数。") {
            DSCard(padding: 12) {
                VStack(spacing: 0) {
                    Button { AppFlowCoordinator.shared.activeSheet = .pocketAdvisor } label: {
                        Label("安排学习",systemImage:"sparkles").frame(minHeight:44)
                    }
                    LSNavRow(icon: "bubble.left.and.bubble.right", title: "学科问答", subtitle: "学习提问与历史记录", trailing: "ASK") { AskAIPage() }
                    LSNavRow(icon: "wand.and.stars", title: "对接 AI 交接包", subtitle: "脱敏汇总与任务结果队列", trailing: "BRIEF") { BriefAIPage() }
                    LSNavRow(icon: "slider.horizontal.3", title: "独立 DeepSeek 直连与生成参数", subtitle: "模型 / max_tokens / 温度 / 自定义规则", trailing: "DIRECT") { TodayOSFullCenterView() }
                }
            }
        }
    }
}

private struct PlanAndCalendarWorkbench: View {
    var body: some View {
        LSPage(no: "04C", en: "SCHEDULE", title: "计划与日历", subtitle: "统一管理日历、任务清单与通知提醒。") {
            DSCard(padding: 12) {
                VStack(spacing: 0) {
                    LSNavRow(icon: "calendar", title: "日历视图", subtitle: "任务与专注叠层", trailing: "MONTH") { CalendarPage() }
                    LSNavRow(icon: "list.bullet.clipboard", title: "按日期计划", subtitle: "添加、调整与完成任务", trailing: "PLAN") { PlanPage() }
                    LSNavRow(icon: "bell.badge", title: "提醒中心", subtitle: "免打扰与排程预览", trailing: "ALERT") { ReminderCenterPage() }
                }
            }
        }
    }
}

private struct FocusAndHealthWorkbench: View {
    @EnvironmentObject private var sync: SyncEngine
    @EnvironmentObject private var auth: AuthStore
    @State private var showStatus = false

    private var emotionServerURL: String {
        let addr = sync.activeAddress.trimmingCharacters(in: .whitespacesAndNewlines)
        return addr.isEmpty ? (sync.candidates.first ?? "http://127.0.0.1:8000") : addr
    }

    var body: some View {
        LSPage(no: "05A", en: "FOCUS & HEALTH", title: "专注与健康", subtitle: "灵动岛专注锁、任务计时与客观健康/每日自评。") {
            DSCard(padding: 12) {
                VStack(spacing: 0) {
                    LSCardGroupLabel(text: "专注与计时")
                    LSNavRow(icon: "lock.shield", title: "专注锁 + 灵动岛", subtitle: "专注计时 + 锁屏实时活动", trailing: "LIVE") { FocusView() }
                    LSNavRow(icon: "timer", title: "任务计时器", subtitle: "一个任务一段专注记录", trailing: "TIMER") { TimerPage() }
                    LSCardGroupLabel(text: "状态与生活")
                    Button { showStatus = true } label: {
                        Label("今日状态与学习模式",systemImage:"slider.horizontal.3").frame(minHeight:44)
                    }.sheet(isPresented:$showStatus) { TodayStatusSheet() }
                    if EmotionCenterStore.isOwnerAccount(auth.effectiveUser) {
                        LSNavRow(icon: "heart.circle", title: "情绪与认知成长中心", subtitle: "仅 fxerly 专属 · 隐私锁保护 · 与学习数据隔离", trailing: "LIFE") {
                            PrivacyGate {
                                EmotionCenterView(serverBase: emotionServerURL, user: auth.effectiveUser, token: auth.effectiveToken ?? "")
                            }
                        }
                    }
                    LSNavRow(icon: "heart.text.square", title: "HealthKit 睡眠与健康", subtitle: "读取本机睡眠与心率（只读参考）", trailing: "APPLE") { HealthView() }
                    LSNavRow(icon: "list.bullet.clipboard", title: "每日 1 分钟问卷", subtitle: "主观状态与精力回顾", trailing: "1 MIN") { PrivacyGate { SurveyPage() } }
                }
            }
        }
    }
}

private struct SettingsAndSystemWorkbench: View {
    var body: some View {
        LSPage(no: "05B", en: "SETTINGS & SYS", title: "设置与系统", subtitle: "服务端连接、本地快照备份与 iOS 系统集成。") {
            DSCard(padding: 12) {
                VStack(spacing: 0) {
                    LSNavRow(icon: "gearshape", title: "连接与同步设置", subtitle: "服务端地址、账号与同步策略", trailing: "SYNC") { SettingsPage() }
                    LSNavRow(icon: "clock.arrow.circlepath", title: "本地版本备份", subtitle: "每日自动快照 · 误删或考前回退", trailing: "BACKUP") { BackupPage() }
                    LSNavRow(icon: "switch.2", title: "系统集成", subtitle: "StandBy · 锁屏卡 · 控制中心 · Siri · 隐私锁", trailing: "SYS") { SystemIntegrationPage() }
                }
            }
        }
    }
}
