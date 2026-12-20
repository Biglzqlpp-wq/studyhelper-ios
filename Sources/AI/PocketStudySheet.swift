import SwiftUI

@MainActor
struct PocketStudySheet: View {
    enum Route: Hashable { case plan, focus, timer, weekPeek, mistakes, review, lesson, geography, desk, drive, week, ask, ledger, shelf }
    enum Mode { case advice, send, settings }
    struct Choice {
        var tag: String
        var title: String
        var note: String
        var button: String
        var route: Route?
        var task: PlanTask?
        var minutes = 0
        var fromGuide = false
        var complete = false
        var school = false
        var exec: (() -> Void)? = nil
    }
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme
    @AppStorage(AppSettingKey.studyTone) private var tone = StudyTone.night
    @EnvironmentObject private var store: LocalStore
    @EnvironmentObject private var sync: SyncEngine
    @ObservedObject private var planner = LocalPlannerV3Store.shared
    @State private var paths: [Route] = []
    @State private var height: PresentationDetent = .medium
    @State private var query = ""
    @State private var skipped = Set<String>()
    @State private var addOpen = false
    private var guided: StudioStep? {
        try? StudySchedule.guide(store, minutes:budget, energy:light ? "low" : "medium", excluding:skipped)
    }
    @State private var quickSelection: String?
    @State private var owner = ""
    @State private var mode: Mode = .advice
    @State private var choice: Choice?
    @State private var stamp = ""
    @State private var message = ""
    @State private var model: PocketAdvisor.Model = .flash
    @State private var cloudReply = ""
    @State private var limit = 15
    @State private var pending: Task<Void, Never>?
    @State private var requestID = UUID()
    @State private var confirmDone = false
    @State private var schoolOpen = false
    @State private var lessonOpen = false
    @State private var preview = ""
    @FocusState private var typing: Bool
    private var tasks: [PlanTask] {
        store.todayTasks().filter { !["done", "已完成", "stopped", "已终止"].contains(store.status(for: $0.id)) }
    }
    private var signature: String {
        let settings = [store.spaceID, String(store.dataVersion), TaskDate.dayKey(for: Date()), String(planner.budgetMinutes),
                        planner.energy.rawValue, String(QuickWeekEngine.isRest()), String(Int(Date().timeIntervalSince1970 / 60))]
        return settings.joined(separator: "|") + planner.lockedTaskIDs.sorted().joined(separator: "|")
    }
    private var prompt: String { TodayButlerPlanner.questionOnly(query) }
    private var decision: TodayButlerPlanner.Snapshot {
        TodayButlerPlanner.next(tasks: tasks, in: store, budget: light ? min(5, budget) : budget, query: query)
    }
    private var dueCount: Int? {
        guard let raw = store.rawValue(forKey: "ios.review"), JSONSerialization.isValidJSONObject(raw),
              let data = try? JSONSerialization.data(withJSONObject: raw),
              let doc = try? JSONDecoder().decode(ReviewDocument.self, from: data) else { return nil }
        return ReviewEngine.dueTargets(doc, today: ReviewDate.key()).count
    }
    private var light: Bool { matches("累|疲|压力|低负荷|轻量|没精神|卡住|不会写|写不下去|写不完") }
    private func matches(_ pattern: String) -> Bool { query.range(of: pattern, options: .regularExpression) != nil }
    private var budget: Int { TodayButlerPlanner.budget(query, base: planner.budgetMinutes) }

    private func adjustStudy(_ minutes: Int, light: Bool) {
        let subject = QuickWeekEngine.subject(query)
        let text = (subject == "其他" ? "" : subject) + "安排 \(minutes) 分钟" + (light ? "轻量学习" : "")
        if query == text { analyse() }
        else { quickSelection = text; query = text }
    }
    private var geoTopic: Int? {
        if matches("洋流") { return 0 }
        if matches("气压带|风带") { return 1 }
        if matches("季风") { return 2 }
        if matches("气候") { return 3 }
        if matches("降水") { return 4 }
        if matches("日照|太阳直射|昼长|晨昏线") { return 5 }
        if matches("地形|海拔|等高线|剖面") { return 6 }
        return nil
    }
    private var advisor: PocketAdvisor { PocketAdvisor.shared }

    var body: some View {
        NavigationStack(path: $paths) {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    header
                    if mode == .settings { settings }
                    else {
                        input
                        if mode == .send {
                            if let suggestion = choice {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text("本机建议").font(.caption).foregroundStyle(DS.Palette.brass)
                                    Text(suggestion.title).font(.headline)
                                }
                            }
                            cloud
                        }
                        else {
                            advice
                            evidenceSection
                        }
                    }
                    if !message.isEmpty {
                        Text(message).font(.footnote).foregroundStyle(DS.Palette.brass)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 20).padding(.vertical, 18)
            }
            .scrollDismissesKeyboard(.interactively)
            .background(DS.Palette.canvas.ignoresSafeArea())
            .navigationDestination(for: Route.self) { route in
                switch route {
                case .plan: PlanPage()
                case .focus: FocusView()
                case .timer: TimerPage(initialTaskID: choice?.task?.id, initialMode: timerPreset.mode, preset: timerPreset)
                case .weekPeek: StudyWeekPeek()
                case .mistakes: MistakeBookPage()
                case .review: ReviewPage()
                case .lesson: TodayNextLessonView()
                case .geography: GeoMapPage(initialTopic: geoTopic, reviewErrors: matches("错题|再练|复做"))
                case .desk: ExamWorkshopPage()
                case .drive: DrivePage()
                case .ledger: PersonalLedgerPage()
                case .shelf: BookshelfComicsPage()
                case .ask: AskAIPage(initialQuestion:query)
                case .week: PocketWeekView(minutes: budget, light: light)
                }
            }
        }
        .foregroundStyle(DS.Palette.text1)
        .tint(DS.Palette.brass)
        .presentationDetents([.medium, .large], selection: $height)
        .presentationDragIndicator(.visible)
        .onAppear {
            owner = store.spaceID
            planner.activate(store: store)
            limit = advisor.limit(owner)
            analyse()
        }
        .fullScreenCover(isPresented:$lessonOpen) { OfflineStudyView() }
        .sheet(isPresented:$addOpen, onDismiss:{ analyse() }) { AddTaskSheet(defaultDate:TaskDate.taskKey(for:Date())) }
        .sheet(isPresented: $schoolOpen, onDismiss: { analyse() }) { SchoolCheckInView() }
        .onDisappear { cancel() }
        .onChange(of: store.spaceID) { _, _ in cancel(); advisor.clear(); dismiss() }
        .onChange(of: store.dataVersion) { _, _ in
            if paths.isEmpty { cancel(); mode = .advice; analyse(); message = "计划已更新，已重新核对任务。" }
        }
        .onChange(of: paths) { _, value in if value.isEmpty { analyse() } }
        .onChange(of: query) { _, value in
            skipped.removeAll()
            if value.count > 180 { query = String(value.prefix(180)) }
            cancel(); mode = .advice; message = ""; choice = nil; cloudReply = ""
            if quickSelection == value { quickSelection = nil; analyse() }
        }
        .confirmationDialog("这次是否用了 AI 辅助？", isPresented:$confirmDone, titleVisibility:.visible) {
            CompletionChoices { mode in act(confirmed:true,assisted:mode) }
        }
    }

    private var header: some View {
        let isLight = (colorScheme == .light)
        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                Image("StarWolfFoxAvatar")
                    .resizable()
                    .scaledToFill()
                    .frame(width: 42, height: 42)
                    .clipShape(Circle())
                    .overlay(Circle().stroke(DS.Palette.brass.opacity(0.7), lineWidth: 1.2))
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 5) {
                        FourPointStarShape()
                            .fill(DS.Palette.accent)
                            .frame(width: 8, height: 8)
                        Text("PRTS · TACTICAL ADVISOR")
                            .font(DS.Typography.tag)
                            .foregroundStyle(isLight ? Color(hex: 0x8A5E0A) : DS.Palette.brass)
                    }
                    Text("Today OS 学习管家")
                        .font(.system(size: 18, weight: .bold))
                        .foregroundStyle(isLight ? Color(hex: 0x101926) : .white)
                    Text(mode == .send ? "核对发送至 DeepSeek" : mode == .settings ? "直连密钥与月度限额" : "用本机记录解释下一步，并直达对应工具")
                        .font(.system(size: 11))
                        .foregroundStyle(isLight ? Color(hex: 0x3B5066) : Color.white.opacity(0.75))
                }
                Spacer(minLength: 4)
                Button {
                    typing = false
                    mode = mode == .settings ? .advice : .settings
                    message = ""
                } label: {
                    Image(systemName: mode == .settings ? "arrow.uturn.backward" : "slider.horizontal.3")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(isLight ? Color(hex: 0x101926) : .white)
                        .frame(width: 34, height: 34)
                        .background((isLight ? Color.white : Color.black).opacity(0.55))
                        .overlay(Rectangle().stroke(DS.Palette.brass.opacity(0.45), lineWidth: 1))
                }
                .buttonStyle(.plain)
                .disabled(pending != nil)
                .accessibilityLabel(mode == .settings ? "返回建议" : "设置与费用")

                Button { cancel(); dismiss() } label: {
                    Image(systemName: "xmark")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(isLight ? Color(hex: 0x101926) : .white)
                        .frame(width: 34, height: 34)
                        .background((isLight ? Color.white : Color.black).opacity(0.55))
                        .overlay(Rectangle().stroke(DS.Palette.separator, lineWidth: 1))
                }
                .buttonStyle(.plain)
                .accessibilityLabel("关闭助手")
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background {
                Color.clear
                    .overlay {
                        Image(isLight ? "StarWolfAssistantBannerDay" : "StarWolfAssistantBanner")
                            .resizable()
                            .scaledToFill()
                    }
                    .clipped()
                    .overlay {
                        LinearGradient(
                            colors: isLight
                                ? [Color.white.opacity(0.94), Color.white.opacity(0.68)]
                                : [Color(hex: 0x0B111C, opacity: 0.90), Color(hex: 0x0B111C, opacity: 0.42)],
                            startPoint: .leading, endPoint: .trailing
                        )
                    }
                    .allowsHitTesting(false)
            }
            .clipShape(CutCornerShape(cut: 10))
            .contentShape(CutCornerShape(cut: 10))
            .overlay { CutCornerShape(cut: 10).stroke(DS.Palette.brass.opacity(0.35), lineWidth: 1).allowsHitTesting(false) }

            // 智能快捷指令胶囊条
            if mode == .advice {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        assistantQuickChip("今晚先做什么", prompt: "帮我安排今晚最合理的学习任务")
                        assistantQuickChip("先做 5 分钟", prompt: "我有点累，给我一个 5 分钟轻量启动")
                        assistantQuickChip("卡住了", prompt: "作业卡住了，下一步做什么")
                        assistantQuickChip("复做错题", prompt: "我想复习错题")
                    }
                }
            }
        }
    }

    private func assistantQuickChip(_ title: String, prompt text: String) -> some View {
        Button {
            DSHaptics.tap()
            if query == text { analyse() }
            else { quickSelection = text; query = text }
        } label: {
            Text(title)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(DS.Palette.brass)
                .padding(.horizontal, 10).padding(.vertical, 6)
                .background(DS.Palette.card)
                .overlay(Rectangle().stroke(DS.Palette.brass.opacity(0.38), lineWidth: 1))
        }
        .buttonStyle(.plain)
    }

    private var input: some View {
        HStack {
            TextField("只剩 30 分钟，先做什么？", text: $query)
                .textFieldStyle(.plain).focused($typing).submitLabel(.go)
                .onSubmit { analyse() }.disabled(pending != nil)
            Button { analyse() } label: { Image(systemName: "arrow.right").frame(width: 40, height: 44) }
                .disabled(pending != nil).accessibilityLabel("本机分析")
        }
        .padding(.leading, 12).background(DS.Palette.card)
        .overlay(Rectangle().stroke(typing ? DS.Palette.brass : DS.Palette.separator))
    }

    private var advice: some View {
        Group {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 19) {
                    if choice?.task != nil && budget >= 15 {
                        Button("少 10 分钟") { adjustStudy(budget - 10, light: light) }.disabled(pending != nil)
                    }
                    if choice?.task != nil && !light && budget >= 5 {
                        Button("轻量 5 分钟") { adjustStudy(5, light: true) }.disabled(pending != nil)
                    }
                    ForEach(["继续上次","在校补录","七天预览","收工"], id: \.self) { item in
                        Button(item) {
                            if query == item { analyse() }
                            else { quickSelection = item; query = item }
                        }.font(.subheadline).foregroundStyle(DS.Palette.text2).frame(minHeight: 38)
                    }
                }
            }
            Divider()
            if let suggestion = choice {
                VStack(alignment: .leading, spacing: 6) {
                    Text(suggestion.tag).font(.caption).foregroundStyle(DS.Palette.brass)
                    Text(suggestion.title).font(.title3.weight(.semibold)).fixedSize(horizontal: false, vertical: true)
                    Text(suggestion.note).font(.subheadline).foregroundStyle(DS.Palette.text2)
                }
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 16) { actions(suggestion) }
                    VStack(alignment: .leading, spacing: 8) { actions(suggestion) }
                }
            } else {
                Button("本机分析") { analyse() }.buttonStyle(PocketActionStyle())
            }
            if !cloudReply.isEmpty {
                VStack(alignment: .leading, spacing: 5) {
                    Text("DeepSeek 补充思路").font(.caption).foregroundStyle(DS.Palette.brass)
                    Text(cloudReply).font(.subheadline).textSelection(.enabled)
                }
            }
            DisclosureGroup("更多学习工具") {
                Button { lessonOpen = true } label: {
                    Label("离线微课与公式推导", systemImage: "function").frame(maxWidth: .infinity, alignment: .leading)
                }
                Button("学科问答") { show(.ask) }.frame(maxWidth: .infinity, alignment: .leading)
                Button {
                    typing = false; preview = prompt; stamp = signature
                    mode = .send; message = ""; height = .large
                } label: {
                    Label("核对后再发给 DeepSeek", systemImage: "network")
                        .frame(maxWidth: .infinity, alignment: .leading)
                }.disabled(prompt.isEmpty)
            }.font(.subheadline)
        }
    }

    @ViewBuilder private func actions(_ suggestion: Choice) -> some View {
        Button(suggestion.button) { act(confirmed: false) }.buttonStyle(PocketActionStyle())
        if suggestion.fromGuide {
            HStack {
                Button("先做 5 分钟") { adjustStudy(5, light:true) }
                Spacer()
                if let task = suggestion.task {
                    Button("换一项") { skipped.insert(task.id); analyse() }
                } else if !skipped.isEmpty {
                    Button("恢复建议") { skipped.removeAll(); analyse() }
                }
            }.font(.subheadline)
        }
        if suggestion.route != .plan {
            Button("查看计划") { show(.plan) }.font(.subheadline)
        }
    }

    private var settings: some View {
        VStack(alignment: .leading, spacing: 14) {
            DeepSeekKeySettings(space: store.spaceID).id(store.spaceID)
            Divider()
            Text("本机本账号 · 每月额度").font(.headline)
            Picker("月额度", selection: $limit) {
                Text("关闭").tag(0); Text("¥5").tag(5); Text("¥15").tag(15)
            }.pickerStyle(.segmented).onChange(of: limit) { _, n in advisor.setLimit(n, space: owner) }
            Text("本月估算 " + PocketAdvisor.yuan(advisor.spent(owner))).monospacedDigit()
            Text("仅统计这台手机的助手。电脑、其他设备和独立辅导的费用另计。用量未知时保留预扣，实际费用以账单为准。")
                .font(.footnote).foregroundStyle(DS.Palette.text2)
            Button("返回建议") { mode = .advice }
        }
    }

    private var cloud: some View {
        VStack(alignment: .leading, spacing: 14) {
            Picker("选择分析模型", selection: $model) {
                Text("Flash · 日常").tag(PocketAdvisor.Model.flash)
                Text("Pro · 深度").tag(PocketAdvisor.Model.pro)
            }.pickerStyle(.segmented).disabled(pending != nil)
            Text("仅发送下方文字，不附计划、成绩、健康、记账、书单或历史记录。").font(.footnote).foregroundStyle(DS.Palette.text2)
            let direct = (try? DeepSeekKeychain.key(for: store.spaceID)) != nil
            Text(direct
                 ? "将由本机直接发送至 DeepSeek 官方接口（无需连接电脑）。请先检查隐私信息。"
                 : "未配置本机 DeepSeek Key，仍可使用完整的本机建议。要补充问答，可以在右上角设置。")
                .font(.footnote).foregroundStyle(DS.Palette.text2)
            Text(verbatim: preview).font(.subheadline).textSelection(.enabled)
                .padding(12).frame(maxWidth: .infinity, alignment: .leading).background(DS.Palette.card)
            if pending != nil {
                ProgressView("正在分析，停止等待仍可能计费")
                Button("停止等待") { cancel(); mode = .advice; analyse(); message = "已停止等待，可能已产生费用。" }
            } else {
                let needKey = !direct
                Text(PocketAdvisor.blocked(preview) ? "含敏感内容或过长，已阻止发送" :
                        limit == 0 ? "本机云端已关闭" : needKey ? "未配置本机 DeepSeek Key" :
                        "\(model.label) · 预扣不超过 \(model == .flash ? "¥0.02" : "¥0.08")")
                    .font(.footnote).foregroundStyle(DS.Palette.brass)
                HStack(spacing: 16) {
                    Button("确认发送") { send() }.buttonStyle(PocketActionStyle())
                        .disabled(preview.isEmpty || limit == 0 || needKey || PocketAdvisor.blocked(preview))
                    Button("返回本机") { mode = .advice; analyse() }
                }
            }
        }
    }

    private func show(_ route: Route) {
        typing = false; height = .large; paths.append(route)
    }
    private func analyse() {
        guard pending == nil else { return }
        typing = false; mode = .advice; message = ""; stamp = signature
        choice = localChoice()
    }
    private var timerPreset: StudioPreset {
        func amount(_ regex: String) -> Int? {
            guard let range = query.range(of: regex, options:.regularExpression) else { return nil }
            return Int(String(query[range].filter(\.isNumber)))
        }
        let mode: String
        if matches("限时练|题库计时|计时刷题|逐题|刷题计时|纸笔打点") { mode = "drill" }
        else if matches("晚自习|自习排程") { mode = "evening" }
        else if matches("自由计时|正计时|倒计时|多轮|番茄") { mode = "free" }
        else { mode = "task" }
        let subject = geoTopic != nil ? "地理" : QuickWeekEngine.subject(query)
        let style: String? = matches("多轮|番茄") ? "rounds" : matches("倒计时") ? "down" : matches("正计时") ? "up" : nil
        return StudioPreset(mode: mode, subject: subject == "其他" ? nil : subject, topic: geoTopic,
                            minutes: (mode == "evening" || matches("分钟|小时")) ? budget : nil,
                            count: amount(#"[0-9]+\s*题"#), seconds: amount(#"[0-9]+\s*秒"#), style: style, light: light)
    }

    private func localChoice() -> Choice {
        let list = tasks
        let active = list.first { store.timer(for: $0.id).isRunning }
        let hint = list.filter { query.contains($0.name) }
        let subject = QuickWeekEngine.subject(query)
        let names = hint.isEmpty ? list.filter { subject != "其他" && QuickWeekEngine.subject(for: $0) == subject } : hint
        if (prompt.isEmpty || matches("不知道该干什么|不知道做什么|先做什么|下一步做什么|帮我安排今晚|给我一个.*轻量启动")),
            names.isEmpty, let step = guided {
            if step.kind == "task", let task = list.first(where: { $0.id == step.id }) {
                return Choice(tag:"现在可做 · 本机",title:step.name,note:step.why ?? "根据可用时间和当前任务安排。",
                              button:"开始 \(step.minutes) 分钟",route:nil,task:task,minutes:step.minutes,fromGuide:true)
            }
            if step.kind == "add" {
                return Choice(tag:"今天",title:"先记下一件事",note:"短期任务直接计时，长期目标会按空档分段。",button:"添加任务",route:nil,fromGuide:true,exec:{ addOpen = true })
            }
            if step.kind == "again" {
                return Choice(tag:"下一步",title:step.name,note:step.why ?? "根据可用时间和当前任务安排。",button:"重新推荐",route:nil,exec:{ skipped.removeAll(); analyse() })
            }
            let actions: [String:(String,Route)] = ["geo":("地图复练",.geography),"review":("打开错题",.mistakes),
                "studio":("继续计时",.timer),"active":("回到计时",.timer),"rest":("查看计时",.timer),"week":("看周报",.weekPeek)]
            let next = actions[step.kind] ?? ("核对计划",Route.plan)
            return Choice(tag:"当前建议 · 本机",title:step.name,note:step.why ?? "根据可用时间和当前任务安排。",button:next.0,route:next.1,fromGuide:true)
        }
        // 全局统管指令（0 Token 直接调度整套 App）
        if matches("(切换|改成|换成|设置为).*(日间|白天|浅色)|^(日间|白天|浅色)(模式)?$") && !matches("夜间|深色") {
            return Choice(tag: "外观统管", title: "切换为日间模式", note: "启动页与全站页面将同步切至日间护眼模式。", button: "切换日间", exec: {
                tone = .day; dismiss()
            })
        }
        if matches("(切换|改成|换成|设置为).*(夜间|深色|暗黑)|^(夜间|深色|暗黑)(模式)?$") {
            return Choice(tag: "外观统管", title: "切换为夜间模式", note: "启动页与全站页面将同步切至夜间模式。", button: "切换夜间", exec: {
                tone = .night; dismiss()
            })
        }
        if matches("跟随系统") {
            return Choice(tag: "外观统管", title: "外观跟随系统", note: "自动同步 iOS 浅色与深色模式。", button: "设为跟随系统", exec: {
                tone = .system; dismiss()
            })
        }
        if matches("闪念|速记|收件箱") {
            return Choice(tag: "全局统管", title: "打开闪电入箱", note: "快速记录想法或待办。", button: "打开入箱", exec: {
                dismiss(); DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { AppFlowCoordinator.shared.activeSheet = .quickInbox }
            })
        }
        if matches("拍卷|扫描") {
            return Choice(tag: "全局统管", title: "拍卷传电脑", note: "拍摄试卷或题目并同步。", button: "打开拍卷", exec: {
                dismiss(); DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { AppFlowCoordinator.shared.activeSheet = .wirelessScanner }
            })
        }
        if matches("扣桌") {
            return Choice(tag: "全局统管", title: "扣桌专注", note: "屏幕朝下自动开始纸笔专注。", button: "开始扣桌", exec: {
                dismiss(); DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { AppFlowCoordinator.shared.activeSheet = .faceDownFocus }
            })
        }
        if matches("考前急救|急救") {
            return Choice(tag: "全局统管", title: "考前急救箱", note: "高频考点与速览。", button: "打开急救箱", exec: {
                dismiss(); DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { AppFlowCoordinator.shared.activeSheet = .examEmergency }
            })
        }
        if matches("呼吸|放松|冥想") {
            return Choice(tag: "全局统管", title: "呼吸放松", note: "2 分钟平复心率与专注重置。", button: "开始呼吸", exec: {
                dismiss(); DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { AppFlowCoordinator.shared.activeSheet = .breathCalm }
            })
        }
        if matches("语音复盘|听错题") {
            return Choice(tag: "全局统管", title: "语音复盘", note: "碎片时间听错题精讲。", button: "打开语音复盘", exec: {
                dismiss(); DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { AppFlowCoordinator.shared.activeSheet = .audioReview }
            })
        }
        if matches("周报|这周学了|本周学了|本周总结|每周回顾") {
            return Choice(tag:"复盘",title:"本周速览",note:"查看有效时间、卡题和到期复习。",button:"打开周报",route:.weekPeek)
        }
        if timerPreset.mode != "task" {
            let title = StudyStudioStore.modes[timerPreset.mode] ?? "计时器"
            let step = timerPreset.mode == "evening" ? "按剩余时间和实际用时重排。" : timerPreset.mode == "drill" ? "可以练题库或在纸面逐题打点。" : "可选正计时、倒计时和多轮。"
            return Choice(tag:"计时 · 本机",title:title,note:step,button:"打开"+title,route:.timer)
        }
        if matches("记账|账本|存钱|攒钱|储蓄|剩多少钱|零花钱|生活费|查余额|预算还剩|转账|还能花|还能存") {
            let account = PersonalLedgerSummaryStore.shared
            if matches("还能花|还能存|存多少|剩多少钱|查余额|余额多少|预算还剩"), account.hasLedgerFile {
                let amount = account.availableSavings
                let daily = account.dailyAllowanceCents.map { "日均可用 " + PersonalLedgerSummaryStore.formatYuan($0) } ?? "尚未设置预算"
                let saved = account.spendingReserve.excess.map { "留足生活费后可再存 " + PersonalLedgerSummaryStore.formatYuan($0) } ?? "记录不足，暂不估算可存金额"
                let title = (amount < 0 ? "预留缺口 " : "未预留余额 ") + PersonalLedgerSummaryStore.formatYuan(abs(amount))
                return Choice(tag:"生活 · 本机账本",title:title,note:daily+" · "+saved,button:"打开记账本",route:.ledger)
            }
            return Choice(tag: "生活 · 账本", title: "查看可用余额和存钱进度", note: "核对账户后手动记账，转账不计作消费。", button: "打开记账本", route: .ledger)
        }
        if matches("漫画|电子书|书架|接书|推书|收到的书|继续阅读|接着读|[eE][pP][uU][bB]|[cC][bB][zZ]") {
            return Choice(tag: "阅读", title: "继续读或接收电脑推送", note: "从书架查看阅读进度和云盘来书。", button: "打开书架", route: .shelf)
        }
        if matches("云盘|文件|资料下载|同步资料") {
            return Choice(tag: "资料", title: "查找学习资料", note: "打开云盘查看上传和下载。", button: "打开云盘", route: .drive)
        }
        if matches("地理地图|地理 *3[dD]|3[dD] *地图|地球仪|地形剖面|海拔|洋流|季风|太阳直射|晨昏线|昼长|日照图|地形图|气压带|气候类型|交通线|人文地理|川渝|成渝|降水分布|读图练习|地理.*错题|地图.*错题") {
            let count = GeographyPractice.missed(store.spaceFileToken)
            if count > 0 && matches("错题|再练|复做") {
                return Choice(tag: "地理 · 读图练习", title: "还有 \(count) 道读图题要复做",
                              note: "回到对应专题，先看图再作答。", button: "开始再练", route: .geography)
            }
            if count == 0 && matches("错题") {
                return Choice(tag: "地理", title: "读图练习没有待复做题", note: "日常整理的题目在错题本里。", button: "打开错题本", route: .mistakes)
            }
            return Choice(tag: "应用入口", title: "地理 3D 地图", note: "看地形、切换月份或做一道读图题。", button: "打开地图", route: .geography)
        }
        if matches("微课|通勤课") {
            return Choice(tag: "应用入口", title: "互动微课", note: "打开本机课堂，不假定有保存进度。", button: "打开微课", route: .lesson)
        }
        if matches("公式") {
            return Choice(tag: "全局统管", title: "学科微课与公式推导", note: "24 课交互式推导与错题再练。", button: "打开微课", exec: {
                lessonOpen = true
            })
        }
        if matches("隐藏桌宠|关闭桌宠") {
            return Choice(tag: "全局统管", title: "隐藏星轨桌宠", note: "随时可在设置或再次语音/输入恢复。", button: "隐藏桌宠", exec: {
                GeminiPetStore.shared.visible = false; dismiss()
            })
        }
        if matches("显示桌宠|召唤桌宠") {
            return Choice(tag: "全局统管", title: "显示星轨桌宠", note: "恢复桌面伴学悬浮宠。", button: "显示桌宠", exec: {
                GeminiPetStore.shared.visible = true; GeminiPetStore.shared.collapsed = false; dismiss()
            })
        }
        if matches("立即同步|同步数据") {
            return Choice(tag: "全局统管", title: "立即同步数据", note: "与云端和 Windows 端对齐最新进度。", button: "立即同步", exec: {
                Task { await sync.syncNow(reason: "assistant") }; dismiss()
            })
        }
        if matches("搜索|秒搜") {
            return Choice(tag: "全局统管", title: "全局秒搜", note: "检索任务、错题、资料与笔记。", button: "打开搜索", exec: {
                dismiss(); DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { AppFlowCoordinator.shared.openSearch() }
            })
        }
        if matches("概览|首页") {
            return Choice(tag: "全局统管", title: "切换至概览", note: "返回今日总览首页。", button: "前往概览", exec: { AppFlowCoordinator.shared.selectedTab = 0; dismiss() })
        }
        if matches("^我的$|我的页面|打开设置|个人中心|^设置$|情绪中心|生活中心") {
            return Choice(tag: "全局统管", title: "切换至「我的」中心", note: "可查看账号、设置、情绪中心与外观。", button: "前往我的", exec: { AppFlowCoordinator.shared.selectedTab = 4; dismiss() })
        }
        if matches("(在校|校内|学校).*(写完|做完|完成)|纸质清单|补录") && !matches("没|未|不|别|如何|怎么|能否|[?？]") {
            return Choice(tag: "在校完成", title: "核对当天内容", note: "教辅、试卷和校内用时可以单独填写。", button: "打开补录", school: true)
        }
        if matches("写完|做完|完成了|标记完成") && !matches("没|未|不|别|如何|怎么|能否|[?？]") {
            if names.count == 1, let task = names.first, !store.timer(for: task.id).isRunning {
                return Choice(tag: "待核对", title: task.name, note: "仅标记这项任务，不补记时长。", button: "核对并完成", task: task, complete: true)
            }
            return Choice(tag: "核对任务", title: "请检查名称、时段和计时状态", note: "当前没有更改记录。", button: "查看计划", route: .plan)
        }
        if matches("收工|不想学|想休息|^休息$|不学了") || budget == 0 {
            if let active {
                return Choice(tag: "准备收工", title: active.name, note: "这项还在计时，先暂停并记下下次从哪里开始。", button: "查看计时", route: .timer)
            }
            return Choice(tag: "收工", title: "今天可以到这里", note: "未完成的 \(list.count) 项仍保留在计划里。", button: "收起助手")
        }
        if matches("错题|复做|订正") {
            return Choice(tag: "独立复做", title: "先遮住答案做一遍", note: "完成后再看关键步骤。", button: "打开错题本", route: .mistakes)
        }
        if matches("到期|复习|复盘") {
            let note = dueCount.map { "本机考点复习 · 今日到期 \($0) 项。" } ?? "本机还没有可读取的复习档案。"
            return Choice(tag: "考点复习", title: "看今天该复习什么", note: note, button: "打开考点复习", route: .review)
        }
        if matches("七天|周计划|下周") {
            return Choice(tag: "计划预览", title: "核对接下来七天", note: "先预览，不改变现有任务。", button: "预览七天", route: .week)
        }
        if let active {
            let timer = store.timer(for: active.id)
            let onPC = timer.timerDevice == "windows"
            let stuck = matches("卡住|写不完|不会写|写不下去")
            let step = TodayButlerPlanner.firstStep(subject: QuickWeekEngine.subject(for: active))
            return Choice(tag: onPC ? "电脑正在计时" : "正在专注", title: active.name,
                          note: onPC ? "先在电脑暂停并同步，再在手机继续。" : (stuck ? step + "。仍然卡住就暂停，记下题号。" : "暂停时可以记下下一步。"),
                          button: "查看计时", route: .timer)
        }
        if matches("^(打开)?(计时|专注)(器|锁)?$") {
            return Choice(tag: "计时", title: "选择任务和本轮时长", note: "正计时或按轮专注都保留累计时间。", button: "打开计时器", route: .timer)
        }
        if matches("继续|接力|接着") && FocusSessionEngine.shared.snapshot != nil {
            return Choice(tag: "上轮暂停", title: "从暂停处继续", note: "保留原有进度和剩余时间。", button: "回到专注", route: .focus)
        }
        if matches("怎么|为什么|解释|讲解|是什么|[?？]") && !matches("先做|安排|计划|下一步|学什么|做什么|分钟|小时|卡住|写不完|继续|计时|专注") {
            return Choice(tag: "离线学习", title: "查公式，跟着推导一遍", note: "可以先看本机微课和例题。", button: "打开微课", exec: { lessonOpen = true })
        }
        if matches("打开试卷|试卷工坊|组卷|打印") {
            return Choice(tag: "练习", title: "试卷工坊", note: "从现有试卷中选择一份。", button: "打开试卷", route: .desk)
        }
        if QuickWeekEngine.isRest() {
            return Choice(tag: "休整模式", title: "留出休息时间", note: "今天不主动追加练习。", button: "收起助手")
        }
        let snapshot = decision
        guard let winning = snapshot.recommendation,
              let task = list.first(where: { $0.stableId == winning.candidate.id }) else {
            if subject != "其他" {
                return Choice(tag: "今日计划", title: "没有待做的\(subject)任务", note: TodayButlerPlanner.firstStep(subject: subject), button: "查看计划", route: .plan)
            }
            if let dueCount, dueCount > 0 {
                return Choice(tag: "本机复习", title: "先看今天到期的考点", note: "复习档案有 \(dueCount) 项到期，今日没有可推荐的待办。", button: "打开考点复习", route: .review)
            }
            return Choice(tag: "本机计划", title: "今日没有合适的已记录待办", note: "没有可用任务或可用时间。未自动新增任务。", button: "查看计划", route: .plan)
        }
        let timer = store.timer(for: task.id)
        let left = timer.pendingRoundMs ?? 0
        if timer.status == "paused", left > 0 {
            let leftMinutes = min(480, (min(28_800_000, left) + 59_999) / 60_000)
            let checkpoint = timer.note.isEmpty ? "从上轮暂停的位置继续" : String(timer.note.prefix(72))
            return Choice(tag: "上轮还剩约 \(leftMinutes) 分钟", title: task.name, note: checkpoint, button: "核对并继续", route: .timer, task: task)
        }
        let detail = winning.reasons.suffix(2).joined(separator: " · ")
        guard let duration = winning.minutes else {
            return Choice(tag: "先核对预算", title: task.name, note: detail, button: "核对任务时长", route: .plan)
        }
        let checkpoint = timer.note.trimmingCharacters(in: .whitespacesAndNewlines)
        let step = checkpoint.isEmpty ? (winning.floor.map { "\($0) · " } ?? "") : "上次停在 \(checkpoint.prefix(60)) · "
        return Choice(tag: "本机建议 · \(duration) 分钟", title: task.name, note: step + detail, button: "开始 \(duration) 分钟专注", task: task, minutes: duration)
    }

    private func act(confirmed: Bool, assisted: Bool? = nil) {
        guard owner == store.spaceID, signature == stamp, let action = choice else {
            analyse(); message = "时间或计划有变化，请再核对一次。"; return
        }
        if let exec = action.exec { exec(); return }
        if action.school { schoolOpen = true; return }
        if let route = action.route { show(route); return }
        guard let task = action.task else { dismiss(); return }
        guard tasks.filter({ $0.id == task.id }).count == 1 else { show(.plan); return }
        let timer = store.timer(for: task.id)
        let engine = FocusSessionEngine.shared
        if action.complete {
            guard !timer.isRunning, engine.snapshot?.taskID != task.id else { show(.focus); return }
            if !confirmed { confirmDone = true; return }
            guard store.finishTask(task,status:"done",elapsedMs:timer.elapsedMs,from:"ios-assistant",assisted:assisted) else {
                message = "任务状态已变化，请回到计划核对。"
                return
            }
            dismiss(); return
        }
        guard engine.snapshot == nil else { show(.focus); return }
        guard !tasks.contains(where: { store.timer(for: $0.id).isRunning }) else { show(.timer); return }
        let valid: Bool
        if action.fromGuide {
            let now = guided
            valid = now?.id == task.id && now?.kind == "task" && now?.minutes == action.minutes
        } else {
            let now = decision.recommendation
            valid = now?.candidate.id == task.stableId && now?.minutes == action.minutes
        }
        guard valid, action.minutes > 0, !QuickWeekEngine.isRest(), budget > 0 else {
            analyse(); message = "推荐条件已变，请核对新的建议。"; return
        }
        guard engine.begin(task, store: store, minutes: action.minutes) else { show(.timer); return }
        show(.focus)
    }

    private func cancel() {
        requestID = UUID(); pending?.cancel(); pending = nil
    }
    private func send() {
        guard pending == nil, owner == store.spaceID, !preview.isEmpty else { return }
        guard preview == prompt, stamp == signature else {
            preview = prompt; stamp = signature; message = "计划已更新，请重新核对发送内容。"; return
        }
        let ticket = UUID()
        requestID = ticket
        let key = stamp, version = store.dataVersion, text = preview
        message = ""
        pending = Task { @MainActor in
            defer { if requestID == ticket { pending = nil } }
            do {
                let answer = try await advisor.ask(text, model: model, sync: sync, store: store, space: owner, version: version, signature: key, confirmed: true, directQuestionOnly: true)
                guard requestID == ticket, !Task.isCancelled else { return }
                mode = .advice
                guard key == signature else { choice = nil; message = "时间或计划有变化，请重新分析。"; return }
                // Provider output is a second opinion, not an action or permission.
                choice = localChoice()
                cloudReply = answer.reply.summary.trimmingCharacters(in: .whitespacesAndNewlines)
            } catch {
                guard requestID == ticket, !Task.isCancelled else { return }
                mode = .advice; choice = localChoice(); stamp = signature
                cloudReply = ""
                message = "已显示本机建议。云端未返回结果，请检查网络后重试。"
            }
        }
    }

    // Measured counts and plan estimates. Do not display estimates as completed study time.
    private var evidenceSection: some View {
        let snapshot = decision
        let total = store.todayTasks().count
        let done = total - snapshot.pending
        return VStack(alignment: .leading, spacing: 9) {
            Text("判断依据").font(.headline)
            Text("来源：本机今日计划 · 核对 \(Date().formatted(date: .abbreviated, time: .shortened))")
                .font(.caption).foregroundStyle(DS.Palette.text3)
            if total > 0 {
                ProgressView(value: Double(done), total: Double(total)) { Text("任务完成：\(done) / \(total)") }
                  .accessibilityValue("\(done) 项完成，共 \(total) 项")
            } else {
                Text("任务：今日计划未记录").font(.subheadline)
            }
            if snapshot.pending > snapshot.unknownEstimates && snapshot.budget > 0 {
                ProgressView(value: Double(min(snapshot.knownMinutes, snapshot.budget)), total: Double(snapshot.budget)) {
                    Text("已估待办 \(snapshot.knownMinutes) 分钟 / 本轮预算 \(snapshot.budget) 分钟")
                }
                .tint(snapshot.knownMinutes > snapshot.budget ? DS.Palette.warning : DS.Palette.brass)
                .accessibilityValue("已估 \(snapshot.knownMinutes) 分钟，预算 \(snapshot.budget) 分钟")
                if snapshot.knownMinutes > snapshot.budget {
                    Text("已估部分超出 \(snapshot.knownMinutes - snapshot.budget) 分钟，不自动挪动任务。")
                        .font(.caption).foregroundStyle(DS.Palette.warning)
                }
            } else {
                Text("本轮预算 \(snapshot.budget) 分钟").font(.subheadline)
            }
            if snapshot.unknownEstimates > 0 {
                Text("\(snapshot.unknownEstimates) 项缺少估时，未计入总量。").font(.caption).foregroundStyle(DS.Palette.text3)
            }
            Text(dueCount.map { "本机考点复习 · 今日到期 \($0) 项" } ?? "本机考点复习 · 无可读档案")
                .font(.subheadline)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(DS.Palette.card)
    }

    // MARK: - Today OS 详细分时段可执行作战蓝图（离线本地 & DeepSeek 全系统联动）

    private var detailedBlueprintSection: some View {
        let bp = LocalDetailedBlueprintEngine.generate(store: store, budgetMinutes: budget, light: light)
        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("COMMANDER BLUEPRINT · 详细分时段作战安排")
                        .font(DS.Typography.tag)
                        .tracking(1.4)
                        .foregroundStyle(DS.Palette.accent)
                    Text(bp.diagnosis)
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(DS.Palette.text3)
                }
                Spacer()
            }

            ForEach(bp.blocks) { blk in
                DSCard(padding: 12) {
                    VStack(alignment: .leading, spacing: 7) {
                        HStack {
                            Text(blk.timeRange)
                                .font(.system(size: 11, weight: .bold, design: .monospaced))
                                .foregroundStyle(DS.Palette.brass)
                            Text(blk.badge)
                                .font(.system(size: 9.5, weight: .bold))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 6).padding(.vertical, 2)
                                .background(DS.Palette.accent)
                                .clipShape(RoundedRectangle(cornerRadius: 4))
                            Spacer()
                            Button {
                                DSHaptics.tap()
                                executeBlueprintAction(blk.actionKind)
                            } label: {
                                Text(blk.actionLabel)
                                    .font(.system(size: 11, weight: .bold))
                                    .foregroundStyle(DS.Palette.accent)
                                    .padding(.horizontal, 8).padding(.vertical, 4)
                                    .background(DS.Palette.accentSoft)
                                    .clipShape(RoundedRectangle(cornerRadius: 5))
                            }
                            .buttonStyle(.plain)
                        }

                        Text(blk.title)
                            .font(.system(size: 14, weight: .bold))
                            .foregroundStyle(DS.Palette.text1)

                        VStack(alignment: .leading, spacing: 4) {
                            ForEach(blk.steps, id: \.self) { st in
                                Text("• \(st)")
                                    .font(.system(size: 12))
                                    .foregroundStyle(DS.Palette.text2)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }

                        Text("✓ 验收标准：\(blk.verifyRule)")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(DS.Palette.success)
                    }
                }
            }
        }
    }

    private func executeBlueprintAction(_ kind: BlueprintActionKind) {
        switch kind {
        case .focus:
            paths.append(.focus)
        case .doSports:
            dismiss()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.16) {
                IndustrialNavState.shared.sidebarRoute = .doSports
            }
        case .bookshelf:
            dismiss()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.16) {
                IndustrialNavState.shared.sidebarRoute = .bookshelf
            }
        case .ledgerDeposit:
            dismiss()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.16) {
                IndustrialNavState.shared.sidebarRoute = .ledger
            }
        case .biliStudy(let kw):
            BiliUsageTracker.shared.recordVideoClassification(title: kw, tag: "知识")
            dismiss()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.16) {
                AppFlowCoordinator.shared.selectedTab = 2
            }
        }
    }
}

struct PocketActionStyle: ButtonStyle {
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(.subheadline.weight(.semibold)).foregroundStyle(Color.black)
            .padding(.horizontal, 20).frame(minHeight: 44)
            .background(DS.Palette.brass, in: CutCornerShape(cut: 7))
            .opacity(!enabled ? 0.38 : configuration.isPressed ? 0.72 : 1)
    }
}
