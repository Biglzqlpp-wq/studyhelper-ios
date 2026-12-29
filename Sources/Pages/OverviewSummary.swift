import SwiftUI
import Combine

/// 按自然日对齐两段七天记录。间断的日期保留空位，避免把漏记解释成退步。
struct StudyTrend: View {
    let week: StudioWeek
    var animateOnLaunch = false
    @ObservedObject private var boot = AppBootstrapCoordinator.shared
    @Environment(\.studyAllowsMotion) private var allowsMotion
    @State private var metric = 0
    @State private var cursor = 6
    @State private var reveal: CGFloat = 0
    private let titles = ["有效时长","任务完成","逐题打点","独立完成"]
    private var unit: String { metric == 0 ? " 分" : metric == 1 ? " 项" : " 题" }
    private func label(_ value: Int?) -> String { value.map { "\($0)" + unit } ?? "未记录" }

    var body: some View {
        if week.trend.count == 14 {
            let values = week.trend.map { $0.value(metric) }
            let index = cursor + 7
            let peak = max(1,values.compactMap { $0 }.max() ?? 0)
            VStack(alignment:.leading,spacing:DS.Spacing.control) {
                HStack(alignment:.firstTextBaseline) {
                    Text("近七天").font(.headline)
                    Spacer()
                    Text("实线 · 本期   虚线 · 前七天").font(.caption).foregroundStyle(DS.Palette.text3)
                }
                HStack(alignment:.firstTextBaseline) {
                    Text(String(week.trend[index].date.suffix(5))).font(.caption.monospaced())
                    Text(label(values[index])).font(.title3.monospacedDigit().bold()).foregroundStyle(DS.Palette.accent)
                    Spacer()
                    Text("上周同日 " + label(values[cursor])).font(.caption.monospacedDigit()).foregroundStyle(DS.Palette.text2)
                }
                GeometryReader { geo in
                    let width = max(7,geo.size.width)
                    Canvas { context,size in
                        let step = size.width / 7
                        let high = size.height - 12
                        let baseline = size.height - 5
                        func point(_ i: Int,_ v: Int) -> CGPoint {
                            CGPoint(x:(CGFloat(i)+0.5)*step,y:baseline-high*CGFloat(v)/CGFloat(peak))
                        }
                        for n in 0...3 {
                            var grid = Path()
                            let y = baseline - high * CGFloat(n)/3
                            grid.move(to: CGPoint(x:0,y:y))
                            grid.addLine(to: CGPoint(x:size.width,y:y))
                            context.stroke(grid,with:.color(DS.Palette.separator),style:StrokeStyle(lineWidth:0.7,dash:[3,3]))
                        }
                        for layer in 0...1 {
                            let ink = layer == 1 ? DS.Palette.accent : DS.Palette.cold.opacity(0.72)
                            var last: CGPoint?
                            for i in 0..<7 {
                                guard let v = values[layer*7+i] else { last = nil; continue }
                                let p = point(i,v)
                                if let prev = last {
                                    var span = Path()
                                    span.move(to:prev)
                                    span.addLine(to:p)
                                    if layer == 1 {
                                        var shade = span
                                        shade.addLine(to: CGPoint(x:p.x,y:baseline))
                                        shade.addLine(to: CGPoint(x:prev.x,y:baseline))
                                        shade.closeSubpath()
                                        context.fill(shade,with:.linearGradient(Gradient(colors:[ink.opacity(0.24),ink.opacity(0.01)]),
                                            startPoint:.zero,endPoint:CGPoint(x:0,y:baseline)))
                                    }
                                    context.stroke(span,with:.color(ink),style:StrokeStyle(lineWidth:layer==1 ? 2.2 : 1.25,dash:layer==1 ? [] : [4,3]))
                                }
                                let radius: CGFloat = layer == 0 ? 1.8 : i == cursor ? 4.6 : 2.8
                                context.fill(Path(ellipseIn:CGRect(x:p.x-radius,y:p.y-radius,width:2*radius,height:2*radius)),with:.color(ink))
                                last = p
                            }
                        }
                        let x = point(cursor,0).x
                        context.fill(Path(CGRect(x:x-0.5,y:0,width:1,height:size.height)),with:.color(DS.Palette.accent.opacity(0.38)))
                    }
                    .mask(alignment:.leading) { Rectangle().frame(width:width*reveal) }
                    .contentShape(Rectangle())
                    .simultaneousGesture(DragGesture(minimumDistance:0).onChanged { v in
                        cursor = max(0,min(6,Int(v.location.x / width * 7)))
                    })
                }.frame(height:112)
                HStack(spacing:0) {
                    ForEach(0..<7,id:\.self) { i in
                        Button(i == 6 ? "今天" : String(week.trend[i+7].date.suffix(5))) { cursor = i }
                            .font(.caption2.monospacedDigit())
                            .frame(maxWidth:.infinity,minHeight:26)
                            .foregroundStyle(i == cursor ? DS.Palette.accent : DS.Palette.text3)
                            .accessibilityValue(label(values[i+7]))
                    }
                }.buttonStyle(.plain)
                Picker("趋势指标",selection:$metric) {
                    ForEach(0..<titles.count,id:\.self) { i in Text(titles[i]).tag(i) }
                }.pickerStyle(.segmented)
                if values.suffix(7).contains(where: { $0 == nil }) {
                    Text("空白处没有记录").font(.caption).foregroundStyle(DS.Palette.text3)
                }
            }
            .onAppear { draw() }
            .onChange(of:boot.entered) { _, _ in draw() }
            .onChange(of:allowsMotion) { _, _ in draw() }
        }
    }
    private func draw() {
        guard !animateOnLaunch || boot.entered else { return }
        guard reveal == 0 else { return }
        if !animateOnLaunch || !allowsMotion || boot.trendShown { reveal=1; return }
        boot.trendShown = true
        withAnimation(.easeOut(duration:0.42)) { reveal=1 }
    }
}

struct OverviewSummary: View {
    let pendingMinutes: Int
    var priorityID: String? = nil
    @Environment(\.isStudyTabActive) private var isActive
    let openGuide: () -> Void
    let openWeek: () -> Void
    @EnvironmentObject private var store: LocalStore
    @ObservedObject private var studio = StudyStudioStore.shared
    @Environment(\.scenePhase) private var scene
    @State private var week: StudioWeek?
    @State private var showAssistant = false
    @State private var adding = false
    @State private var openCalendar = false
    @State private var openQuestions = false
    @State private var nextFixed = ""
    private var list: [PlanTask] { store.todayTasks() }
    private var pending: [PlanTask] { list.filter { !$0.markedComplete && !["stopped","done","已完成","已终止"].contains(store.status(for:$0.id)) } }

    var body: some View {
        let done = list.filter { $0.markedComplete || ["done","已完成"].contains(store.status(for:$0.id)) }.count
        let ms = week?.days.first(where: { $0.date == week?.today })?.ms
        let next = pending.first(where:{ store.timer(for:$0.id).isRunning }) ??
            pending.first(where:{ store.timer(for:$0.id).status == "paused" }) ??
            pending.first(where:{ $0.id == priorityID }) ?? pending.first
        VStack(alignment:.leading,spacing:DS.Layout.gutter) {
            DSCard {
                VStack(alignment:.leading,spacing:DS.Layout.gutter) {
                    HStack(alignment:.center,spacing:DS.Layout.inset) {
                        VStack(alignment:.leading,spacing:DS.Spacing.sm) {
                            Text(studio.active == nil ? (next == nil ? "今天" : "下一项") : "正在专注")
                                .font(.caption.weight(.semibold)).foregroundStyle(DS.Palette.accent)
                            Text(studio.active?.name ?? next?.name ?? (list.isEmpty ? "记下第一件事" : "今日已收尾"))
                                .font(.title2.bold()).fixedSize(horizontal:false,vertical:true)
                            Text(next == nil ? "有效 " + (ms.map { StudioSession.shortTime($0) } ?? "—") :
                                 "剩 \(pending.count) 项 · 约 \(max(0,pendingMinutes)) 分钟")
                                .font(.footnote.monospacedDigit()).foregroundStyle(DS.Palette.text2)
                        }.frame(maxWidth:.infinity,alignment:.leading)
                        StudyCompletionDial(count:done,total:list.count).frame(width:86,height:86).padding(DS.Spacing.xs)
                    }
                    if !nextFixed.isEmpty {
                        Label(nextFixed,systemImage:"clock").font(.footnote).foregroundStyle(DS.Palette.text2)
                    }
                    HStack(spacing:DS.Layout.inset) {
                        Group {
                            if let active = studio.active {
                                NavigationLink { TimerPage(initialMode:active.mode) } label: {
                                    Label("继续专注",systemImage:"play.fill").frame(maxWidth:.infinity)
                                }
                            } else if let t = next {
                                NavigationLink { TimerPage(initialTaskID:t.id) } label: {
                                    Label("开始专注",systemImage:"play.fill").frame(maxWidth:.infinity)
                                }
                            } else {
                                Button { adding=true } label: {
                                    Label("添加任务",systemImage:"plus").frame(maxWidth:.infinity)
                                }
                            }
                        }.buttonStyle(LSButtonStyle())
                        Menu {
                            Button { openCalendar=true } label: { Label("日历与计划",systemImage:"calendar") }
                            Button { openQuestions=true } label: { Label("问答与讲解",systemImage:"text.bubble") }
                            Button("帮我安排") { showAssistant = true }
                            Button("添加任务") { adding = true }
                            Button("上手引导",action:openGuide)
                            Button("本周复盘",action:openWeek)
                        } label: {
                            Image(systemName:"ellipsis").font(.title3.bold()).frame(width:44,height:44)
                        }.accessibilityLabel("计划与管家")
                    }
                }
            }
            if let week {
                DSCard {
                    VStack(alignment:.leading,spacing:DS.Spacing.md) {
                        StudyTrend(week:week,animateOnLaunch:true)
                        HStack {
                            Text("待复练 \(week.due) 题").font(.footnote).foregroundStyle(DS.Palette.text3)
                            Spacer()
                            Button("看周报",action:openWeek).font(.subheadline.bold())
                        }
                    }
                }
            }
        }
        .onAppear { update() }
        .onChange(of:isActive) { _,active in if active { update() } }
        .onChange(of: store.dataVersion) { _,_ in update() }
        .onChange(of: store.spaceID) { _,_ in update() }
        .onChange(of: studio.snapshot.records.first?.id) { _,_ in update() }
        .onChange(of: scene) { _,s in if s == .active { update() } }
        .navigationDestination(isPresented:$openCalendar) { PlanAndCalendarWorkbench() }
        .navigationDestination(isPresented:$openQuestions) { UnifiedAIWorkbench() }
        .task(id:isActive && scene == .active) {
            guard isActive, scene == .active else {return}
            while !Task.isCancelled {
                do { try await Task.sleep(for:.seconds(60)) } catch {return}
                update()
            }
        }
        .sheet(isPresented:$adding) { AddTaskSheet(defaultDate:TaskDate.taskKey(for:Date())) }
        .sheet(isPresented:$showAssistant) { PocketStudySheet() }
    }
    private func update() {
        guard isActive, scene == .active else { return }
        week = try? StudySchedule.week(store)
        let rows = (store.rawValue(forKey:"计划") as? [String:Any])?["任务"] as? [[String:Any]] ?? []
        let time = Calendar.current.dateComponents([.hour,.minute], from:Date())
        let future = String(format:"%02d:%02d",time.hour ?? 0,time.minute ?? 0)
        let fixed = pending.filter { p in
            guard let t = p.time, !t.isEmpty, t >= future else { return false }
            return rows.contains { ($0["日期"] as? String) == p.date && ($0["名称"] as? String) == p.name &&
                ($0["时段"] as? String) == p.slot && ($0["fixed"] as? Bool) == true }
        }.sorted { ($0.time ?? "") < ($1.time ?? "") }.first
        nextFixed = fixed.map { "下一项固定安排  " + ($0.time ?? "") + "  " + $0.name } ?? ""
    }
}

struct OverviewDetails: View {
    @EnvironmentObject private var store: LocalStore
    @ObservedObject private var ledger = PersonalLedgerSummaryStore.shared
    @ObservedObject private var brain = TodayDeepIntelligenceEngine.shared
    @ObservedObject private var booking = CS2WatchBookingStore.shared
    @AppStorage("todayos.ios.hideHomeBalance") private var hidden = false
    var body: some View {
        VStack(alignment:.leading,spacing:DS.Spacing.control) {
            LSSection(index:"01",title:"今天的安排",trailing:"PLAN")
            let pending = store.todayTasks().filter { !["done","stopped","已终止","已完成"].contains(store.status(for:$0.id)) }
            if pending.isEmpty {
                NavigationLink { PlanPage() } label: { Label("查看或添加计划",systemImage:"calendar") }
            } else {
                ForEach(pending.prefix(4)) { task in
                    NavigationLink { TimerPage(initialTaskID:task.id) } label: {
                        HStack {
                            Text(task.time?.isEmpty == false ? task.time ?? "" : task.slot).monospacedDigit().foregroundStyle(DS.Palette.text3)
                            Text(task.name).lineLimit(2)
                            Spacer()
                            if let n = task.plannedMinutes { Text("\(n) 分").monospacedDigit() }
                            Image(systemName:"chevron.right").font(.caption)
                        }.frame(minHeight:40)
                    }
                }
                NavigationLink { TimerPage(initialMode:"evening") } label: {
                    Label("按剩余时间安排晚自习",systemImage:"moon.stars")
                }
            }
            let wrong = GeographyPractice.missed(store.spaceFileToken)
            if wrong > 0 {
                NavigationLink { GeoMapPage(reviewErrors:true) } label: {
                    Label("读图还有 \(wrong) 题需要独立复练",systemImage:"map")
                }
            }
            if !ledger.rows.isEmpty || !ledger.savingsGoals.isEmpty || ledger.totalCents != 0 {
                Divider()
                HStack {
                    Text("生活费").font(.headline)
                    Spacer()
                    Button { hidden.toggle() } label: {
                        Image(systemName:hidden ? "eye.slash" : "eye").frame(width:44,height:40)
                    }.accessibilityLabel(hidden ? "显示金额" : "隐藏金额")
                }
                let value = hidden ? "••••" : PersonalLedgerSummaryStore.formatYuan(ledger.availableSavings)
                GuideSentence(before:"未预留 " + value + "，",link:"看账本",after:"和存钱目标。") {
                    IndustrialNavState.shared.sidebarRoute = .ledger
                }
                if let goal = ledger.savingsGoals.first, !hidden {
                    let ratio = min(1,Double(goal.savedCents)/Double(max(1,goal.targetCents)))
                    HStack { Text(goal.title); Spacer(); Text(ratio,format:.percent.precision(.fractionLength(0))) }
                    ProgressView(value:ratio).tint(DS.Palette.accent)
                }
            }
            if brain.pendingPushedBooksCount > 0 {
                GuideSentence(before:"电脑有 \(brain.pendingPushedBooksCount) 份推送，",link:"去书架核对",after:"。") {
                    IndustrialNavState.shared.sidebarRoute = .bookshelf
                }
            }
            if let b = booking.booking, let time = b.startDate, time > Date() {
                GuideSentence(before:b.startTimeCST + "  " + b.title + "  ",link:"看预约") {
                    AppFlowCoordinator.shared.selectedTab = 2
                }
            }
            HabitSyncLine()
        }.font(.subheadline)
    }
}
