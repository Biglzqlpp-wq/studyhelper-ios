import SwiftUI
import Combine

struct StudioSplitList: View {
    let record: StudioSession
    let prior: StudioSession?
    var save: ((Int) -> Void)? = nil
    var open: ((StudioDestination) -> Void)? = nil
    var body: some View {
        VStack(alignment: .leading, spacing: DS.Spacing.md) {
            ForEach(Array(record.splits.indices.reversed()), id: \.self) { i in
                let x = record.splits[i]
                VStack(alignment: .leading, spacing: DS.Spacing.tight) {
                    HStack {
                        Text("第 \(x.number) \(record.isDrill ? "题" : "段") · \(x.label)").font(.subheadline.bold())
                            .foregroundStyle(x.mark == "ok" ? DS.Palette.text1 : DS.Palette.warning)
                        Spacer()
                        Text(StudioSession.time(x.seconds * 1000)).font(.headline.monospacedDigit()).foregroundStyle(DS.Palette.brass)
                    }
                    if record.isDrill && x.seconds > record.target {
                        Text("超时 \(x.seconds - record.target) 秒").font(.caption).foregroundStyle(DS.Palette.warning)
                    }
                    if let old = prior?.splits.first(where: { $0.number == x.number }) {
                        let diff = x.seconds - old.seconds
                        Text(diff == 0 ? "与上次相同" : "比上次\(diff < 0 ? "快" : "多") \(abs(diff)) 秒")
                            .font(.caption).foregroundStyle(DS.Palette.text2)
                    }
                    if x.assisted { Text("看过提示").font(.caption).foregroundStyle(DS.Palette.text3) }
                    if !x.note.isEmpty { Text(x.note).font(.footnote) }
                    if save != nil, record.questions.indices.contains(i) { question(record.questions[i], result:x) }
                    if record.isDrill, let save {
                        Button(x.saved ? "已入错题本" : "记错题") { save(i) }
                            .buttonStyle(LSButtonStyle(kind:.ghost, compact:true)).disabled(x.saved)
                    }
                }
                if i != 0 { Divider() }
            }
        }
    }
    private func question(_ q: StudioQuestion, result: StudioSplit) -> some View {
        DisclosureGroup("看原题") {
            VStack(alignment:.leading, spacing:DS.Spacing.sm) {
                Text(q.stem)
                ForEach(q.options) { x in
                    Text(x.k + "　" + x.v)
                        .foregroundStyle(x.k == q.answer ? DS.Palette.success : DS.Palette.text2)
                }
                if !result.choice.isEmpty { Text("我的答案　" + result.choice) }
                Text("参考答案　" + q.answer)
                if !q.analysis.isEmpty { Text(q.analysis).foregroundStyle(DS.Palette.text2) }
                if let topic = q.topic {
                    Button("回到地图") { open?(.geo(topic, q.atlasKey.flatMap { Int($0.suffix(1)) }, false)) }
                        .buttonStyle(LSButtonStyle(kind:.ghost))
                }
            }.padding(.vertical,DS.Spacing.sm)
        }.tint(DS.Palette.brass).font(.footnote)
    }
}

struct StudioReviewPage: View {
    let recordID: String
    @EnvironmentObject private var store: LocalStore
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var studio = StudyStudioStore.shared
    @State private var selected: Int?
    @State private var reason = ""
    @State private var route: StudioDestination?
    @State private var errorText = ""

    var body: some View {
        NavigationStack {
            ScrollView {
                if let s = studio.recent(store).first(where: { $0.id == recordID }) {
                    VStack(alignment: .leading,spacing:DS.Spacing.lg) {
                        Text(s.name).font(.title2.bold())
                        HStack {
                            Text("有效专注").font(.subheadline)
                            Spacer()
                            Text(StudioSession.time(s.totalMs)).font(.title2.monospacedDigit()).foregroundStyle(DS.Palette.brass)
                        }
                        if !s.note.isEmpty { Text("断点　" + s.note).font(.footnote) }
                        if s.isDrill {
                            if let slow = s.splits.max(by: { $0.seconds < $1.seconds }) {
                                Text("已打点 \(s.splits.count) 题 · 最慢第 \(slow.number) 题，用时 \(slow.seconds) 秒")
                                    .font(.footnote).foregroundStyle(DS.Palette.text2)
                            }
                            if !s.needReview.isEmpty {
                                Button("复做重点题 · \(s.needReview.count)") { again(s, retry:true) }
                                    .buttonStyle(LSButtonStyle())
                            }
                        } else {
                            ForEach(s.blocks,id:\.index) { item in
                                HStack {
                                    Text(item.name).font(.subheadline)
                                    Spacer()
                                    Text(StudioSession.time(item.ms)).font(.subheadline.monospacedDigit())
                                }
                            }
                        }
                        HStack {
                            if !s.isPlan {
                                Button(s.isDrill ? "重做整组" : "再来一轮") { again(s,retry:false) }
                                    .buttonStyle(LSButtonStyle(kind:.ghost))
                            }
                            Button("周报") { route = .week }.buttonStyle(LSButtonStyle(kind:.ghost))
                            Button("错题本") { route = .mistakes }.buttonStyle(LSButtonStyle(kind:.ghost))
                        }
                        if !errorText.isEmpty { Text(errorText).font(.footnote).foregroundStyle(DS.Palette.warning) }
                        if !s.splits.isEmpty {
                            DSCard(padding:DS.Layout.gutter) {
                                StudioSplitList(record:s,prior:studio.snapshot.records.first { $0.id == s.prior },
                                                save: { i in reason = s.splits[i].note; selected = i },
                                                open: { route = $0 })
                            }
                        }
                    }.padding(DS.Spacing.lg)
                }
            }
            .background(DS.Palette.canvas.ignoresSafeArea())
            .navigationTitle("计时复盘").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement:.confirmationAction) { Button("关闭") { dismiss() } } }
            .sheet(item:$route) { StudioSheet(target: $0) }
            .alert("加入错题本", isPresented:Binding(get: { selected != nil }, set: { if !$0 { selected = nil } }),
                   presenting:selected) { index in
                TextField("知识点或卡在哪里",text:$reason)
                Button("保存") {
                    studio.saveMistake(sessionID:recordID,index:index,note:reason,store:store)
                    errorText = studio.notice
                }
                Button("取消",role:.cancel) {}
            } message: { _ in Text("会保留科目、题号和用时，明天提醒复习。") }
        }
    }

    private func again(_ s: StudioSession,retry:Bool) {
        if studio.repeatSession(s,retry:retry,store:store) {
            if studio.presentedCount > 0 { dismiss() }
            else { route = .timer(s.mode) }
        } else { errorText = studio.notice }
    }
}

struct StudioMiniTimer: View {
    @EnvironmentObject private var store: LocalStore
    @Environment(\.scenePhase) private var phase
    @ObservedObject private var studio = StudyStudioStore.shared
    @ObservedObject private var focus = FocusSessionEngine.shared
    @State private var now = Date()
    @State private var presenting = false
    @State private var compact = false
    @State private var trailing = true
    @State private var runningID: String?
    private let ticker = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    var body: some View {
        Group {
            if studio.presentedCount == 0 && !presenting && studio.scope == store.spaceFileToken,
               let text = current {
                HStack(spacing:DS.Spacing.control) {
                    Button { presenting = true } label: {
                        VStack(alignment:.leading,spacing:1) {
                            if !compact { Text(text.title).font(.caption2).lineLimit(1).frame(maxWidth:144,alignment:.leading) }
                            Text(text.clock).font(.headline.monospacedDigit()).foregroundStyle(DS.Palette.brass)
                        }
                    }.buttonStyle(.plain)
                    if !compact, let s = studio.active, s.running || s.phase == "linked" && runningID != nil {
                        Button { studio.pause(store) } label: { Image(systemName:"pause.fill").frame(width:30,height:36) }
                            .accessibilityLabel("暂停")
                    }
                    Button { compact.toggle() } label: {
                        Image(systemName:compact ? "chevron.up" : "chevron.down").font(.caption).frame(width:23,height:36)
                    }.accessibilityLabel(compact ? "展开计时" : "收起计时")
                }
                .padding(.horizontal,DS.Spacing.control).padding(.vertical,DS.Spacing.xs)
                .background(DS.Palette.card, in: CutCornerShape(cut: 9))
                .overlay(CutCornerShape(cut: 9).stroke(DS.Palette.brass.opacity(0.55)))
                .shadow(color: .black.opacity(0.15), radius: 6, y: 3)
                .foregroundStyle(DS.Palette.text1)
                .simultaneousGesture(DragGesture(minimumDistance:25).onEnded { x in
                    trailing = x.translation.width > 0
                })
                .padding(.horizontal,DS.Spacing.md).padding(.bottom,86)
            } else { Color.clear.frame(width:0,height:0).allowsHitTesting(false) }
        }
        .frame(maxWidth:.infinity,alignment:trailing ? .trailing : .leading)
        .onAppear { activate() }
        .onChange(of: store.spaceID) { _, _ in presenting = false; activate() }
        .onChange(of: store.dataVersion) { _, _ in findTask() }
        .onChange(of: phase) { _, p in if p == .active { activate() } }
        .onReceive(ticker) { date in
            guard phase == .active else { return }
            if let snap = focus.snapshot, let end = snap.endAt, date >= end { focus.reconcile(store:store) }
            if studio.active != nil || runningID != nil {
                now = date
                studio.tick(store,now:date)
            }
        }
        .sheet(isPresented:$presenting) { StudioSheet(target:.timer(studio.active?.mode ?? "task")) }
    }
    private var current: (title:String,clock:String)? {
        if let s = studio.active {
            if s.phase == "linked", let id = s.step.id {
                return (s.step.name,StudioSession.time(store.timer(for:id).elapsedMs(now:now)))
            }
            let time = s.isDrill ? s.current(now) : s.step.minutes > 0 ? s.cap - s.elapsed(now) + 999 : s.elapsed(now)
            let title = s.number.map { s.subject + " · 第 \($0) 题" } ?? s.step.name
            return (title,StudioSession.time(time))
        }
        if let id = runningID, let task = store.allTasks().first(where:{ $0.id == id }) {
            return (task.name,StudioSession.time(store.timer(for:id).elapsedMs(now:now)))
        }
        return nil
    }
    private func findTask() { runningID = store.allTasks().first(where: { store.timer(for:$0.id).isRunning })?.id }
    private func activate() {
        studio.activate(store)
        focus.activateSpace(store.spaceID)
        focus.reconcile(store:store)
        studio.tick(store, now:Date())
        findTask()
    }
}
