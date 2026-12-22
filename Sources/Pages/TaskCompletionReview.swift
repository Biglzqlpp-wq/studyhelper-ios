import SwiftUI
import PhotosUI
import UIKit

private enum CompletionTags {
    static let aiDirections = ["思路提示", "步骤拆解", "错因讲解", "批改核对", "作文润色", "单词助记"]
}

struct CompletionChoices: View {
    let choose: (Bool?) -> Void
    var body: some View {
        Button("独立完成") { choose(false) }
        Button("用了 AI 辅助") { choose(true) }
        Button("暂不标注") { choose(nil) }
        Button("取消",role:.cancel) {}
    }
}

@MainActor
extension LocalStore {
    func completionHistory(rollingMonth:Bool = false) -> CompletionHistory {
        CompletionHistory(rawValue(forKey:"完成记录") as? [[String:Any]] ?? [],owner:spaceFileToken,now:Date(),rollingMonth:rollingMonth)
    }

    func editCompletion(_ item: CompletionHistory.Entry, mode: Bool?, directions:Set<String> = []) throws {
        guard item.owner == spaceFileToken else { throw StudyChangeError.stale }
        try commitStudyEdit(owner:spaceID,version:dataVersion,keys:["完成记录"]) { data in
            guard var rows = data["完成记录"] as? [[String:Any]], item.matches(rows) else { throw StudyChangeError.stale }
            CompletionHistory.set(mode, in:&rows[item.id])
            if mode == true { rows[item.id]["aiDirections"]=CompletionTags.aiDirections.filter { directions.contains($0) } }
            else { rows[item.id].removeValue(forKey:"aiDirections") }
            data["完成记录"] = rows
        }
    }

    func planIndependentReview(_ item: CompletionHistory.Entry) throws {
        guard item.owner == spaceFileToken, item.assisted == true, let source = item.review, !source.isEmpty,
              let records = rawValue(forKey:"完成记录") as? [[String:Any]], item.matches(records) else { throw StudyChangeError.stale }
        let now = Date(), hour = Calendar.current.component(.hour,from:Date())
        let slot = hour < 12 ? "上午" : hour < 18 ? "下午" : "晚上"
        var name = item.title.trimmingCharacters(in:.whitespacesAndNewlines)
        let prefix = "独立复练 · "
        while name.hasPrefix(prefix) { name.removeFirst(prefix.count) }
        guard !name.isEmpty, !name.contains("|"), name.rangeOfCharacter(from:.controlCharacters) == nil else { throw StudyChangeError.invalid }
        while name.utf16.count > 98 { name.removeLast() }
        name = prefix + name
        guard !allTasks().contains(where:{ $0.matchesDay(now) && $0.slot == slot && $0.name == name }) else { throw StudyChangeError.invalid }
        let uid = TaskIdentityHelper.makeUUID()
        let date = TaskDate.taskKey(for:now)
        try commitStudyEdit(owner:spaceID,version:dataVersion,keys:["计划"]) { data in
            guard var plan = data["计划"] as? [String:Any], var rows = plan["任务"] as? [[String:Any]],
                  !rows.contains(where:{ ($0["independentReviewOf"] as? String) == source }) else { throw StudyChangeError.invalid }
            rows.append(["日期":date,"fullDate":TaskDate.dayKey(for:now),"时段":slot,"名称":name,"类型":"独立复练",
                         "保底":"合上解析，独立重做一道题，再核对关键一步。","预计分钟":5,"提醒":false,"id":uid,"taskId":uid,
                         "independentReviewOf":source,"legacyRefs":[date+"|"+slot+"|"+name]])
            plan["任务"] = rows
            data["计划"] = plan
        }
    }
}

struct CompletionReviewPage: View {
    @EnvironmentObject private var store: LocalStore
    @State private var selected: CompletionHistory.Entry?
    @State private var issue = ""
    @State private var previewImage: UIImage? = nil
    @State private var rollingMonth=false
    @State private var editUsedAI: Bool = false
    @State private var editDirs: Set<String> = []

    var body: some View {
        let history = store.completionHistory(rollingMonth:rollingMonth)
        let grouped = Dictionary(grouping:store.allTasks().filter { $0.independentReviewOf != nil },
                                 by: { $0.independentReviewOf ?? "" })
        LSPage(no:"08",en:"REVIEW",title:"完成记录与照片",sideTop:"\(history.recent.count)",sideBottom:"次完成") {
            Picker("查看时段",selection:$rollingMonth) {
                Text("本周").tag(false)
                Text("近 30 天").tag(true)
            }.pickerStyle(.segmented)
            Text(history.summary).font(DS.Typography.body).foregroundStyle(DS.Palette.brass)
            if !issue.isEmpty { Text(issue).font(DS.Typography.small).foregroundStyle(DS.Palette.accent) }
            if history.recent.isEmpty {
                EmptyStateView(icon:"checkmark.square",title:rollingMonth ? "近 30 天没有完成记录" : "本周还没有完成记录",
                               message:rollingMonth ? "完成任务后可以在这里补标或加照片。" : "要给上周的任务补传照片，请选「近 30 天」。")
            }
            ForEach(history.recent) { item in
                row(item, retry:grouped[item.review ?? ""]?.first)
            }
        }
        .sheet(item: $selected) { item in
            NavigationStack {
                Form {
                    if !issue.isEmpty { Text(issue).foregroundStyle(DS.Palette.accent) }
                    Section("完成方式") {
                        Picker("完成方式", selection: $editUsedAI) {
                            Text("独立完成").tag(false)
                            Text("使用了 AI 辅助").tag(true)
                        }
                        .pickerStyle(.segmented)
                    }
                    if editUsedAI {
                        Section("AI 辅助方向（可多选，已选 \(editDirs.count) 项）") {
                            LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], spacing: 8) {
                                ForEach(CompletionTags.aiDirections, id: \.self) { dir in
                                    let on = editDirs.contains(dir)
                                    Button {
                                        if on { editDirs.remove(dir) } else { editDirs.insert(dir) }
                                    } label: {
                                        HStack(spacing: 5) {
                                            Image(systemName: on ? "checkmark.circle.fill" : "circle")
                                                .font(.caption)
                                            Text(dir)
                                                .font(.caption.weight(on ? .bold : .medium))
                                                .lineLimit(1)
                                        }
                                        .foregroundStyle(on ? Color.black : DS.Palette.text1)
                                        .frame(maxWidth: .infinity, minHeight: 36)
                                        .padding(.horizontal, 8)
                                        .background(on ? DS.Palette.brass : DS.Palette.card3)
                                        .overlay(
                                            RoundedRectangle(cornerRadius: 8)
                                                .stroke(on ? DS.Palette.brass : DS.Palette.line, lineWidth: 1)
                                        )
                                        .clipShape(RoundedRectangle(cornerRadius: 8))
                                    }
                                    .buttonStyle(.borderless)
                                }
                            }
                            .padding(.vertical, 4)
                        }
                    }
                    Section {
                        Button("保存标注") {
                            do {
                                try store.editCompletion(item, mode: editUsedAI, directions:editDirs)
                                issue = ""
                                selected = nil
                            } catch { issue = error.localizedDescription }
                        }
                        .bold()
                        Button("设为暂不标注", role: .destructive) {
                            do {
                                try store.editCompletion(item, mode: nil)
                                issue = ""
                                selected = nil
                            } catch { issue = error.localizedDescription }
                        }
                    }
                }
                .navigationTitle("标注「\(item.title)」")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("取消") { selected = nil } }
                }
            }
            .presentationDetents([.medium, .large])
        }
        .onChange(of:store.spaceID) { _,_ in selected=nil; issue=""; previewImage=nil;editDirs=[];rollingMonth=false }
        .sheet(isPresented: Binding(get: { previewImage != nil }, set: { if !$0 { previewImage = nil } })) {
            NavigationStack {
                ZStack {
                    Color.black.ignoresSafeArea()
                    if let img = previewImage {
                        Image(uiImage: img).resizable().scaledToFit().padding(12)
                    }
                }
                .navigationTitle("完成凭证照片")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) { Button("关闭") { previewImage = nil } }
                }
            }
        }
    }

    private func row(_ item: CompletionHistory.Entry, retry: PlanTask?) -> some View {
        DSCard {
            VStack(alignment:.leading,spacing:9) {
                HStack(alignment:.top) {
                    VStack(alignment:.leading,spacing:4) {
                        Text(item.title).font(DS.Typography.body).foregroundStyle(DS.Palette.text1)
                        Text(String(item.at.prefix(16))).font(.caption.monospacedDigit()).foregroundStyle(DS.Palette.text4)
                    }
                    Spacer()
                    Button(item.label) {
                        editUsedAI = (item.assisted == true)
                        editDirs = Set(item.record["aiDirections"] as? [String] ?? [])
                        selected = item
                    }.buttonStyle(LSButtonStyle(kind:.ghost,compact:true))
                }
                let savedDirs = item.record["aiDirections"] as? [String] ?? []
                if item.assisted == true && !savedDirs.isEmpty {
                    Text("AI 辅助方向：\(savedDirs.joined(separator: " · "))")
                        .font(.caption)
                        .foregroundStyle(DS.Palette.accent)
                }
                CompletionPhotoRow(item:CompletionPhotoTarget(item)) { previewImage=$0 }
                    .id(item.owner+"/"+item.recordKey)
                if item.assisted == true {
                    if let retry {
                        if store.status(for:retry.id) == "done" {
                            Text("已完成一次复练").font(DS.Typography.small).foregroundStyle(DS.Palette.brass)
                        } else {
                            NavigationLink { TimerPage(initialTaskID:retry.id) } label: {
                                Label("打开复练计时", systemImage:"timer")
                            }.buttonStyle(LSButtonStyle(kind:.ghost))
                        }
                    } else {
                        Button("加入今日计划 · 5 分钟独立复练") {
                            do { try store.planIndependentReview(item); issue = "" }
                            catch { issue = error.localizedDescription }
                        }.buttonStyle(LSButtonStyle(kind:.ghost))
                    }
                }
            }
        }
    }
}
