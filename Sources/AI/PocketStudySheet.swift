import SwiftUI

@MainActor
struct PocketStudySheet: View {
    enum Route: Hashable { case plan, focus, timer, weekPeek, mistakes, review, lesson, geography, desk, drive, week, ask, ledger, shelf, quiz(TopicFocus), drill(TopicFocus) }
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
    private var budget: Int {
        let now=Calendar.current.dateComponents([.hour,.minute],from:Date())
        let minute=(now.hour ?? 0)*60+(now.minute ?? 0)
        let base=(1320..<1440).contains(minute) ? min(planner.budgetMinutes,max(0,1440-minute)) : planner.budgetMinutes
        return TodayButlerPlanner.budget(query,base:base)
    }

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

    @State private var studies = [TopicFocus]()
    @State private var shareStudy = false
    @State private var lastAction = ""
    @State private var lastReceipt = ""
    @State private var memoCount = 0
    @State private var showWhy = false
    @State private var confirmSpend = false
    @State private var spend: ButlerExpense?

    private var safePrompt:String {
        guard shareStudy else { return prompt }
        let subjects=studies.prefix(3).map { $0.card.subject+" "+$0.card.title+" "+$0.state }.joined(separator:"、")
        return prompt+"\n已核对摘要：\(budget) 分钟，未完 \(tasks.count) 项。复习候选："+subjects
    }
    private var focusItem: TopicFocus? {
        studies.first { $0.card.matches(query) } ??
        studies.first { query.contains($0.card.subject) } ?? studies.first
    }
    private func refreshStudyContext(cards:[TopicLabItem]) {
        studies=TopicLab.prepare(store,cards:cards)
        let memos=MemoStore.shared
        memos.activate(store)
        memoCount=memos.book.list.filter { !$0.done && !$0.archived }.count
    }
    private func receipt(_ text:String) {
        lastReceipt=text
    }
    private func topicChoice() -> Choice? {
        let value=query.trimmingCharacters(in:.whitespacesAndNewlines)
        if let note=ButlerExpense.note(value) {
            return Choice(tag:"备忘 · 仅本机",title:note,note:"保存到学习灵感",button:"记下",route:nil,exec:{
                let m=MemoStore.shared
                m.activate(store)
                guard !m.book.list.contains(where:{!$0.archived && !$0.done && $0.text==note}) else {
                    receipt("这条已经记过");return
                }
                var n=StudyMemo();n.text=note
                receipt(m.save(n,in:store)==nil ? "未保存，请检查备忘录" : "已记入备忘录")
            })
        }
        if let amount=ButlerExpense.parse(value) {
            let ledger=PersonalLedgerSummaryStore.shared
            ledger.reload(spaceID:store.spaceID)
            if ledger.platforms.contains(where:{$0.name==amount.platform}) {
                return Choice(tag:"支出 · "+amount.platform,title:amount.label,note:"点击后核对收支平台和金额",button:"核对记账",route:nil,exec:{
                    spend=amount;confirmSpend=true
                })
            }
            return Choice(tag:"账本",title:"先选收支平台",note:"账本没有这个平台，金额还未写入。",button:"打开账本",route:.ledger)
        }
        guard let focus=focusItem else { return nil }
        let item=focus.card
        let info=item.subject+" · "+item.title
        let key=focus.id+"-"+store.spaceID
        if matches("书包|出门清单|明天带|明早带") {
            let label=value.replacingOccurrences(of:#"^.*?(?:书包清单|加入书包|出门清单|明天带|明早带|书包)[：:，、 ]*"#,with:"",options:.regularExpression)
            let text=label.isEmpty ? item.subject+"复习纸" : label
            return Choice(tag:"06:35 出门",title:text,note:TopicLab.schoolDate(),button:"放入清单",route:nil,exec:{
                receipt(TopicLab.queue(text,key:TopicLab.bagKey,in:store))
            })
        }
        if matches("A4|a4|返校单|返校纸") {
            return Choice(tag:"返校 A4",title:info,note:item.principle,button:"写入返校单",route:nil,exec:{
                receipt(TopicLab.queue(info+" · "+item.principle,key:TopicLab.paperKey,in:store))
            })
        }
        if matches("发.*手表|手表速记") {
            return Choice(tag:"速记卡",title:info,note:item.principle,button:"发到手表",route:nil,exec:{
                let account=store.spaceID
                Task { let text=await TopicLab.send(item,in:store);if account==store.spaceID { receipt(text) } }
            })
        }
        if matches("组卷|同类错题|错题组|针对.*错题") {
            return Choice(tag:"同考点复练",title:info,note:"只提取你已有的同考点文字题",button:"生成练习",route:nil,exec:{ show(.drill(focus)) })
        }
        if matches("加到|加入|排进|排入|添加|安排到") && matches("薄弱|专题|考点|复习") {
            let day=matches("明天|明晚|明日")
            return Choice(tag:"计划 · 12 分钟",title:info,note:focus.reason,button:day ? "排入明天" : "排入今天",route:nil,exec:{
                receipt(TopicLab.plan(item,in:store,tomorrow:day))
            })
        }
        if matches("专注锁|开始专注|锁定专注") {
            let minutes=max(1,min(budget,90))
            if FocusSessionEngine.shared.snapshot != nil || tasks.contains(where:{store.timer(for:$0.id).isRunning}) {
                return Choice(tag:"专注",title:"继续正在进行的一轮",note:"保留当前计时",button:"回到专注",route:.focus)
            }
            guard budget>0, !QuickWeekEngine.isRest() else { return nil }
            return Choice(tag:"专注 · \(minutes) 分钟",title:info,note:item.principle,button:"开始专注",route:nil,exec:{
                guard FocusSessionEngine.shared.snapshot == nil else { show(.focus);return }
                FocusSessionEngine.shared.start(title:info,subject:item.subject,minutes:minutes,taskID:nil)
                show(.focus)
            })
        }
        let noPlan=tasks.isEmpty && !QuickWeekEngine.isRest() && budget>=3 && (value.isEmpty || matches("先做什么|帮我安排"))
        if noPlan || matches("薄弱|速测|三题|专题|学什么|没掌握|连错|补什么") {
            return Choice(tag:"先做三题 · "+focus.state,title:info,note:focus.reason+"。"+item.trap,
                          button:"开始速测",route:nil,exec:{show(.quiz(focus));lastAction=key})
        }
        return nil
    }

    private func addExpense() {
        guard let spend, owner==store.spaceID,stamp==signature,ButlerExpense.parse(query)==spend else {
            receipt("内容已变化，请重新核对");return
        }
        let ledger=PersonalLedgerSummaryStore.shared
        ledger.reload(spaceID:owner)
        let options=ledger.platforms.filter { $0.name==spend.platform }
        guard let wallet=options.first,options.count==1 else { receipt("平台不唯一，请到记账本核对");return }
        let key=owner+"|"+query
        guard lastAction != key else { receipt("本次已记，请勿重复提交");return }
        let old=ledger.rows.count
        ledger.addTransaction(spaceID:owner,kind:"out",amountCents:spend.cents,platformID:wallet.id,category:spend.category,note:"管家记账")
        if ledger.rows.count==old+1 && ledger.lastSaveError==nil {
            lastAction=key;receipt("已记录 "+spend.label)
        } else { receipt("未确认保存，请先核对账本流水") }
    }

    var body: some View {
        NavigationStack(path: $paths) {
            ScrollView {
                VStack(alignment: .leading, spacing: DS.Layout.gutter) {
                    header
                    if mode == .settings { settings }
                    else {
                        input
                        if mode == .send {
                            if let suggestion = choice {
                                VStack(alignment: .leading, spacing: DS.Spacing.xs) {
                                    Text("本机建议").font(.caption).foregroundStyle(DS.Palette.brass)
                                    Text(suggestion.title).font(.headline)
                                }
                            }
                            cloud
                        }
                        else {
                            advice
                            DisclosureGroup("查看依据与其他选择", isExpanded:$showWhy) {
                            VStack(alignment:.leading,spacing:DS.Layout.inset) {
                                Text("未完备忘 \(memoCount) 条 · 当前精力 \(planner.energy.rawValue)")
                                    .font(.footnote).foregroundStyle(DS.Palette.text2)
                                ForEach(Array(studies.prefix(3))) { candidate in
                                    Button { show(.quiz(candidate)) } label: {
                                        VStack(alignment:.leading,spacing:DS.Spacing.xs) {
                                            Text(candidate.card.title).font(.headline)
                                            Text(candidate.reason).font(.footnote)
                                        }.frame(maxWidth:.infinity,alignment:.leading)
                                    }
                                }
                                evidenceSection
                            }
                        }
                        }
                    }
                    if !message.isEmpty {
                        Text(message).font(.footnote).foregroundStyle(DS.Palette.brass)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, DS.Spacing.airy).padding(.vertical, DS.Spacing.lg)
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
                case .quiz(let topic): TopicStudyDetail(focus:topic,quick:true)
                case .drill(let topic): TopicReviewPaper(focus:topic)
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
        .task(id:"\(store.spaceID):\(store.dataVersion):\(paths.isEmpty)") {
            guard paths.isEmpty else {return}
            let account=store.spaceID
            let version=store.dataVersion
            if !studies.isEmpty {
                do {try await Task.sleep(for:.milliseconds(150))} catch {return}
            }
            let cards=await Task.detached(priority:.userInitiated) {TopicLibrary.all}.value
            guard !Task.isCancelled,account==store.spaceID,version==store.dataVersion else {return}
            refreshStudyContext(cards:cards)
            if !typing && mode == .advice && pending == nil { analyse() }
        }
        .confirmationDialog(spend?.label ?? "确认支出", isPresented:$confirmSpend,titleVisibility:.visible) {
            Button("确认记为支出") { addExpense() }
            Button("取消",role:.cancel) { spend=nil }
        }
        .fullScreenCover(isPresented:$lessonOpen) { OfflineStudyView() }
        .sheet(isPresented:$addOpen, onDismiss:{ analyse() }) { AddTaskSheet(defaultDate:TaskDate.taskKey(for:Date())) }
        .sheet(isPresented: $schoolOpen, onDismiss: { analyse() }) { SchoolCheckInView() }
        .onDisappear { cancel() }
        .onChange(of: store.spaceID) { _, _ in cancel(); advisor.clear(); dismiss() }
        .onChange(of: store.dataVersion) { _, _ in
            if paths.isEmpty && owner == store.spaceID { cancel(); mode = .advice; choice=nil; cloudReply="" }
        }
        .onChange(of: paths) { _, value in if value.isEmpty { analyse() } }
        .onChange(of: query) { _, value in
            skipped.removeAll()
            lastReceipt="";spend=nil;shareStudy=false
            if value.count > 180 { query = String(value.prefix(180)) }
            cancel(); mode = .advice; message = ""; choice = nil; cloudReply = ""
            if quickSelection == value { quickSelection = nil; analyse() }
        }
        .confirmationDialog("这次是否用了 AI 辅助？", isPresented:$confirmDone, titleVisibility:.visible) {
            CompletionChoices { mode in act(confirmed:true,assisted:mode) }
        }
    }

    private var header: some View {
        HStack(spacing:DS.Layout.inset) {
            Text(mode == .settings ? "费用与模型" : mode == .send ? "核对发送内容" : "学习管家")
                .font(.title2.bold()).layoutPriority(1)
            Spacer(minLength:0)
            Button { mode = mode == .advice ? .settings : .advice } label: {
                Image(systemName:mode == .advice ? "slider.horizontal.3" : "arrow.uturn.backward")
                    .frame(width:44,height:44)
            }.disabled(pending != nil).accessibilityLabel(mode == .advice ? "设置与费用" : "返回建议")
            Button { cancel();dismiss() } label: {
                Image(systemName:"xmark").frame(width:44,height:44)
            }.accessibilityLabel("关闭")
        }
    }

    private var input: some View {
        HStack {
            TextField("还剩 30 分钟，先补哪一科？", text: $query)
                .textFieldStyle(.plain).focused($typing).submitLabel(.go)
                .onSubmit { analyse() }.disabled(pending != nil)
            Button { analyse() } label: { Image(systemName: "arrow.right").frame(width: 40, height: 44) }
                .disabled(pending != nil).accessibilityLabel("本机分析")
        }
        .padding(.leading, DS.Spacing.md).background(DS.Palette.card)
        .clipShape(RoundedRectangle(cornerRadius:DS.Layout.tile,style:.continuous))
    }

    private var advice: some View {
        Group {
            if !lastReceipt.isEmpty { Text(lastReceipt).font(.callout).foregroundStyle(DS.Palette.success) }
            if let suggestion = choice {
                VStack(alignment: .leading, spacing: DS.Spacing.tight) {
                    Text(suggestion.tag).font(.caption).foregroundStyle(DS.Palette.brass)
                    Text(suggestion.title).font(.title3.weight(.semibold)).fixedSize(horizontal: false, vertical: true)
                    Text(suggestion.note).font(.subheadline).foregroundStyle(DS.Palette.text2)
                }
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: DS.Layout.gutter) { actions(suggestion) }
                    VStack(alignment: .leading, spacing: DS.Spacing.sm) { actions(suggestion) }
                }
            } else {
                Button("本机分析") { analyse() }.buttonStyle(PocketActionStyle())
            }
            if !cloudReply.isEmpty {
                VStack(alignment: .leading, spacing: DS.Spacing.xs) {
                    Text("DeepSeek 补充思路").font(.caption).foregroundStyle(DS.Palette.brass)
                    Text(LocalizedStringKey(cloudReply)).font(.body).lineSpacing(5).textSelection(.enabled)
                }
            }
            DisclosureGroup("其他指令") {
                Text("可说「排入今晚薄弱专题」「记账 微信 午饭 12元」「书包 英语试卷」「发到手表」。")
                    .font(.footnote).foregroundStyle(DS.Palette.text3)
                ForEach(["继续上次","在校补录","七天预览","收工"],id:\.self) { label in
                    Button(label) { if query == label { analyse() } else { quickSelection=label;query=label } }
                        .frame(maxWidth:.infinity,minHeight:40,alignment:.leading)
                }
                Button { lessonOpen = true } label: {
                    Label("离线微课与公式推导", systemImage: "function").frame(maxWidth: .infinity, alignment: .leading)
                }
                Button("学科问答") { show(.ask) }.frame(maxWidth: .infinity, alignment: .leading)
                Button {
                    typing = false; preview = safePrompt; stamp = signature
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
        if suggestion.route != .plan && suggestion.exec == nil {
            Button("查看计划") { show(.plan) }.font(.subheadline)
        }
    }

    private var settings: some View {
        VStack(alignment: .leading, spacing: DS.Spacing.md) {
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
        VStack(alignment: .leading, spacing: DS.Spacing.md) {
            Picker("选择分析模型", selection: $model) {
                Text("Flash · 日常").tag(PocketAdvisor.Model.flash)
                Text("Pro · 深度").tag(PocketAdvisor.Model.pro)
            }.pickerStyle(.segmented).disabled(pending != nil)
            Toggle("附上时间和三个专题摘要",isOn:$shareStudy)
                .disabled(pending != nil)
                .onChange(of:shareStudy) { _,_ in preview=safePrompt;stamp=signature }
            Text("只发送下方预览内容。不会自动附加备忘、账目、日记或具体任务。").font(.footnote).foregroundStyle(DS.Palette.text2)
            let direct = (try? DeepSeekKeychain.key(for: store.spaceID)) != nil
            Text(direct
                 ? "将由本机直接发送至 DeepSeek 官方接口（无需连接电脑）。请先检查隐私信息。"
                 : "未配置本机 DeepSeek Key，仍可使用完整的本机建议。要补充问答，可以在右上角设置。")
                .font(.footnote).foregroundStyle(DS.Palette.text2)
            Text(verbatim: preview).font(.subheadline).textSelection(.enabled)
                .padding(DS.Spacing.md).frame(maxWidth: .infinity, alignment: .leading).background(DS.Palette.card)
            if pending != nil {
                ProgressView("正在分析，停止等待仍可能计费")
                Button("停止等待") { cancel(); mode = .advice; analyse(); message = "已停止等待，可能已产生费用。" }
            } else {
                let needKey = !direct
                Text(PocketAdvisor.blocked(preview) ? "含敏感内容或过长，已阻止发送" :
                        limit == 0 ? "本机云端已关闭" : needKey ? "未配置本机 DeepSeek Key" :
                        "\(model.label) · 预扣不超过 \(model == .flash ? "¥0.02" : "¥0.08")")
                    .font(.footnote).foregroundStyle(DS.Palette.brass)
                HStack(spacing: DS.Layout.gutter) {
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
        if let direct=topicChoice() { return direct }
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
            account.reload(spaceID:store.spaceID)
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
        guard preview == safePrompt, stamp == signature else {
            preview = safePrompt; stamp = signature; message = "计划已更新，请重新核对发送内容。"; return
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
        return VStack(alignment: .leading, spacing: DS.Spacing.sm) {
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
        .padding(DS.Spacing.md)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(DS.Palette.card)
    }

    // MARK: - Today OS 详细分时段可执行作战蓝图（离线本地 & DeepSeek 全系统联动）

    private var detailedBlueprintSection: some View {
        let bp = LocalDetailedBlueprintEngine.generate(store: store, budgetMinutes: budget, light: light)
        return VStack(alignment: .leading, spacing: DS.Spacing.control) {
            HStack {
                VStack(alignment: .leading, spacing: DS.Spacing.xxs) {
                    Text("COMMANDER BLUEPRINT · 详细分时段作战安排")
                        .font(DS.Typography.tag)
                        .tracking(1.4)
                        .foregroundStyle(DS.Palette.accent)
                    Text(bp.diagnosis)
                        .font(DS.Typography.small.weight(.medium))
                        .foregroundStyle(DS.Palette.text3)
                }
                Spacer()
            }

            ForEach(bp.blocks) { blk in
                DSCard(padding: DS.Spacing.md) {
                    VStack(alignment: .leading, spacing: DS.Spacing.tight) {
                        HStack {
                            Text(blk.timeRange)
                                .font(DS.Typography.micro.monospaced().weight(.bold))
                                .foregroundStyle(DS.Palette.brass)
                            Text(blk.badge)
                                .font(DS.Typography.micro.weight(.bold))
                                .foregroundStyle(.white)
                                .padding(.horizontal, DS.Spacing.tight).padding(.vertical, DS.Spacing.xxs)
                                .background(DS.Palette.accent)
                                .clipShape(RoundedRectangle(cornerRadius: DS.Layout.marker))
                            Spacer()
                            Button {
                                DSHaptics.tap()
                                executeBlueprintAction(blk.actionKind)
                            } label: {
                                Text(blk.actionLabel)
                                    .font(DS.Typography.micro.weight(.bold))
                                    .foregroundStyle(DS.Palette.accent)
                                    .padding(.horizontal, DS.Spacing.sm).padding(.vertical, DS.Spacing.xs)
                                    .background(DS.Palette.accentSoft)
                                    .clipShape(RoundedRectangle(cornerRadius: DS.Layout.marker))
                            }
                            .buttonStyle(.plain)
                        }

                        Text(blk.title)
                            .font(DS.Typography.caption.weight(.bold))
                            .foregroundStyle(DS.Palette.text1)

                        VStack(alignment: .leading, spacing: DS.Spacing.xs) {
                            ForEach(blk.steps, id: \.self) { st in
                                Text("• \(st)")
                                    .font(DS.Typography.small)
                                    .foregroundStyle(DS.Palette.text2)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }

                        Text("✓ 验收标准：\(blk.verifyRule)")
                            .font(DS.Typography.micro.weight(.semibold))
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
            .padding(.horizontal, DS.Spacing.airy).frame(minHeight: 44)
            .background(DS.Palette.brass, in: CutCornerShape(cut: 7))
            .opacity(!enabled ? 0.38 : configuration.isPressed ? 0.72 : 1)
    }
}
