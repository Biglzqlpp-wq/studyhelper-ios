import SwiftUI

@MainActor
struct PocketStudySheet: View {
    enum Route: Hashable { case plan, focus, timer, mistakes, desk, drive, week, ask }
    enum Mode { case advice, send, settings }
    struct Choice {
        var tag: String
        var title: String
        var note: String
        var button: String
        var route: Route?
        var task: PlanTask?
        var minutes = 0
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
    @State private var quickSelection: String?
    @State private var owner = ""
    @State private var mode: Mode = .advice
    @State private var choice: Choice?
    @State private var stamp = ""
    @State private var message = ""
    @State private var model: PocketAdvisor.Model = .flash
    @State private var share = false
    @State private var limit = 15
    @State private var pending: Task<Void, Never>?
    @State private var requestID = UUID()
    @State private var confirmDone = false
    @State private var schoolOpen = false
    @State private var lessonOpen = false
    @State private var preview = ""
    @FocusState private var typing: Bool
    private var tasks: [PlanTask] {
        store.todayTasks().filter { !["done", "已完成"].contains(store.status(for: $0.id)) }
    }
    private var signature: String {
        let settings = [store.spaceID, String(store.dataVersion), TaskDate.dayKey(for: Date()), String(planner.budgetMinutes),
                        planner.energy.rawValue, String(QuickWeekEngine.isRest()), String(Int(Date().timeIntervalSince1970 / 60))]
        return settings.joined(separator: "|") + planner.lockedTaskIDs.sorted().joined(separator: "|")
    }
    private var prompt: String {
        var text = query.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.isEmpty { text = "请结合我现在的全系统状态，给我一份详细到分时段、执行步骤和验收标准的今晚作战安排。" }
        text += "\n\n" + TodaySystemContextBuilder.buildSnapshot(store: store, budgetMinutes: budget)
        if share {
            let lines = tasks.prefix(6).enumerated().map { index, t in
                "\(index + 1) / \(t.name) / \(QuickWeekEngine.subject(t.name)) / \(max(0,min(t.plannedMinutes ?? 0,1440)))m"
            }
            text += "\n今日待办（编号 / 任务 / 科目 / 预计分钟）\n" + (lines.isEmpty ? "无" : lines.joined(separator: "\n"))
        }
        return text
    }
    private var light: Bool { matches("累|疲|压力|低负荷|轻量") }
    private func matches(_ pattern: String) -> Bool { query.range(of: pattern, options: .regularExpression) != nil }
    private var budget: Int {
        if query.contains("半小时") { return 30 }
        guard let r = query.range(of: #"[0-9]{1,3}\s*(分钟|分|min|小时)"#, options: [.regularExpression,.caseInsensitive]) else {
            return planner.budgetMinutes
        }
        let part = query[r]
        let n = (Int(part.prefix(while: { $0.isNumber })) ?? 0) * (part.hasSuffix("小时") ? 60 : 1)
        return matches(#"(?:少了?|减去|减少)\s*\d"#) && !query.contains("多少") ? max(0,planner.budgetMinutes - n) : min(600,n)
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
                        if mode == .send { cloud }
                        else {
                            advice
                            detailedBlueprintSection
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
                case .timer: TimerPage()
                case .mistakes: MistakeBookPage()
                case .desk: ExamWorkshopPage()
                case .drive: DrivePage()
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
        .sheet(isPresented: $schoolOpen, onDismiss: { analyse() }) { SchoolCheckInView() }
        .onDisappear { cancel() }
        .onChange(of: store.spaceID) { _, _ in cancel(); advisor.clear(); dismiss() }
        .onChange(of: store.dataVersion) { _, _ in
            if paths.isEmpty { cancel(); mode = .advice; analyse(); message = "计划已更新，已重新核对任务。" }
        }
        .onChange(of: paths) { _, value in if value.isEmpty { analyse() } }
        .onChange(of: query) { _, value in
            if value.count > 180 { query = String(value.prefix(180)) }
            cancel(); mode = .advice; message = ""; choice = nil
            if quickSelection == value { quickSelection = nil; analyse() }
        }
        .onChange(of: share) { _, _ in preview = prompt }
        .confirmationDialog("将「\(choice?.task?.name ?? "")」记为完成？", isPresented: $confirmDone, titleVisibility: .visible) {
            Button("确认完成") { act(confirmed: true) }
            Button("取消", role: .cancel) {}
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
                    Text("Today OS 学习助手")
                        .font(.system(size: 18, weight: .bold))
                        .foregroundStyle(isLight ? Color(hex: 0x101926) : .white)
                    Text(mode == .send ? "核对发送至 DeepSeek" : mode == .settings ? "直连密钥与月度限额" : "结合身体状态与任务紧迫度实时排程")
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
            if mode != .settings {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        assistantQuickChip("今晚最优安排", prompt: "帮我安排今晚最合理的学习任务")
                        assistantQuickChip("5 分钟轻启动", prompt: "我有点累，给我一个 15 分钟轻量启动")
                        assistantQuickChip("30 分钟冲刺", prompt: "给我安排 30 分钟高效冲刺")
                        assistantQuickChip("去错题复盘", prompt: "我想复习错题")
                    }
                }
            }
        }
    }

    private func assistantQuickChip(_ title: String, prompt text: String) -> some View {
        Button {
            DSHaptics.tap()
            quickSelection = text
            query = text
            analyse()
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
                    ForEach(["安排今晚","轻量安排","复做错题","收工"], id: \.self) { item in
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
            Button("转到学科问答") { show(.ask) }.font(.subheadline)
            Button { lessonOpen = true } label: {
                Label("学科微课与公式推导",systemImage:"function").font(.subheadline)
            }
            Divider()
            Button {
                typing = false; preview = prompt; stamp = signature
                mode = .send; message = ""; height = .large
            } label: {
                HStack {
                    Text("DeepSeek 分析").font(.subheadline)
                    Text("确认后才发送").font(.caption).foregroundStyle(DS.Palette.text3)
                    Spacer()
                    Image(systemName: "chevron.right").font(.caption)
                }.frame(minHeight: 40)
            }.foregroundStyle(DS.Palette.text1)
        }
    }

    @ViewBuilder private func actions(_ suggestion: Choice) -> some View {
        Button(suggestion.button) { act(confirmed: false) }.buttonStyle(PocketActionStyle())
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
            Toggle("附科目和预计时长，最多 6 项", isOn: $share).font(.subheadline).disabled(pending != nil)
            let direct = (try? DeepSeekKeychain.key(for: store.spaceID)) != nil
            Text(direct
                 ? "将由本机直接发送至 DeepSeek 官方接口（无需连接电脑）。请先检查隐私信息。"
                 : "未填本机 Key，将经已连接的电脑发送。也可点击右上角设置填入 Key 实现手机独立直连。")
                .font(.footnote).foregroundStyle(DS.Palette.text2)
            Text(verbatim: preview).font(.subheadline).textSelection(.enabled)
                .padding(12).frame(maxWidth: .infinity, alignment: .leading).background(DS.Palette.card)
            if pending != nil {
                ProgressView("正在分析，停止等待仍可能计费")
                Button("停止等待") { cancel(); mode = .advice; analyse(); message = "已停止等待，可能已产生费用。" }
            } else {
                let needLogin = !direct && owner == LocalStore.anonymousSpace
                Text(PocketAdvisor.blocked(preview) ? "含敏感内容或过长，已阻止发送" :
                        limit == 0 ? "本机云端已关闭" : needLogin ? "请先登录账号，或在右上角设置填入本机 DeepSeek Key" :
                        "\(model.label) · 预扣不超过 \(model == .flash ? "¥0.02" : "¥0.08")")
                    .font(.footnote).foregroundStyle(DS.Palette.brass)
                HStack(spacing: 16) {
                    Button("确认发送") { send() }.buttonStyle(PocketActionStyle())
                        .disabled(limit == 0 || needLogin || PocketAdvisor.blocked(preview))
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
    private func localChoice() -> Choice {
        let list = tasks
        let active = list.first { store.timer(for: $0.id).isRunning }
        let hint = list.filter { query.contains($0.name) }
        let subject = QuickWeekEngine.subject(query)
        let names = hint.isEmpty ? list.filter { subject != "其他" && QuickWeekEngine.subject($0.name) == subject } : hint
        // 全局统管指令（0 Token 直接调度整套 App）
        if matches("日间|白天|浅色") && !matches("夜间|深色") {
            return Choice(tag: "外观统管", title: "切换为日间模式", note: "启动页与全站页面将同步切至日间护眼模式。", button: "切换日间", exec: {
                tone = .day; dismiss()
            })
        }
        if matches("夜间|深色|暗黑") {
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
        if matches("微课|公式") {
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
        if matches("我的|设置|情绪|生活") {
            return Choice(tag: "全局统管", title: "切换至「我的」中心", note: "可查看账号、设置、情绪中心与外观。", button: "前往我的", exec: { AppFlowCoordinator.shared.selectedTab = 4; dismiss() })
        }
        if matches("在校|校内|学校.*写完|纸质清单|补录") {
            return Choice(tag: "在校完成", title: "核对当天内容", note: "教辅、试卷和校内用时可以单独填写。", button: "打开补录", school: true)
        }
        if matches("写完|做完|完成了|标记完成") && !matches("没|未|不|别|如何|怎么|能否|[?？]") {
            if names.count == 1, let task = names.first, !store.timer(for: task.id).isRunning {
                return Choice(tag: "待核对", title: task.name, note: "仅标记这项任务，不补记时长。", button: "核对并完成", task: task, complete: true)
            }
            return Choice(tag: "核对任务", title: "请检查名称、时段和计时状态", note: "当前没有更改记录。", button: "查看计划", route: .plan)
        }
        if let active {
            return Choice(tag: "正在专注", title: active.name, note: "可随时暂停，休息后再继续。", button: "查看计时", route: FocusSessionEngine.shared.snapshot?.taskID == active.id ? .focus : .timer)
        }
        if matches("休息|收工|不想学") || budget == 0 {
            return Choice(tag: "收工", title: "今天可以到这里", note: "待办仍在计划中。", button: "收起助手")
        }
        if matches("错题|复做|订正") {
            return Choice(tag: "独立复做", title: "先遮住答案做一遍", note: "完成后再看关键步骤。", button: "打开错题本", route: .mistakes)
        }
        if matches("试卷|组卷|打印") {
            return Choice(tag: "练习", title: "试卷工坊", note: "从现有试卷中选择一份。", button: "打开试卷", route: .desk)
        }
        if matches("云盘|文件|电子书|阅读") {
            return Choice(tag: "资料", title: "学习云盘", note: "从已有资料继续阅读。", button: "查看资料", route: .drive)
        }
        if QuickWeekEngine.isRest() {
            return Choice(tag: "休整模式", title: "留出休息时间", note: "今天不主动追加练习。", button: "收起助手")
        }
        guard let p = QuickWeekEngine.run(store: store, minutes: budget, light: light, options: .read(store.spaceFileToken)),
              let day = p.week.days.first else {
            return Choice(tag: "今日安排", title: "请先核对可用时间和作息", note: "暂时无法计算今天的空档。",
                          button: "预览七天", route: .week)
        }
        if let block = day.plan.first, let task = p.task(block) {
            let note = "\(QuickWeekEngine.clock(block.start)) 开始　·　\(block.minutes) 分钟　·　净可用 \(day.capacity) 分钟"
            if matches("安排|重排|多久|分钟|计划|轻量|预算|剩下|只剩") || (!names.isEmpty && !names.contains(task)) {
                return Choice(tag: "建议安排", title: task.name, note: note, button: "预览七天", route: .week)
            }
            return Choice(tag: "下一步", title: task.name, note: note, button: "开始专注", task: task, minutes: block.minutes)
        }
        let available = min(budget, day.capacity)
        guard available >= 3 else {
            return Choice(tag: "今日安排", title: "今天可以收工了", note: "空档不足 3 分钟，待办保留在计划里。",
                          button: "查看计划", route: .plan)
        }
        let runMin = min(45, available)
        let warm = min(5, max(1, runMin / 4)), end = min(3, max(1, runMin / 5))
        let main = runMin - warm - end
        if let fallbackTask = list.first {
            let planNote = "① \(warm) 分钟审题列框架 · ② \(main) 分钟做核心题 · ③ \(end) 分钟记下卡点"
            return Choice(tag: "本机安排 · \(runMin) 分钟", title: fallbackTask.name, note: planNote, button: "查看计划", route: .plan)
        }
        return Choice(tag: "本机安排 · \(runMin) 分钟", title: "选一道旧错题复做",
                      note: "① \(warm) 分钟回忆思路 · ② \(main) 分钟独立复做 · ③ \(end) 分钟核对并记录错因",
                      button: "打开错题本", route: .mistakes)
    }

    private func act(confirmed: Bool) {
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
            store.finishTask(task, status: "done", elapsedMs: timer.elapsedMs, from: "ios-assistant")
            dismiss(); return
        }
        guard engine.snapshot == nil else { show(.focus); return }
        guard !tasks.contains(where: { store.timer(for: $0.id).isRunning }) else { show(.timer); return }
        guard action.minutes > 0, !QuickWeekEngine.isRest(), budget > 0,
              let fresh = QuickWeekEngine.run(store: store, minutes: budget, light: light, options: .read(store.spaceFileToken)),
              let first = fresh.week.days.first?.plan.first, fresh.task(first)?.id == task.id,
              first.minutes == action.minutes else { show(.week); return }
        store.writeTimer(id: task.id, status: "running", elapsedMs: timer.elapsedMs, lastStart: Int(Date().timeIntervalSince1970 * 1000))
        engine.start(title: task.name, subject: QuickWeekEngine.subject(task.name), minutes: action.minutes, taskID: task.id)
        show(.focus)
    }

    private func cancel() {
        requestID = UUID(); pending?.cancel(); pending = nil
    }
    private func send() {
        guard pending == nil, owner == store.spaceID else { return }
        guard preview == prompt, stamp == signature else {
            preview = prompt; stamp = signature; message = "计划已更新，请重新核对发送内容。"; return
        }
        let ticket = UUID()
        requestID = ticket
        let key = stamp, version = store.dataVersion, text = preview, ids = share ? Array(tasks.prefix(6)) : []
        let available = budget
        message = ""
        pending = Task { @MainActor in
            defer { if requestID == ticket { pending = nil } }
            do {
                let answer = try await advisor.ask(text, model: model, sync: sync, store: store, space: owner, version: version, signature: key, confirmed: true)
                guard requestID == ticket, !Task.isCancelled else { return }
                mode = .advice
                guard key == signature else { choice = nil; message = "时间或计划有变化，请重新分析。"; return }
                let r = answer.reply
                var next = Choice(tag: answer.cache ? "缓存 · 本次免费" : "DeepSeek · 估算 " + PocketAdvisor.yuan(answer.fee),
                                  title: r.summary, note: "核对后再执行。", button: "预览安排", route: .week)
                switch r.action {
                case "focus":
                    if ids.indices.contains(r.task - 1), available > 0, !QuickWeekEngine.isRest() {
                        let task = ids[r.task - 1]
                        let result = QuickWeekEngine.run(store: store, minutes: available, light: light, options: .read(store.spaceFileToken))
                        if let result, let block = result.week.days.first?.plan.first, result.task(block)?.id == task.id {
                            next.task = task; next.route = nil; next.minutes = block.minutes
                            next.note = "\(task.name) · \(block.minutes) 分钟"; next.button = "开始专注"
                        }
                    }
                case "mistake": next.route = .mistakes; next.button = "打开错题本"
                case "exam": next.route = .desk; next.button = "打开试卷"
                case "drive": next.route = .drive; next.button = "查看资料"
                case "sports":
                    next.route = nil; next.button = "去 Do Sports 拉伸"
                    next.exec = { dismiss(); DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { IndustrialNavState.shared.sidebarRoute = .doSports } }
                case "bookshelf":
                    next.route = nil; next.button = "打开电子书书架"
                    next.exec = { dismiss(); DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { IndustrialNavState.shared.sidebarRoute = .bookshelf } }
                case "ledger":
                    next.route = nil; next.button = "打开记账心愿目标"
                    next.exec = { dismiss(); DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { IndustrialNavState.shared.sidebarRoute = .ledger } }
                case "rest": next.route = nil; next.button = "收起助手"
                default: break
                }
                choice = next
            } catch {
                guard requestID == ticket, !Task.isCancelled else { return }
                mode = .advice; choice = localChoice(); stamp = signature
                message = (error as? PocketAdvisor.Failure)?.message ?? "暂时连不上服务，已切回本机。请求送出后可能保留预扣。"
            }
        }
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
