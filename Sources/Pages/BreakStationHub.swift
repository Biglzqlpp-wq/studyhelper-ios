import SwiftUI

/// 课间驿站（Tab 3 · BREAK）：将课余资讯、CS2 赛程、原生 B 站与独立记账本与“今日学习主战场”物理隔离，避免学习分心。
struct BreakStationHub: View {
    @Environment(\.colorScheme) private var colorScheme
    @EnvironmentObject private var store: LocalStore
    @ObservedObject private var ledger = PersonalLedgerSummaryStore.shared
    @ObservedObject private var news = NewsStore.shared
    @ObservedObject private var cs2 = CS2MatchStore.shared

    @State private var segment: Segment = .bili
    @State private var showStandaloneBili = false
    @State private var biliURL: URL = BiliLink.home
    @State private var showFullNews = false
    @State private var breakMinutes = 0
    @State private var rechargeActive = false
    @State private var rechargeRemainSec = 900
    @ObservedObject private var biliUsage = BiliUsageTracker.shared
    private let rechargeTicker = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    enum Segment: String, CaseIterable, Identifiable {
        case bili     = "B 站"
        case cs2      = "CS2 赛程"
        case news     = "全球快讯"
        case recovery = "护航放松仓"
        var id: String { rawValue }
    }

    var body: some View {
        LSPage(no: "03", en: "BREAK & RECOVERY", title: "休息区 · 护航驿站",
               subtitle: "原休整护航站与课间驿站合一 · B站/CS2/书架/运动/15分钟充电。",
               sideTop: breakMinutes >= 15 ? "该收心了" : "RELAX",
               sideBottom: "BREAK", back: false) {

            // 顶部可横向拖动工业导航栏（支持简略模式/隐藏选项；B站原风格完全不动）
            SectionTopBar(
                scopeKey: "break_station_top",
                items: [
                    SectionTopBarItem(id: Segment.bili.rawValue, title: "B 站", icon: "play.tv.fill"),
                    SectionTopBarItem(id: Segment.cs2.rawValue, title: "CS2 赛程", icon: "scope"),
                    SectionTopBarItem(id: Segment.news.rawValue, title: "全球快讯", icon: "newspaper.fill"),
                    SectionTopBarItem(id: Segment.recovery.rawValue, title: "护航放松仓", icon: "leaf.fill"),
                    SectionTopBarItem(id: "bookshelf", title: "电子书/漫画", icon: "books.vertical.fill"),
                    SectionTopBarItem(id: "dosports", title: "Do Sports", icon: "figure.run")
                ],
                selectedID: Binding(
                    get: { segment.rawValue },
                    set: { val in
                        if val == "bookshelf" {
                            IndustrialNavState.shared.sidebarRoute = .bookshelf
                        } else if val == "dosports" {
                            IndustrialNavState.shared.sidebarRoute = .doSports
                        } else if let s = Segment(rawValue: val) {
                            segment = s
                        }
                    }
                )
            )

            // 课间治愈星狐热茶视觉头卡
            let isDay = (colorScheme == .light)
            VStack(alignment: .leading, spacing: 4) {
                Text("BREAK SANCTUARY · 课间充电站")
                    .font(DS.Typography.tag)
                    .foregroundStyle(isDay ? Color(hex: 0x8A5E0A) : DS.Palette.brass)
                Text("安心小憩 · 资讯 / 赛程 / B 站 / 记账")
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(isDay ? Color(hex: 0x101926) : .white)
                Text("与晚自习主战场隔离，放松完一键回今日继续推进")
                    .font(.system(size: 11))
                    .foregroundStyle(isDay ? Color(hex: 0x3B5066) : Color.white.opacity(0.76))
            }
            .padding(14)
            .frame(maxWidth: .infinity, minHeight: 88, alignment: .leading)
            .background {
                Color.clear
                    .overlay {
                        Image(isDay ? "StarWolfBreakBannerDay" : "StarWolfBreakBanner")
                            .resizable()
                            .scaledToFill()
                    }
                    .clipped()
                    .overlay {
                        LinearGradient(
                            colors: isDay
                                ? [Color.white.opacity(0.93), Color.white.opacity(0.65), Color.white.opacity(0.12)]
                                : [Color(hex: 0x0B121E, opacity: 0.90), Color(hex: 0x0B121E, opacity: 0.56), Color(hex: 0x0B121E, opacity: 0.14)],
                            startPoint: .leading, endPoint: .trailing
                        )
                    }
            }
            .clipShape(CutCornerShape(cut: 11))
            .overlay { CutCornerShape(cut: 11).stroke(DS.Palette.brass.opacity(0.35), lineWidth: 1) }

            CoachMarkBanner(
                key: "break_station_v13",
                icon: "sparkles",
                title: "专注与放松物理隔离",
                message: "把快讯、CS2 赛程、B 站和记账本收在「课间」，晚自习在「今日」专心推进，课间再来这里充电。"
            )

            // 课间温和防沉迷提示条（满 15 分钟自动浮现，不强制锁屏）
            if breakMinutes >= 15 {
                HStack(spacing: 10) {
                    Image(systemName: "hourglass.bottomhalf.filled")
                        .foregroundStyle(DS.Palette.brass)
                    Text("课间已放松 \(breakMinutes) 分钟，要不要回「今日」做 5 分钟轻启动？")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(DS.Palette.text1)
                    Spacer(minLength: 4)
                    Button("回今日") {
                        DSHaptics.tap()
                        AppFlowCoordinator.shared.selectedTab = 0
                    }
                    .font(.caption.weight(.bold))
                    .foregroundStyle(.black)
                    .padding(.horizontal, 10).padding(.vertical, 6)
                    .background(DS.Palette.brass)
                    .buttonStyle(.plain)
                }
                .padding(10)
                .background(DS.Palette.card)
                .overlay(Rectangle().stroke(DS.Palette.brass.opacity(0.45), lineWidth: 1))
            }

            // 顶部高质感双入口卡：独立原生记账本 + 原生 B 站客户端
            HStack(spacing: 10) {
                NavigationLink {
                    PersonalLedgerPage()
                } label: {
                    VStack(alignment: .leading, spacing: 5) {
                        HStack(spacing: 5) {
                            Image(systemName: "wallet.pass.fill")
                                .font(.caption.weight(.bold))
                                .foregroundStyle(DS.Palette.brass)
                            Text("独立记账本")
                                .font(.caption.weight(.bold))
                                .foregroundStyle(DS.Palette.text2)
                        }
                        Text(PersonalLedgerSummaryStore.formatYuan(ledger.totalCents))
                            .font(.system(size: 19, weight: .bold, design: .monospaced).monospacedDigit())
                            .foregroundStyle(DS.Palette.text1)
                            .lineLimit(1)
                            .minimumScaleFactor(0.75)
                        Text("本月支 \(PersonalLedgerSummaryStore.formatYuan(ledger.monthOutCents)) ›")
                            .font(.system(size: 10, design: .monospaced))
                            .foregroundStyle(DS.Palette.text3)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(12)
                    .background(DS.Palette.card)
                    .overlay(Rectangle().stroke(DS.Palette.brass.opacity(0.32), lineWidth: 1))
                    .overlay(alignment: .leading) { Rectangle().fill(DS.Palette.brass).frame(width: 3) }
                }
                .buttonStyle(.plain)

                Button {
                    DSHaptics.tap()
                    biliURL = BiliLink.home
                    showStandaloneBili = true
                } label: {
                    VStack(alignment: .leading, spacing: 5) {
                        HStack(spacing: 5) {
                            Image(systemName: "play.rectangle.fill")
                                .font(.caption.weight(.bold))
                                .foregroundStyle(DS.Palette.accent)
                            Text("B 站原生版")
                                .font(.caption.weight(.bold))
                                .foregroundStyle(DS.Palette.text2)
                        }
                        Text(BiliAuthStore.shared.isLoggedIn ? (BiliAuthStore.shared.username) : "本地高帧播放")
                            .font(.subheadline.weight(.bold))
                            .foregroundStyle(DS.Palette.text1)
                            .lineLimit(1)
                        Text("扫码登录 · 120Hz弹幕 ›")
                            .font(.system(size: 10))
                            .foregroundStyle(DS.Palette.accentBright)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(12)
                    .background(DS.Palette.card)
                    .overlay(Rectangle().stroke(DS.Palette.accent.opacity(0.35), lineWidth: 1))
                    .overlay(alignment: .leading) { Rectangle().fill(DS.Palette.accent).frame(width: 3) }
                }
                .buttonStyle(.plain)
            }

            // B 站纯娱乐超时柔性三选一分流条（知识区学习视频不触发）
            if biliUsage.todayLeisureMinutes >= TodayDeepIntelligenceEngine.shared.biliLeisureLimitMin {
                DSCard(padding: 12) {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Label("今日 B 站纯娱乐已达 \(biliUsage.todayLeisureMinutes) 分钟（学习视频 \(biliUsage.todayStudyMinutes) 分钟已豁免）", systemImage: "sparkles")
                                .font(.system(size: 11.5, weight: .bold))
                                .foregroundStyle(DS.Palette.brass)
                            Spacer()
                        }
                        HStack(spacing: 8) {
                            Button("5m 学习破冰") {
                                DSHaptics.tap()
                                AppFlowCoordinator.shared.selectedTab = 0
                            }
                            .font(.system(size: 11, weight: .bold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 10).padding(.vertical, 6)
                            .background(DS.Palette.accent)
                            .clipShape(RoundedRectangle(cornerRadius: 6))

                            Button("5m 拉伸唤醒") {
                                DSHaptics.tap()
                                IndustrialNavState.shared.sidebarRoute = .doSports
                            }
                            .font(.system(size: 11, weight: .bold))
                            .foregroundStyle(DS.Palette.success)
                            .padding(.horizontal, 10).padding(.vertical, 6)
                            .background(DS.Palette.success.opacity(0.15))
                            .clipShape(RoundedRectangle(cornerRadius: 6))

                            Button("看电子书") {
                                DSHaptics.tap()
                                IndustrialNavState.shared.sidebarRoute = .bookshelf
                            }
                            .font(.system(size: 11, weight: .bold))
                            .foregroundStyle(DS.Palette.cold)
                            .padding(.horizontal, 10).padding(.vertical, 6)
                            .background(DS.Palette.card3)
                            .clipShape(RoundedRectangle(cornerRadius: 6))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            // 合并自原「休整护航站」的 15 分钟温柔充电闹钟（护航放松仓）
            DSCard(padding: 13) {
                HStack(spacing: 12) {
                    Image(systemName: "leaf.fill")
                        .font(.system(size: 20))
                        .foregroundStyle(DS.Palette.success)
                        .frame(width: 40, height: 40)
                        .background(DS.Palette.success.opacity(0.14))
                        .clipShape(RoundedRectangle(cornerRadius: 9))
                    VStack(alignment: .leading, spacing: 3) {
                        Text("护航放松仓 · 15 分钟温柔充电闹钟")
                            .font(.system(size: 13, weight: .bold))
                            .foregroundStyle(DS.Palette.text1)
                        Text(rechargeActive
                             ? String(format: "剩余 %02d:%02d · 安心闭眼放空或听首轻音乐", rechargeRemainSec / 60, rechargeRemainSec % 60)
                             : "合并原休整护航站：到点轻震提醒收心，不焦虑不超时")
                            .font(.system(size: 11))
                            .foregroundStyle(DS.Palette.text3)
                    }
                    Spacer()
                    Button {
                        DSHaptics.tap()
                        if rechargeActive {
                            rechargeActive = false
                        } else {
                            rechargeRemainSec = 900
                            rechargeActive = true
                        }
                    } label: {
                        Text(rechargeActive ? "停止" : "开始 15m")
                            .font(.system(size: 11.5, weight: .bold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 11).padding(.vertical, 7)
                            .background(rechargeActive ? DS.Palette.warning : DS.Palette.success)
                            .clipShape(RoundedRectangle(cornerRadius: 7))
                    }
                    .buttonStyle(.plain)
                }
            }
            .onReceive(rechargeTicker) { _ in
                guard rechargeActive else { return }
                if rechargeRemainSec > 0 { rechargeRemainSec -= 1 }
                else {
                    rechargeActive = false
                    DSHaptics.success()
                }
            }

            // 快讯与 CS2 实时赛程聚合架
            NewsShelf()

            // 快捷打开全屏 CS2 数据中心与全球快讯
            HStack(spacing: 8) {
                NavigationLink {
                    CS2MatchCenterView(onOpenBiliSearch: { kw in
                        if let u = BiliLink.destination(for: kw) { biliURL = u }
                        showStandaloneBili = true
                    })
                    .navigationTitle("CS2 赛程与战绩")
                    .navigationBarTitleDisplayMode(.inline)
                } label: {
                    Label("完整 CS2 赛程与 Rating", systemImage: "trophy.fill")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(DS.Palette.brass)
                        .frame(maxWidth: .infinity, minHeight: 42)
                        .background(DS.Palette.card)
                        .overlay(Rectangle().stroke(DS.Palette.separator, lineWidth: 1))
                }
                .buttonStyle(.plain)

                Button {
                    DSHaptics.tap()
                    showFullNews = true
                } label: {
                    Label("全部快讯与翻译", systemImage: "newspaper.fill")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(DS.Palette.cold)
                        .frame(maxWidth: .infinity, minHeight: 42)
                        .background(DS.Palette.card)
                        .overlay(Rectangle().stroke(DS.Palette.separator, lineWidth: 1))
                }
                .buttonStyle(.plain)
            }
        }
        .onAppear {
            ledger.reload(spaceID: store.spaceID)
        }
        .task {
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(60))
                breakMinutes += 1
            }
        }
        .fullScreenCover(isPresented: $showStandaloneBili) {
            BiliNativePage(initialURL: biliURL, showCloseButton: true)
                .environmentObject(store)
                .studyToneColorScheme()
        }
        .fullScreenCover(isPresented: $showFullNews) {
            NewsHubSheet(initialTab: .news)
                .environmentObject(store)
                .studyToneColorScheme()
        }
    }
}
