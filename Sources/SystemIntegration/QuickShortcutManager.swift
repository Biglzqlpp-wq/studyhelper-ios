import SwiftUI
import UIKit

// MARK: - 全局流调度器 + 长按 App 图标四键 + 拇指单手快捷坞

enum GlobalQuickSheet: String, Identifiable {
    case pocketAdvisor
    case schoolCheckIn
    case quickInbox
    case quickLedger
    case wirelessScanner
    case unifiedSearch
    case faceDownFocus
    case examEmergency
    case breathCalm
    case qrPair
    case audioReview

    var id: String { rawValue }
}

@MainActor
final class AppFlowCoordinator: ObservableObject {
    static let shared = AppFlowCoordinator()

    /// 0: 今日  1: 学习  2: 训练  3: 成长  4: 我的
    @Published var selectedTab: Int = 0
    @Published var activeSheet: GlobalQuickSheet?
    @Published var initialSearchQuery: String = ""
    @Published var showThumbMenu: Bool = false

    private init() {}

    func openSearch(query: String = "") {
        initialSearchQuery = query
        activeSheet = .unifiedSearch
    }

    func routeTellIntent(_ intent: String, query: String = "") {
        switch intent {
        case "search":
            openSearch(query: query)
        case "inbox":
            activeSheet = .quickInbox
        case "focus":
            activeSheet = .faceDownFocus
        case "exam_review", "review":
            selectedTab = 2
            AppRouter.shared.present(.examReview)
        case "essay":
            selectedTab = 2
        case "paper_sim":
            selectedTab = 2
            AppRouter.shared.present(.paperSim)
        case "emergency":
            activeSheet = .examEmergency
        case "breath":
            activeSheet = .breathCalm
        case "wireless_scan":
            activeSheet = .wirelessScanner
        default:
            selectedTab = 0
        }
    }
}

// MARK: - #16 长按桌面 App 图标 1 秒直达四键（0 权限）

enum HomeQuickActionType: String {
    case quickInbox = "asia.fxerly.studyhelper.action.inbox"
    case wirelessScan = "asia.fxerly.studyhelper.action.scan"
    case faceDownFocus = "asia.fxerly.studyhelper.action.focus"
    case unifiedSearch = "asia.fxerly.studyhelper.action.search"
}

@MainActor
enum QuickShortcutManager {
    static func registerHomeShortcuts() {
        UIApplication.shared.shortcutItems = [
            UIApplicationShortcutItem(
                type: HomeQuickActionType.quickInbox.rawValue,
                localizedTitle: "闪电入箱",
                localizedSubtitle: "语音或一句话 1 秒暂存",
                icon: UIApplicationShortcutIcon(systemImageName: "bolt.fill")
            ),
            UIApplicationShortcutItem(
                type: HomeQuickActionType.wirelessScan.rawValue,
                localizedTitle: "拍卷传电脑",
                localizedSubtitle: "无线高拍直达电脑复盘",
                icon: UIApplicationShortcutIcon(systemImageName: "camera.viewfinder")
            ),
            UIApplicationShortcutItem(
                type: HomeQuickActionType.faceDownFocus.rawValue,
                localizedTitle: "扣桌专注",
                localizedSubtitle: "手机朝下自动纸笔计时",
                icon: UIApplicationShortcutIcon(systemImageName: "iphone.gen3.radiowaves.left.and.right")
            ),
            UIApplicationShortcutItem(
                type: HomeQuickActionType.unifiedSearch.rawValue,
                localizedTitle: "秒搜公式与错题",
                localizedSubtitle: "学习库 + 端侧 E2EE 检索",
                icon: UIApplicationShortcutIcon(systemImageName: "magnifyingglass")
            )
        ]
    }

    @discardableResult
    static func handle(shortcutItem: UIApplicationShortcutItem) -> Bool {
        guard let kind = HomeQuickActionType(rawValue: shortcutItem.type) else { return false }
        switch kind {
        case .quickInbox:
            AppFlowCoordinator.shared.activeSheet = .quickInbox
        case .wirelessScan:
            AppFlowCoordinator.shared.activeSheet = .wirelessScanner
        case .faceDownFocus:
            AppFlowCoordinator.shared.activeSheet = .faceDownFocus
        case .unifiedSearch:
            AppFlowCoordinator.shared.openSearch()
        }
        return true
    }
}

final class StudyHelperAppDelegate: NSObject, UIApplicationDelegate {
    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        Task { @MainActor in
            QuickShortcutManager.registerHomeShortcuts()
            if let shortcut = launchOptions?[.shortcutItem] as? UIApplicationShortcutItem {
                _ = QuickShortcutManager.handle(shortcutItem: shortcut)
            }
        }
        return true
    }

    func application(_ application: UIApplication,
                     configurationForConnecting connectingSceneSession: UISceneSession,
                     options: UIScene.ConnectionOptions) -> UISceneConfiguration {
        if let shortcut = options.shortcutItem {
            Task { @MainActor in
                _ = QuickShortcutManager.handle(shortcutItem: shortcut)
            }
        }
        let cfg = UISceneConfiguration(name: nil, sessionRole: connectingSceneSession.role)
        cfg.delegateClass = StudyHelperSceneDelegate.self
        return cfg
    }
}

final class StudyHelperSceneDelegate: NSObject, UIWindowSceneDelegate {
    func windowScene(_ windowScene: UIWindowScene,
                     performActionFor shortcutItem: UIApplicationShortcutItem,
                     completionHandler: @escaping (Bool) -> Void) {
        Task { @MainActor in
            completionHandler(QuickShortcutManager.handle(shortcutItem: shortcutItem))
        }
    }
}

// MARK: - #14 单手拇指快捷浮钮（右下角，可随时关闭，不遮挡核心文字）

struct ThumbQuickDockOverlay: View {
    @ObservedObject private var flow = AppFlowCoordinator.shared
    @ObservedObject private var appearance = TodayOSAppearanceStore.shared
    @ObservedObject private var pet = GeminiPetStore.shared
    @ObservedObject private var nav = IndustrialNavState.shared

    private var shouldHideForAvoidance: Bool {
        flow.activeSheet != nil || nav.sidebarOpen || (pet.visible && !pet.collapsed)
    }

    var body: some View {
        if appearance.showThumbDock && !shouldHideForAvoidance {
            VStack {
                Spacer()
                HStack {
                    Spacer()
                    VStack(alignment: .trailing, spacing: DS.Spacing.sm) {
                        if flow.showThumbMenu {
                            dockButton(icon: "location.north.circle", title: "学习助手", tint: DS.Palette.brass) {
                                flow.showThumbMenu = false
                                flow.activeSheet = .pocketAdvisor
                            }
                            dockButton(icon: "bolt.fill", title: "闪电入箱", tint: DS.Palette.brass) {
                                flow.showThumbMenu = false
                                flow.activeSheet = .quickInbox
                            }
                            dockButton(icon: "camera.viewfinder", title: "拍卷传电脑", tint: DS.Palette.accent) {
                                flow.showThumbMenu = false
                                flow.activeSheet = .wirelessScanner
                            }
                            dockButton(icon: "iphone.gen3", title: "扣桌专注", tint: DS.Palette.success) {
                                flow.showThumbMenu = false
                                flow.activeSheet = .faceDownFocus
                            }
                            dockButton(icon: "magnifyingglass", title: "全局秒搜", tint: DS.Palette.cold) {
                                flow.showThumbMenu = false
                                flow.openSearch()
                            }
                            dockButton(icon: "cross.case.fill", title: "考前急救", tint: DS.Palette.warning) {
                                flow.showThumbMenu = false
                                flow.activeSheet = .examEmergency
                            }
                        }

                        Button {
                            DSHaptics.tap()
                            withAnimation(.spring(response: 0.25, dampingFraction: 0.82)) {
                                flow.showThumbMenu.toggle()
                            }
                        } label: {
                            Group {
                                if flow.showThumbMenu {
                                    Image(systemName: "xmark")
                                        .font(DS.Typography.body.weight(.bold))
                                        .foregroundStyle(Color.white)
                                        .frame(width: 38, height: 38)
                                        .background(DS.Palette.raised)
                                } else {
                                    Image("StarWolfFoxAvatar")
                                        .resizable()
                                        .scaledToFill()
                                        .frame(width: 38, height: 38)
                                }
                            }
                            .clipShape(Circle())
                            .overlay(Circle().stroke(DS.Palette.brass.opacity(0.65), lineWidth: 1.2))
                            .shadow(color: Color.black.opacity(0.28), radius: 4, y: 2)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("快捷工具")
                    }
                    .padding(.trailing, DS.Spacing.md)
                    .padding(.bottom, 60)
                }
            }
        }
    }

    private func dockButton(icon: String, title: String, tint: Color, action: @escaping () -> Void) -> some View {
        Button {
            DSHaptics.tap()
            action()
        } label: {
            HStack(spacing: DS.Spacing.sm) {
                Text(title)
                    .font(DS.Typography.small.weight(.semibold))
                    .foregroundStyle(DS.Palette.text1)
                Image(systemName: icon)
                    .font(DS.Typography.caption.weight(.semibold))
                    .foregroundStyle(tint)
                    .frame(width: 24, height: 24)
                    .background(tint.opacity(0.16))
                    .clipShape(Circle())
            }
            .padding(.horizontal, DS.Spacing.md)
            .padding(.vertical, DS.Spacing.sm)
            .background(DS.Palette.raised.opacity(0.96))
            .clipShape(Capsule())
            .overlay(Capsule().stroke(DS.Palette.hairline, lineWidth: 1))
            .shadow(color: Color.black.opacity(0.35), radius: 6, y: 3)
        }
        .buttonStyle(.plain)
        .transition(.move(edge: .trailing).combined(with: .opacity))
    }
}

// MARK: - 摇一摇通知扩展（#17 App 内防误触摇一摇入箱）

extension Notification.Name {
    static let todayOSDeviceDidShake = Notification.Name("todayos.device.didShake")
}

extension UIWindow {
    open override func motionEnded(_ motion: UIEvent.EventSubtype, with event: UIEvent?) {
        super.motionEnded(motion, with: event)
        if motion == .motionShake {
            NotificationCenter.default.post(name: .todayOSDeviceDidShake, object: nil)
        }
    }
}
