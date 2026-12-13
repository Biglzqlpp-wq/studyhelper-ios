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
    @AppStorage(AppSettingKey.studyTone) private var tone = StudyTone.night
    @EnvironmentObject private var store: LocalStore
    @EnvironmentObject private var sync: SyncEngine
    @ObservedObject private var planner = LocalPlannerV3Store.shared
    @ObservedObject private var todayOS = TodayOSStore.shared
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
    @State private var apiKeyDraft = ""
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
        if text.isEmpty { text = "给出今天一个具体可验证的学习行动。" }
        if share {
            let lines = tasks.prefix(6).enumerated().map { index, t in
                "\(index + 1) / \(QuickWeekEngine.subject(t.name)) / \(max(0,min(t.plannedMinutes ?? 0,1440)))"
            }
            text += "\n今日任务（编号 / 科目 / 预计分钟）\n" + (lines.isEmpty ? "无" : lines.joined(separator: "\n"))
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
                        else { advice }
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
            apiKeyDraft = todayOS.deepSeekApiKey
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
        HStack(spacing: 9) {
            Image(systemName: "location.north.circle").foregroundStyle(DS.Palette.brass)
            Text("学习助手").font(.headline)
            Text(mode == .send ? "核对发送" : mode == .settings ? "本机额度" : "本机优先")
                .foregroundStyle(DS.Palette.text3).font(.caption)
            Spacer()
            Button {
                typing = false
                mode = mode == .settings ? .advice : .settings
                message = ""
            } label: {
                Image(systemName: mode == .settings ? "arrow.uturn.backward" : "slider.horizontal.3")
                    .frame(minWidth: 42, minHeight: 44)
            }.accessibilityLabel(mode == .settings ? "返回建议" : "设置与费用").disabled(pending != nil)
            Button { cancel(); dismiss() } label: { Image(systemName: "xmark").frame(minWidth: 34, minHeight: 44) }
                .accessibilityLabel("关闭助手")
        }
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
            Text("手机独立直连 DeepSeek（无需连电脑）").font(.headline)
            Text(advisor.hasDirectKey
                 ? "当前已配置本机 Key：发送分析时将直接连接 api.deepseek.com，不依赖电脑端服务。"
                 : "填入 DeepSeek API Key 后，iOS 可脱离电脑独立发消息；Key 仅存本机，不上传代码库。")
                .font(.footnote).foregroundStyle(DS.Palette.text2)
            SecureField("粘贴 sk-... API Key", text: $apiKeyDraft)
                .textFieldStyle(.plain)
                .padding(10)
                .background(DS.Palette.card)
                .overlay(Rectangle().stroke(DS.Palette.separator))
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
            HStack(spacing: 12) {
                Button("保存 Key") {
                    todayOS.saveDeepSeekKey(apiKeyDraft)
                    message = todayOS.deepSeekApiKey.isEmpty ? "已清除本机 DeepSeek Key。" : "已保存本机 Key，现在可不连电脑直连 DeepSeek。"
                }.buttonStyle(PocketActionStyle())
                if !todayOS.deepSeekApiKey.isEmpty {
                    Button("清除 Key") {
                        apiKeyDraft = ""
                        todayOS.saveDeepSeekKey("")
                        message = "已清除本机 DeepSeek Key。"
                    }.font(.subheadline).foregroundStyle(DS.Palette.text2)
                }
            }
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
            Text(advisor.hasDirectKey
                 ? "将由本机直接发送至 DeepSeek 官方接口（无需连接电脑）。请先检查隐私信息。"
                 : "未填本机 Key，将经已连接的电脑发送。也可点击右上角设置填入 Key 实现手机独立直连。")
                .font(.footnote).foregroundStyle(DS.Palette.text2)
            Text(verbatim: preview).font(.subheadline).textSelection(.enabled)
                .padding(12).frame(maxWidth: .infinity, alignment: .leading).background(DS.Palette.card)
            if pending != nil {
                ProgressView("正在分析，停止等待仍可能计费")
                Button("停止等待") { cancel(); mode = .advice; analyse(); message = "已停止等待，可能已产生费用。" }
            } else {
                let needLogin = !advisor.hasDirectKey && owner == LocalStore.anonymousSpace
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
        let p = QuickWeekEngine.run(store: store, minutes: budget, light: light, options: .read(store.spaceFileToken))
        if let p, let day = p.week.days.first, let block = day.plan.first, let task = p.task(block) {
            let note = "\(QuickWeekEngine.clock(block.start)) 开始　·　\(block.minutes) 分钟　·　净可用 \(day.capacity) 分钟"
            if matches("安排|重排|多久|分钟|计划|轻量|预算|剩下|只剩") || (!names.isEmpty && !names.contains(task)) {
                return Choice(tag: "建议安排", title: task.name, note: note, button: "预览七天", route: .week)
            }
            return Choice(tag: "下一步", title: task.name, note: note, button: "开始专注", task: task, minutes: block.minutes)
        }
        // 本机兜底安排：即使不连 DeepSeek、空档不足或今日待办为空，也能给出具体可执行 3 步安排
        let runMin = max(15, min(45, budget > 0 ? budget : 25))
        if let fallbackTask = list.first {
            let warm = min(5, runMin / 4), main = max(5, runMin - warm - 3)
            let planNote = "① 前 \(warm) 分审题列框架 · ② 中间 \(main) 分主攻核心 · ③ 最后 3 分记错题卡点（本机直接可跑）"
            return Choice(tag: "本机可执行安排（\(runMin) 分钟）", title: fallbackTask.name, note: planNote, button: "查看计划", route: .plan)
        }
        return Choice(tag: "本机兜底安排（\(runMin) 分钟）", title: "先复做 2 道旧错题，再看 1 节微课",
                      note: "今日暂无待办：① \(runMin / 2) 分错题独立复做 · ② \(runMin - runMin / 2) 分学科微课公式推导。",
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
