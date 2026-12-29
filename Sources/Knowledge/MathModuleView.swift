import SwiftUI

struct StudyTopic: Identifiable, Decodable, Sendable {
    struct Block: Decodable, Sendable {
        let title: String
        let body: String
        var hidesAnswer: Bool { ["答案","解析","解法","参考解","提示"].contains(where: { title.contains($0) }) }
    }
    let id, group, subject, chapter, title, summary: String
    let sections: [Block]
    let related: [String]

    static func readBundle() throws -> [StudyTopic] {
        guard let url = Bundle.main.url(forResource: "catalog", withExtension: "json", subdirectory: "StudyFlow")
        else { throw CocoaError(.fileNoSuchFile) }
        let rows = try JSONDecoder().decode([StudyTopic].self, from: Data(contentsOf:url))
        guard !rows.isEmpty, Set(rows.map(\.id)).count == rows.count else { throw CocoaError(.fileReadCorruptFile) }
        return rows
    }

    func matches(_ terms: [String]) -> Bool {
        if terms.isEmpty { return true }
        let headline = [title,subject,chapter,summary].joined(separator:" ")
        return terms.allSatisfy { t in
            headline.localizedCaseInsensitiveContains(t) ||
                sections.contains { $0.title.localizedCaseInsensitiveContains(t) || $0.body.localizedCaseInsensitiveContains(t) }
        }
    }
}

struct KnowledgeLibrary: View {
    @EnvironmentObject private var store: LocalStore
    @State private var scope: String
    @State private var subject: String
    @State private var query = ""
    @State private var terms = [String]()
    @State private var rows = [StudyTopic]()
    @State private var failed = false
    @State private var reload = 0
    @State private var recent = ""
    @State private var saved = Set<String>()
    @State private var limit = 24
    private let groups = ["全部","知识网格","数学专题","提高专区","已收藏"]

    init(group: String = "全部", subject: String = "全科") {
        _scope = State(initialValue:group)
        _subject = State(initialValue:subject)
    }

    private var account: String { "study.topics.1." + store.spaceFileToken }
    private var subjects: [String] {
        ["全科"] + ["数学","物理","英语","化学","地理","语文","生物","历史","政治"].filter { name in
            rows.contains { $0.subject == name }
        }
    }
    private var scan: [StudyTopic] {
        rows.filter { item in
            (scope == "全部" || scope == item.group || (scope == "已收藏" && saved.contains(item.id))) &&
            (subject == "全科" || item.subject == subject) && item.matches(terms)
        }
    }

    var body: some View {
        let results = scan
        LSPage(no:"02A", en:"KNOWLEDGE", title:"知识与专题",
               subtitle:"查一个考点，先独立做题，再展开解析。",
               sideTop:"\(results.count) / \(rows.count)", sideBottom:"OFFLINE") {
            if failed {
                Text("本地资料未能读取。请重试，若仍失败请检查安装包。")
                Button("重新读取") { reload += 1 }
            } else if rows.isEmpty {
                ProgressView("正在读取本地资料")
            } else {
                if let old = rows.first(where:{ $0.id == recent }), query.isEmpty, scope == "全部", subject == "全科" {
                    topicLink(old, prefix:"继续上次")
                }
                DSCard(padding:DS.Spacing.md) {
                    VStack(alignment:.leading,spacing:DS.Spacing.control) {
                        HStack {
                            Image(systemName:"magnifyingglass").foregroundStyle(DS.Palette.accent)
                            TextField("考点、单元或关键词",text:$query).submitLabel(.search)
                            if !query.isEmpty { Button("清空") { query = "" } }
                        }.frame(minHeight:36)
                        filters(groups, selection:$scope)
                        if scope != "数学专题" { filters(subjects, selection:$subject) }
                    }
                }
                if results.isEmpty {
                    Text(scope == "已收藏" ? "还没有符合条件的收藏。" : "本地目录没有匹配内容。")
                    Button("看全部资料") { query = ""; scope = "全部"; subject = "全科" }
                } else {
                    LazyVStack(spacing:0) {
                        ForEach(results.prefix(limit)) { item in
                            topicLink(item,prefix:item.group)
                            Divider()
                        }
                        if results.count > limit {
                            Button("再看 \(min(24,results.count-limit)) 项") { limit += 24 }.padding()
                        }
                    }
                }
                NavigationLink { KnowledgeGridPage() } label: {
                    Label("查看同步的考点掌握记录",systemImage:"chart.bar.xaxis")
                }.padding(.vertical,DS.Spacing.tight)
            }
        }
        .task(id:reload) {
            failed = false
            do {
                let found = try await Task.detached(priority:.userInitiated) { try StudyTopic.readBundle() }.value
                if !Task.isCancelled { rows = found }
            } catch { failed = true }
        }
        .task(id:query) {
            if !query.isEmpty { try? await Task.sleep(nanoseconds:180_000_000) }
            guard !Task.isCancelled else { return }
            limit = 24
            terms = String(query.prefix(80)).split(whereSeparator:\.isWhitespace).map(String.init)
        }
        .onChange(of:scope) { _, value in if value == "数学专题" { subject = "全科" }; limit = 24 }
        .onChange(of:subject) { _, _ in limit = 24 }
        .onAppear { restore() }
        .onChange(of:store.spaceID) { _, _ in query = ""; restore() }
    }

    private func restore() {
        recent = UserDefaults.standard.string(forKey:account+".last") ?? ""
        saved = Set(UserDefaults.standard.stringArray(forKey:account+".pins") ?? [])
    }

    private func filters(_ values: [String], selection: Binding<String>) -> some View {
        ScrollView(.horizontal,showsIndicators:false) {
            HStack(spacing:DS.Spacing.tight) {
                ForEach(values,id:\.self) { value in
                    let on = selection.wrappedValue == value
                    Button(value) { selection.wrappedValue = value }
                        .font(.subheadline.weight(.medium))
                        .padding(.horizontal,DS.Spacing.control).frame(minHeight:38)
                        .foregroundStyle(on ? DS.Palette.accent : DS.Palette.text2)
                        .overlay(Rectangle().stroke(on ? DS.Palette.accent : DS.Palette.separator))
                        .accessibilityAddTraits(on ? .isSelected : [])
                }
            }.padding(1)
        }
    }

    private func topicLink(_ item: StudyTopic, prefix: String) -> some View {
        NavigationLink {
            NativeTopicPage(item:item,rows:rows,account:account)
        } label: {
            HStack {
                VStack(alignment:.leading,spacing:DS.Spacing.tight) {
                    Text([prefix,item.subject,item.chapter].filter{ !$0.isEmpty }.joined(separator:"  /  "))
                        .font(.caption).foregroundStyle(DS.Palette.text3).lineLimit(2)
                    Text(item.title).font(.headline).foregroundStyle(DS.Palette.text1).multilineTextAlignment(.leading)
                }
                Spacer()
                if saved.contains(item.id) { Image(systemName:"bookmark.fill").foregroundStyle(DS.Palette.accent) }
                Image(systemName:"chevron.right").foregroundStyle(DS.Palette.text3)
            }.padding(.vertical,DS.Spacing.md).contentShape(Rectangle())
        }.buttonStyle(.plain)
    }
}