import SwiftUI

struct MemoPage: View {
    @EnvironmentObject private var store: LocalStore
    @ObservedObject private var privacy = PrivacyLockManager.shared

    var body: some View {
        ZStack {
            MemoList().id(store.spaceID)
                .opacity(privacy.enabled && privacy.shieldVisible ? 0 : 1)
                .accessibilityHidden(privacy.enabled && privacy.shieldVisible)
            if privacy.enabled && privacy.shieldVisible { PrivacyShieldView() }
        }
        .privacySensitive(privacy.enabled)
        .navigationTitle("备忘录")
    }
}

private struct MemoList: View {
    @EnvironmentObject private var store: LocalStore
    @EnvironmentObject private var sync: SyncEngine
    @StateObject private var memos = MemoStore.shared
    @State private var folder = "全部"
    @State private var query = ""
    @State private var editing: StudyMemo?
    @State private var showInbox = false

    private var visible: [StudyMemo] {
        memos.book.list.filter { note in
            let matches = folder == "已归档" ? note.archived : !note.archived && (folder == "全部" || note.folder == folder)
            return matches && (query.isEmpty || (note.subject + note.text).localizedCaseInsensitiveContains(query))
        }.sorted { a,b in a.pinned == b.pinned ? a.modified > b.modified : a.pinned }
    }

    var body: some View {
        List {
            Section {
                Picker("分类",selection:$folder) {
                    ForEach(["全部"] + StudyMemo.folders + ["已归档"],id:\.self) { Text($0) }
                }
                HStack {
                    Button("闪电收件箱",systemImage:"tray") { showInbox = true }
                    Spacer()
                    Button(memos.busy ? "同步中…" : "加密同步",systemImage:"arrow.triangle.2.circlepath") {
                        Task { await memos.sync(store,with:sync) }
                    }.disabled(memos.busy || !memos.ready)
                }.buttonStyle(.borderless)
                if !memos.status.isEmpty { Text(memos.status).font(.footnote).foregroundStyle(.secondary) }
            }
            Section {
                if visible.isEmpty { Text(query.isEmpty ? "还没有备忘" : "没有匹配内容").foregroundStyle(.secondary) }
                ForEach(visible) { n in
                    Button { editing = n } label: {
                        VStack(alignment:.leading,spacing:DS.Spacing.tight) {
                            HStack {
                                if n.pinned { Image(systemName:"pin.fill").foregroundStyle(DS.Palette.brass) }
                                Text(n.title).font(.headline).strikethrough(n.done).lineLimit(2)
                                Spacer()
                                if n.done { Image(systemName:"checkmark.circle.fill") }
                            }
                            HStack {
                                Text(n.folder)
                                Text(n.subject)
                                Spacer()
                                Text(Date(timeIntervalSince1970:Double(n.modified)/1000),style:.date)
                            }.font(.caption).foregroundStyle(.secondary)
                        }
                    }.buttonStyle(.plain).disabled(memos.busy)
                }
            }
        }
        .searchable(text:$query,prompt:"正文或学科")
        .toolbar {
            ToolbarItem(placement:.primaryAction) {
                Button("新建",systemImage:"square.and.pencil") {
                    var draft = StudyMemo()
                    if StudyMemo.folders.contains(folder) { draft.folder = folder }
                    editing = draft
                }.disabled(!memos.ready || memos.busy)
            }
        }
        .onAppear { memos.activate(store) }
        .sheet(item:$editing) { item in
            NavigationStack { MemoEditor(model:memos,note:item,owner:store.spaceID) }
                .environmentObject(store).studyToneColorScheme()
        }
        .sheet(isPresented:$showInbox) {
            LightningInboxV3Sheet().environmentObject(store).environmentObject(sync).studyToneColorScheme()
        }
    }
}

private struct MemoEditor: View {
    @EnvironmentObject private var store: LocalStore
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var phase
    @ObservedObject private var privacy = PrivacyLockManager.shared
    @ObservedObject var model: MemoStore
    @State var note: StudyMemo
    let owner: String
    @State private var preview = false
    @State private var start = Date().addingTimeInterval(1800)
    @State private var level = 0
    @State private var feedback = ""
    @State private var discard = false

    private var changed: Bool {
        if let old = model.book.list.first(where: { $0.id == note.id }) { return old != note }
        return !note.text.isEmpty
    }

    @ViewBuilder private var rendered: some View {
        let rows = note.text.components(separatedBy:"\n")
        ForEach(rows.indices,id:\.self) { i in
            let line = rows[i]
            if line.lowercased().hasPrefix("- [x] ") || line.hasPrefix("- [ ] ") {
                Button {
                    var lines = rows
                    lines[i] = (line.hasPrefix("- [ ] ") ? "- [x] " : "- [ ] ") + String(line.dropFirst(6))
                    note.text = lines.joined(separator:"\n")
                } label: {
                    Label(String(line.dropFirst(6)),systemImage:line.hasPrefix("- [ ] ") ? "circle" : "checkmark.circle.fill")
                }.buttonStyle(.borderless)
            } else if line.hasPrefix("# ") || line.hasPrefix("## ") {
                Text(String(line.drop(while: { $0 == "#" }))).font(.headline)
            } else {
                Text((try? AttributedString(markdown:line)) ?? AttributedString(line))
                    .environment(\.openURL,OpenURLAction { _ in .discarded })
            }
        }
    }

    var body: some View {
        Group {
            if privacy.enabled && privacy.shieldVisible { PrivacyShieldView() }
            else {
                Form {
                    Section {
                        if preview { rendered }
                        else {
                            TextEditor(text:$note.text).frame(minHeight:160)
                            Button("添加清单项",systemImage:"checklist") {
                                note.text += (note.text.isEmpty || note.text.hasSuffix("\n") ? "" : "\n") + "- [ ] "
                            }
                        }
                        Button(preview ? "继续编辑" : "预览") { preview.toggle() }
                        if note.text.utf16.count > 12000 { Text("超出长度，请分两条保存。").foregroundStyle(.red) }
                    }
                    Section {
                        Picker("分类",selection:$note.folder) {
                            ForEach(StudyMemo.folders,id:\.self) { Text($0) }
                        }
                        Picker("学科",selection:$note.subject) {
                            ForEach(StudyMemo.subjects,id:\.self) { Text($0.isEmpty ? "无学科" : $0).tag($0) }
                        }
                        Toggle("置顶",isOn:$note.pinned)
                        Toggle("完成",isOn:$note.done)
                        Toggle("归档",isOn:$note.archived)
                    }
                    Section {
                        Button("转为今日任务",action:plan)
                        Button("归入作文素材") { note.folder = "作文素材"; if save() { feedback = "已归入作文素材" } }
                        DatePicker("日程",selection:$start,in:Date()...)
                        Picker("提醒",selection:$level) {
                            Text("仅日程").tag(0)
                            Text("准点 L2").tag(2)
                            Text("准点 L3").tag(3)
                        }.pickerStyle(.segmented)
                        Button("写入日历",action:schedule)
                        if !feedback.isEmpty { Text(feedback).font(.footnote).foregroundStyle(.secondary) }
                    }
                }
            }
        }
        .navigationTitle("备忘")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement:.cancellationAction) { Button("关闭") { if changed { discard = true } else { dismiss() } } }
            ToolbarItem(placement:.confirmationAction) { Button("保存") { if save() { dismiss() } } }
        }
        .interactiveDismissDisabled(changed)
        .confirmationDialog("放弃未保存的修改？",isPresented:$discard) {
            Button("放弃修改",role:.destructive) { dismiss() }
        }
        .privacySensitive(privacy.enabled)
        .onChange(of:store.spaceID) { _,_ in dismiss() }
        .onChange(of:phase) { _,value in if value == .background && changed { _ = save() } }
    }

    private func save() -> Bool {
        guard owner == store.spaceID else { return false }
        if !changed && note.valid { return true }
        guard let saved = model.save(note,in:store) else { feedback = model.status; return false }
        note = saved
        return true
    }

    private func plan() {
        guard save() else { return }
        if store.todayTasks().contains(where: { $0.name == note.title && $0.slot == "晚上" }) {
            feedback = "今天晚上已有这项任务。"
            return
        }
        let ok = store.addTask(date:TaskDate.taskKey(for:Date()),slot:"晚上",name:note.title,type:"计划",
                               subject:note.subject,minutes:25,reminderEnabled:false)
        feedback = ok ? "已加入今天晚上 · 25 分钟" : "写入失败，请检查今日计划。"
    }

    private func schedule() {
        guard save(), start > Date() else { if start <= Date() { feedback = "请选择未来的时间。" }; return }
        var events = CalendarData.load(store)
        let existing = events.firstIndex { $0.title == note.title && abs($0.start.timeIntervalSince(start)) < 60 }
        if existing != nil { feedback = "该时段已有同名日程。"; return }
        var entry = CalendarEvent.make(title:note.title,kind:.task,subject:note.subject,start:start,end:nil,
                                       allDay:false,remind:[])
        entry.memoLevel = level
        events.append(entry)
        guard CalendarData.save(events,to:store) else { feedback = "日程写入失败，请先检查日历。"; return }
        if level > 0 { MemoAlarms.refresh(store,request:true) }
        feedback = level > 0 ? "已记入日历，提醒遵循系统权限与免打扰设置。" : "已记入日历"
    }
}
