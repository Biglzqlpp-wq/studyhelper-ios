import SwiftUI

struct TopicStudyDetail: View {
    let focus: TopicFocus
    var quick = false
    @EnvironmentObject private var store: LocalStore
    @Environment(\.dismiss) private var dismiss
    @State private var answers=[Int]()
    @State private var selected:Int?
    @State private var showing=false
    @State private var owner=""
    @State private var result:TopicTrace?
    @State private var status=""
    @State private var sending=false
    @State private var paper=false
    @State private var started: Date?
    @State private var elapsed=0
    private var item:TopicLabItem { focus.card }

    var body:some View {
        LSPage(no:"02",en:item.subject,title:item.title,subtitle:focus.reason) {
            if showing {
                quiz
            } else {
                TopicIllustration(card:item)
                DSCard {
                    VStack(alignment:.leading,spacing:DS.Spacing.md) {
                        Text("推导与判断").font(.headline)
                        Text(item.principle).font(.headline.monospacedDigit()).foregroundStyle(DS.Palette.accent)
                        Text(item.why).font(.body).lineSpacing(4)
                        Label(item.trap,systemImage:"exclamationmark.triangle")
                            .font(.subheadline).foregroundStyle(DS.Palette.warning)
                    }
                }
            }
            if !status.isEmpty { Text(status).font(.subheadline).foregroundStyle(DS.Palette.text2) }
            if !showing || result != nil {
                NavigationLink { KnowledgeLibrary(subject:item.subject) } label: {
                    Label("查阅同科目录",systemImage:"books.vertical")
                }
                if item.subject=="地理" { NavigationLink { GeoMapPage() } label: { Label("到地球上找一找",systemImage:"globe") } }
            }
        }
        .safeAreaInset(edge:.bottom,spacing:0) {
            HStack(spacing:DS.Layout.inset) {
                if !showing || result != nil {
                    Button {
                        answers.removeAll();selected=nil;result=nil;showing=true;status="";started=Date()
                    } label: {
                        Label(result == nil ? "开始三题" : "再测一次",systemImage:"play.fill").frame(maxWidth:.infinity)
                    }.buttonStyle(LSButtonStyle())
                } else {
                    Button("返回讲解") { showing=false }.disabled(answers.count == item.questions.count && result == nil)
                }
                Menu {
                    Button("排入今日计划") { status=TopicLab.plan(item,in:store) }
                    Button("组一份同类错题") { paper=true }
                    Button("写入返校 A4") { status=TopicLab.queue(item.subject+" · "+item.title+" · "+item.principle,key:TopicLab.paperKey,in:store) }
                    Button("加入出门清单") { status=TopicLab.queue(item.subject+" · "+item.title+" 复习纸",key:TopicLab.bagKey,in:store) }
                    Button("发送手表速记") {
                        sending=true
                        Task { status=await TopicLab.send(item,in:store);sending=false }
                    }.disabled(sending)
                } label: { Label("带走", systemImage:"square.and.arrow.up").frame(minHeight:44) }
            }.padding(.horizontal,DS.Layout.gutter).padding(.vertical,DS.Spacing.sm).background(DS.Palette.canvas)
        }
        .navigationDestination(isPresented:$paper) { TopicReviewPaper(focus:focus) }
        .onAppear { if owner.isEmpty { owner=store.spaceID;showing=quick;if quick { started=Date() } } }
        .onChange(of:store.spaceID) { _,_ in paper=false;dismiss() }
    }

    @ViewBuilder private var quiz:some View {
        if let result {
            DSCard {
                VStack(alignment:.leading,spacing:DS.Layout.gutter) {
                    HStack {
                        StudyCompletionDial(count:result.right,total:3,caption:"答对").frame(width:88)
                        VStack(alignment:.leading,spacing:DS.Spacing.sm) {
                            Text(result.right==3 ? "明天再独立做一次" : "先看错在哪").font(.headline)
                            Text("本次 \(elapsed) 秒 · 练习估计 \(Int((100*result.known).rounded()))%")
                                .font(.footnote.monospacedDigit())
                        }
                    }
                    Text("同日重复练习不增加掌握度。").font(.caption).foregroundStyle(DS.Palette.text3)
                }
            }
            ForEach(item.questions.indices,id:\.self) { i in
                let q=item.questions[i]
                DSCard {
                    VStack(alignment:.leading,spacing:DS.Spacing.sm) {
                        Label(q.prompt,systemImage:result.incorrect.contains(i) ? "xmark.circle":"checkmark.circle")
                        Text(q.options[q.answer]).font(.headline).foregroundStyle(DS.Palette.accent)
                        Text(q.explain).foregroundStyle(DS.Palette.text2)
                    }
                }
            }
        } else if answers.count < item.questions.count {
            let step=answers.count
            let q=item.questions[step]
            DSCard {
                VStack(alignment:.leading,spacing:DS.Layout.gutter) {
                    Text("第 \(step+1) 题 / 3").font(.subheadline.monospacedDigit())
                    ProgressView(value:Double(step),total:3)
                    Text(q.prompt).font(.title3.bold())
                    ForEach(q.options.indices,id:\.self) { option in
                        Button {
                            guard step==answers.count, selected == nil else {return}
                            selected=option
                            if option==q.answer {DSHaptics.success()}
                        } label: {
                            HStack {
                                Text(q.options[option]).multilineTextAlignment(.leading)
                                    .frame(maxWidth:.infinity,alignment:.leading)
                                if selected != nil && option==q.answer {
                                    Image(systemName:"checkmark.circle.fill").foregroundStyle(DS.Palette.success)
                                } else if selected==option {
                                    Image(systemName:"xmark.circle.fill").foregroundStyle(DS.Palette.danger)
                                }
                            }
                        }.buttonStyle(LSButtonStyle(kind:.ghost)).disabled(selected != nil)
                    }
                    if let value=selected {
                        Text(value==q.answer ? "答对了" : "再看一步 · "+q.options[q.answer]).font(.headline)
                        Text(q.explain).font(.callout).foregroundStyle(DS.Palette.text2)
                        Button {
                            guard step==answers.count, selected==value else {return}
                            answers.append(value)
                            selected=nil
                            if answers.count==item.questions.count {commit()}
                        } label: {
                            Text(step+1 == item.questions.count ? "保存本轮并复盘" : "下一题").frame(maxWidth:.infinity)
                        }.buttonStyle(LSButtonStyle())
                    }
                }
            }.id(step)
        } else {
            Button("重试保存") { commit() }
        }
    }
    private func commit() {
        guard owner==store.spaceID else { return }
        do {
            result=try TopicLab.record(focus,answers:answers,owner:owner,in:store)
            elapsed=Int(Date().timeIntervalSince(started ?? Date()))
            status=""
        } catch { status="没有保存这轮结果，答案已保留，检查存储后重试。" }
    }
}

struct TopicReviewPaper: View {
    let focus:TopicFocus
    @EnvironmentObject private var store:LocalStore
    @Environment(\.dismiss) private var dismiss
    @State private var completed=false
    @State private var rows=[ExamMistakeRecord]()
    @State private var revealed=Set<String>()
    @State private var owner=""
    @State private var status=""
    var body:some View {
        LSPage(no:"02",en:"REVIEW",title:"同类错题",subtitle:focus.card.title) {
            if rows.isEmpty && !completed {
                Text("还没有同考点的文字错题，可以做专题三题，或到错题本找原卷。")
                NavigationLink { TopicStudyDetail(focus:focus,quick:true) } label: { Label("开始速测",systemImage:"pencil") }
            }
            ForEach(rows) { row in
                DSCard {
                    VStack(alignment:.leading,spacing:DS.Spacing.md) {
                        Text(row.stem).font(.body)
                        ForEach(row.options.indices,id:\.self) { index in
                            Text(row.options[index].k+"  "+row.options[index].v)
                        }
                        if revealed.contains(row.id) {
                            Text(row.answer.isEmpty ? "对照原卷核查" : row.answer).font(.headline)
                            Text(row.analysis).font(.subheadline)
                            HStack {
                                Button("仍有疑问") { rate(row,false) }
                                Spacer()
                                Button("独立做对") { rate(row,true) }
                            }
                        } else { Button("核对答案") { revealed.insert(row.id) } }
                    }
                }
            }
            if !status.isEmpty { Text(status) }
        }
        .onAppear {
            if !owner.isEmpty { return }
            owner=store.spaceID
            let item=focus.card
            rows=Array(ExamMistakeStore.records(from:store).filter {
                !$0.mastered && !$0.stem.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty &&
                $0.subject==item.subject && item.matches($0.point+" "+$0.stem)
            }.sorted { $0.nextReview < $1.nextReview }.prefix(5))
        }
        .onChange(of:store.spaceID) { _,_ in rows=[];dismiss() }
    }
    private func rate(_ row:ExamMistakeRecord,_ ok:Bool) {
        guard owner==store.spaceID else { return }
        if ExamMistakeStore.recordReview(id:row.id,correct:ok,in:store) != nil {
            rows.removeAll { $0.id==row.id }
            completed=rows.isEmpty
            status=rows.isEmpty ? "这组已复练完成" : "结果已写回错题本"
        } else { status="错题已变化，请重新组卷。" }
    }
}
