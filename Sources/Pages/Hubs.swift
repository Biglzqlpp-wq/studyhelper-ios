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
    var body:some View { TopicStudyHome() }
}

struct StudySectionLibrary: View {
    var body:some View {
        VStack(alignment:.leading,spacing:DS.Layout.gutter) {
            DSCard {
                VStack(spacing:0) {
                    NavigationLink { KnowledgeLibrary() } label: {
                        Label("查找 253 条知识与例题",systemImage:"books.vertical")
                            .frame(maxWidth:.infinity,minHeight:48,alignment:.leading)
                    }
                    NavigationLink { PracticeHub() } label: {
                        Label("错题、刷题与作文",systemImage:"pencil.and.outline")
                            .frame(maxWidth:.infinity,minHeight:48,alignment:.leading)
                    }
                    NavigationLink { GeoMapPage() } label: {
                        Label("地理与城市模型",systemImage:"globe.asia.australia")
                            .frame(maxWidth:.infinity,minHeight:48,alignment:.leading)
                    }
                    DisclosureGroup {
                        NavigationLink { LiveKnowledgeStatusPage() } label: { Label("三态诊断",systemImage:"waveform.path.ecg") }
                        NavigationLink { KnowledgeWorkbench() } label: { Label("网格与公式",systemImage:"function") }
                        NavigationLink { KnowledgeLibrary(group:"数学专题") } label: { Label("数学专题",systemImage:"sum") }
                        NavigationLink { BoostAndUnitWorkbench() } label: { Label("提高与单元讲评",systemImage:"book.pages") }
                        NavigationLink { LessonDirectory() } label: { Label("课程目录",systemImage:"play.rectangle") }
                        NavigationLink { LearningFlowHub() } label: { Label("学习流程",systemImage:"arrow.triangle.branch") }
                    } label: {
                        Label("学科工具",systemImage:"graduationcap").frame(maxWidth:.infinity,minHeight:48,alignment:.leading)
                    }
                    DisclosureGroup {
                        NavigationLink { EnglishInputWorkbench() } label: { Label("词汇与听力",systemImage:"headphones") }
                        NavigationLink { RealExamVocabPage() } label: { Label("真题生词",systemImage:"character.book.closed") }
                        NavigationLink { PoetryTrapDrillPage() } label: { Label("易错字",systemImage:"text.quote") }
                        NavigationLink { ClozeRecitePage() } label: { Label("拍书挖空",systemImage:"camera.viewfinder") }
                        NavigationLink { PaperWashCleanPage() } label: { Label("清理旧卷",systemImage:"eraser") }
                        NavigationLink { StudyMaterialsWorkbench() } label: { Label("资料与采集",systemImage:"folder") }
                    } label: {
                        Label("语言与资料",systemImage:"doc.text").frame(maxWidth:.infinity,minHeight:48,alignment:.leading)
                    }
                }.font(.body).foregroundStyle(DS.Palette.text1)
            }
        }
    }
}

struct PracticeHub: View {
    @EnvironmentObject private var store: LocalStore
    @State private var errors=[ExamMistakeRecord]()
    @State private var visibleAnswer=false
    @State private var more=false

    private var queue:[ExamMistakeRecord] {
        errors.filter { !$0.mastered }.sorted { $0.nextReview < $1.nextReview }
    }

    var body:some View {
        LSPage(no:"02",en:"DRILL",title:"练习与错题",subtitle:"先独立想一遍，再打开答案检查卡住的那一步。") {
            DSCard {
                let remaining=queue
                let done=errors.count-remaining.count
                VStack(alignment:.leading,spacing:DS.Layout.gutter) {
                    HStack(spacing:DS.Layout.gutter) {
                        ZStack {
                            Circle().stroke(DS.Palette.card3,lineWidth:9)
                            Circle().trim(from:0,to:CGFloat(done)/CGFloat(max(1,errors.count)))
                                .stroke(DS.Palette.success,style:StrokeStyle(lineWidth:9,lineCap:.round))
                                .rotationEffect(.degrees(-90))
                            Text("\(remaining.count)").font(.title.bold()).monospacedDigit().minimumScaleFactor(0.65)
                        }.frame(width:82,height:82)
                        VStack(alignment:.leading,spacing:DS.Spacing.xs) {
                            Text(remaining.isEmpty ? "当前没有待订正题" : "待巩固").font(.title3.bold())
                            Text(errors.isEmpty ? "可以先从一张试卷开始" : "\(done) 题已掌握 · 共 \(errors.count) 题")
                                .font(.subheadline).foregroundStyle(DS.Palette.text3)
                        }
                    }
                    if let row=remaining.first(where:{ !$0.stem.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty }) {
                        Text(row.subject + (row.point.isEmpty ? "" : " · "+row.point)).font(.headline)
                        Text(row.stem).font(.body).fixedSize(horizontal:false,vertical:true)
                        if !row.options.isEmpty {
                            ForEach(row.options.indices,id:\.self) { i in
                                Text(row.options[i].k+"   "+row.options[i].v).font(.callout)
                            }
                        }
                        if !row.answer.isEmpty || !row.analysis.isEmpty {
                            DisclosureGroup("核对答案",isExpanded:$visibleAnswer) {
                                VStack(alignment:.leading,spacing:DS.Spacing.sm) {
                                    Text(row.answer).font(.headline)
                                    Text(row.analysis).font(.body)
                                }.frame(maxWidth:.infinity,alignment:.leading)
                            }
                        }
                    }
                    if remaining.isEmpty {
                        NavigationLink { ExamAndSprintWorkbench() } label: {
                            Label("试卷与冲刺",systemImage:"doc.text.magnifyingglass").frame(maxWidth:.infinity)
                        }.buttonStyle(LSButtonStyle())
                    } else {
                        NavigationLink { MistakeBookPage() } label: {
                            Label("进入错题本订正",systemImage:"pencil.and.list.clipboard").frame(maxWidth:.infinity)
                        }.buttonStyle(LSButtonStyle())
                    }
                }
            }
            DSCard {
                VStack(spacing:0) {
                    LSNavRow(icon:"pencil.and.outline",title:"作文工坊") { EssayPage() }
                    LSNavRow(icon:"character.book.closed",title:"默写与记忆") { DictationAndFragmentWorkbench() }
                }
            }
            DisclosureGroup("试卷与分步讲解") {
                DSCard {
                    VStack(spacing:0) {
                        LSNavRow(icon:"doc.text",title:"试卷与冲刺") { ExamAndSprintWorkbench() }
                        LSNavRow(icon:"checkmark.square",title:"涂卡对答案") { QuickAnswerSheetGraderPage() }
                        LSNavRow(icon:"doc.text.magnifyingglass",title:"考后复盘") { ExamReviewV3Page() }
                        LSNavRow(icon:"lightbulb",title:"分步提示") { SocraticTutorPage() }
                        LSNavRow(icon:"stopwatch",title:"纸笔限时考场") { PaperExamSimPage() }
                        Button("考前 10 分钟急救") {
                            AppFlowCoordinator.shared.activeSheet = .examEmergency
                        }.frame(maxWidth:.infinity,minHeight:DS.Layout.touch,alignment:.leading)
                    }
                }
            }
            DisclosureGroup("复习与巩固",isExpanded:$more) {
                DSCard {
                    VStack(spacing:0) {
                        LSNavRow(icon:"exclamationmark.bubble",title:"错题与复习") { MistakeAndReviewWorkbench() }
                        LSNavRow(icon:"arrow.triangle.2.circlepath",title:"间隔复习") { ReviewPage() }
                        LSNavRow(icon:"chart.bar.doc.horizontal",title:"错因周报") { MistakeWeeklyPage() }
                        LSNavRow(icon:"square.stack.3d.up",title:"碎片复习") { FragmentReviewHub() }
                        LSNavRow(icon:"character.book.closed",title:"英语默写") { DictationPage() }
                        LSNavRow(icon:"person.wave.2",title:"三分钟小老师") { MiniTeacherPage() }
                        LSNavRow(icon:"wand.and.stars",title:"作文改句") { EssayUpgradeSheet() }
                    }
                }
            }
        }
        .task(id:store.spaceID+"|"+String(store.dataVersion)) {
            errors=ExamMistakeStore.records(from:store)
            visibleAnswer=false
        }
        .onChange(of:store.spaceID) { _,_ in errors=[]; visibleAnswer=false }
    }
}

// MARK: - 成长 Tab（成绩证据、计划日历与统一 AI）

struct GrowthHub: View {
    @State private var showWeeklyPoster = false
    @State private var tools = false
    var body:some View {
        LSPage(no:"04",en:"TRENDS",title:"数据",subtitle:"点选曲线看变化，挑一处失分回到学习页复练。",back:false) {
            StudyCurvesCardView(allowFullScreenLink:true,chartHeight:244)
            Button { showWeeklyPoster=true } label: {
                Label("生成本周报告",systemImage:"chart.bar.doc.horizontal").frame(maxWidth:.infinity)
            }.buttonStyle(LSButtonStyle())
            DisclosureGroup("成绩与记录",isExpanded:$tools) {
                DSCard {
                    VStack(spacing:0) {
                        LSNavRow(icon:"camera.viewfinder",title:"拍成绩条建档") { ScoreSlipScanPage() }
                        LSNavRow(icon:"chart.xyaxis.line",title:"成绩与诊断") { ScoreAndDataWorkbench() }
                        LSNavRow(icon:"calendar",title:"考试倒推") { ExamCountdownPlannerPage() }
                        LSNavRow(icon:"heart",title:"身体与健康") { HealthView() }
                    }
                }
            }
        }
        .navigationDestination(isPresented:$showWeeklyPoster) { WeeklyEvidencePosterSheet(inStack:true) }
    }
}

struct MePage: View {
    var body: some View { MomentsFeedPage(embeddedInMeTab: true) }
}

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

            DSCard(padding: DS.Spacing.md) {
                VStack(spacing:0) {
                    LSRouteRow(title:"备忘录",icon:"note.text") { MemoPage() }
                    LSRouteRow(title:"我的记账本",icon:"wallet.pass.fill") { PersonalLedgerPage() }
                }
            }

            // 明确可验证的离线能力与双机互联卡片
            DSCard(padding: DS.Layout.gutter) {
                VStack(alignment: .leading, spacing: DS.Spacing.sm) {
                    LSCardHeader(kicker: "设备与同步", tag: core.status.badgeText)
                    kv("当前通道", sync.channelText)
                    kv("本机存档版本", "rev \(store.rev)")

                    kv("待同步变更", store.isDirty ? "有未同步改动" : "已对齐",
                       tint: store.isDirty ? DS.Palette.warning : DS.Palette.success, last: true)
                    HStack(spacing: DS.Spacing.sm) {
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
                    .padding(.top, DS.Spacing.xs)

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
            DSCard(padding: DS.Layout.gutter) {
                VStack(alignment: .leading, spacing: DS.Spacing.control) {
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

            DSCard(padding: DS.Spacing.md) {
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
        DSCard(padding: DS.Layout.gutter) {
            HStack(spacing: DS.Spacing.md) {
                AvatarButton(size: 50)
                VStack(alignment: .leading, spacing: DS.Spacing.xxs) {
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
        .padding(.vertical, DS.Spacing.xs)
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
            DSCard(padding: DS.Spacing.md) {
                VStack(spacing: 0) {
                    LSNavRow(icon: "point.3.connected.trianglepath.dotted", title: "掌握记录", subtitle: "查看已同步的科目与考点", trailing: "GRID") { KnowledgeGridPage() }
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
            DSCard(padding: DS.Spacing.md) {
                VStack(spacing: 0) {
                    LSNavRow(icon: "books.vertical", title: "六科提高专区", subtitle: "查例题、解析和相关考点", trailing: "6 SUBJ") { KnowledgeLibrary(group:"提高专区") }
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
            DSCard(padding: DS.Spacing.md) {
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
            DSCard(padding: DS.Spacing.md) {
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
            DSCard(padding: DS.Spacing.md) {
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
            DSCard(padding: DS.Spacing.md) {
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
            DSCard(padding: DS.Spacing.md) {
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
            DSCard(padding: DS.Spacing.md) {
                VStack(spacing: 0) {
                    LSNavRow(icon: "chart.bar.doc.horizontal", title: "成绩档案与目标", subtitle: "多科分数 / 校次 / 攻略", trailing: "SCORE") { PlacementPage() }
                    LSNavRow(icon: "chart.bar.xaxis", title: "学习时长与分布", subtitle: "专注时长与六科投入证据", trailing: "DATA") { DataPage() }
                    LSNavRow(icon: "chart.xyaxis.line", title: "考试策略诊断", subtitle: "逐题用时 · 跳过 · 改答案复盘", trailing: "POST") { ExamStrategyPage() }
                }
            }
        }
    }
}

struct UnifiedAIWorkbench: View {
    var body: some View {
        LSPage(no: "04B", en: "UNIFIED AI", title: "统一 AI 助手", subtitle: "问答、交接包与本机 DeepSeek 直连参数。") {
            DSCard(padding: DS.Spacing.md) {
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

struct PlanAndCalendarWorkbench: View {
    var body: some View {
        LSPage(no: "04C", en: "SCHEDULE", title: "计划与日历", subtitle: "统一管理日历、任务清单与通知提醒。") {
            DSCard(padding: DS.Spacing.md) {
                VStack(spacing: 0) {
                    LSNavRow(icon: "calendar", title: "日历视图", subtitle: "任务与专注叠层", trailing: "MONTH") { CalendarPage() }
                    LSNavRow(icon:"note.text",title:"备忘录",subtitle:"灵感、错题与作文素材",trailing:"MEMO") { MemoPage() }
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
            DSCard(padding: DS.Spacing.md) {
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
            DSCard(padding: DS.Spacing.md) {
                VStack(spacing: 0) {
                    LSNavRow(icon: "gearshape", title: "连接与同步设置", subtitle: "服务端地址、账号与同步策略", trailing: "SYNC") { SettingsPage() }
                    LSNavRow(icon: "clock.arrow.circlepath", title: "本地版本备份", subtitle: "每日自动快照 · 误删或考前回退", trailing: "BACKUP") { BackupPage() }
                    LSNavRow(icon: "switch.2", title: "系统集成", subtitle: "StandBy · 锁屏卡 · 控制中心 · Siri · 隐私锁", trailing: "SYS") { SystemIntegrationPage() }
                }
            }
        }
    }
}
