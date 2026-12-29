import SwiftUI

@MainActor
struct SchoolCheckInView: View {
    @EnvironmentObject private var store: LocalStore
    @Environment(\.dismiss) private var dismiss
    @State private var items = [SchoolItem]()
    @State private var day = Date()
    @State private var loadedDay = Date()
    @State private var version = 0
    @State private var owner = ""
    @State private var mode = SchoolMode.done
    @State private var codes = ""
    @State private var note = ""
    @State private var confirm = false
    @State private var undoConfirm = false
    @State private var changeDate = false
    @State private var title = ""
    @State private var week = false
    @State private var compact = false
    @State private var blanks = 4
    @State private var receipt: LocalStore.StudyEditReceipt?
    @State private var behavior = ""
    @State private var openPlan = false
    @FocusState private var typing: Bool
    private var selected: [SchoolItem] { items.filter { $0.selected && !$0.disabled } }
    private var iso: String { TaskDate.dayKey(for: day) }
    private var sum: Int { selected.reduce(0) { $0 + max(0, min(1441, $1.count(mode))) } }
    private var valid: Bool {
        !selected.isEmpty && selected.count <= 100 && sum <= 1440 &&
        selected.allSatisfy { !$0.name.isEmpty && (mode == .done || (1...1440).contains($0.count(mode))) } &&
        iso <= TaskDate.dayKey(for: Date()) && store.spaceID == owner && store.dataVersion == version
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: DS.Spacing.lg) {
                    DatePicker("学习日期", selection: $day, displayedComponents: .date)
                    Picker("统计方式", selection: $mode) {
                        ForEach(SchoolMode.allCases, id: \.self) { m in Text(m.title).tag(m) }
                    }.pickerStyle(.segmented)
                    Text(mode == .done ? "保留已有计时，不补估算分钟。" :
                            mode == .merge ? "只填新增分钟，合并统计不改变原计时。" : "只填新增分钟，与普通专注分开。")
                        .font(.footnote).foregroundStyle(DS.Palette.text2)
                    printControls
                    HStack {
                        TextField("输入纸上编号，多个用空格分开", text: $codes).focused($typing).submitLabel(.done).onSubmit { match() }
                        Button("匹配") { match() }
                    }.padding(DS.Spacing.control).background(DS.Palette.card)
                    HStack {
                        Text("当天计划").font(.headline)
                        Spacer()
                        Button("全选 / 取消") {
                            let all = items.filter { !$0.disabled && $0.task != nil }.allSatisfy(\.selected)
                            for i in items.indices where !items[i].disabled && items[i].task != nil { items[i].selected = !all }
                        }.font(.subheadline)
                    }
                    if items.isEmpty { Text("当天还没有计划，可以直接补一项。").font(.footnote) }
                    ForEach($items) { $item in row($item) }
                    Button("＋ 补一项计划外内容") { items.append(SchoolItem(task: nil, selected: true)) }
                    history
                    if store.dataVersion != version {
                        Text("计划已变化。重新读取会清除当前选择。").font(.footnote)
                        Button("重新读取") { reload() }
                    }
                    if !note.isEmpty { Text(note).font(.callout).foregroundStyle(DS.Palette.brass) }
                    if let receipt {
                        Button("撤销刚才记录") { undoConfirm = true }
                            .disabled(receipt.version != store.dataVersion || !selected.isEmpty)
                    }
                    if !behavior.isEmpty {
                        Text(behavior).font(.footnote).foregroundStyle(DS.Palette.text2)
                        Button("查看剩余安排") { openPlan = true }
                    }
                }.padding(DS.Spacing.lg)
            }
            .scrollDismissesKeyboard(.interactively)
            .safeAreaInset(edge: .bottom) {
                HStack {
                    Text("已选 \(selected.count) 项" + (mode == .done ? "" : " · \(sum) 分钟")).font(.subheadline)
                    Spacer()
                    Button("核对并记入") { typing = false; confirm = true }.buttonStyle(PocketActionStyle()).disabled(!valid)
                }.padding(.horizontal, DS.Layout.gutter).padding(.vertical, DS.Spacing.control).background(DS.Palette.card)
            }
            .navigationTitle("在校完成")
            .navigationBarTitleDisplayMode(.inline)
            .background(DS.Palette.canvas.ignoresSafeArea())
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("关闭") { dismiss() } } }
            .navigationDestination(isPresented: $openPlan) {
                PocketWeekView(minutes: LocalPlannerV3Store.shared.budgetMinutes, light: false)
            }
        }
        .tint(DS.Palette.brass)
        .onAppear { owner = store.spaceID; reload() }
        .onChange(of: store.spaceID) { _, _ in dismiss() }
        .onChange(of: day) { _, next in
            if !Calendar.current.isDate(next, inSameDayAs: loadedDay) {
                if selected.isEmpty { reload() } else { changeDate = true }
            }
        }
        .confirmationDialog("切换日期会清除未保存的选择", isPresented: $changeDate, titleVisibility: .visible) {
            Button("切换日期") { reload() }
            Button("取消", role: .cancel) { day = loadedDay }
        }
        .confirmationDialog("确认 \(iso) 的 \(selected.count) 项，\(mode.title)？", isPresented: $confirm, titleVisibility: .visible) {
            Button("确认记入") { commit() }
            Button("取消", role: .cancel) {}
        } message: { Text(selected.prefix(8).map(\.name).joined(separator: "、")) }
        .confirmationDialog("撤销刚才录入的一批任务？", isPresented: $undoConfirm, titleVisibility: .visible) {
            Button("恢复原记录") {
                guard let receipt else { return }
                do {
                    try store.undoStudyEdit(receipt)
                    self.receipt = nil; reload(); note = "已撤销，原计时已保留。"
                } catch { note = error.localizedDescription }
            }
            Button("取消", role: .cancel) {}
        }
    }

    private func row(_ binding: Binding<SchoolItem>) -> some View {
        let item = binding.wrappedValue
        return VStack(alignment: .leading, spacing: DS.Spacing.control) {
            if let task = item.task {
                Toggle(isOn: binding.selected) {
                    VStack(alignment: .leading, spacing: DS.Spacing.xs) {
                        Text(SchoolCode.make(iso,task) + "　" + task.name).font(.subheadline.weight(.semibold))
                        Text(item.disabled ? "已完成、计时中或存在同名冲突" : "\(task.slot) · 已计时 \(store.timer(for: task.id).elapsedMs / 60_000) 分钟")
                            .foregroundStyle(DS.Palette.text3).font(.caption)
                    }
                }.disabled(item.disabled)
            } else {
                HStack {
                    TextField("计划外任务名称", text: binding.title)
                    Button("移除") { items.removeAll { $0.id == item.id } }.font(.caption)
                }
            }
            if item.selected {
                if mode != .done { TextField("校内新增分钟", text: binding.minutes).keyboardType(.numberPad) }
                TextField("教辅或资料（选填）", text: binding.material)
                TextField("试卷名称或卷号（选填）", text: binding.paper)
            }
        }
        .padding(DS.Spacing.md).background(DS.Palette.card)
    }

    private var history: some View {
        let summary = store.schoolSummary(on: day)
        return DisclosureGroup(summary.label) {
            ForEach(summary.rows.indices, id: \.self) { i in
                Text(summary.rows[i]).font(.footnote).frame(maxWidth: .infinity, alignment: .leading).padding(.top, DS.Spacing.xs)
            }
        }
    }

    private var printControls: some View {
        DisclosureGroup("纸质清单与打印") {
            VStack(alignment: .leading, spacing: DS.Spacing.control) {
                TextField("清单标题（选填）", text: $title)
                Toggle("整周清单", isOn: $week)
                Picker("尺寸", selection: $compact) { Text("A4").tag(false); Text("A5").tag(true) }.pickerStyle(.segmented)
                Stepper("留白 \(blanks) 行", value: $blanks, in: 0...20)
                Button("打印或预览 PDF") {
                    let rows = store.allTasks().filter { !["running","done","stopped"].contains(store.status(for: $0.id)) }
                    let doc = StudyPrintBuilder.schoolChecklist(rows, on: day, weekly: week, compact: compact, title: title, blanks: blanks)
                    guard let data = StudyPrintService.pdfData(from: doc, compact: compact),
                          let file = StudyPrintService.writeTemporary(data, title: doc.title) else {
                        note = "无法生成清单，请检查可用空间。"; return
                    }
                    StudyPrintService.print(url: file, jobName: doc.title)
                }
            }.padding(.top, DS.Spacing.control)
        }
    }

    private func reload() {
        items = store.schoolItems(on: day)
        loadedDay = day
        version = store.dataVersion
        codes = ""; note = ""; behavior = ""
    }
    private func match() {
        typing = false
        let tokens = codes.components(separatedBy: CharacterSet(charactersIn: ",，;；、").union(.whitespacesAndNewlines)).filter { !$0.isEmpty }
        var errors = [String]()
        for code in Set(tokens) {
            let matches = items.indices.filter { i in items[i].task.map { SchoolCode.make(iso,$0) == code } ?? false }
            if matches.count == 1, let index = matches.first, !items[index].disabled { items[index].selected = true }
            else { errors.append(code) }
        }
        note = !errors.isEmpty ? "请核对未匹配或重复编号 " + errors.joined(separator: "、") : "请核对勾选内容。"
    }
    private func commit() {
        guard valid else { note = "输入或计划已变化，请重新核对。"; return }
        do {
            receipt = try store.checkIn(selected, on: day, mode: mode, owner: owner, version: version)
            reload()
            note = "已保存。继续编辑或关闭前可撤销本次记录。"
            let value = QuickWeekEngine.run(store: store, minutes: LocalPlannerV3Store.shared.budgetMinutes,
                                           light: false, options: .read(store.spaceFileToken))
            if let first = value?.week.days.first?.plan.first { behavior = "下一项 · \(first.name) \(first.minutes) 分钟" }
            else { behavior = "暂无下一项安排。" }
        } catch { note = error.localizedDescription }
    }
}
