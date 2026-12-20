import Foundation
import SwiftUI

/// 统一承接二维码、Widget、控制中心与 Siri 的深链。
@MainActor
final class AppRouter: ObservableObject {
    static let shared = AppRouter()

    @Published var route: SystemDeepLink?
    @Published var reminder: ReminderDestination?

    private init() {}

    func handle(_ url: URL) {
        guard let link = SystemDeepLink(url: url) else { return }
        if link == .math25 {
            SystemIntegrationCoordinator.shared.startMathFocus()
        }
        route = link
    }

    func present(_ link: SystemDeepLink) {
        if link == .math25 {
            SystemIntegrationCoordinator.shared.startMathFocus()
        }
        route = link
    }

    func clear() {
        route = nil
    }
}

/// 把路由映射成实际页面。所有页面都继承根环境对象。
struct SystemRouteHost: View {
    let route: SystemDeepLink

    @ViewBuilder
    var body: some View {
        switch route {
        case .math25:
            FocusView()
        case .dictation:
            DictationPage()
        case .mistakes:
            MistakeBookPage()
        case .daily3:
            DailyThreePage()
        case .review:
            ReviewPage()
        case .quickNote:
            QuickNoteComposer()
        case .dailyCard:
            DailyCardPage()
        case .inbox:
            LightningInboxV3Sheet()
        case .standby:
            StandByGuidePage()
        case .weekend:
            WeekendBoardPage()
        case .qr:
            QRLaunchPage()
        case .integration:
            SystemIntegrationPage()
        case .examReview:
            ExamReviewV3Page()
        case .paperSim:
            PaperExamSimPage()
        case .unifiedSearch:
            StudyUnifiedSearchSheet(initialQuery: AppFlowCoordinator.shared.initialSearchQuery)
        case .wirelessScan:
            WirelessScannerSheet()
        case .emergency:
            ExamEmergencyKitSheet()
        case .faceDownFocus:
            FaceDownFocusSheet()
        }
    }
}