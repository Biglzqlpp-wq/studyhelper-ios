import SwiftUI

struct TopicStudyHome: View {
    @EnvironmentObject private var store: LocalStore
    @Environment(\.isStudyTabActive) private var active
    @State private var items:[TopicFocus] = []
    @State private var subject = ""
    @State private var failed = false
    @State private var more = false
    @State private var selection:TopicFocus?
    @State private var keyword=""
    private var filtered:[TopicFocus] {
        let search=keyword.trimmingCharacters(in:.whitespacesAndNewlines)
        if subject.isEmpty && search.isEmpty {return Array(items.prefix(3))}
        return items.filter { row in
            let c=row.card
            guard subject.isEmpty || c.subject==subject else {return false}
            return search.isEmpty || ([c.subject,c.title,c.principle]+c.terms).contains { $0.localizedCaseInsensitiveContains(search) }
        }
    }
    private var identity:String { active ? "\(store.spaceID)·\(store.dataVersion)" : "" }

    var body:some View {
        LSPage(no:"02",en:"STUDY",title:"学习",subtitle:"先选一科，做三题找出今天最值得补的地方。",back:false) {
            let results=filtered
            if !items.isEmpty {
                if let lead = results.first {
                Button { selection=lead } label: {
                    DSCard {
                        VStack(alignment:.leading,spacing:DS.Spacing.md) {
                            HStack {
                                Label(lead.card.subject,systemImage:"book.closed.fill")
                                    .font(.subheadline.bold()).foregroundStyle(DS.Palette.accent)
                                Spacer()
                                Text(lead.state).font(.caption.weight(.semibold))
                            }
                            Text(lead.card.title).font(.title2.bold())
                            TopicIllustration(card:lead.card,interactive:false)
                            HStack {
                                Text(lead.reason).font(.footnote).foregroundStyle(DS.Palette.text2)
                                Spacer()
                                Label("图解与速测",systemImage:"arrow.right.circle.fill")
                                    .font(.subheadline.bold()).foregroundStyle(DS.Palette.accent)
                            }
                        }
                    }
                }.buttonStyle(.plain).multilineTextAlignment(.leading)
                }
                heatmap
                ForEach(Array(results.dropFirst())) { focus in
                    Button { selection=focus } label: {
                        HStack(spacing:DS.Spacing.md) {
                            VStack(alignment:.leading,spacing:DS.Spacing.xs) {
                                Text(focus.card.title).font(.headline)
                                Text(focus.card.subject+" · "+focus.reason).font(.caption).foregroundStyle(DS.Palette.text3)
                            }
                            Spacer(minLength:4)
                            Text(focus.state).font(.caption).foregroundStyle(DS.Palette.accent)
                            Image(systemName:"chevron.right").font(.caption)
                        }.frame(minHeight:48).contentShape(Rectangle())
                    }.buttonStyle(.plain).multilineTextAlignment(.leading)
                }
                if results.isEmpty {
                    ContentUnavailableView("没有匹配的专题",systemImage:"text.magnifyingglass",
                    description:Text("换个关键词，或取消学科筛选。"))
                }
            } else if failed {
                Text("专题包未读到，可从下面的知识目录进入。")
            } else { ProgressView() }
            DisclosureGroup("全部学科与工具",isExpanded:$more) {
                StudySectionLibrary()
            }.font(.headline)
        }
        .navigationDestination(item:$selection) { value in TopicStudyDetail(focus:value) }
        .task(id:identity) {
            guard active else { return }
            let owner = store.spaceID
            if !items.isEmpty { do {try await Task.sleep(for:.milliseconds(120))} catch {return} }
            let cards = await Task.detached(priority:.userInitiated) { TopicLibrary.all }.value
            guard !Task.isCancelled, owner==store.spaceID else { return }
            items = TopicLab.prepare(store,cards:cards)
            failed = items.isEmpty
        }
        .onChange(of:store.spaceID) { _,_ in selection=nil;items=[];subject="";keyword="" }
    }

    private var heatmap:some View {
        DSCard {
            VStack(alignment:.leading,spacing:DS.Spacing.md) {
                HStack {
                    Text("六科掌握度").font(.headline)
                    Spacer()
                    if !subject.isEmpty || !keyword.isEmpty { Button("先补三项") { subject="";keyword="" }.font(.subheadline) }
                }
                HStack(spacing:DS.Spacing.sm) {
                    Image(systemName:"magnifyingglass").foregroundStyle(DS.Palette.text3)
                    TextField("搜考点、题型或公式",text:$keyword).submitLabel(.search)
                    if !keyword.isEmpty {
                        Button {keyword=""} label: { Image(systemName:"xmark.circle.fill") }
                            .accessibilityLabel("清除搜索")
                    }
                }.padding(DS.Layout.inset).background(DS.Palette.card3,in:RoundedRectangle(cornerRadius:DS.Layout.inset,style:.continuous))
                LazyVGrid(columns:[GridItem(.adaptive(minimum:115),spacing:DS.Layout.gutter)],spacing:DS.Spacing.sm) {
                    ForEach(TopicDecision.subjects,id:\.self) { name in
                        let subset=items.filter { $0.card.subject==name }
                        Button { subject = subject==name ? "" : name } label: {
                            VStack(alignment:.leading,spacing:DS.Spacing.xs) {
                                HStack {
                                    Text(name).font(.subheadline.weight(.medium))
                                    Spacer()
                                    Text("\(subset.filter{$0.trace != nil}.count)/\(subset.count)").monospacedDigit().font(.caption)
                                    if subject==name { Image(systemName:"checkmark").font(.caption) }
                                }
                                HStack(spacing:DS.Spacing.xxs) {
                                    ForEach(subset) { item in
                                        RoundedRectangle(cornerRadius:DS.Layout.marker).fill(heat(item)).frame(height:12)
                                    }
                                }
                            }.frame(minHeight:44).contentShape(Rectangle())
                        }.buttonStyle(.plain).foregroundStyle(subject==name ? DS.Palette.accent : DS.Palette.text1)
                    }
                }
                Text("灰色待测，橙色优先补，蓝色练习中，绿色较稳。").font(.caption).foregroundStyle(DS.Palette.text3)
            }
        }
    }
    private func heat(_ item:TopicFocus)->Color {
        if item.state=="较稳" { return DS.Palette.success }
        if item.state=="待测" { return DS.Palette.text4.opacity(0.22) }
        return item.state=="易错" && item.due==0 ? DS.Palette.accent : DS.Palette.warning
    }
}

struct TopicIllustration: View {
    let card:TopicLabItem
    var interactive=true
    @State private var level=3.0
    @State private var back=false
    @Environment(\.studyUIStyle) private var style

    var body:some View {
        VStack(alignment:.leading,spacing:DS.Layout.inset) {
            let sample=TopicPlot.make(card.id,Int(level))
            if let plot=sample {
                ViewThatFits(in:.horizontal) {
                    HStack { Text(plot.name); Spacer(); reading(plot) }
                    VStack(alignment:.leading,spacing:DS.Spacing.xs) { Text(plot.name); reading(plot) }
                }.font(.subheadline)
                TopicCurve(plot:plot)
                if interactive {
                    Slider(value:$level,in:1...8,step:1)
                        .accessibilityLabel(plot.name).accessibilityValue(plot.reading)
                }
            } else {
                Label(card.principle,systemImage:symbol)
                    .font(.headline).fixedSize(horizontal:false,vertical:true)
            }
            if !interactive || sample == nil {
                ViewThatFits(in:.horizontal) {
                    HStack(spacing:DS.Spacing.sm) {
                        ForEach(card.steps.indices,id:\.self) { i in
                            if i>0 { Image(systemName:"arrow.right").font(.caption) }
                            Text(card.steps[i]).fixedSize()
                        }
                    }
                    VStack(alignment:.leading,spacing:DS.Spacing.sm) {
                        ForEach(card.steps.indices,id:\.self) { i in
                            Label(card.steps[i],systemImage:"\(i+1).circle")
                        }
                    }
                }.font(.subheadline.weight(.medium)).foregroundStyle(DS.Palette.accent)
            }
            if interactive {
                Button { back.toggle() } label: {
                    HStack(alignment:.top,spacing:DS.Spacing.sm) {
                        Image(systemName:back ? "arrow.uturn.backward.circle":"rectangle.on.rectangle")
                        Text(back ? card.example : "先口述思路，再翻开例题")
                            .font(.callout).multilineTextAlignment(.leading).fixedSize(horizontal:false,vertical:true)
                    }.frame(maxWidth:.infinity,minHeight:DS.Layout.touch,alignment:.leading)
                }.buttonStyle(.plain)
            }
        }
        .padding(DS.Layout.gutter)
        .frame(maxWidth:.infinity,alignment:.leading)
        .background(DS.Palette.raised,in:StudyPanelShape(style:style,radius:DS.Layout.tile))
    }
    private func reading(_ plot:TopicPlot)->some View {
        Text(plot.reading).font(.title3.bold()).monospacedDigit().foregroundStyle(DS.Palette.accent)
    }
    private var symbol:String {
        switch card.subject {
        case "物理": return "waveform.path"
        case "化学": return "atom"
        case "地理": return "globe.asia.australia.fill"
        case "数学": return "function"
        case "语文": return "text.book.closed.fill"
        default:return "textformat.abc"
        }
    }
}

private struct TopicCurve: View {
    let plot:TopicPlot
    var body:some View {
        Canvas { context,size in
            let points=plot.values
            let lower=min(0,points.min() ?? 0)
            let upper=max(0,points.max() ?? 0)
            let span=max(0.0001,upper-lower)
            let w=max(1,size.width-16)
            let h=max(1,size.height-16)
            func point(_ i:Int,_ y:Double)->CGPoint {
                CGPoint(x:8+w*CGFloat(i)/CGFloat(max(1,points.count-1)),y:8+h*CGFloat((upper-y)/span))
            }
            var axis=Path()
            axis.move(to:point(0,0))
            axis.addLine(to:point(points.count-1,0))
            let mark=point(plot.cursor,points[plot.cursor])
            axis.move(to:point(plot.cursor,lower))
            axis.addLine(to:point(plot.cursor,upper))
            context.stroke(axis,with:.color(DS.Palette.text4.opacity(0.5)),style:StrokeStyle(lineWidth:1,dash:[3,3]))
            var line=Path()
            for i in points.indices {
                let p=point(i,points[i])
                if i==0 { line.move(to:p) } else { line.addLine(to:p) }
                context.fill(Path(ellipseIn:CGRect(x:p.x-2,y:p.y-2,width:4,height:4)),with:.color(DS.Palette.accent))
            }
            context.stroke(line,with:.color(DS.Palette.accent),style:StrokeStyle(lineWidth:2.5,lineCap:.round,lineJoin:.round))
            context.fill(Path(ellipseIn:CGRect(x:mark.x-7,y:mark.y-7,width:14,height:14)),with:.color(DS.Palette.accent))
            context.fill(Path(ellipseIn:CGRect(x:mark.x-3,y:mark.y-3,width:6,height:6)),with:.color(DS.Palette.raised))
        }
        .frame(height:94)
        .accessibilityHidden(true)
    }
}
