import SwiftUI

struct StudyDurationAdvice {
    let minutes: Int
    let samples: Int
    let period: String
    static let empty = Self(minutes: 0, samples: 0, period: "")
}

struct StudyMaterialProgress {
    var book = ""
    var purpose = "练习"
    var questionType = ""
    var questions = 1
    var done = 0
    var remaining = 30
    var covered = false
    var interrupted = false
    static let purposes = ["新学","练习","复习","限时","订正"]
    private func trimmed(_ s: String) -> String { s.trimmingCharacters(in: .whitespacesAndNewlines) }
    var valid: Bool {
        !trimmed(book).isEmpty && !trimmed(questionType).isEmpty &&
        book.utf16.count <= 80 && questionType.utf16.count <= 36 &&
        !(book + questionType).unicodeScalars.contains { CharacterSet.controlCharacters.contains($0) } &&
        Self.purposes.contains(purpose) && (1...1000).contains(questions) && (0..<questions).contains(done) &&
        (1...1440).contains(remaining)
    }
    var profile: [String: Any] {
        ["bookId":trimmed(book), "purpose":purpose, "questionType":trimmed(questionType),
         "questions":questions, "unitsDone":done, "covered":covered, "interrupted":interrupted]
    }
    func input(base: Int) -> [String: Any] {
        var x = profile
        x["questions"] = questions - done
        x["minutes"] = Int(ceil(Double(max(1,min(1440,base))) * Double(questions - done) / Double(max(1,questions))))
        return x
    }
}

extension LocalStore {
    private static func forTask(_ row: [String: Any], _ task: PlanTask) -> Bool {
        row["名称"] as? String == task.name && row["日期"] as? String == task.date &&
            (row["时段"] as? String ?? "") == task.slot
    }

    func materialProgress(for task: PlanTask) -> StudyMaterialProgress {
        let rows = (rawValue(forKey: "计划") as? [String: Any])?["任务"] as? [[String: Any]] ?? []
        let row = rows.first(where: { Self.forTask($0,task) }) ?? [:]
        let p = row["studyMaterialV1"] as? [String: Any] ?? [:]
        let remaining = min(1440,max(1,row["remainingMin"] as? Int ?? task.plannedMinutes ?? 30))
        let additional = max(0,timer(for: task.id).elapsedMs - max(0,row["remainingAtMs"] as? Int ?? 0))
        return StudyMaterialProgress(book: p["bookId"] as? String ?? "", purpose: p["purpose"] as? String ?? "练习",
            questionType: p["questionType"] as? String ?? "", questions: p["questions"] as? Int ?? row["questions"] as? Int ?? 1,
            done: p["unitsDone"] as? Int ?? 0, remaining: max(1, remaining - additional / 60_000),
            covered: p["covered"] as? Bool ?? false, interrupted: p["interrupted"] as? Bool ?? false)
    }

    func materialSamples() -> [[String: Any]] {
        let records = rawValue(forKey: "完成记录") as? [[String: Any]] ?? []
        return Array(records.reversed().lazy.filter {
            ["已完成","done","completed"].contains($0["status"] as? String ?? "") && $0["from"] as? String != "school-v1"
        }.compactMap { $0["studySampleV1"] as? [String: Any] }.prefix(500).reversed())
    }

    static func completedSample(task: PlanTask, root: [String: Any], elapsedMs: Int) -> [String: Any]? {
        guard (60000...86_400_000).contains(elapsedMs),
              let plan = root["计划"] as? [String: Any], let tasks = plan["任务"] as? [[String: Any]],
              let row = tasks.first(where: { forTask($0,task) }),
              var p = row["studyMaterialV1"] as? [String: Any],
              p["covered"] as? Bool == true, p["interrupted"] as? Bool != true,
              let timers = root["任务计时"] as? [String: Any], let timer = timers[task.id] as? [String: Any],
              let hour = timer["studyHour"] as? Int, (0...23).contains(hour) else { return nil }
        p["hour"] = hour
        p["completed"] = true
        p["estimated"] = false
        p["netMinutes"] = (Double(elapsedMs) / 600).rounded() / 100
        return p
    }

    func saveMaterial(_ progress: StudyMaterialProgress, task: PlanTask, owner: String, version: Int) throws {
        let t = timer(for: task.id)
        guard progress.valid, !t.isRunning, ["paused","todo"].contains(t.status) else { throw StudyChangeError.invalid }
        try commitStudyEdit(owner: owner, version: version, keys: ["计划"]) { data in
            guard var plan = data["计划"] as? [String: Any], var rows = plan["任务"] as? [[String: Any]] else {
                throw StudyChangeError.invalid
            }
            let hits = rows.indices.filter { Self.forTask(rows[$0],task) }
            guard hits.count == 1, let i = hits.first, rows[i]["completed"] as? Bool != true else { throw StudyChangeError.invalid }
            var p = progress.profile
            if progress.done > 0 && t.elapsedMs == 0 { p["covered"] = false }
            rows[i]["studyMaterialV1"] = p
            rows[i]["remainingMin"] = progress.remaining
            rows[i]["remainingAtMs"] = t.elapsedMs
            plan["任务"] = rows
            data["计划"] = plan
        }
    }
}

struct MaterialProgressSheet: View {
    @EnvironmentObject private var store: LocalStore
    @Environment(\.dismiss) private var dismiss
    let task: PlanTask
    @State private var p = StudyMaterialProgress()
    @State private var samples: [[String: Any]] = []
    @State private var owner = ""
    @State private var version = -1
    @State private var note = ""

    var body: some View {
        NavigationStack {
            Form {
                Section(task.name) {
                    TextField("教辅名称与版次",text:$p.book)
                    let names = Array(Set(samples.compactMap { $0["bookId"] as? String })).sorted()
                    if !names.isEmpty {
                        Menu("从历史教辅中选择") {
                            ForEach(names, id: \.self) { text in Button(text) { p.book = text } }
                        }
                    }
                    Picker("用途", selection:$p.purpose) {
                        ForEach(StudyMaterialProgress.purposes, id: \.self) { v in Text(v).tag(v) }
                    }
                    TextField("题型或单位，如选择题、页",text:$p.questionType)
                    number("总量", $p.questions)
                    number("累计已做", $p.done)
                    number("预计还需（分）", $p.remaining)
                }.listRowBackground(DS.Palette.card)
                Section("个人用时") {
                    if p.valid {
                        let a = QuickWeekEngine.advice(p.input(base:task.plannedMinutes ?? 30), samples:samples)
                        if a.samples > 0 {
                            Text("匹配 \(a.samples) 次完整计时，剩余约 \(a.minutes) 分钟。")
                            if a.samples < 5 { Text("记录还少，优先参考你的预估。").font(.footnote) }
                            if !a.period.isEmpty { Text("相同题型在\(a.period)每题用时较短。").font(.footnote) }
                            Button("采用建议") { p.remaining = a.minutes }
                        } else { Text("暂无相同教辅、用途和题型的完整计时。").font(.footnote) }
                    } else { Text("填写教辅、题型与剩余量，全部做完请返回计时器点完成。").font(.footnote) }
                    Toggle("计时覆盖全部题目",isOn:$p.covered)
                    Toggle("有打断或漏计，排除本次样本",isOn:$p.interrupted)
                    Text("更新剩余量不会完成任务，已开始的分段保留原时段。").font(.footnote)
                }.listRowBackground(DS.Palette.card)
                if !note.isEmpty { Text(note).foregroundStyle(DS.Palette.brass) }
            }
            .scrollDismissesKeyboard(.interactively)
            .scrollContentBackground(.hidden).background(DS.Palette.canvas)
            .navigationTitle("教辅与进度").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存进度") {
                        do {
                            try store.saveMaterial(p, task:task, owner:owner, version:version)
                            GlobalToastCenter.shared.show("已保存进度，任务保留。")
                            dismiss()
                        } catch { note = error.localizedDescription }
                    }.disabled(!p.valid || owner.isEmpty)
                }
            }
        }
        .onAppear {
            guard version == -1 else { return }
            owner = store.spaceID; version = store.dataVersion
            samples = store.materialSamples(); p = store.materialProgress(for:task)
        }
        .onChange(of: store.spaceID) { _, _ in dismiss() }
    }

    private func number(_ label: String, _ binding: Binding<Int>) -> some View {
        HStack {
            Text(label)
            Spacer()
            TextField(label,value:binding,format:.number)
                .keyboardType(.numberPad).multilineTextAlignment(.trailing).frame(width:95)
        }
    }
}
