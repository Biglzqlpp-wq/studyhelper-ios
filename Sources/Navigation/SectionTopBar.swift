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
        withAnimation(.spring(response: 0.28, dampingFraction: 0.86)) {
            sidebarOpen = true
        }
    }

    func closeSidebar() {
        withAnimation(.spring(response: 0.25, dampingFraction: 0.90)) {
            sidebarOpen = false
        }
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

    var body: some View {
        HStack(spacing: 6) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 7) {
                    ForEach(visibleItems) { item in
                        let active = (selectedID == item.id)
                        Button {
                            DSHaptics.light()
                            withAnimation(.spring(response: 0.24, dampingFraction: 0.85)) {
                                selectedID = item.id
                            }
                        } label: {
                            HStack(spacing: nav.topBarCompact ? 0 : 5) {
                                Image(systemName: item.icon)
                                    .font(.system(size: 11.5, weight: .semibold))
                                if !nav.topBarCompact {
                                    Text(item.title)
                                        .font(.system(size: 12.5, weight: active ? .bold : .medium))
                                        .lineLimit(1)
                                    if item.isExternal {
                                        Image(systemName: "arrow.up.right")
                                            .font(.system(size: 9, weight: .bold))
                                            .opacity(0.65)
                                    }
                                }
                                if let b = item.badge, !b.isEmpty, !nav.topBarCompact {
                                    Text(b)
                                        .font(.system(size: 9, weight: .bold, design: .monospaced))
                                        .padding(.horizontal, 4).padding(.vertical, 1)
                                        .background(active ? Color.white.opacity(0.22) : DS.Palette.accentSoft)
                                        .clipShape(Capsule())
                                }
                            }
                            .fixedSize(horizontal: true, vertical: false)
                            .foregroundStyle(active ? Color.white : DS.Palette.text2)
                            .padding(.horizontal, nav.topBarCompact ? 11 : 12)
                            .frame(minHeight: 34)
                            .background(active ? DS.Palette.accent : DS.Palette.card3)
                            .overlay(
                                RoundedRectangle(cornerRadius: 8)
                                    .stroke(active ? DS.Palette.accentBright.opacity(0.75) : DS.Palette.separator, lineWidth: 0.9)
                            )
                            .clipShape(RoundedRectangle(cornerRadius: 8))
                            .contentShape(RoundedRectangle(cornerRadius: 8))
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.vertical, 2)
            }
            .frame(maxWidth: .infinity)
            .frame(height: 38)
            .scrollBounceBehavior(.basedOnSize, axes: .horizontal)

            // 简略模式切换
            Button {
                DSHaptics.light()
                withAnimation(.easeInOut(duration: 0.18)) {
                    nav.topBarCompact.toggle()
                }
            } label: {
                Image(systemName: nav.topBarCompact ? "rectangle.expand.vertical" : "rectangle.compress.vertical")
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(nav.topBarCompact ? DS.Palette.accent : DS.Palette.text3)
                    .frame(width: 30, height: 30)
                    .background(DS.Palette.card3)
                    .overlay(RoundedRectangle(cornerRadius: 7).stroke(DS.Palette.separator, lineWidth: 0.8))
                    .clipShape(RoundedRectangle(cornerRadius: 7))
            }
            .buttonStyle(.plain)
            .accessibilityLabel(nav.topBarCompact ? "展开顶部导航文字" : "切换顶部导航简略模式")

            // 自定义显隐选项
            Button {
                DSHaptics.light()
                showCustomize = true
            } label: {
                Image(systemName: "slider.horizontal.3")
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(DS.Palette.text3)
                    .frame(width: 30, height: 30)
                    .background(DS.Palette.card3)
                    .overlay(RoundedRectangle(cornerRadius: 7).stroke(DS.Palette.separator, lineWidth: 0.8))
                    .clipShape(RoundedRectangle(cornerRadius: 7))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("自定义顶部导航选项")
        }
        .zIndex(50)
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

    var body: some View {
        ZStack(alignment: .leading) {
            if nav.sidebarOpen {
                Color.black.opacity(0.52)
                    .ignoresSafeArea()
                    .onTapGesture { nav.closeSidebar() }
                    .transition(.opacity)

                VStack(alignment: .leading, spacing: 0) {
                    // 顶部标题栏（自动处于安全区内，不被灵动岛遮挡）
                    HStack(alignment: .center) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("TODAY OS")
                                .font(DS.Typography.tag)
                                .tracking(2.0)
                                .foregroundStyle(DS.Palette.accent)
                            Text("快捷导航")
                                .font(.system(size: 19, weight: .bold))
                                .foregroundStyle(DS.Palette.text1)
                        }
                        Spacer()
                        Button { nav.closeSidebar() } label: {
                            Image(systemName: "xmark")
                                .font(.system(size: 13, weight: .bold))
                                .foregroundStyle(DS.Palette.text2)
                                .frame(width: 34, height: 34)
                                .background(DS.Palette.card3)
                                .clipShape(Circle())
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(.horizontal, 18)
                    .padding(.top, 14)
                    .padding(.bottom, 12)

                    Divider().overlay(DS.Palette.separator)

                    ScrollView(.vertical, showsIndicators: false) {
                        VStack(alignment: .leading, spacing: 14) {
                            VStack(alignment: .leading, spacing: 6) {
                                Text("主页面")
                                    .font(.system(size: 11, weight: .bold))
                                    .foregroundStyle(DS.Palette.text4)
                                    .padding(.leading, 4)
                                sidebarTabRow(index: 0, title: "今天 · 首页", icon: "house.fill")
                                sidebarTabRow(index: 1, title: "学习 · 计划与错题", icon: "book.closed.fill")
                                sidebarTabRow(index: 2, title: "休息区 · B站/CS2/快讯", icon: "sparkles.tv")
                                sidebarTabRow(index: 3, title: "成长 · 成绩与曲线", icon: "chart.xyaxis.line")
                                sidebarTabRow(index: 4, title: "我的 · 朋友圈", icon: "person.crop.circle.fill")
                            }

                            Divider().overlay(DS.Palette.separator)

                            VStack(alignment: .leading, spacing: 6) {
                                Text("常用功能")
                                    .font(.system(size: 11, weight: .bold))
                                    .foregroundStyle(DS.Palette.text4)
                                    .padding(.leading, 4)
                                sidebarRouteRow(.ledger, title: "记账本 & 存钱目标", icon: "yensign.circle.fill", tint: DS.Palette.brass)
                                sidebarRouteRow(.bookshelf, title: "电子书与漫画馆", icon: "books.vertical.fill", tint: DS.Palette.cold)
                                sidebarRouteRow(.doSports, title: "运动打卡（Do Sports）", icon: "figure.run", tint: DS.Palette.success)
                                sidebarRouteRow(.weeklyReport, title: "每周学习周报", icon: "doc.text.magnifyingglass", tint: DS.Palette.accent)
                                sidebarRouteRow(.onboarding, title: "功能使用引导", icon: "questionmark.circle.fill", tint: DS.Palette.text3)
                                sidebarRouteRow(.settings, title: "软件设置", icon: "gearshape.fill", tint: DS.Palette.text3)
                            }

                            Divider().overlay(DS.Palette.separator)

                            VStack(alignment: .leading, spacing: 8) {
                                Text("一键切换主题")
                                    .font(.system(size: 11, weight: .bold))
                                    .foregroundStyle(DS.Palette.text4)
                                    .padding(.leading, 4)
                                HStack(spacing: 6) {
                                    quickThemePill("日间白金", active: tone == .day, hex: 0x805810) {
                                        tone = .day
                                    }
                                    quickThemePill("夜间黑金", active: tone != .day && industrialTheme.nightTheme == .blackGold, hex: 0xE3BF73) {
                                        tone = .night
                                        industrialTheme.nightTheme = .blackGold
                                    }
                                    quickThemePill("夜间黑红", active: tone != .day && industrialTheme.nightTheme == .blackRed, hex: 0xD81938) {
                                        tone = .night
                                        industrialTheme.nightTheme = .blackRed
                                    }
                                }
                            }
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 14)
                    }
                }
                .frame(width: 282)
                .frame(maxHeight: .infinity)
                .background(
                    DS.Palette.canvas
                        .ignoresSafeArea()
                )
                .overlay(alignment: .trailing) {
                    Rectangle().fill(DS.Palette.accent.opacity(0.32)).frame(width: 1).ignoresSafeArea()
                }
                .shadow(color: .black.opacity(0.42), radius: 24, x: 8, y: 0)
                .gesture(
                    DragGesture(minimumDistance: 24)
                        .onEnded { val in
                            if val.translation.width < -50 {
                                nav.closeSidebar()
                            }
                        }
                )
                .transition(.move(edge: .leading))
            }
        }
        .allowsHitTesting(nav.sidebarOpen)
        .zIndex(999)
        .animation(.spring(response: 0.28, dampingFraction: 0.88), value: nav.sidebarOpen)
    }

    private func sidebarTabRow(index: Int, title: String, icon: String) -> some View {
        let active = (flow.selectedTab == index)
        return Button {
            DSHaptics.light()
            flow.selectedTab = index
            nav.closeSidebar()
        } label: {
            HStack(spacing: 10) {
                Image(systemName: icon)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(active ? DS.Palette.accent : DS.Palette.text3)
                    .frame(width: 22)
                Text(title)
                    .font(.system(size: 13.5, weight: active ? .bold : .medium))
                    .foregroundStyle(active ? DS.Palette.text1 : DS.Palette.text2)
                Spacer()
                if active {
                    Circle().fill(DS.Palette.accent).frame(width: 6, height: 6)
                }
            }
            .padding(.horizontal, 10).padding(.vertical, 9)
            .background(active ? DS.Palette.accentSoft : Color.clear)
            .clipShape(RoundedRectangle(cornerRadius: 8))
        }
        .buttonStyle(.plain)
    }

    private func sidebarRouteRow(_ route: SidebarQuickRoute, title: String, icon: String, tint: Color) -> some View {
        Button {
            DSHaptics.light()
            nav.closeSidebar()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.16) {
                nav.sidebarRoute = route
            }
        } label: {
            HStack(spacing: 10) {
                Image(systemName: icon)
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundStyle(tint)
                    .frame(width: 22)
                Text(title)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(DS.Palette.text2)
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(DS.Palette.text5)
            }
            .padding(.horizontal, 10).padding(.vertical, 8)
            .background(DS.Palette.card3.opacity(0.6))
            .clipShape(RoundedRectangle(cornerRadius: 8))
        }
        .buttonStyle(.plain)
    }

    private func quickThemePill(_ label: String, active: Bool, hex: UInt32, action: @escaping () -> Void) -> some View {
        Button {
            DSHaptics.light()
            withAnimation(.easeInOut(duration: 0.2)) { action() }
        } label: {
            HStack(spacing: 4) {
                Circle().fill(Color(hex: hex)).frame(width: 7, height: 7)
                Text(label)
                    .font(.system(size: 11, weight: active ? .bold : .medium))
            }
            .foregroundStyle(active ? DS.Palette.text1 : DS.Palette.text3)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 7)
            .background(active ? Color(hex: hex, opacity: 0.20) : DS.Palette.card3)
            .overlay(RoundedRectangle(cornerRadius: 6).stroke(active ? Color(hex: hex) : DS.Palette.separator, lineWidth: 0.9))
            .clipShape(RoundedRectangle(cornerRadius: 6))
        }
        .buttonStyle(.plain)
    }
}
