import SwiftUI
import Combine

struct StudyStudioPage: View {
    @EnvironmentObject private var store: LocalStore
    @ObservedObject private var studio = StudyStudioStore.shared
    @Binding var mode: String
    let now: Date
    let preset: StudioPreset?
    @State private var prefs = StudyStudioStore.Preferences()
    @State private var name = ""
    @State private var first = 1
    @State private var budget = 90
    @State private var energy = "medium"
    @State private var includeReview = true
    @State private var pinned = ""
    @State private var omitted = Set<String>()
    @State private var preview: StudioPlan?
    @State private var previewAt = Date()
    @State private var revising = false
    @State private var destination: StudioDestination?
    @State private var confirmEnd = false
    @State private var completing: StudioSession?
    @State private var chosen = ""
    @State private var point = ""
    @State private var remark = ""

    var body: some View {
        VStack(alignment: .leading, spacing: DS.Spacing.md) {
            if !studio.notice.isEmpty {
                Text(studio.notice).font(.footnote).foregroundStyle(DS.Palette.warning)
            }
            if let s = studio.active {
                if s.mode != mode {
                    Button("返回" + (StudyStudioStore.modes[s.mode] ?? "当前计时")) { mode = s.mode }
                        .buttonStyle(LSButtonStyle())
                } else if revising {
                    planCard
                } else {
                    live(s)
                }
            } else {
                if mode == "evening" { planCard }
                else { settings }
                recent
            }
        }
        .onAppear { prepare() }
        .onChange(of: mode) { _, _ in prepare() }
        .onChange(of: store.spaceID) { _, _ in completing = nil; destination = nil; prepare() }
        .onChange(of: studio.lastFinished) { _, id in
            if let id { destination = .review(id) }
        }
        .onChange(of: studio.active?.index) { _, _ in chosen = ""; point = "" }
        .onChange(of: studio.active?.splits.count) { _, _ in chosen = ""; point = "" }
        .sheet(item: $destination, onDismiss: {
            if studio.active == nil && mode == "evening" { makePlan() }
        }) { StudioSheet(target: $0) }
        .confirmationDialog("这项任务是否用了 AI 辅助？",
                            isPresented:Binding(get:{ completing != nil },set:{ if !$0 { completing=nil } }),
                            titleVisibility:.visible,presenting:completing) { intent in
            CompletionChoices { mode in
                guard let active = studio.active, active.id == intent.id, active.index == intent.index,
                      active.phase == "linked", active.step.id == intent.step.id,
                      let task = studio.task(store), task.id == intent.step.id,
                      ["paused","running"].contains(store.status(for:task.id)) else { return }
                studio.advance(store,complete:true,assisted:mode)
            }
        }
        .confirmationDialog("结束后保留已计时间，未开始的部分退出本次安排。",
                            isPresented: $confirmEnd, titleVisibility: .visible) {
            Button("结束本次计时") { studio.advance(store, end: true) }
            Button("取消", role: .cancel) {}
        }
    }

    private func prepare() {
        studio.activate(store)
        prefs = studio.preferences
        if mode == "evening" { prefs.rest = min(20, prefs.rest) }
        budget = max(5, min(480, LocalPlannerV3Store.shared.budgetMinutes))
        energy = LocalPlannerV3Store.shared.energy.rawValue
        if !["low","medium","high"].contains(energy) { energy = "medium" }
        if let preset, preset.mode == mode {
            if let minutes = preset.minutes { budget = min(480, max(5,minutes)); prefs.minutes = min(180,max(1,minutes)) }
            if let subject = preset.subject { prefs.drillSubject = subject; prefs.freeSubject = subject }
            if let style = preset.style { prefs.style = style }
            if preset.light { energy = "low" }
            if let count = preset.count { prefs.count = max(1,min(200,count)) }
            if let seconds = preset.seconds { prefs.target = max(10,min(3600,seconds)) }
        }
        name = ""; point = ""; chosen = ""; remark = studio.active?.note ?? ""
        pinned = ""; omitted.removeAll(); revising = false
        if mode == "evening" && studio.active == nil { makePlan() }
    }

    private var settings: some View {
        DSCard(padding: DS.Layout.gutter) {
            VStack(alignment: .leading, spacing: DS.Spacing.md) {
                HStack {
                    Text(mode == "drill" ? "逐题练习" : "自由计时").font(.headline)
                    Spacer()
                    toggleSound
                }
                Picker("科目", selection: mode == "drill" ? $prefs.drillSubject : $prefs.freeSubject) {
                    ForEach(StudyStudioStore.subjects, id: \.self) { Text($0).tag($0) }
                }.pickerStyle(.menu).tint(DS.Palette.brass)
                TextField(mode == "drill" ? "题组名称" : "这次做什么", text: $name)
                    .textFieldStyle(.roundedBorder)
                if mode == "drill" { drillSettings } else { freeSettings }
            }
        }
    }

    private var toggleSound: some View {
        Button {
            prefs.muted.toggle()
            studio.update(prefs, store: store)
        } label: {
            Label(prefs.muted ? "静音" : "到点提醒", systemImage: prefs.muted ? "bell.slash" : "bell")
        }.buttonStyle(LSButtonStyle(kind: .ghost, compact: true))
    }

    @ViewBuilder private var freeSettings: some View {
        Picker("方式", selection: $prefs.style) {
            Text("正计时").tag("up")
            Text("倒计时").tag("down")
            Text("多轮").tag("rounds")
        }.pickerStyle(.segmented)
        if prefs.style != "up" {
            Stepper("专注 \(prefs.minutes) 分钟", value: $prefs.minutes, in: 1...180)
            HStack {
                ForEach([5,15,25,45], id: \.self) { n in
                    Button("\(n) 分") { prefs.minutes = n }
                        .buttonStyle(LSButtonStyle(kind: prefs.minutes == n ? .primary : .ghost, compact: true))
                }
            }
        } else {
            Text("随时分段，连续 6 小时自动暂停").font(.caption).foregroundStyle(DS.Palette.text3)
        }
        if prefs.style == "rounds" {
            Stepper("\(prefs.rounds) 轮", value: $prefs.rounds, in: 2...12)
            Stepper("休息 \(prefs.rest) 分钟", value: $prefs.rest, in: 1...30)
            let total = prefs.minutes * prefs.rounds + prefs.rest * (prefs.rounds - 1)
            Text("专注 \(prefs.minutes * prefs.rounds) 分钟 · 预计 \(time(now.addingTimeInterval(Double(total * 60)))) 结束")
                .font(.footnote).foregroundStyle(DS.Palette.text2)
        }
        Button {
            let config: [String: Any] = ["mode": "free", "name": name, "subject": prefs.freeSubject,
                                         "minutes": prefs.minutes, "style": prefs.style, "rounds": prefs.rounds, "rest": prefs.rest]
            studio.start(config, store: store, preferences: prefs)
        } label: { Label("开始专注", systemImage: "play.fill").frame(maxWidth: .infinity) }
        .buttonStyle(LSButtonStyle())
    }

    @ViewBuilder private var drillSettings: some View {
        Stepper("从第 \(first) 题开始", value: $first, in: 1...9800)
        Stepper("\(prefs.count) 题", value: $prefs.count, in: 1...200)
        Stepper("每题 \(prefs.target) 秒", value: $prefs.target, in: 10...3600, step: 5)
        HStack {
            ForEach([60,90,120,180], id: \.self) { n in
                Button("\(n) 秒") { prefs.target = n }
                    .buttonStyle(LSButtonStyle(kind: prefs.target == n ? .primary : .ghost, compact: true))
            }
        }
        Text("目标用时 " + StudioSession.time(prefs.count * prefs.target * 1000))
            .font(.footnote.monospacedDigit()).foregroundStyle(DS.Palette.text2)
        Button {
            let config: [String: Any] = ["mode": "drill", "subject": prefs.drillSubject, "name": name,
                                         "count": prefs.count, "target": prefs.target, "first": first]
            studio.start(config, store: store, preferences: prefs)
        } label: { Label("纸笔打点", systemImage: "pencil").frame(maxWidth: .infinity) }
        .buttonStyle(LSButtonStyle())
        Button {
            studio.update(prefs, store: store)
            studio.bank(subject: prefs.drillSubject, topic: preset?.subject == prefs.drillSubject ? preset?.topic : nil,
                        count: prefs.count, target: prefs.target, name: name, store: store)
        } label: {
            Label("从题库选题计时 · 最多 20 题", systemImage: "square.grid.2x2").frame(maxWidth: .infinity)
        }.buttonStyle(LSButtonStyle(kind: .ghost))
    }

    private func time(_ date: Date) -> String {
        let cal = Calendar.current
        return String(format: "%02d:%02d", cal.component(.hour, from: date),cal.component(.minute, from: date))
    }

    private var recent: some View {
        let rows = studio.recent(store).filter { $0.mode == mode }
        return DSCard(padding: DS.Layout.gutter) {
            VStack(alignment: .leading, spacing: DS.Spacing.md) {
                Text("最近记录").font(.headline)
                if rows.isEmpty {
                    Text("结束一段计时后，可在这里查看用时和复盘。").font(.footnote).foregroundStyle(DS.Palette.text3)
                }
                ForEach(rows.prefix(12)) { r in
                    Button {
                        destination = .review(r.id)
                    } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: DS.Spacing.xs) {
                                Text(r.name).font(.subheadline.weight(.semibold)).lineLimit(2)
                                Text(TaskDate.dayKey(for: StudioSession.date(r.created)) + " · " + time(StudioSession.date(r.created)))
                                    .font(.caption).foregroundStyle(DS.Palette.text3)
                            }
                            Spacer()
                            Text(StudioSession.time(r.totalMs)).font(.subheadline.monospacedDigit()).foregroundStyle(DS.Palette.brass)
                            Image(systemName: "chevron.right").font(.caption)
                        }.contentShape(Rectangle())
                    }.buttonStyle(.plain)
                }
            }.frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func makePlan() {
        let s = studio.active
        if revising, let s { budget = max(0, (s.deadline - StudioSession.ms()) / 60000) }
        var exclusions = omitted
        var ongoing = 0
        if revising, let s {
            let lastBreak = s.steps.prefix(s.index).lastIndex { $0.kind == "break" } ?? -1
            ongoing = s.blocks.filter { $0.index > lastBreak }.reduce(0) { $0 + $1.ms } / 60000
            if s.step.kind != "break" { ongoing += s.bank / 60000 }
            for block in s.blocks where block.kind != "task" && s.steps.indices.contains(block.index) {
                if let id = s.steps[block.index].id { exclusions.insert(id) }
            }
        }
        previewAt = Date()
        do {
            preview = try StudySchedule.plan(store.todayTasks(), store: store, minutes: budget, energy: energy,
                                             rest: min(20,prefs.rest), includeReview: includeReview, evening: true,
                                             pinned: pinned, omitted: exclusions, continuous: ongoing, now: previewAt)
        } catch { preview = nil; studio.notice = error.localizedDescription }
    }

    private var planCard: some View {
        DSCard(padding: DS.Layout.gutter) {
            VStack(alignment: .leading, spacing: DS.Spacing.md) {
                Text(revising ? "还剩 \(budget) 分钟" : "晚自习").font(.headline)
                if !revising {
                    Stepper("可用 \(budget) 分钟", value: $budget, in: 5...480, step: 5)
                }
                Picker("精力", selection: $energy) {
                    Text("偏低").tag("low")
                    Text("一般").tag("medium")
                    Text("充足").tag("high")
                }.pickerStyle(.segmented)
                Stepper("休息 \(prefs.rest) 分钟", value: $prefs.rest, in: 1...20)
                Toggle("带上到期错题和读图再练", isOn: $includeReview).font(.subheadline).tint(DS.Palette.brass)
                if let preview {
                    if preview.items.isEmpty {
                        Text("没有排进当前时段的任务。可以换个时长，或打开自由计时。").font(.footnote)
                    } else {
                        Text("专注 \(preview.study) 分 · \(time(previewAt.addingTimeInterval(Double(preview.total * 60)))) 收尾 · 余 \(preview.free) 分")
                            .font(.subheadline.weight(.semibold)).foregroundStyle(DS.Palette.brass)
                        Button {
                            applyPlan(preview)
                        } label: {
                            Text(revising ? "替换剩余安排" : "按顺序开始").frame(maxWidth: .infinity)
                        }.buttonStyle(LSButtonStyle())
                    }
                    if revising { Button("不更改") { revising = false }.buttonStyle(LSButtonStyle(kind:.ghost)) }
                    ForEach(Array(preview.items.enumerated()), id: \.offset) { _, item in planItem(item) }
                    if !preview.deferred.isEmpty {
                        DisclosureGroup("未全部排入 · \(preview.deferred.count) 项") {
                            ForEach(preview.deferred, id: \.id) { d in
                                HStack {
                                    VStack(alignment:.leading) {
                                        Text(d.name).font(.subheadline)
                                        Text(d.why).font(.caption).foregroundStyle(DS.Palette.text3)
                                    }
                                    Spacer()
                                    Button("优先") { pinned = d.id; makePlan() }.buttonStyle(LSButtonStyle(kind: .ghost, compact: true))
                                }.padding(.vertical, DS.Spacing.xs)
                            }
                        }.tint(DS.Palette.brass)
                    }
                    if !omitted.isEmpty || !pinned.isEmpty {
                        Button("恢复推荐顺序") { omitted.removeAll(); pinned = ""; makePlan() }
                            .buttonStyle(LSButtonStyle(kind: .ghost))
                    }
                }
            }
        }
        .onChange(of: budget) { _, _ in makePlan() }
        .onChange(of: energy) { _, _ in makePlan() }
        .onChange(of: prefs.rest) { _, _ in makePlan() }
        .onChange(of: includeReview) { _, _ in makePlan() }
        .onChange(of: store.dataVersion) { _, _ in makePlan() }
    }

    private func planItem(_ item: StudioStep) -> some View {
        HStack(alignment:.top,spacing:DS.Spacing.sm) {
            Text(time(previewAt.addingTimeInterval(Double((item.offset ?? 0) * 60))))
                .font(.caption.monospacedDigit()).foregroundStyle(DS.Palette.text3)
            VStack(alignment: .leading, spacing: DS.Spacing.xxs) {
                Text(item.name).font(.subheadline.weight(.medium))
                if let why = item.why, !why.isEmpty {
                    Text(why).font(.caption).foregroundStyle(DS.Palette.text3)
                }
            }
            Spacer()
            Text("\(item.minutes) 分").font(.caption).foregroundStyle(DS.Palette.brass)
            if let id = item.id, !id.isEmpty {
                Menu {
                    Button(id == pinned ? "取消优先" : "优先安排") { pinned = id == pinned ? "" : id; makePlan() }
                    Button("本次移出") {
                        omitted.insert(id); if pinned == id { pinned = "" }
                        makePlan()
                    }
                } label: { Image(systemName: "ellipsis").frame(width: 31,height: 25) }
                .accessibilityLabel("调整" + item.name)
            }
        }
    }

    private func applyPlan(_ plan: StudioPlan) {
        makePlan()
        guard let updated = preview, updated.items == plan.items else {
            studio.notice = "任务或可用时间有变化，请核对新顺序。"; return
        }
        if revising {
            studio.replan(updated.items, store: store)
            revising = false
            return
        }
        do {
            let config: [String: Any] = ["mode": "evening", "name": "晚自习", "budget": budget,
                                         "steps": try StudyRuntime.shared.json(updated.items)]
            if studio.start(config, store: store, preferences: prefs), updated.items.first?.kind != "wait" {
                begin()
            }
        } catch { studio.notice = error.localizedDescription }
    }

    private func begin() {
        studio.play(store)
        guard let s = studio.active, s.running else { return }
        if s.step.kind == "geo" { destination = .geo(nil,nil,true) }
        if s.step.kind == "review" { destination = .mistakes }
    }

    private func live(_ s: StudioSession) -> some View {
        let t = studio.task(store).map { store.timer(for: $0.id) }
        let ms = t.map { s.phase == "linked" ? max(s.bank,$0.elapsedMs(now: now) - s.base) : 0 } ?? s.elapsed(now)
        let running = s.running || t?.isRunning == true
        return VStack(spacing: DS.Spacing.md) {
            DSCard(padding: DS.Layout.gutter) {
                VStack(alignment: .leading, spacing: DS.Spacing.md) {
                    HStack {
                        Text(running ? "进行中" : s.phase == "ready" ? "待开始" : s.phase == "due" ? "到点" : "已暂停")
                            .font(.caption.bold()).foregroundStyle(DS.Palette.brass)
                        Spacer()
                        toggleSound
                    }
                    Text(liveTitle(s)).font(.title3.bold()).lineLimit(3)
                    Text(mainClock(s,ms: ms))
                        .font(.system(size: 59, weight: .light, design: .rounded).monospacedDigit())
                        .foregroundStyle(s.isDrill && s.current(now) >= s.target * 1000 ? DS.Palette.brass : DS.Palette.text1)
                        .minimumScaleFactor(0.65).lineLimit(1)
                        .accessibilityLabel("当前用时 " + mainClock(s,ms: ms))
                    meters(s,ms: ms)
                    if let q = s.question { question(q, session:s) }
                    if s.isDrill && !s.revealed && !s.feedback && s.splits.count < s.numbers.count {
                        TextField("卡点、页码或知识点", text: $point).textFieldStyle(.roundedBorder)
                    }
                    controls(s, running: running, timer:t)
                }
            }
            if !s.isDrill { queue(s) }
            if !s.splits.isEmpty {
                DSCard(padding: DS.Layout.gutter) {
                    StudioSplitList(record:s, prior: studio.snapshot.records.first { $0.id == s.prior })
                }
            }
        }
    }

    private func liveTitle(_ s: StudioSession) -> String {
        if s.isDrill { return s.number.map { s.name + " · 第 \($0) 题" } ?? "本组打点完成" }
        return s.step.name
    }
    private func mainClock(_ s: StudioSession, ms:Int) -> String {
        if s.isDrill { return StudioSession.time(s.number == nil ? ms : s.current(now)) }
        return StudioSession.time(s.step.minutes > 0 ? max(0, s.cap - ms) + 999 : ms)
    }
    private func bar(_ title: String, _ value: String, _ fraction: Double, _ color: Color) -> some View {
        VStack(spacing: DS.Spacing.tight) {
            HStack {
                Text(title)
                Spacer()
                Text(value).monospacedDigit()
            }.font(.caption).foregroundStyle(DS.Palette.text2)
            ProgressView(value: min(1,max(0,fraction))).tint(color)
        }
    }
    @ViewBuilder private func meters(_ s: StudioSession, ms: Int) -> some View {
        if s.isDrill {
            let current = s.current(now)
            let diff = s.target * 1000 - current
            bar("本题目标 \(s.target) 秒", (diff < 0 ? "超 " : "余 ") + StudioSession.time(abs(diff)),
                Double(current)/Double(s.target*1000),DS.Palette.success)
            bar("已打点 \(s.splits.count) / \(s.numbers.count) 题", "累计 " + StudioSession.time(ms),
                Double(s.splits.count)/Double(max(1,s.numbers.count)),DS.Palette.brass)
            if s.feedback || s.revealed {
                Text("看解析时已停表").font(.footnote).foregroundStyle(DS.Palette.text3)
            } else if let p = studio.pace(s, now: now) {
                Text("\(p.hint) · 余下每题约 \(p.next) 秒").font(.footnote).foregroundStyle(DS.Palette.text3)
            }
        } else {
            let elapsed = s.totalMs + (["work","task","geo","review"].contains(s.step.kind) ? ms : 0)
            let goal = s.steps.filter { ["work","task","geo","review"].contains($0.kind) }.reduce(0) { $0 + $1.minutes } * 60000
            let fraction = s.step.minutes > 0 ? Double(ms) / Double(s.cap) : Double(ms % 3600000) / 3600000
            bar("第 \(s.index+1) / \(s.steps.count) 段", s.step.minutes > 0 ? "已用 " + StudioSession.time(ms) : "每小时一格", fraction, DS.Palette.success)
            if goal > 0 {
                bar("有效专注 " + StudioSession.time(elapsed),"预计 " + StudioSession.time(goal),Double(elapsed)/Double(goal),DS.Palette.brass)
            }
            if s.deadline > 0 {
                Text(time(StudioSession.date(s.deadline)) + " 前收尾").font(.footnote).foregroundStyle(DS.Palette.text3)
            }
        }
    }

    @ViewBuilder private func question(_ q: StudioQuestion, session s: StudioSession) -> some View {
        let result = s.feedback ? s.splits.last : nil
        HStack {
            Text(q.knowledge.isEmpty ? q.subject : q.knowledge).font(.caption.weight(.medium))
            Spacer()
            if let topic = q.topic, StudyStudioStore.layers.indices.contains(topic) {
                Button("看地图 · " + StudyStudioStore.layers[topic]) {
                    if !s.feedback { studio.act("assist", store: store) }
                    destination = .geo(topic, q.atlasKey.flatMap { Int($0.suffix(1)) }, false)
                }.buttonStyle(LSButtonStyle(kind: .ghost, compact: true))
            }
        }
        Text(q.stem).font(.body).fixedSize(horizontal:false,vertical:true)
        if q.type == "single" {
            ForEach(q.options) { option in
                Button { chosen = option.k } label: {
                    HStack(alignment: .top) {
                        Text(option.k).bold()
                        Text(option.v).multilineTextAlignment(.leading)
                        Spacer()
                        if s.feedback && option.k == q.answer { Image(systemName:"checkmark").foregroundStyle(DS.Palette.success) }
                    }
                    .padding(DS.Spacing.control)
                    .background((result?.choice ?? chosen) == option.k ? DS.Palette.accentSoft : DS.Palette.card3)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain).disabled(!s.running)
            }
        }
        if s.feedback || s.revealed {
            if let result {
                Text((result.mark == "ok" ? "答对" : result.label) + " · \(result.seconds) 秒" + (result.assisted ? " · 看过提示" : ""))
                    .font(.headline).foregroundStyle(result.mark == "ok" ? DS.Palette.success : DS.Palette.warning)
            }
            Text("参考答案　" + q.answer).font(.subheadline.bold()).foregroundStyle(DS.Palette.brass)
            if !q.analysis.isEmpty { Text(q.analysis).font(.subheadline).foregroundStyle(DS.Palette.text2) }
            if s.revealed {
                HStack {
                    Button("自评正确") { mark("ok") }.buttonStyle(LSButtonStyle())
                    Button("自评错误") { mark("wrong") }.buttonStyle(LSButtonStyle(kind:.ghost))
                }
            } else if s.splits.count < s.numbers.count {
                Button("下一题") { begin() }.buttonStyle(LSButtonStyle())
            }
        } else if s.running {
            if q.type == "single" {
                Button("确认答案") { mark("ok") }.buttonStyle(LSButtonStyle()).disabled(chosen.isEmpty)
            } else {
                Button("查看参考答案") { studio.act("reveal", store: store) }.buttonStyle(LSButtonStyle())
            }
        }
    }

    private func mark(_ kind: String) {
        studio.act("mark", ["mark": kind, "note": point, "choice": chosen], store: store)
    }

    @ViewBuilder private func controls(_ s: StudioSession, running: Bool, timer: TaskTimer?) -> some View {
        let remote = timer?.isRunning == true && timer?.timerDevice == "windows"
        if remote {
            Text("请先在电脑暂停计时并同步。").font(.footnote)
        } else {
            if s.isDrill && !s.feedback && !s.revealed && s.splits.count < s.numbers.count {
                HStack {
                    if s.questions.isEmpty { Button("做完打点") { mark("ok") }.buttonStyle(LSButtonStyle()) }
                    Button("卡住") { mark("stuck") }.buttonStyle(LSButtonStyle(kind:.ghost))
                    Button("跳过") { mark("skip") }.buttonStyle(LSButtonStyle(kind:.ghost))
                }
            }
            HStack {
                if running {
                    Button("暂停") { studio.pause(store) }.buttonStyle(LSButtonStyle(kind: .ghost))
                } else if s.phase != "due" && !s.feedback && !s.revealed {
                    Button(s.phase == "ready" ? "开始这段" : "继续") { begin() }.buttonStyle(LSButtonStyle())
                }
                if s.mode == "free" {
                    if s.step.minutes == 0 && running {
                        Button("分段") { mark("ok") }.buttonStyle(LSButtonStyle(kind:.ghost))
                    } else if s.step.minutes > 0 && s.phase != "ready" && s.extra < 3_600_000 {
                        Button("加 5 分") { studio.act("extend", store:store) }.buttonStyle(LSButtonStyle(kind:.ghost))
                    }
                }
                if s.isDrill && s.questions.isEmpty && !s.splits.isEmpty {
                    Button("撤销") { studio.act("undo", store: store) }.buttonStyle(LSButtonStyle(kind:.ghost))
                }
                Button(s.isDrill ? "结束复盘" : "结束") {
                    if s.index+1 < s.steps.count { confirmEnd = true } else { studio.advance(store, end:true) }
                }.buttonStyle(LSButtonStyle(kind: s.phase == "due" ? .primary : .ghost))
            }
            if !s.isDrill {
                HStack {
                    if s.phase == "linked", let timer, ["paused","running"].contains(timer.status) {
                        Button("完成任务") { completing = s }.buttonStyle(LSButtonStyle())
                    }
                    if s.index + 1 < s.steps.count {
                        Button(s.step.kind == "break" ? "跳过休息" : s.phase == "ready" ? "跳过此段" : "下一段") {
                            studio.advance(store)
                        }.buttonStyle(LSButtonStyle(kind: .ghost))
                    }
                }
                HStack {
                    TextField("记下次从哪里继续", text:$remark).textFieldStyle(.roundedBorder)
                    Button("记断点") { studio.saveNote(remark, store:store) }.buttonStyle(LSButtonStyle(kind:.ghost,compact:true))
                }
            }
            HStack {
                if s.isPlan {
                    Button("按余时重排") { revising = true; pinned = ""; makePlan() }
                        .buttonStyle(LSButtonStyle(kind: .ghost, compact:true)).disabled(running)
                }
                if s.step.subject == "地理" && s.question == nil {
                    Button("地理地图") { destination = .geo(nil,nil,s.step.kind == "geo") }
                        .buttonStyle(LSButtonStyle(kind:.ghost,compact:true))
                }
                Button("错题本") { destination = .mistakes }.buttonStyle(LSButtonStyle(kind:.ghost,compact:true))
            }
        }
    }

    private func queue(_ s: StudioSession) -> some View {
        DSCard(padding: DS.Layout.gutter) {
            VStack(alignment: .leading, spacing: DS.Spacing.md) {
                Text("本次安排").font(.headline)
                ForEach(Array(s.steps.enumerated()), id:\.offset) { i, b in
                    HStack {
                        Text("\(i+1)").font(.caption.monospacedDigit())
                        Text(b.name).font(.subheadline)
                        Spacer()
                        Text(b.minutes > 0 ? "\(b.minutes) 分" : "正计时").font(.caption)
                    }.foregroundStyle(s.index == i ? DS.Palette.brass : i < s.index ? DS.Palette.text3 : DS.Palette.text1)
                    if s.index == i, let why = b.why {
                        Text(why).font(.caption).foregroundStyle(DS.Palette.text3)
                    }
                }
            }
        }
    }
}

struct StudioPreset {
    var mode: String
    var subject: String?
    var topic: Int?
    var minutes: Int?
    var count: Int?
    var seconds: Int?
    var style: String?
    var light: Bool = false
}
