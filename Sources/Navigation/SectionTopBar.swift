import SwiftUI

// MARK: - 工业风全局侧边栏 & 顶部横滑导航状态

enum SidebarQuickRoute: String, Identifiable {
    case ledger
    case bookshelf
    case doSports
    case weeklyReport
    case settings
    case onboarding

    var id: String { rawValue }
}

@MainActor
final class IndustrialNavState: ObservableObject {
    static let shared = IndustrialNavState()

    @Published var sidebarOpen: Bool = false
    @Published var sidebarRoute: SidebarQuickRoute? = nil
    @Published var topBarCompact: Bool {
        didSet { UserDefaults.standard.set(topBarCompact, forKey: "todayos.nav.topbar.compact") }
    }
    @Published var hiddenTopItems: Set<String> {
        didSet { UserDefaults.standard.set(Array(hiddenTopItems), forKey: "todayos.nav.topbar.hidden") }
    }

    private init() {
        self.topBarCompact = UserDefaults.standard.bool(forKey: "todayos.nav.topbar.compact")
        let saved = UserDefaults.standard.stringArray(forKey: "todayos.nav.topbar.hidden") ?? []
        self.hiddenTopItems = Set(saved)
    }

    func toggleHidden(_ id: String) {
        if hiddenTopItems.contains(id) { hiddenTopItems.remove(id) }
        else { hiddenTopItems.insert(id) }
    }

    func openSidebar() {
        DSHaptics.light()
        sidebarOpen = true
    }

    func closeSidebar() {
        sidebarOpen = false
    }
}

struct SectionTopBarItem: Identifiable, Hashable {
    let id: String
    let title: String
    let icon: String
    var badge: String? = nil
    var isExternal: Bool = false
}

/// 每个板块页顶部的可横向拖动工业导航栏（支持切换“简略模式”与自定义隐藏部分选项）
struct SectionTopBar: View {
    let scopeKey: String
    let items: [SectionTopBarItem]
    @Binding var selectedID: String
    @ObservedObject private var nav = IndustrialNavState.shared
    @State private var showCustomize = false

    private var visibleItems: [SectionTopBarItem] {
        let filtered = items.filter { !nav.hiddenTopItems.contains("\(scopeKey):\($0.id)") }
        return filtered.isEmpty ? items : filtered
    }

    @Environment(\.studyAllowsMotion) private var motion

    var body: some View {
        HStack(spacing: DS.Spacing.md) {
            Menu {
                ForEach(visibleItems) { item in
                    Button {
                        DSHaptics.light()
                        withAnimation(motion ? .easeOut(duration: 0.14) : nil) { selectedID = item.id }
                    } label: {
                        Label(item.title + (item.badge.map { " · " + $0 } ?? ""),
                              systemImage: item.id == selectedID ? "checkmark" : item.icon)
                    }
                }
                Divider()
                Button { showCustomize = true } label: {
                    Label("编辑可见分区",systemImage:"slider.horizontal.3")
                }
            } label: {
                let current = items.first(where: { $0.id == selectedID })
                HStack(spacing: DS.Spacing.sm) {
                    Image(systemName:current?.icon ?? "square.grid.2x2")
                    if !nav.topBarCompact {
                        Text(current?.title ?? "选择分区").font(.subheadline.weight(.semibold))
                    }
                    Image(systemName:"chevron.down").font(.caption.weight(.bold))
                }.frame(minHeight:DS.Layout.touch)
            }.accessibilityLabel("切换分区")
            Spacer(minLength:0)
            if let index = visibleItems.firstIndex(where: { $0.id == selectedID }) {
                HStack(spacing:DS.Spacing.xs) {
                    ForEach(visibleItems.indices, id:\.self) { i in
                        RoundedRectangle(cornerRadius: 2)
                            .fill(i == index ? DS.Palette.accent : DS.Palette.text4.opacity(0.25))
                            .frame(width:i == index ? 20 : 5,height:4)
                    }
                }.accessibilityHidden(true)
            }
        }
        .foregroundStyle(DS.Palette.text2)
        .sheet(isPresented: $showCustomize) {
            NavigationStack {
                List {
                    Section("显示形态") {
                        Toggle("简略模式（仅显示图标）", isOn: $nav.topBarCompact)
                    }
                    Section("勾选要显示的顶部选项") {
                        ForEach(items) { item in
                            let key = "\(scopeKey):\(item.id)"
                            let isShown = !nav.hiddenTopItems.contains(key)
                            Toggle(isOn: Binding(
                                get: { isShown },
                                set: { show in
                                    if show { nav.hiddenTopItems.remove(key) }
                                    else if visibleItems.count > 1 { nav.hiddenTopItems.insert(key) }
                                }
                            )) {
                                Label(item.title, systemImage: item.icon)
                            }
                        }
                    }
                }
                .navigationTitle("顶部导航栏设置")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("完成") { showCustomize = false }
                    }
                }
            }
            .presentationDetents([.medium])
        }
    }
}

/// 全局工业风左侧抽屉侧边栏（完整适配安全区、支持左滑关闭、滚动不裁切、清晰易懂的分组命名）
struct IndustrialSidebarOverlay: View {
    @ObservedObject private var nav = IndustrialNavState.shared
    @ObservedObject private var flow = AppFlowCoordinator.shared
    @ObservedObject private var industrialTheme = IndustrialThemeStore.shared
    @AppStorage(AppSettingKey.studyTone) private var tone = StudyTone.night
    @Environment(\.studyUIStyle) private var uiStyle
    @Environment(\.studyAllowsMotion) private var animate
    @Environment(\.dynamicTypeSize) private var size

    private var columns: [GridItem] {
        Array(repeating: GridItem(.flexible(minimum: 0), spacing: DS.Layout.inset),
              count: size.isAccessibilitySize ? 2 : 3)
    }

    var body: some View {
        ZStack(alignment: .bottom) {
            if nav.sidebarOpen {
                Color.black.opacity(0.35).ignoresSafeArea()
                    .onTapGesture { nav.closeSidebar() }
                    .accessibilityHidden(true)
                VStack(spacing: 0) {
                    HStack {
                        Text("快捷导航").font(.title2.bold())
                        Spacer()
                        Button { nav.closeSidebar() } label: {
                            Image(systemName: "xmark").frame(width: DS.Layout.touch, height: DS.Layout.touch)
                        }.accessibilityLabel("关闭导航")
                    }
                    .padding(.horizontal, DS.Layout.gutter)
                    .padding(.top, DS.Spacing.sm)
                    ScrollView {
                        VStack(alignment: .leading, spacing: DS.Layout.gutter) {
                            LazyVGrid(columns: columns, spacing: DS.Layout.inset) {
                                route(.ledger, "记账", "wallet.pass.fill", DS.Palette.brass)
                                route(.bookshelf, "书架", "books.vertical.fill", DS.Palette.cold)
                                route(.doSports, "活动", "figure.run", DS.Palette.success)
                                route(.weeklyReport, "周报", "chart.bar.xaxis", DS.Palette.accent)
                                route(.settings, "设置", "gearshape.fill", DS.Palette.text2)
                                route(.onboarding, "导览", "map.fill", DS.Palette.active)
                            }
                            HStack(spacing: 0) {
                                tab(0,"今日","scope")
                                tab(1,"学习","book.closed")
                                tab(2,"课间","cup.and.saucer")
                                tab(3,"数据","chart.bar")
                                tab(4,"我的","person")
                            }
                            Menu {
                                Button("跟随系统") { tone = .system }
                                Button("日间") { tone = .day }
                                ForEach(IndustrialNightTheme.allCases) { t in
                                    Button(t.title) { tone = .night; industrialTheme.nightTheme = t }
                                }
                            } label: {
                                HStack {
                                    Label("外观",systemImage:"circle.lefthalf.filled")
                                    Spacer()
                                    Text(tone == .system ? "跟随系统" : tone == .day ? "日间" : industrialTheme.nightTheme.title)
                                        .foregroundStyle(DS.Palette.text3)
                                    Image(systemName:"chevron.up.chevron.down").font(.caption)
                                }.frame(minHeight: DS.Layout.touch)
                            }
                        }.padding(DS.Layout.gutter)
                    }
                    .scrollBounceBehavior(.basedOnSize)
                }
                .foregroundStyle(DS.Palette.text1)
                .frame(maxWidth: 480, maxHeight: size.isAccessibilitySize ? 680 : 470)
                .background(DS.Palette.canvas, in: StudyPanelShape(style: uiStyle, radius: 30))
                .padding(.horizontal, DS.Spacing.sm)
                .padding(.bottom, DS.Spacing.xs)
                .accessibilityAddTraits(.isModal)
                .accessibilityAction(.escape) { nav.closeSidebar() }
                .transition(animate ? .move(edge: .bottom) : .identity)
            }
        }
        .frame(maxWidth:.infinity, maxHeight:.infinity, alignment:.bottom)
        .buttonStyle(.plain)
        .allowsHitTesting(nav.sidebarOpen)
        .animation(animate ? .easeOut(duration: 0.18) : nil, value: nav.sidebarOpen)
    }

    private func route(_ item: SidebarQuickRoute, _ title: String, _ icon: String, _ tint: Color) -> some View {
        Button {
            nav.closeSidebar()
            nav.sidebarRoute = item
        } label: {
            VStack(spacing: DS.Spacing.sm) {
                Image(systemName: icon).symbolRenderingMode(.hierarchical)
                    .font(.title2.weight(.semibold))
                    .foregroundStyle(uiStyle == .classic ? DS.Palette.accent : tint)
                Text(title).font(.subheadline.weight(.medium))
            }
            .frame(maxWidth:.infinity, minHeight:88)
            .background(DS.Palette.card, in: StudyPanelShape(style:uiStyle, radius:DS.Layout.tile))
            .contentShape(Rectangle())
        }
    }

    private func tab(_ index:Int, _ title:String, _ icon:String) -> some View {
        Button {
            flow.selectedTab = index
            nav.closeSidebar()
        } label: {
            VStack(spacing:DS.Spacing.xs) {
                Image(systemName:icon).font(.body)
                if !size.isAccessibilitySize { Text(title).font(.caption) }
            }
            .foregroundStyle(flow.selectedTab == index ? DS.Palette.accent : DS.Palette.text2)
            .frame(maxWidth:.infinity, minHeight:DS.Layout.touch)
            .contentShape(Rectangle())
        }.accessibilityLabel(title)
    }
}
