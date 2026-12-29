import SwiftUI

struct NativeTopicPage: View {
    let item: StudyTopic
    let rows: [StudyTopic]
    let account: String
    @EnvironmentObject private var store: LocalStore
    @ObservedObject private var studio = StudyStudioStore.shared
    @Environment(\.dismiss) private var dismiss
    @State private var saved = false
    @State private var openAdd = false
    @State private var openTimer = false
    @State private var matchCount: Int?
    @State private var note = ""
    @State private var expanded = Set<Int>()

    private var practiceTitle: String { item.subject + " · " + item.title }
    private var related: [StudyTopic] {
        item.related.compactMap { id in rows.first { $0.id == id && id != item.id } }
    }
    private var personalKey: String { "study.topics.1." + store.spaceFileToken }

    var body: some View {
        LSPage(no:"02A",en:"STUDY",title:item.title,
               subtitle:[item.subject,item.chapter,item.group].filter{ !$0.isEmpty }.joined(separator:"  /  "),
               sideTop:"\(item.sections.count) 节",sideBottom:"OFFLINE") {
            if !item.summary.isEmpty { Text(item.summary).textSelection(.enabled).lineSpacing(5) }
            practiceRow
            ForEach(item.sections.indices,id:\.self) { i in
                block(i)
            }
            if !related.isEmpty {
                LSSection(index:"↗",title:"关联考点",trailing:"LINKS")
                ForEach(related) { peer in
                    NavigationLink {
                        NativeTopicPage(item:peer,rows:rows,account:account)
                    } label: {
                        HStack {
                            Text(peer.group).font(.caption).foregroundStyle(DS.Palette.text3)
                            Text(peer.title).multilineTextAlignment(.leading)
                            Spacer()
                            Image(systemName:"chevron.right")
                        }.frame(minHeight:44)
                    }
                }
            }
        }
        .onAppear {
            guard personalKey == account else { dismiss(); return }
            UserDefaults.standard.set(item.id,forKey:account+".last")
            saved = (UserDefaults.standard.stringArray(forKey:account+".pins") ?? []).contains(item.id)
        }
        .task(id:item.id) {
            guard personalKey == account else { return }
            do {
                let set = try StudySchedule.select(store:store,subject:item.subject,topic:nil,count:3,focus:item.title)
                matchCount = set.questions.count
            } catch { note = error.localizedDescription }
        }
        .onChange(of:store.spaceID) { _,_ in dismiss() }
        .sheet(isPresented:$openAdd) {
            AddTaskSheet(defaultDate:TaskDate.taskKey(for:Date()),taskTitle:practiceTitle)
        }
        .navigationDestination(isPresented:$openTimer) { TimerPage(initialMode:"drill") }
    }

    private var practiceRow: some View {
        DSCard(padding:DS.Spacing.md) {
            VStack(alignment:.leading,spacing:DS.Spacing.control) {
                if let n = matchCount {
                    if n > 0 {
                        GuideSentence(before:"同科题库可",link:"限时练 \(n) 题",after:"，优先复做刚错的题。") {
                            guard personalKey == account else { return }
                            if studio.active != nil { note = "有一轮计时未结束，先回计时器继续。"; return }
                            if studio.bank(subject:item.subject,count:n,name:practiceTitle,focus:item.title,store:store) {
                                openTimer = true
                            } else { note = studio.notice }
                        }
                    } else {
                        Text("本地题库暂无直接匹配的题，可以用纸质教辅逐题计时。")
                            .font(.subheadline).foregroundStyle(DS.Palette.text2)
                    }
                }
                if !note.isEmpty { Text(note).font(.footnote).foregroundStyle(DS.Palette.accent) }
                HStack {
                    NavigationLink {
                        TimerPage(initialMode:"drill",preset:StudioPreset(mode:"drill",subject:item.subject,count:3))
                    } label: { Text(studio.active == nil ? "纸笔计时" : "继续计时") }
                    Spacer()
                    Button("加入计划") { openAdd = true }
                    Spacer()
                    Button(saved ? "取消收藏" : "收藏") {
                        guard account == personalKey else { return }
                        var ids = Set(UserDefaults.standard.stringArray(forKey:account+".pins") ?? [])
                        if saved { ids.remove(item.id) } else { ids.insert(item.id) }
                        UserDefaults.standard.set(Array(ids),forKey:account+".pins")
                        saved.toggle()
                    }
                }.font(.subheadline).frame(minHeight:40)
                if item.subject == "地理" {
                    NavigationLink { GeoMapPage() } label: { Label("对照地图和剖面",systemImage:"globe.asia.australia") }
                }
            }
        }
    }

    private func block(_ i: Int) -> some View {
        let content = item.sections[i]
        let hidden = content.hidesAnswer && !expanded.contains(i)
        return DSCard(padding:DS.Layout.gutter) {
            VStack(alignment:.leading,spacing:DS.Spacing.control) {
                if content.hidesAnswer {
                    Button {
                        if hidden { expanded.insert(i) } else { expanded.remove(i) }
                    } label: {
                        HStack {
                            Text(content.title).multilineTextAlignment(.leading)
                            Spacer()
                            Image(systemName:hidden ? "chevron.down" : "chevron.up")
                        }.frame(minHeight:38)
                    }
                } else if !content.title.isEmpty {
                    Text(content.title).font(.headline).foregroundStyle(DS.Palette.accent)
                }
                if !hidden && !content.body.isEmpty {
                    Text(content.body).frame(maxWidth:.infinity,alignment:.leading)
                        .font(.body).lineSpacing(6).textSelection(.enabled).fixedSize(horizontal:false,vertical:true)
                }
            }
        }
    }
}