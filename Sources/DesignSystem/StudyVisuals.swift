import SwiftUI
import Charts

/// One ring represents one observed quantity. Unknown and zero remain distinct.
struct StudyCompletionDial: View {
    let count: Int
    let total: Int
    var tint: Color = DS.Palette.accent
    var caption = "已完成"
    var body: some View {
        ZStack {
            Circle().stroke(tint.opacity(0.13), lineWidth: 9)
            Circle().trim(from: 0, to: min(1, CGFloat(count) / CGFloat(max(1, total))))
                .stroke(tint, style: StrokeStyle(lineWidth: 9, lineCap: .round))
                .rotationEffect(.degrees(-90))
            VStack(spacing: DS.Spacing.xs) {
                Text(total == 0 ? "—" : "\(count)/\(total)")
                    .font(.title3.bold().monospacedDigit()).lineLimit(1).minimumScaleFactor(0.65)
                Text(caption).font(.caption2)
            }.padding(DS.Layout.inset)
        }
        .aspectRatio(1,contentMode:.fit)
        .accessibilityElement(children:.ignore)
        .accessibilityLabel(caption)
        .accessibilityValue(total == 0 ? "暂无记录" : "\(count) / \(total)")
    }
}

struct StudyCashWheel: View {
    struct Slice: Identifiable {
        let category: String
        let value: Int
        let tint: Color
        var id: String { category }
    }
    let slices: [Slice]
    @State private var angle: Int?
    private var selected: Slice? {
        var at = angle ?? 0
        for item in slices {
            if at < item.value { return item }
            at -= item.value
        }
        return slices.first
    }
    var body: some View {
        VStack(alignment:.leading,spacing:DS.Layout.gutter) {
            Chart(slices) { row in
                SectorMark(angle:.value("支出（分）",row.value),innerRadius:.ratio(0.72),angularInset:1.2)
                    .cornerRadius(DS.Layout.marker)
                    .foregroundStyle(row.tint)
                    .opacity(selected?.id == row.id || angle == nil ? 1 : 0.44)
                    .accessibilityLabel(row.category)
                    .accessibilityValue(PersonalLedgerSummaryStore.formatYuan(row.value))
            }
            .chartAngleSelection(value:$angle)
            .frame(height:184)
            .overlay {
                if let item = selected {
                    VStack(spacing:DS.Spacing.xs) {
                        Text(item.category).font(.caption).foregroundStyle(DS.Palette.text2)
                        Text(PersonalLedgerSummaryStore.formatYuan(item.value))
                            .font(.headline.monospacedDigit()).lineLimit(1).minimumScaleFactor(0.6)
                    }.frame(maxWidth:112).allowsHitTesting(false)
                }
            }
            LazyVGrid(columns:[GridItem(.adaptive(minimum:118),spacing:DS.Layout.inset)],spacing:DS.Spacing.sm) {
                ForEach(slices) { item in
                    Button {
                        angle = slices.prefix(while: { $0.id != item.id }).reduce(0) { $0 + $1.value } + item.value / 2
                    } label: {
                        HStack(spacing:DS.Spacing.sm) {
                            Circle().fill(item.tint).frame(width:8,height:8)
                            VStack(alignment:.leading,spacing:DS.Spacing.xxs) {
                                Text(item.category).font(.caption).foregroundStyle(DS.Palette.text3)
                                Text(PersonalLedgerSummaryStore.formatYuan(item.value))
                                    .font(.subheadline.monospacedDigit()).lineLimit(1).minimumScaleFactor(0.65)
                            }.frame(maxWidth:.infinity,alignment:.leading)
                        }.frame(minHeight:DS.Layout.touch)
                    }.buttonStyle(.plain)
                }
            }
        }.onChange(of:slices.map(\.value)) { _,_ in angle = nil }
    }
}

/// The artwork is static. Only the clock and progress stroke update while a break is active.
struct StudyRestLandscape: View {
    @Environment(\.isStudyTabActive) private var active
    @Environment(\.scenePhase) private var phase
    @Environment(\.studyUIStyle) private var style
    @Environment(\.colorScheme) private var scheme
    @State private var end: Date?
    @State private var now = Date()
    @State private var length = 180
    private var seconds: Int { end.map { max(0,Int(ceil($0.timeIntervalSince(now)))) } ?? length }
    private var running: Bool { end != nil && phase == .active && active }
    private var picture: some View {
        GeometryReader { geo in
            Image(scheme == .dark ? "StarWolfBreakBanner" : "StarWolfBreakBannerDay")
                .resizable().scaledToFill()
                .frame(width:geo.size.width,height:geo.size.height,alignment:.trailing)
                .clipped().accessibilityHidden(true)
        }
        .overlay(LinearGradient(colors:[Color.black.opacity(0.85),Color.black.opacity(0.56),Color.black.opacity(0.12)],startPoint:.leading,endPoint:.trailing))
    }
    var body: some View {
        VStack(alignment:.leading,spacing:DS.Spacing.md) {
            HStack {
                Label(length == 20 ? "抬眼看远处" : length == 180 ? "离屏，松松肩" : "闭目休息",systemImage:"leaf.fill")
                    .font(.subheadline.weight(.semibold))
                Spacer()
                if end == nil {
                    Menu {
                        Button("远眺 20 秒") { length = 20 }
                        Button("离屏 3 分钟") { length = 180 }
                        Button("放松 15 分钟") { length = 900 }
                    } label: {
                        Image(systemName:"clock.arrow.circlepath").frame(width:44,height:44)
                    }.accessibilityLabel("更换时长")
                }
            }
            Text(String(format:"%02d:%02d",seconds/60,seconds%60))
                .font(.system(size:46,weight:.semibold,design:.rounded).monospacedDigit())
            if end != nil {
                ProgressView(value:1-Double(seconds)/Double(length)).tint(.white)
            }
            Button {
                if end != nil { end=nil }
                else { now=Date();end=now.addingTimeInterval(Double(length)) }
            } label: {
                Label(end == nil ? "开始休息" : "结束休息",systemImage:end == nil ? "play.fill" : "stop.fill")
                    .font(.subheadline.bold()).foregroundStyle(Color.black)
                    .padding(.horizontal,DS.Layout.gutter).frame(minHeight:44)
                    .background(Color.white,in:StudyPanelShape(style:style,radius:DS.Layout.tile))
            }.buttonStyle(.plain)
        }
        .padding(DS.Layout.gutter)
        .foregroundStyle(.white)
        .background { picture }
        .clipShape(StudyPanelShape(style:style))
        .task(id:running) {
            guard running else { return }
            while let target = end, !Task.isCancelled {
                now=Date()
                if now >= target { end=nil; DSHaptics.success();return }
                do { try await Task.sleep(for:.seconds(1)) } catch { return }
            }
        }
    }
}
