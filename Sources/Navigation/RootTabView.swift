import CoreSpotlight
import SwiftUI

/// 底部导航栏外观。设置页可切换，选择持久化在 UserDefaults。
enum TabBarAppearance: String, CaseIterable, Identifiable {
    case glass
    case solid

    var id: String { rawValue }

    var title: String {
        switch self {
        case .glass: return "液态玻璃"
        case .solid: return "常规实底"
        }
    }

    var caption: String {
        switch self {
        case .glass: return "iOS 26/27 的 Liquid Glass 材质，能透出下方内容并做模糊"
        case .solid: return "不透明底色，最稳，低电量或看不清时用"
        }
    }
}

enum StudyTone: String {
    case night, day, system
    var scheme: ColorScheme? {
        switch self {
        case .night: return .dark
        case .day: return .light
        case .system: return nil
        }
    }
}

enum AppSettingKey {
    static let studyTone = "study.appearance"
    static let tabBarAppearance = "fx.ui.tabbar.appearance"
}

private struct StudyToneSchemeModifier: ViewModifier {
    @AppStorage(AppSettingKey.studyTone) private var tone = StudyTone.night
    func body(content: Content) -> some View {
        content.preferredColorScheme(tone.scheme)
    }
}

extension View {
    func studyToneColorScheme() -> some View {
        modifier(StudyToneSchemeModifier())
    }
}

/// 只让进入的内容轻移。旧栈立即停止显示、触控和辅助功能命中。
private struct StudyTabStage: ViewModifier {
    let active: Bool
    @Environment(\.studyAllowsMotion) private var allowsMotion

    func body(content: Content) -> some View {
        content
            .environment(\.isStudyTabActive, active)
            .animation(active && allowsMotion ? .easeOut(duration: 0.16) : nil, value: active)
            .opacity(active ? 1 : 0)
            .allowsHitTesting(active)
            .accessibilityHidden(!active)
            .zIndex(active ? 1 : 0)
    }
}

/// 5 个 Tab + 自定义底部导航。
/// 主站是 6 组导航，这里收敛为：概览 / 学习 / 练习 / 提高 / 我的。
struct RootTabView: View {
    @AppStorage(AppSettingKey.studyTone) private var tone = StudyTone.night
    @EnvironmentObject private var placement: PlacementStore
    @State private var lowerInset: CGFloat = 0
    @ObservedObject private var flow = AppFlowCoordinator.shared
    @ObservedObject private var navState = IndustrialNavState.shared
    @AppStorage(AppSettingKey.tabBarAppearance) private var appearanceRaw = TabBarAppearance.glass.rawValue
    /// 懒加载保活集合：已访问过的 Tab 常驻内存不销毁，彻底根治切换导航栏卡顿
    @State private var mountedTabs: Set<Int> = [0]

    private var appearanceMode: TabBarAppearance {
        TabBarAppearance(rawValue: appearanceRaw) ?? .glass
    }

    var body: some View {
        ZStack {
            if flow.selectedTab == 0 || mountedTabs.contains(0) {
                NavigationStack { OverviewPage() }
                    .modifier(StudyTabStage(active: flow.selectedTab == 0))
            }
            if flow.selectedTab == 1 || mountedTabs.contains(1) {
                NavigationStack { LearningHub() }
                    .modifier(StudyTabStage(active: flow.selectedTab == 1))
            }
            if flow.selectedTab == 2 || mountedTabs.contains(2) {
                NavigationStack { BreakStationHub() }
                    .modifier(StudyTabStage(active: flow.selectedTab == 2))
            }
            if flow.selectedTab == 3 || mountedTabs.contains(3) {
                NavigationStack { GrowthHub() }
                    .modifier(StudyTabStage(active: flow.selectedTab == 3))
            }
            if flow.selectedTab == 4 || mountedTabs.contains(4) {
                NavigationStack { MePage() }
                    .modifier(StudyTabStage(active: flow.selectedTab == 4))
            }
        }
        .onChange(of: flow.selectedTab, initial: true) { _, newTab in
            if !mountedTabs.contains(newTab) {
                mountedTabs.insert(newTab)
            }
        }
        // 为导航预留触控空间，悬浮胶囊下方仍可透出滚动内容。
        .safeAreaInset(edge: .bottom, spacing: 0) {
            LSTabBar(selection: $flow.selectedTab, appearance: appearanceMode, bottomSafeArea: lowerInset)
        }
        .onGeometryChange(for: CGFloat.self) { $0.safeAreaInsets.bottom } action: { lowerInset = $0 }
        .overlay {
            GeminiPetOverlay()
        }
        .overlay {
            ThumbQuickDockOverlay()
        }
        .overlay {
            GlobalToastOverlay()
        }
        .overlay {
            IndustrialSidebarOverlay()
        }
        .preferredColorScheme(tone.scheme)
        .tint(DS.Palette.accent)
        .sheet(item: $navState.sidebarRoute) { route in
            sidebarRouteSheet(route)
                .preferredColorScheme(tone.scheme)
        }
        .sheet(isPresented: $placement.showOnboarding) {
            PlacementOnboardingView()
                .environmentObject(placement)
        }
        .background { StudySpaceListener() }
        .sheet(item: $flow.activeSheet) { sheet in
            globalSheetView(sheet)
                .preferredColorScheme(tone.scheme)
        }
        .onReceive(NotificationCenter.default.publisher(for: .todayOSDeviceDidShake)) { _ in
            guard TodayOSAppearanceStore.shared.shakeToInboxEnabled, flow.activeSheet == nil else { return }
            DSHaptics.tap()
            flow.activeSheet = .quickInbox
        }
        .onContinueUserActivity(CSSearchableItemActionType) { activity in
            if let uid = activity.userInfo?[CSSearchableItemActivityIdentifier] as? String,
               let url = URL(string: uid),
               let comp = URLComponents(url: url, resolvingAgainstBaseURL: false),
               let q = comp.queryItems?.first(where: { $0.name == "q" })?.value {
                flow.openSearch(query: q)
            } else {
                flow.openSearch()
            }
        }
    }

    @ViewBuilder
    private func globalSheetView(_ sheet: GlobalQuickSheet) -> some View {
        switch sheet {
        case .pocketAdvisor:
            PocketStudySheet()
        case .schoolCheckIn:
            SchoolCheckInView()
        case .quickLedger:
            NavigationStack { PersonalLedgerPage(quick: true) }
                .presentationDetents([.large])
        case .quickInbox:
            LightningInboxV3Sheet()
        case .wirelessScanner:
            WirelessScannerSheet()
        case .unifiedSearch:
            StudyUnifiedSearchSheet(initialQuery: flow.initialSearchQuery)
        case .faceDownFocus:
            FaceDownFocusSheet()
        case .examEmergency:
            ExamEmergencyKitSheet()
        case .breathCalm:
            BreathCalmSheet()
        case .qrPair:
            ServerQRScannerSheet()
        case .audioReview:
            AudioMistakeBriefSheet()
        }
    }

    @ViewBuilder
    private func sidebarRouteSheet(_ route: SidebarQuickRoute) -> some View {
        switch route {
        case .ledger:
            NavigationStack { PersonalLedgerPage(quick: false) }
        case .bookshelf:
            NavigationStack { BookshelfComicsPage() }
        case .doSports:
            NavigationStack { DoSportsHubView() }
        case .weeklyReport:
            WeeklyEvidencePosterSheet()
        case .settings:
            NavigationStack { SettingsPage() }
        case .onboarding:
            OnboardingFlowView()
        }
    }
}

struct LSTabBar: View {
    @Environment(\.studyUIStyle) private var uiStyle
    @Binding var selection: Int
    var appearance: TabBarAppearance = .glass
    var bottomSafeArea: CGFloat = 0
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorScheme) private var scheme
    @Namespace private var tabIndicatorNS
    @Environment(\.studyAllowsMotion) private var allowsMotion

    private struct Item {
        let name: String
        let icon: String
        let activeIcon: String
    }

    private let items: [Item] = [
        .init(name: "今日", icon: "scope", activeIcon: "scope"),
        .init(name: "学习", icon: "book.closed", activeIcon: "book.closed.fill"),
        .init(name: "课间", icon: "cup.and.saucer", activeIcon: "cup.and.saucer.fill"),
        .init(name: "数据", icon: "chart.bar.xaxis", activeIcon: "chart.bar.xaxis"),
        .init(name: "我的", icon: "person", activeIcon: "person.fill")
    ]

    var body: some View {
        if uiStyle == .bento {
            floatingBar
                .padding(.horizontal, DS.Layout.inset)
                .padding(.top, DS.Spacing.xs)
                .padding(.bottom, -min(10, max(0, bottomSafeArea - 18)))
        } else {
            buttons
                .padding(.horizontal, DS.Spacing.sm)
                .background {
                    TabBarBackground(appearance: appearance)
                        .ignoresSafeArea(edges: .bottom)
                        .allowsHitTesting(false)
                }
                .overlay(alignment: .top) {
                    Rectangle()
                        .fill(LinearGradient(colors: [DS.Palette.cold.opacity(0.25), DS.Palette.separator, DS.Palette.accent.opacity(0.22)],
                                             startPoint: .leading, endPoint: .trailing))
                        .frame(height: 0.8)
                        .allowsHitTesting(false)
                }
        }
    }

    @ViewBuilder
    private var floatingBar: some View {
        let content = buttons.padding(DS.Spacing.xs)
        if appearance == .solid || reduceTransparency || ProcessInfo.processInfo.isLowPowerModeEnabled {
            content
                .background(DS.Palette.card, in: Capsule())

        } else if #available(iOS 26.0, *) {
            content.glassEffect(.regular.interactive(), in: Capsule())
        } else {
            content.background(.regularMaterial, in: Capsule())
        }
    }

    private var buttons: some View {
        HStack(spacing: DS.Spacing.xs) {
            ForEach(items.indices, id: \.self) { i in
                let active = selection == i
                Button {
                    DSHaptics.tap()
                    selection = i
                } label: {
                    VStack(spacing: DS.Spacing.xxs) {
                        ZStack {
                            if active && uiStyle == .classic {
                                Capsule()
                                    .fill(DS.Palette.accent.opacity(scheme == .dark ? 0.22 : 0.14))
                                    .frame(width: 40, height: 24)
                                    .studyTabIndicator("tabPill", namespace: tabIndicatorNS, animated: allowsMotion)
                            }
                            Image(systemName: active ? items[i].activeIcon : items[i].icon)
                                .symbolRenderingMode(.hierarchical)
                                .font(.system(size: 16, weight: active ? .bold : .regular))
                                .foregroundStyle(active ? DS.Palette.accent : DS.Palette.text3)
                                .scaleEffect(allowsMotion && active ? 1.06 : 1)
                        }
                        .frame(height: 24)

                        Text(items[i].name)
                            .font(.system(size: 10, weight: active ? .bold : .medium))
                            .foregroundStyle(active ? DS.Palette.text1 : DS.Palette.text4)
                    }
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .padding(.vertical, DS.Spacing.xxs)
                    .contentShape(Rectangle())
                    .background {
                        if uiStyle == .bento && active {
                            Capsule()
                                .fill(DS.Palette.accentSoft)
                                .studyTabIndicator("tabSelection", namespace: tabIndicatorNS, animated: allowsMotion)
                        }
                    }
                    .overlay(alignment: .top) {
                        if active && uiStyle == .classic {
                            HStack(spacing: DS.Spacing.xxs) {
                                Rectangle()
                                    .fill(DS.Palette.accent)
                                    .frame(width: 18, height: 2)
                                FourPointStarShape()
                                    .fill(DS.Palette.brass)
                                    .frame(width: 5, height: 5)
                            }
                            .studyTabIndicator("tabIndicator", namespace: tabIndicatorNS, animated: allowsMotion)
                        }
                    }
                }
                .buttonStyle(.plain)
                .accessibilityLabel(items[i].name)
                .accessibilityAddTraits(active ? .isSelected : [])
            }
        }
        .animation(allowsMotion ? .easeOut(duration: 0.18) : nil, value: selection)
    }
}

private extension View {
    @ViewBuilder
    func studyTabIndicator(_ id: String, namespace: Namespace.ID, animated: Bool) -> some View {
        if animated {
            matchedGeometryEffect(id: id, in: namespace)
        } else {
            self
        }
    }
}

/// 导航栏底色。玻璃模式用 iOS 26+ 的 Liquid Glass，低版本/常规模式退回实底。
private struct TabBarBackground: View {
    let appearance: TabBarAppearance
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        if appearance == .glass {
            glass
        } else {
            solid
        }
    }

    @ViewBuilder
    private var glass: some View {
        if #available(iOS 26.0, *) {
            ZStack {
                DS.Palette.card.opacity(scheme == .dark ? 0.42 : 0.72)
                Color.clear
                    .overlay {
                        Image(scheme == .dark ? "StarWolfNavAura" : "StarWolfNavAuraDay")
                            .resizable()
                            .scaledToFill()
                            .allowsHitTesting(false)
                    }
                    .clipped()
                    .opacity(scheme == .dark ? 0.36 : 0.26)
                    .allowsHitTesting(false)
                Color.clear
                    .glassEffect(.regular.tint(DS.Palette.card.opacity(0.32)), in: Rectangle())
                LinearGradient(colors: [.clear, (scheme == .dark ? Color.black : DS.Palette.cold).opacity(scheme == .dark ? 0.18 : 0.06)],
                               startPoint: .top, endPoint: .bottom)
            }
        } else {
            solid
        }
    }

    private var solid: some View {
        ZStack {
            DS.Palette.card
            Color.clear
                .overlay {
                    Image(scheme == .dark ? "StarWolfNavAura" : "StarWolfNavAuraDay")
                        .resizable()
                        .scaledToFill()
                        .allowsHitTesting(false)
                }
                .clipped()
                .opacity(scheme == .dark ? 0.34 : 0.24)
                .allowsHitTesting(false)
            LinearGradient(colors: [.clear, (scheme == .dark ? Color.black : DS.Palette.cold).opacity(scheme == .dark ? 0.35 : 0.06)],
                           startPoint: .top, endPoint: .bottom)
        }
    }
}

private struct StudySpaceListener: View {
    @EnvironmentObject private var store: LocalStore
    var body:some View {
        Color.clear.allowsHitTesting(false)
            .onChange(of:store.spaceID,initial:true) { old,new in
                if old != new {
                    AppFlowCoordinator.shared.activeSheet=nil
                    IndustrialNavState.shared.sidebarOpen=false
                    IndustrialNavState.shared.sidebarRoute=nil
                    PocketAdvisor.shared.clear()
                }
                LocalPlannerV3Store.shared.activate(store:store)
            }
    }
}
