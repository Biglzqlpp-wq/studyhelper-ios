import SwiftUI
import PhotosUI
import UIKit

/// 完成凭证照片本地存储（按账号空间隔离，持久化至 Documents/CompletionProofs）
@MainActor
final class CompletionProofStore: ObservableObject {
    static let shared = CompletionProofStore()
    @Published private(set) var revision: Int = 0

    private func proofURL(space: String, key: String) -> URL {
        let safeSpace = space.replacingOccurrences(of: "/", with: "_")
        let dir = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("CompletionProofs", isDirectory: true)
            .appendingPathComponent(safeSpace, isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let hash = String(abs(key.trimmingCharacters(in: .whitespacesAndNewlines).lowercased().hashValue))
        return dir.appendingPathComponent("proof-\(hash).jpg")
    }

    func image(space: String, key: String) -> UIImage? {
        let u = proofURL(space: space, key: key)
        return UIImage(contentsOfFile: u.path)
    }

    func save(data: Data, space: String, key: String) {
        let finalData: Data
        if let img = UIImage(data: data), let jpg = img.jpegData(compressionQuality: 0.78) {
            finalData = jpg
        } else {
            finalData = data
        }
        try? finalData.write(to: proofURL(space: space, key: key), options: .atomic)
        revision += 1
    }

    static let aiDirections = ["思路提示", "步骤拆解", "错因讲解", "批改核对", "作文润色", "单词助记"]

    private func dirDefaultsKey(space: String, key: String) -> String {
        let h = String(abs(key.trimmingCharacters(in: .whitespacesAndNewlines).lowercased().hashValue))
        return "todayos.completion.aidirs.\(space).\(h)"
    }

    func directions(space: String, key: String) -> [String] {
        UserDefaults.standard.stringArray(forKey: dirDefaultsKey(space: space, key: key)) ?? []
    }

    func setDirections(_ dirs: [String], space: String, key: String) {
        UserDefaults.standard.set(dirs, forKey: dirDefaultsKey(space: space, key: key))
        revision += 1
    }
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
    func completionHistory() -> CompletionHistory {
        CompletionHistory(rawValue(forKey:"完成记录") as? [[String:Any]] ?? [],owner:spaceFileToken,now:Date())
    }

    func editCompletion(_ item: CompletionHistory.Entry, mode: Bool?) throws {
        guard item.owner == spaceFileToken else { throw StudyChangeError.stale }
        try commitStudyEdit(owner:spaceID,version:dataVersion,keys:["完成记录"]) { data in
            guard var rows = data["完成记录"] as? [[String:Any]], item.matches(rows) else { throw StudyChangeError.stale }
            CompletionHistory.set(mode, in:&rows[item.id])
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
    @ObservedObject private var proofs = CompletionProofStore.shared
    @State private var selected: CompletionHistory.Entry?
    @State private var issue = ""
    @State private var uploadingKey: String? = nil
    @State private var pickerItem: PhotosPickerItem? = nil
    @State private var previewImage: UIImage? = nil
    @State private var editUsedAI: Bool = false
    @State private var editDirs: Set<String> = []

    var body: some View {
        let history = store.completionHistory()
        let grouped = Dictionary(grouping:store.allTasks().filter { $0.independentReviewOf != nil },
                                 by: { $0.independentReviewOf ?? "" })
        LSPage(no:"08",en:"REVIEW",title:"本周完成方式",sideTop:"\(history.recent.count)",sideBottom:"次完成") {
            Text(history.summary).font(DS.Typography.body).foregroundStyle(DS.Palette.brass)
            if !issue.isEmpty { Text(issue).font(DS.Typography.small).foregroundStyle(DS.Palette.accent) }
            if history.recent.isEmpty {
                EmptyStateView(icon:"checkmark.square",title:"本周还没有完成记录",
                               message:"任务完成时可选择是否使用 AI，之后也可以来这里补标。")
            }
            ForEach(history.recent) { item in
                row(item, retry:grouped[item.review ?? ""]?.first)
            }
        }
        .sheet(item: $selected) { item in
            NavigationStack {
                Form {
                    Section("是否使用 AI 辅助") {
                        Toggle("本次使用了 AI 辅助", isOn: $editUsedAI)
                    }
                    if editUsedAI {
                        Section("AI 辅助方向（可多选）") {
                            LazyVGrid(columns: [GridItem(.adaptive(minimum: 92), spacing: 8)], spacing: 8) {
                                ForEach(CompletionProofStore.aiDirections, id: \.self) { dir in
                                    let on = editDirs.contains(dir)
                                    Button(dir) {
                                        if on { editDirs.remove(dir) } else { editDirs.insert(dir) }
                                    }
                                    .font(.caption.bold())
                                    .foregroundStyle(on ? .white : DS.Palette.text2)
                                    .frame(maxWidth: .infinity, minHeight: 34)
                                    .background(on ? DS.Palette.accent : DS.Palette.card3)
                                    .clipShape(RoundedRectangle(cornerRadius: 8))
                                    .buttonStyle(.plain)
                                }
                            }
                            .padding(.vertical, 4)
                        }
                    }
                    Section {
                        Button("保存标注") {
                            do {
                                try store.editCompletion(item, mode: editUsedAI)
                                proofs.setDirections(editUsedAI ? Array(editDirs).sorted() : [], space: store.spaceID, key: item.title)
                                issue = ""
                                selected = nil
                            } catch { issue = error.localizedDescription }
                        }
                        .bold()
                        Button("设为暂不标注", role: .destructive) {
                            do {
                                try store.editCompletion(item, mode: nil)
                                proofs.setDirections([], space: store.spaceID, key: item.title)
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
            .presentationDetents([.medium])
        }
        .onChange(of:store.spaceID) { _,_ in selected = nil; issue = "" }
        .photosPicker(isPresented: Binding(get: { uploadingKey != nil }, set: { if !$0 { uploadingKey = nil } }),
                      selection: $pickerItem, matching: .images)
        .onChange(of: pickerItem) { _, picked in
            guard let picked, let key = uploadingKey else { return }
            Task {
                if let data = try? await picked.loadTransferable(type: Data.self) {
                    proofs.save(data: data, space: store.spaceID, key: key)
                }
                pickerItem = nil
                uploadingKey = nil
            }
        }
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
                        editDirs = Set(proofs.directions(space: store.spaceID, key: item.title))
                        selected = item
                    }.buttonStyle(LSButtonStyle(kind:.ghost,compact:true))
                }
                let savedDirs = proofs.directions(space: store.spaceID, key: item.title)
                if item.assisted == true && !savedDirs.isEmpty {
                    Text("AI 辅助方向：\(savedDirs.joined(separator: " · "))")
                        .font(.caption)
                        .foregroundStyle(DS.Palette.accent)
                }
                HStack(spacing: 10) {
                    if let img = proofs.image(space: store.spaceID, key: item.title) {
                        Button {
                            previewImage = img
                        } label: {
                            HStack(spacing: 6) {
                                Image(uiImage: img).resizable().scaledToFill().frame(width: 34, height: 34).clipShape(RoundedRectangle(cornerRadius: 6))
                                Text("查看完成照片").font(.caption.bold()).foregroundStyle(DS.Palette.brass)
                            }
                        }
                        .buttonStyle(.plain)
                    }
                    Button {
                        uploadingKey = item.title
                    } label: {
                        Label(proofs.image(space: store.spaceID, key: item.title) == nil ? "上传完成照片" : "更换照片", systemImage: "camera.fill")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(DS.Palette.text2)
                    }
                    .buttonStyle(.plain)
                }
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
