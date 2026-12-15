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
                HStack(spacing: 6) {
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
                                        .font(.system(size: 12, weight: active ? .bold : .medium))
                                        .lineLimit(1)
                                }
                                if let b = item.badge, !b.isEmpty, !nav.topBarCompact {
                                    Text(b)
                                        .font(.system(size: 9, weight: .bold, design: .monospaced))
                                        .padding(.horizontal, 4).padding(.vertical, 1)
                                        .background(active ? Color.white.opacity(0.22) : DS.Palette.accentSoft)
                                        .clipShape(Capsule())
                                }
                            }
                            .foregroundStyle(active ? Color.white : DS.Palette.text2)
                            .padding(.horizontal, nav.topBarCompact ? 10 : 11)
                            .padding(.vertical, 7)
                            .background(active ? DS.Palette.accent : DS.Palette.card3)
                            .overlay(
                                RoundedRectangle(cornerRadius: 7)
                                    .stroke(active ? DS.Palette.accentBright.opacity(0.7) : DS.Palette.separator, lineWidth: 0.8)
                            )
                            .clipShape(RoundedRectangle(cornerRadius: 7))
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.vertical, 2)
            }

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

/// 全局工业风左侧抽屉侧边栏
struct IndustrialSidebarOverlay: View {
    @ObservedObject private var nav = IndustrialNavState.shared
    @ObservedObject private var flow = AppFlowCoordinator.shared
    @ObservedObject private var industrialTheme = IndustrialThemeStore.shared
    @AppStorage(AppSettingKey.studyTone) private var tone = StudyTone.night

    var body: some View {
        ZStack(alignment: .leading) {
            if nav.sidebarOpen {
                Color.black.opacity(0.48)
                    .ignoresSafeArea()
                    .onTapGesture { nav.closeSidebar() }
                    .transition(.opacity)

                VStack(alignment: .leading, spacing: 14) {
                    // 顶部工业标识
                    HStack {
                        VStack(alignment: .leading, spacing: 3) {
                            Text("TODAY OS · V2")
                                .font(DS.Typography.label)
                                .tracking(2.0)
                                .foregroundStyle(DS.Palette.accent)
                            Text("工业导航终端")
                                .font(.system(size: 18, weight: .bold))
                                .foregroundStyle(DS.Palette.text1)
                        }
                        Spacer()
                        Button { nav.closeSidebar() } label: {
                            Image(systemName: "xmark")
                                .font(.system(size: 13, weight: .bold))
                                .foregroundStyle(DS.Palette.text3)
                                .frame(width: 30, height: 30)
                                .background(DS.Palette.card3)
                                .clipShape(Circle())
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(.top, 8)

                    Divider().overlay(DS.Palette.separator)

                    // 核心主板块
                    Text("CORE MODULES")
                        .font(DS.Typography.tag)
                        .tracking(1.6)
                        .foregroundStyle(DS.Palette.text4)

                    VStack(spacing: 5) {
                        sidebarTabRow(index: 0, title: "今天 · 指挥台", icon: "scope")
                        sidebarTabRow(index: 1, title: "学习 · 计划与复盘", icon: "book.closed")
                        sidebarTabRow(index: 2, title: "休息区 · 快讯/CS2/B站", icon: "sparkles.tv")
                        sidebarTabRow(index: 3, title: "成长 · 数据与曲线", icon: "chart.xyaxis.line")
                        sidebarTabRow(index: 4, title: "我的 · 朋友圈与档案", icon: "person.crop.circle")
                    }

                    Divider().overlay(DS.Palette.separator)

                    // 专属高频功能直达
                    Text("DIRECT ACCESS")
                        .font(DS.Typography.tag)
                        .tracking(1.6)
                        .foregroundStyle(DS.Palette.text4)

                    VStack(spacing: 5) {
                        sidebarRouteRow(.ledger, title: "记账本 & 存钱目标", icon: "yensign.circle.fill", tint: DS.Palette.brass)
                        sidebarRouteRow(.bookshelf, title: "电子书 & 漫画馆", icon: "books.vertical.fill", tint: DS.Palette.cold)
                        sidebarRouteRow(.doSports, title: "Do Sports · 运动馆", icon: "figure.run", tint: DS.Palette.success)
                        sidebarRouteRow(.weeklyReport, title: "每周学情周报", icon: "doc.text.magnifyingglass", tint: DS.Palette.accent)
                        sidebarRouteRow(.onboarding, title: "重新查看新手引导", icon: "hand.wave.fill", tint: DS.Palette.text3)
                        sidebarRouteRow(.settings, title: "系统设置", icon: "gearshape.fill", tint: DS.Palette.text3)
                    }

                    Spacer(minLength: 8)

                    // 底部快速配色切换
                    VStack(alignment: .leading, spacing: 8) {
                        Text("INDUSTRIAL PALETTE")
                            .font(DS.Typography.tag)
                            .tracking(1.4)
                            .foregroundStyle(DS.Palette.text4)
                        HStack(spacing: 6) {
                            quickThemePill("白瓷日间", active: tone == .day, hex: 0x1B4D89) {
                                tone = .day
                            }
                            quickThemePill("黑金", active: tone != .day && industrialTheme.nightTheme == .blackGold, hex: 0xE3BF73) {
                                tone = .night
                                industrialTheme.nightTheme = .blackGold
                            }
                            quickThemePill("黑红", active: tone != .day && industrialTheme.nightTheme == .blackRed, hex: 0xD81938) {
                                tone = .night
                                industrialTheme.nightTheme = .blackRed
                            }
                        }
                    }
                    .padding(.bottom, 10)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 14)
                .frame(width: 276)
                .frame(maxHeight: .infinity)
                .background(DS.Palette.canvas)
                .overlay(alignment: .trailing) {
                    Rectangle().fill(DS.Palette.accent.opacity(0.35)).frame(width: 1)
                }
                .shadow(color: .black.opacity(0.45), radius: 22, x: 6, y: 0)
                .transition(.move(edge: .leading))
            }
        }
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
