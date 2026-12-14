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

/// 5 个 Tab + 自定义底部导航。
/// 主站是 6 组导航，这里收敛为：概览 / 学习 / 练习 / 提高 / 我的。
struct RootTabView: View {
    @AppStorage(AppSettingKey.studyTone) private var tone = StudyTone.night
    @EnvironmentObject private var placement: PlacementStore
    @EnvironmentObject private var store: LocalStore
    @EnvironmentObject private var sync: SyncEngine
    @ObservedObject private var flow = AppFlowCoordinator.shared
    @ObservedObject private var appearance = TodayOSAppearanceStore.shared
    @AppStorage(AppSettingKey.tabBarAppearance) private var appearanceRaw = TabBarAppearance.glass.rawValue

    private var appearanceMode: TabBarAppearance {
        TabBarAppearance(rawValue: appearanceRaw) ?? .glass
    }

    var body: some View {
        Group {
            switch flow.selectedTab {
            case 0:
                NavigationStack { OverviewPage() }
            case 1:
                NavigationStack { LearningHub() }
            case 2:
                NavigationStack { PracticeHub() }
            case 3:
                NavigationStack { GrowthHub() }
            default:
                NavigationStack { MePage() }
            }
        }
        // safeAreaInset 会把页面可滚动区域让出导航栏高度；
        // 导航栏背景自己再向下 ignoresSafeArea，盖住 Home Indicator 那条缝，
        // 否则页面内容会从导航栏底下漏出来。
        .safeAreaInset(edge: .bottom, spacing: 0) {
            LSTabBar(selection: $flow.selectedTab, appearance: appearanceMode)
        }
        .overlay {
            GeminiPetOverlay()
        }
        .overlay {
            ThumbQuickDockOverlay()
        }
        .overlay {
            GlobalToastOverlay()
        }
        .preferredColorScheme(tone.scheme)
        .tint(DS.Palette.accent)
        .sheet(isPresented: $placement.showOnboarding) {
            PlacementOnboardingView()
                .environmentObject(placement)
        }
        .onChange(of: store.spaceID, initial: true) { old, new in
            if old != new {
                flow.activeSheet = nil
                PocketAdvisor.shared.clear()
            }
            LocalPlannerV3Store.shared.activate(store: store)
        }
        .sheet(item: $flow.activeSheet) { sheet in
            globalSheetView(sheet)
                .environmentObject(store)
                .environmentObject(sync)
                .preferredColorScheme(tone.scheme)
        }
        .onReceive(NotificationCenter.default.publisher(for: .todayOSDeviceDidShake)) { _ in
            guard appearance.shakeToInboxEnabled, flow.activeSheet == nil else { return }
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
}

struct LSTabBar: View {
    @Binding var selection: Int
    var appearance: TabBarAppearance = .glass
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorScheme) private var scheme
    @Namespace private var tabIndicatorNS

    private struct Item {
        let name: String
        let en: String
        let icon: String
    }

    private let items: [Item] = [
        .init(name: "今日", en: "TODAY", icon: "scope"),
        .init(name: "学习", en: "STUDY", icon: "book.closed"),
        .init(name: "训练", en: "DRILL", icon: "square.and.pencil"),
        .init(name: "成长", en: "GROW", icon: "chart.line.uptrend.xyaxis"),
        .init(name: "我的", en: "ME", icon: "person")
    ]

    var body: some View {
        let effectiveAppearance: TabBarAppearance = reduceTransparency ? .solid : appearance
        HStack(spacing: 0) {
            ForEach(items.indices, id: \.self) { i in
                let active = selection == i
                Button {
                    DSHaptics.tap()
                    withAnimation(.spring(response: 0.28, dampingFraction: 0.74)) {
                        selection = i
                    }
                } label: {
                    VStack(spacing: 4) {
                        Image(systemName: items[i].icon)
                            .font(.system(size: 18, weight: active ? .semibold : .regular))
                            .foregroundStyle(active ? DS.Palette.accent : DS.Palette.text4)
                            .scaleEffect(active ? 1.10 : 1.0)
                            .offset(y: active ? -1.5 : 0)
                        Text(items[i].name)
                            .font(.system(size: 10, weight: active ? .semibold : .medium))
                            .foregroundStyle(active ? DS.Palette.text1 : DS.Palette.text4)
                        Text(items[i].en)
                            .font(.system(size: 7.5, weight: .medium, design: .monospaced))
                            .tracking(1.0)
                            .foregroundStyle(active ? DS.Palette.cold : DS.Palette.text5)
                    }
                    .frame(maxWidth: .infinity, minHeight: 50)
                    .padding(.top, 8)
                    .padding(.bottom, 6)
                    .contentShape(Rectangle())
                    .overlay(alignment: .top) {
                        if active {
                            HStack(spacing: 2) {
                                Rectangle()
                                    .fill(DS.Palette.accent)
                                    .frame(width: 24, height: 2.2)
                                FourPointStarShape()
                                    .fill(DS.Palette.cold)
                                    .frame(width: 6, height: 6)
                            }
                            .matchedGeometryEffect(id: "tabIndicator", in: tabIndicatorNS)
                        }
                    }
                }
                .buttonStyle(.plain)
            }
        }
        .background {
            TabBarBackground(appearance: effectiveAppearance)
                .ignoresSafeArea(edges: .bottom)
        }
        .overlay(alignment: .top) {
            Rectangle()
                .fill(LinearGradient(colors: [DS.Palette.cold.opacity(0.28), DS.Palette.separator, DS.Palette.accent.opacity(0.22)],
                                     startPoint: .leading, endPoint: .trailing))
                .frame(height: 1)
        }
        .shadow(color: scheme == .dark ? Color.black.opacity(0.38) : Color(hex: 0x0F1C2E, opacity: 0.08), radius: 8, y: -2)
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
                    }
                    .clipped()
                    .opacity(scheme == .dark ? 0.36 : 0.26)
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
                }
                .clipped()
                .opacity(scheme == .dark ? 0.34 : 0.24)
            LinearGradient(colors: [.clear, (scheme == .dark ? Color.black : DS.Palette.cold).opacity(scheme == .dark ? 0.35 : 0.06)],
                           startPoint: .top, endPoint: .bottom)
        }
    }
}
