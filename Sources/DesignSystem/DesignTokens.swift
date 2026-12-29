import SwiftUI
import UIKit

// =========================================================
// 设计令牌 · 拉普兰德 / PRTS
// 视觉基准：outputs/08-视觉样张-拉普兰德.html（V1）
// 规则：页面只引用 DS 里的颜色/字号/间距/组件，不写裸值。
// =========================================================

enum StudyMotionChoice: String, CaseIterable, Identifiable, Sendable {
    case system, light, reduced
    static let storageKey = "study.device.motion"
    var id: String { rawValue }

    var title: String {
        switch self {
        case .system: return "跟随系统"
        case .light: return "轻动效"
        case .reduced: return "减少动效"
        }
    }

    func allowsMotion(systemReduces: Bool) -> Bool {
        switch self {
        case .system: return !systemReduces
        case .light: return true
        case .reduced: return false
        }
    }
}

private struct StudyMotionKey: EnvironmentKey {
    static let defaultValue = StudyMotionChoice.system
}

extension EnvironmentValues {
    var studyMotionChoice: StudyMotionChoice {
        get { self[StudyMotionKey.self] }
        set { self[StudyMotionKey.self] = newValue }
    }

    var studyAllowsMotion: Bool {
        studyMotionChoice.allowsMotion(systemReduces: accessibilityReduceMotion)
    }
}

enum StudyUIStyle: String, CaseIterable, Identifiable, Sendable {
    case bento, classic
    var id: String { rawValue }
    var title: String { self == .bento ? "苹果液态玻璃" : "原版观测站" }
}

// 同一份环境值驱动 SwiftUI 形状和 UIKit 动态颜色。切换主题无需重建导航栈或编辑器。
private struct StudyStyleTrait: UITraitDefinition {
    static let defaultValue = StudyUIStyle.bento
    static let affectsColorAppearance = true
}

private struct StudyStyleKey: UITraitBridgedEnvironmentKey {
    static let defaultValue = StudyUIStyle.bento

    static func read(from traits: UITraitCollection) -> StudyUIStyle {
        traits[StudyStyleTrait.self]
    }

    static func write(to traits: inout UIMutableTraits, value: StudyUIStyle) {
        traits[StudyStyleTrait.self] = value
    }
}

extension EnvironmentValues {
    var studyUIStyle: StudyUIStyle {
        get { self[StudyStyleKey.self] }
        set { self[StudyStyleKey.self] = newValue }
    }
}

/// 夜间工业艺术配色方案（黑金 / 黑红 / 钛银）
enum IndustrialNightTheme: String, CaseIterable, Identifiable {
    case blackGold = "black_gold"
    case blackRed  = "black_red"
    case titanium  = "titanium"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .blackGold: return "黑金 · 鎏曜"
        case .blackRed:  return "黑红 · 战术"
        case .titanium:  return "钛银 · 航宇"
        }
    }

    var subtitle: String {
        switch self {
        case .blackGold: return "哑光炭黑 × 缎面香槟金"
        case .blackRed:  return "曜石暗夜 × 绯红工业"
        case .titanium:  return "深空钛灰 × 冰蓝精钢"
        }
    }

    var swatchHex: UInt32 {
        switch self {
        case .blackGold: return 0xE3BF73
        case .blackRed:  return 0xD81938
        case .titanium:  return 0x6BB5F5
        }
    }

    static var current: IndustrialNightTheme {
        let raw = UserDefaults.standard.string(forKey: "todayos.industrial.nightTheme") ?? IndustrialNightTheme.blackGold.rawValue
        return IndustrialNightTheme(rawValue: raw) ?? .blackGold
    }
}

@MainActor
final class IndustrialThemeStore: ObservableObject {
    static let shared = IndustrialThemeStore()
    @Published var nightTheme: IndustrialNightTheme {
        didSet {
            UserDefaults.standard.set(nightTheme.rawValue, forKey: "todayos.industrial.nightTheme")
        }
    }
    private init() {
        self.nightTheme = IndustrialNightTheme.current
    }
}

enum DS {
    enum Palette {
        private static func dynamic(_ nightGold: UInt32, _ nightRed: UInt32, _ nightTi: UInt32, _ day: UInt32,
                                    nightAlpha: CGFloat = 1, dayAlpha: CGFloat = 1,
                                    bento: (night: UInt32, day: UInt32)? = nil, opaque: Bool = false) -> Color {
            Color(uiColor: UIColor { trait in
                let isLight = trait.userInterfaceStyle == .light
                let hex: UInt32
                let apple = trait[StudyStyleTrait.self] == .bento
                if apple, let bento {
                    hex = isLight ? bento.day : bento.night
                } else if isLight {
                    hex = day
                } else {
                    switch IndustrialNightTheme.current {
                    case .blackGold: hex = nightGold
                    case .blackRed:  hex = nightRed
                    case .titanium:  hex = nightTi
                    }
                }
                let a: CGFloat = apple && opaque ? 1 : (isLight ? dayAlpha : nightAlpha)
                return UIColor(red: CGFloat(hex >> 16) / 255, green: CGFloat((hex >> 8) & 255) / 255,
                               blue: CGFloat(hex & 255) / 255, alpha: a)
            })
        }
        private static func pair(_ night: UInt32, _ day: UInt32, nightAlpha: CGFloat = 1, dayAlpha: CGFloat = 1,
                                 bento: (UInt32, UInt32)? = nil) -> Color {
            dynamic(night, night, night, day, nightAlpha: nightAlpha, dayAlpha: dayAlpha, bento: bento)
        }
        static let void = dynamic(0x060709, 0x05080E, 0x070B12, 0xEEEBE3, bento: (0x000000, 0xF5F5F7))
        static let canvas = dynamic(0x0B0D11, 0x0A0E16, 0x0C121C, 0xFAF9F6, bento: (0x000000, 0xF5F5F7))
        static let card = dynamic(0x14171E, 0x131A26, 0x151E2D, 0xFFFFFF, nightAlpha: 0.90, dayAlpha: 0.96, bento: (0x171918, 0xFFFFFF), opaque: true)
        static let card3 = dynamic(0x1C2029, 0x1B2434, 0x1D283A, 0xF8F6F0, nightAlpha: 0.92, dayAlpha: 0.96, bento: (0x1D1D1F, 0xF2F2F7), opaque: true)
        static let raised = dynamic(0x252A36, 0x243044, 0x26344B, 0xF0ECE1, nightAlpha: 0.94, dayAlpha: 0.96, bento: (0x242628, 0xF2F2F7), opaque: true)

        static let accent = dynamic(0xE3BF73, 0xD81938, 0x6BB5F5, 0x805810, bento: (0x2997FF, 0x0071E3))
        static let accentDeep = dynamic(0x9E7B34, 0x7C0A1C, 0x2B5E94, 0x563907, bento: (0x1872D4, 0x0059B7))
        static let accentBright = dynamic(0xF5DA9A, 0xFF3B5C, 0x9AD0FF, 0x916615, bento: (0x67B9FF, 0x0063C9))
        static let accentSoft = dynamic(0xE3BF73, 0xD81938, 0x6BB5F5, 0x805810, nightAlpha: 0.15, dayAlpha: 0.10, bento: (0x2997FF, 0x0071E3))
        static let rust = dynamic(0xC98D4B, 0xA8492F, 0x5E88B5, 0x8F5B16)
        static let rustSoft = dynamic(0xC98D4B, 0xA8492F, 0x5E88B5, 0x8F5B16, nightAlpha: 0.14, dayAlpha: 0.10)
        static let brass = dynamic(0xE8C882, 0xDFC286, 0xA7C7E7, 0x855B0B)

        static let success = pair(0x56D492,0x116E4C)
        static let warning = pair(0xE5AA42,0x945500)
        static let danger = pair(0xEA5550,0xB51F30)
        static let cold = dynamic(0xB8B0A0, 0x9AB4D0, 0xA6C4E6, 0x106961, bento: (0x93C6FF, 0x0065C7))

        static let text1 = pair(0xF4F6FA,0x191A1B, bento: (0xF5F5F7, 0x1D1D1F))
        static let text2 = pair(0xCFD7E4,0x353632, bento: (0xD5D5DC, 0x393940))
        static let text3 = pair(0x99A6B8,0x54534D, bento: (0xB6B6BE, 0x535359))
        static let text4 = pair(0x738399,0x64615A, bento: (0xA2A2AA, 0x64646A))
        static let text5 = pair(0x536275,0x706B5F, bento: (0x95959C, 0x6B6B72))

        static let active = pair(0x70D2CA, 0x086962)
        static let onAccent = dynamic(0x18140C, 0xFFFFFF, 0x081420, 0xFFFFFF, bento: (0x001422, 0xFFFFFF))
        static let separator = dynamic(0xEFF4FF, 0xEFF4FF, 0xEFF4FF, 0x77520A, nightAlpha: 0.13, dayAlpha: 0.18, bento: (0xFFFFFF, 0x626268))
        static let hairline = Color.primary.opacity(0.20)
        static let grid = Color.primary.opacity(0.026)

        /// 六科配色（低饱和，标签专用）。
        static func subject(_ name: String) -> Color {
            switch name {
            case "语文": return Color(hex: 0xD9534F)
            case "数学": return Color(hex: 0x5F8FE0)
            case "英语": return Color(hex: 0x3FB3A6)
            case "物理": return Color(hex: 0x9A7FE0)
            case "化学": return Color(hex: 0xE0A33E)
            case "生物": return Color(hex: 0xA8B04A)
            case "地理": return Color(hex: 0x69B56E)
            default: return accent
            }
        }
    }

    enum Spacing {
        static let xxs: CGFloat = 2
        static let xs: CGFloat = 4
        static let sm: CGFloat = 8
        static let md: CGFloat = 12
        static let lg: CGFloat = 16
        static let xl: CGFloat = 24
        static let page: CGFloat = 20
    }

    enum Radius {
        static let card: CGFloat = 2
        static let button: CGFloat = 2
        static let chip: CGFloat = 0
        static let cut: CGFloat = 14
        static let cutSmall: CGFloat = 9
    }

    enum Typography {
        static let pageTitle = Font.system(size: 26, weight: .bold)
        static let cardTitle = Font.system(size: 15.5, weight: .bold)
        static let heroTitle = Font.system(size: 17.5, weight: .bold)
        static let sectionTitle = Font.system(size: 13, weight: .bold)
        /// 题干、解析、古诗文等长阅读正文（15.5pt 舒展清晰）
        static let reading = Font.system(size: 15.5, weight: .regular)
        /// 卡片摘要与常规正文（14pt）
        static let body = Font.system(size: 14, weight: .regular)
        static let bodyStrong = Font.system(size: 14, weight: .semibold)
        /// 次要元信息（12.5pt）
        static let caption = Font.system(size: 12.5, weight: .regular)
        static let small = Font.system(size: 11.5, weight: .regular)
        static let label = Font.system(size: 10, weight: .semibold, design: .monospaced)
        static let tag = Font.system(size: 9, weight: .bold, design: .monospaced)
        static let numeric = Font.system(size: 26, weight: .semibold, design: .monospaced).monospacedDigit()
        static let numericLarge = Font.system(size: 36, weight: .bold, design: .monospaced).monospacedDigit()
        static let numericSmall = Font.system(size: 16.5, weight: .semibold, design: .monospaced).monospacedDigit()
    }
}

extension Color {
    init(hex: UInt32, opacity: Double = 1) {
        self.init(.sRGB,
                  red: Double((hex >> 16) & 0xFF) / 255,
                  green: Double((hex >> 8) & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255,
                  opacity: opacity)
    }
}

// MARK: - 形状

/// 右下切角矩形：样张所有卡片的统一轮廓。
struct CutCornerShape: Shape {
    var cut: CGFloat = DS.Radius.cut

    func path(in rect: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: rect.minX, y: rect.minY))
        p.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
        p.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY - cut))
        p.addLine(to: CGPoint(x: rect.maxX - cut, y: rect.maxY))
        p.addLine(to: CGPoint(x: rect.minX, y: rect.maxY))
        p.closeSubpath()
        return p
    }
}

/// 告示牌斜切标签轮廓。
struct ParallelogramShape: Shape {
    var slant: CGFloat = 5

    func path(in rect: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: rect.minX + slant, y: rect.minY))
        p.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
        p.addLine(to: CGPoint(x: rect.maxX - slant, y: rect.maxY))
        p.addLine(to: CGPoint(x: rect.minX, y: rect.maxY))
        p.closeSubpath()
        return p
    }
}

/// 图标同款锐利四芒星轮廓。
struct FourPointStarShape: Shape {
    func path(in rect: CGRect) -> Path {
        let cx = rect.midX, cy = rect.midY
        let rx = rect.width * 0.5, ry = rect.height * 0.5
        let irx = rx * 0.22, iry = ry * 0.22
        var p = Path()
        p.move(to: CGPoint(x: cx, y: cy - ry))
        p.addQuadCurve(to: CGPoint(x: cx + rx, y: cy), control: CGPoint(x: cx + irx, y: cy - iry))
        p.addQuadCurve(to: CGPoint(x: cx, y: cy + ry), control: CGPoint(x: cx + irx, y: cy + iry))
        p.addQuadCurve(to: CGPoint(x: cx - rx, y: cy), control: CGPoint(x: cx - irx, y: cy + iry))
        p.addQuadCurve(to: CGPoint(x: cx, y: cy - ry), control: CGPoint(x: cx - irx, y: cy - iry))
        p.closeSubpath()
        return p
    }
}

// MARK: - 背景

/// 轻量星尘、呼吸四芒星与偶发流星尾迹（单 Canvas GPU 渲染，自动尊重减弱动态效果）。
private struct StarWolfAmbientFX: View {
    let isDark: Bool
    let paused: Bool

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: paused)) { ctx in
            let t = ctx.date.timeIntervalSinceReferenceDate
            Canvas { g, size in
                let w = size.width, h = size.height
                // 1. 10 颗极细缓飘星尘
                let seeds: [(Double, Double, Double, Double)] = [
                    (0.14, 0.16, 0.23, 1.4), (0.31, 0.28, 0.19, 1.1),
                    (0.78, 0.12, 0.27, 1.6), (0.86, 0.24, 0.17, 1.2),
                    (0.22, 0.48, 0.15, 1.0), (0.68, 0.42, 0.21, 1.3),
                    (0.10, 0.72, 0.18, 1.2), (0.55, 0.65, 0.25, 1.1),
                    (0.84, 0.56, 0.20, 1.5), (0.42, 0.82, 0.16, 1.2)
                ]
                for (i, s) in seeds.enumerated() {
                    let driftY = ((s.1 - t * 0.004 * s.2).truncatingRemainder(dividingBy: 1.0) + 1.0).truncatingRemainder(dividingBy: 1.0)
                    let driftX = s.0 + sin(t * 0.35 + Double(i)) * 0.012
                    let pulse = 0.28 + 0.52 * (0.5 + 0.5 * sin(t * (1.1 + s.2) + Double(i) * 1.7))
                    let col = (i % 4 == 0 ? DS.Palette.accent : DS.Palette.cold).opacity(pulse * (isDark ? 0.55 : 0.36))
                    let r = s.3
                    let rect = CGRect(x: driftX * w - r, y: driftY * h - r, width: r * 2, height: r * 2)
                    g.fill(Path(ellipseIn: rect), with: .color(col))
                }

                // 2. 每 6.5 秒一道极克制的斜掠流星（冰银拖尾 + 绯红尖端微光）
                let period = 6.5
                let phase = t.truncatingRemainder(dividingBy: period)
                if phase < 1.05 {
                    let p = phase / 1.05
                    let ease = 1.0 - pow(1.0 - p, 2.2)
                    let sx = w * (0.94 - 0.58 * ease)
                    let sy = h * (0.06 + 0.24 * ease)
                    let tailLen = 78.0 * sin(Double.pi * p)
                    let ex = sx + tailLen * 0.88
                    let ey = sy - tailLen * 0.38
                    var trail = Path()
                    trail.move(to: CGPoint(x: ex, y: ey))
                    trail.addLine(to: CGPoint(x: sx, y: sy))
                    let alpha = sin(Double.pi * p) * (isDark ? 0.55 : 0.35)
                    g.stroke(
                        trail,
                        with: .linearGradient(
                            Gradient(colors: [.clear, DS.Palette.cold.opacity(alpha), DS.Palette.accent.opacity(alpha * 0.85)]),
                            startPoint: CGPoint(x: ex, y: ey),
                            endPoint: CGPoint(x: sx, y: sy)
                        ),
                        lineWidth: 1.3
                    )
                }
            }
        }
        .allowsHitTesting(false)
    }
}

/// 神圣星轨背景：彻底移除 30fps 常驻 Canvas 空转动画，实现 0% CPU 占用与原生 120Hz 滚动流畅度。
struct LSBackground: View {
    @Environment(\.studyUIStyle) private var uiStyle
    @Environment(\.colorScheme) private var scheme
    @ObservedObject private var wp = TodayOSWallpaperStore.shared
    @ObservedObject private var appearance = TodayOSAppearanceStore.shared

    var body: some View {
        GeometryReader { geo in
            ZStack {
                (scheme == .dark && appearance.isOLEDNightActive ? Color.black : DS.Palette.canvas)
                if let img = wp.wallpaperImage, scheme == .light || !appearance.isOLEDNightActive {
                    Image(uiImage: img)
                        .resizable()
                        .scaledToFill()
                        .frame(width: geo.size.width, height: geo.size.height)
                        .clipped()
                    (scheme == .light ? Color.white.opacity(max(0.78, wp.dimOpacity)) : Color.black.opacity(wp.dimOpacity))
                } else if uiStyle == .classic && (scheme == .light || !appearance.isOLEDNightActive) {
                    Image(scheme == .dark ? "StarWolfBgNight" : "StarWolfBgDay")
                        .resizable()
                        .scaledToFill()
                        .frame(width: geo.size.width, height: geo.size.height)
                        .clipped()
                        .opacity(scheme == .dark ? 0.90 : 0.21)
                }

                if uiStyle == .classic {
                    // 静态极简星芒坐标点缀（零 GPU 轮询消耗）
                    FourPointStarShape()
                        .fill(DS.Palette.cold.opacity(scheme == .dark ? 0.52 : 0.42))
                        .frame(width: 12, height: 12)
                        .position(x: geo.size.width * 0.85, y: 62)
                    FourPointStarShape()
                        .fill(DS.Palette.brass.opacity(scheme == .dark ? 0.44 : 0.36))
                        .frame(width: 8, height: 8)
                        .position(x: geo.size.width * 0.14, y: 118)

                    if scheme == .dark && !appearance.isOLEDNightActive {
                        LinearGradient(colors: [Color.black.opacity(0.05), .clear, Color.black.opacity(0.16)],
                                       startPoint: .top, endPoint: .bottom)
                    }
                }
            }
            .frame(width: geo.size.width, height: geo.size.height)
            .clipped()
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
    }
}

// MARK: - 页面骨架

struct LSPageHeader: View {
    @Environment(\.studyUIStyle) private var uiStyle
    let no: String
    let en: String
    let title: String
    var subtitle: String? = nil
    var sideTop: String? = nil
    var sideBottom: String? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                Button {
                    IndustrialNavState.shared.openSidebar()
                } label: {
                    Image(systemName: "line.3.horizontal")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(DS.Palette.text2)
                        .frame(width: 28, height: 26)
                        .background(DS.Palette.card3)
                        .overlay(RoundedRectangle(cornerRadius: 6).stroke(DS.Palette.separator, lineWidth: 0.8))
                        .clipShape(RoundedRectangle(cornerRadius: 6))
                }
                .buttonStyle(.plain)
                .accessibilityLabel("打开侧边栏")

                FourPointStarShape()
                    .fill(DS.Palette.accent)
                    .frame(width: 9, height: 9)
                Text("\(en) / \(no)")
                    .font(DS.Typography.label)
                    .tracking(2.4)
                    .foregroundStyle(DS.Palette.accent)
            }
            HStack(alignment: .bottom) {
                VStack(alignment: .leading, spacing: 7) {
                    Text(title)
                        .font(DS.Typography.pageTitle)
                        .foregroundStyle(DS.Palette.text1)
                        .lineLimit(2)
                        .minimumScaleFactor(0.82)
                    if let subtitle, !subtitle.isEmpty {
                        Text(subtitle)
                            .font(DS.Typography.caption)
                            .foregroundStyle(DS.Palette.text3)
                            .lineSpacing(3)
                    }
                }
                Spacer(minLength: 10)
                if let sideTop {
                    VStack(alignment: .trailing, spacing: 4) {
                        Text(sideTop)
                            .font(DS.Typography.label)
                            .tracking(1.2)
                            .foregroundStyle(DS.Palette.cold)
                        if let sideBottom {
                            Text(sideBottom)
                                .font(DS.Typography.label)
                                .foregroundStyle(DS.Palette.brass)
                        }
                    }
                    .padding(.bottom, 2)
                }
            }
            .padding(.top, 6)
            if uiStyle == .classic {
                HStack(spacing: 0) {
                    Rectangle()
                        .fill(DS.Palette.accent)
                        .frame(width: 32, height: 2)
                    Rectangle()
                        .fill(LinearGradient(colors: [DS.Palette.cold.opacity(0.60), DS.Palette.separator, .clear],
                                             startPoint: .leading, endPoint: .trailing))
                        .frame(height: 1)
                }
                .padding(.top, 10)
            }
        }
        .padding(.bottom, 10)
    }
}

/// 通用页面容器：背景 + 自定义标题 + 返回 + 内容。
struct LSPage<Content: View>: View {
    var no: String
    var en: String
    var title: String
    var subtitle: String? = nil
    var sideTop: String? = nil
    var sideBottom: String? = nil
    var back: Bool = true
    @ViewBuilder var content: Content

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                if back {
                    HStack {
                        Button {
                            dismiss()
                        } label: {
                            HStack(spacing: 5) {
                                Image(systemName: "chevron.left")
                                    .font(.system(size: 10, weight: .bold))
                                Text("返回")
                                    .font(DS.Typography.label)
                                    .tracking(1.6)
                            }
                            .foregroundStyle(DS.Palette.text3)
                            .padding(.vertical, 6)
                            .padding(.trailing, 8)
                        }
                        .buttonStyle(.plain)
                        Spacer()
                    }
                    .padding(.top, 6)
                }
                LSPageHeader(no: no, en: en, title: title, subtitle: subtitle,
                             sideTop: sideTop, sideBottom: sideBottom)
                VStack(alignment: .leading, spacing: 14) {
                    content
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, DS.Spacing.page)
            .padding(.top, back ? 2 : 14)
            .padding(.bottom, 30)
        }
        .scrollIndicators(.hidden)
        // 底部导航是浮层。即使某些系统版本没把它的高度算进滚动安全区，
        // 也留出这段余量，保证最后一屏内容（如主页快捷入口）不会被挡住、点不到。
        .contentMargins(.bottom, 32, for: .scrollContent)
        .background {
            LSBackground()
                .ignoresSafeArea()
        }
        .toolbar(.hidden, for: .navigationBar)
    }
}

/// 无标题的内页容器（供专注锁 / 健康页复用背景）。
struct LSWrapped<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        ZStack {
            LSBackground()
            content
        }
        .toolbar(.hidden, for: .navigationBar)
    }
}

// MARK: - 卡片

struct DSCard<Content: View>: View {
    @Environment(\.studyUIStyle) private var uiStyle
    @Environment(\.colorScheme) private var scheme
    @ObservedObject private var industrialTheme = IndustrialThemeStore.shared
    var padding: CGFloat = 15
    var cut: CGFloat = DS.Radius.cut
    @ViewBuilder var content: Content

    var body: some View {
        let isDay = (scheme == .light)
        let effectiveCut: CGFloat = isDay ? min(cut, 9) : cut
        let bento = uiStyle == .bento
        let shape = bento
            ? AnyShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
            : AnyShape(CutCornerShape(cut: effectiveCut))
        content
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background {
                DS.Palette.card
                if !bento {
                    LinearGradient(colors: [DS.Palette.brass.opacity(isDay ? 0.035 : 0.065), .clear],
                                   startPoint: .topLeading, endPoint: .center)
                }
            }
            .overlay {
                if bento {
                    shape.stroke(DS.Palette.separator.opacity(0.6), lineWidth: 1)
                } else {
                    shape.stroke(
                        LinearGradient(colors: [DS.Palette.accent.opacity(0.38), DS.Palette.separator,
                                                 DS.Palette.brass.opacity(0.2)],
                                       startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 1)
                }
            }
            .overlay(alignment: .topLeading) {
                if !bento { CornerTick().accessibilityHidden(true) }
            }
            .clipShape(shape)
            .shadow(
                color: bento ? Color.black.opacity(isDay ? 0.045 : 0)
                             : (isDay ? Color(hex: 0x46350A, opacity: 0.052) : Color.black.opacity(0.50)),
                radius: bento ? 9 : (isDay ? 5 : 9),
                x: 0,
                y: bento ? 3 : (isDay ? 3 : 5)
            )
    }
}

struct CornerTick: View {
    var body: some View {
        ZStack(alignment: .topLeading) {
            Path { p in
                p.move(to: CGPoint(x: 0, y: 16))
                p.addLine(to: CGPoint(x: 0, y: 0))
                p.addLine(to: CGPoint(x: 16, y: 0))
            }
            .stroke(DS.Palette.cold.opacity(0.82), lineWidth: 1.5)
            Rectangle()
                .fill(DS.Palette.accent)
                .frame(width: 4, height: 1.5)
        }
        .frame(width: 16, height: 16)
    }
}

/// 带英文小标与右侧标记的卡内标题。
struct LSCardHeader: View {
    let kicker: String
    var tag: String? = nil

    var body: some View {
        HStack(spacing: 8) {
            Text(kicker)
                .font(DS.Typography.label)
                .tracking(1.8)
                .foregroundStyle(DS.Palette.text4)
            Rectangle()
                .fill(LinearGradient(colors: [DS.Palette.hairline, .clear],
                                     startPoint: .leading, endPoint: .trailing))
                .frame(height: 1)
            if let tag {
                Text(tag)
                    .font(DS.Typography.label)
                    .tracking(1)
                    .foregroundStyle(DS.Palette.text4)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 4)
                    .overlay(Rectangle().stroke(DS.Palette.separator, lineWidth: 1))
            }
        }
    }
}

// MARK: - 文字与标签

struct LSSection: View {
    let index: String
    let title: String
    var trailing: String? = nil

    var body: some View {
        HStack(spacing: 8) {
            Rectangle()
                .fill(DS.Palette.accent)
                .frame(width: 2.5, height: 13)
            Text(index)
                .font(DS.Typography.label)
                .foregroundStyle(DS.Palette.cold)
                .padding(.horizontal, 6)
                .padding(.vertical, 2.5)
                .background(DS.Palette.cold.opacity(0.13))
            Text(title)
                .font(DS.Typography.sectionTitle)
                .tracking(1.0)
                .foregroundStyle(DS.Palette.text1)
            Rectangle()
                .fill(LinearGradient(colors: [DS.Palette.cold.opacity(0.38), .clear],
                                     startPoint: .leading, endPoint: .trailing))
                .frame(height: 1)
            if let trailing {
                Text(trailing)
                    .font(DS.Typography.label)
                    .foregroundStyle(DS.Palette.text4)
            }
        }
        .padding(.top, 12)
        .padding(.bottom, 2)
    }
}

struct Chip: View {
    let text: String
    var tint: Color = DS.Palette.text3

    var body: some View {
        Text(text)
            .font(DS.Typography.label)
            .tracking(0.8)
            .padding(.horizontal, 7)
            .padding(.vertical, 4)
            .foregroundStyle(tint)
            .background(tint.opacity(0.07))
            .overlay {
                Rectangle().stroke(tint.opacity(tint == DS.Palette.text3 ? 0.20 : 0.42), lineWidth: 1)
            }
    }
}

enum LSTagTone: Equatable {
    case red, rust, cold, ghost

    var fill: Color {
        switch self {
        case .red: return DS.Palette.accent
        case .rust: return DS.Palette.rust
        case .cold: return Color(hex: 0x2B3740)
        case .ghost: return .clear
        }
    }

    var text: Color {
        switch self {
        case .ghost: return DS.Palette.text3
        default: return .white
        }
    }
}

struct LSTag: View {
    @Environment(\.studyUIStyle) private var uiStyle
    let text: String
    var tone: LSTagTone = .red

    var body: some View {
        let bento = uiStyle == .bento
        let shape = bento ? AnyShape(Capsule()) : AnyShape(ParallelogramShape())
        Text(text)
            .font(DS.Typography.tag)
            .tracking(bento ? 0.3 : 1.5)
            .foregroundStyle(bento && tone == .red ? DS.Palette.onAccent : tone.text)
            .padding(.horizontal, 9)
            .padding(.vertical, 5)
            .background { shape.fill(tone.fill) }
            .overlay {
                if tone == .ghost {
                    shape.stroke(DS.Palette.hairline, lineWidth: 1)
                }
            }
            .clipShape(shape)
    }
}

// MARK: - 按钮

enum LSButtonKind {
    case primary, ghost, dark, danger

    var background: Color {
        switch self {
        case .primary: return DS.Palette.accent
        case .ghost: return .clear
        case .dark: return DS.Palette.card3
        case .danger: return DS.Palette.danger.opacity(0.16)
        }
    }

    var foreground: Color {
        switch self {
        case .primary: return DS.Palette.onAccent
        case .ghost: return DS.Palette.text2
        case .dark: return DS.Palette.text2
        case .danger: return DS.Palette.danger
        }
    }

    var border: Color {
        switch self {
        case .primary: return .clear
        case .ghost: return DS.Palette.hairline
        case .dark: return DS.Palette.separator
        case .danger: return DS.Palette.danger.opacity(0.40)
        }
    }
}

struct LSButtonStyle: ButtonStyle {
    var kind: LSButtonKind = .primary
    var compact: Bool = false

    func makeBody(configuration: Configuration) -> some View {
        Content(configuration: configuration, kind: kind, compact: compact)
    }

    private struct Content: View {
        @Environment(\.studyAllowsMotion) private var allowsMotion
        @Environment(\.studyUIStyle) private var uiStyle
        let configuration: Configuration
        let kind: LSButtonKind
        let compact: Bool

        var body: some View {
            let bento = uiStyle == .bento
            let shape = bento ? AnyShape(Capsule()) : AnyShape(CutCornerShape(cut: DS.Radius.cutSmall))
            configuration.label
                .font(.system(size: bento ? (compact ? 12 : 14) : (compact ? 10.5 : 12), weight: .semibold))
                .foregroundStyle(kind.foreground)
                .padding(.horizontal, compact ? 10 : 14)
                .padding(.vertical, bento ? 6 : (compact ? 8 : 11))
                .frame(minHeight: bento ? 38 : nil)
                .background {
                    ZStack {
                        shape.fill(bento && kind == .ghost ? DS.Palette.raised : kind.background)
                        shape.fill(
                            LinearGradient(colors: [Color.white.opacity(configuration.isPressed ? 0.14 : 0.06), .clear],
                                           startPoint: .top, endPoint: .bottom)
                        )
                    }
                }
                .overlay {
                    shape.stroke(bento ? .clear : kind.border, lineWidth: 1)
                }
                .clipShape(shape)
                .scaleEffect(allowsMotion && configuration.isPressed ? 0.98 : 1.0)
                .opacity(configuration.isPressed ? 0.86 : 1)
                .animation(allowsMotion ? .easeOut(duration: 0.115) : nil, value: configuration.isPressed)
        }
    }
}

/// 禁用态样式（配对 `disabled` 使用）。
struct LSDisabledButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        Content(configuration: configuration)
    }

    private struct Content: View {
        @Environment(\.studyUIStyle) private var uiStyle
        let configuration: Configuration

        var body: some View {
            let bento = uiStyle == .bento
            let shape = bento ? AnyShape(Capsule()) : AnyShape(CutCornerShape(cut: DS.Radius.cutSmall))
            configuration.label
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(DS.Palette.text5)
                .padding(.horizontal, 14)
                .padding(.vertical, bento ? 6 : 11)
                .frame(minHeight: bento ? 38 : nil)
                .background { shape.fill(DS.Palette.card3) }
                .overlay {
                    shape.stroke(DS.Palette.separator, lineWidth: 1)
                }
                .clipShape(shape)
        }
    }
}

// MARK: - 底部工具条（单条 62pt · 左信息 · 右行动）

/// 页面底部工具条：左侧放状态/计数，右侧放次级图标与唯一主行动。
/// 固定 62pt 高，吸附在页面底部（导航栏之上），接近实底 + 顶部 1px 分隔线。
struct LSToolbar<Info: View, Actions: View>: View {
    @ViewBuilder var info: Info
    @ViewBuilder var actions: Actions

    var body: some View {
        HStack(spacing: DS.Spacing.sm) {
            info
            Spacer(minLength: DS.Spacing.sm)
            HStack(spacing: DS.Spacing.sm) {
                actions
            }
        }
        .padding(.horizontal, 14)
        .frame(height: 62)
        .frame(maxWidth: .infinity)
        .background {
            ZStack {
                DS.Palette.canvas
                LinearGradient(colors: [Color.white.opacity(0.02), .clear],
                               startPoint: .top, endPoint: .bottom)
            }
            .ignoresSafeArea(edges: .horizontal)
        }
        .overlay(alignment: .top) {
            Rectangle().fill(DS.Palette.separator).frame(height: 1)
        }
    }
}

/// 工具条左侧状态：等宽小字，可带一行更小的补充说明。
struct LSToolbarInfo: View {
    let text: String
    var note: String? = nil
    var hot: Bool = false

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 5) {
                Rectangle()
                    .fill(hot ? DS.Palette.accent : DS.Palette.text4)
                    .frame(width: 3, height: 3)
                    .rotationEffect(.degrees(45))
                Text(text)
                    .font(DS.Typography.label)
                    .tracking(1)
                    .foregroundStyle(hot ? DS.Palette.accent : DS.Palette.text2)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            if let note {
                Text(note)
                    .font(DS.Typography.tag)
                    .foregroundStyle(DS.Palette.text5)
                    .lineLimit(1)
            }
        }
    }
}

/// 工具条次级操作：44×44 图标 + 小字说明，语义直白；危险操作整颗变红。
struct LSToolbarIconButton: View {
    enum Role: Equatable {
        case normal, danger
    }

    let icon: String
    let title: String
    var role: Role = .normal
    var active: Bool = false
    var disabled: Bool = false
    let action: () -> Void

    private var tint: Color {
        if disabled { return DS.Palette.text5 }
        if role == .danger { return DS.Palette.danger }
        return active ? DS.Palette.accent : DS.Palette.text2
    }

    private var border: Color {
        if disabled { return DS.Palette.separator }
        if role == .danger { return DS.Palette.danger.opacity(0.55) }
        return active ? DS.Palette.accent.opacity(0.60) : DS.Palette.hairline
    }

    private var fill: Color {
        if role == .danger { return DS.Palette.danger.opacity(0.10) }
        return active ? DS.Palette.accentSoft : Color.white.opacity(0.02)
    }

    var body: some View {
        Button(action: action) {
            VStack(spacing: 3) {
                Image(systemName: icon)
                    .font(.system(size: 15, weight: .medium))
                Text(title)
                    .font(.system(size: 8, weight: .semibold))
                    .tracking(0.5)
            }
            .foregroundStyle(tint)
            .frame(width: 44, height: 44)
            .background { CutCornerShape(cut: DS.Radius.cutSmall).fill(fill) }
            .overlay {
                CutCornerShape(cut: DS.Radius.cutSmall).stroke(border, lineWidth: 1)
            }
            .contentShape(Rectangle())
            .opacity(disabled ? 0.5 : 1)
        }
        .buttonStyle(.plain)
        .disabled(disabled)
        .accessibilityLabel(title)
    }
}

/// 工具条主行动：使用主题强调色，高 44pt，宽度随文案（不强制全宽）。
struct LSToolbarPrimaryButtonStyle: ButtonStyle {
    @Environment(\.studyAllowsMotion) private var allowsMotion
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 12, weight: .semibold))
            .foregroundStyle(DS.Palette.onAccent)
            .padding(.horizontal, 18)
            .frame(height: 44)
            .background { CutCornerShape(cut: DS.Radius.cutSmall).fill(DS.Palette.accent) }
            .overlay {
                CutCornerShape(cut: DS.Radius.cutSmall)
                    .stroke(Color.white.opacity(0.08), lineWidth: 1)
            }
            .clipShape(CutCornerShape(cut: DS.Radius.cutSmall))
            .opacity(configuration.isPressed ? 0.82 : 1)
            .animation(allowsMotion ? .easeOut(duration: 0.12) : nil, value: configuration.isPressed)
    }
}

// MARK: - 进度与指标

struct LSProgressBar: View {
    var value: Double
    var tint: Color = DS.Palette.accent
    var height: CGFloat = 3

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Rectangle().fill(Color.white.opacity(0.07))
                Rectangle()
                    .fill(tint)
                    .frame(width: max(0, min(1, value)) * geo.size.width)
                    .shadow(color: tint.opacity(0.35), radius: 4, x: 0, y: 0)
            }
        }
        .frame(height: height)
    }
}

struct LSProgressMeta: View {
    let left: String
    let right: String

    var body: some View {
        HStack {
            Text(left)
            Spacer()
            Text(right).foregroundStyle(DS.Palette.text2)
        }
        .font(DS.Typography.label)
        .tracking(0.8)
        .foregroundStyle(DS.Palette.text4)
    }
}

struct LSKPI: View {
    let label: String
    let value: String
    var unit: String = ""
    var hot: Bool = false

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 5) {
                Rectangle()
                    .fill(hot ? DS.Palette.accent : DS.Palette.text4)
                    .frame(width: 4, height: 4)
                    .rotationEffect(.degrees(45))
                Text(label)
                    .font(DS.Typography.label)
                    .tracking(1.2)
                    .foregroundStyle(hot ? DS.Palette.accent : DS.Palette.text4)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(value)
                    .font(DS.Typography.numeric)
                    .foregroundStyle(hot ? DS.Palette.accentBright : DS.Palette.text1)
                if !unit.isEmpty {
                    Text(unit)
                        .font(DS.Typography.label)
                        .foregroundStyle(DS.Palette.text4)
                }
            }
        }
        .padding(11)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
            ZStack {
                CutCornerShape(cut: 10).fill(hot ? DS.Palette.accentSoft : DS.Palette.card)
                if hot {
                    CutCornerShape(cut: 10).fill(
                        LinearGradient(colors: [DS.Palette.accent.opacity(0.10), .clear],
                                       startPoint: .topLeading, endPoint: .bottomTrailing))
                }
            }
        }
        .overlay {
            CutCornerShape(cut: 10)
                .stroke(hot ? DS.Palette.accent.opacity(0.34) : DS.Palette.separator, lineWidth: 1)
        }
        .clipShape(CutCornerShape(cut: 10))
    }
}

/// 三格统计条。
struct LSStatStrip: View {
    struct Item {
        var value: String
        var label: String
        var hot: Bool = false
    }

    let items: [Item]

    var body: some View {
        HStack(spacing: 0) {
            ForEach(items.indices, id: \.self) { i in
                VStack(spacing: 5) {
                    Text(items[i].value)
                        .font(DS.Typography.numericSmall)
                        .foregroundStyle(items[i].hot ? DS.Palette.accent : DS.Palette.text1)
                    Text(items[i].label)
                        .font(DS.Typography.label)
                        .tracking(1)
                        .foregroundStyle(DS.Palette.text4)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 10)
                if i < items.count - 1 {
                    Rectangle().fill(DS.Palette.separator).frame(width: 1)
                }
            }
        }
        .background(DS.Palette.card)
        .overlay(Rectangle().stroke(DS.Palette.separator, lineWidth: 1))
    }
}

// MARK: - 列表

enum LSTaskState: Equatable {
    case todo, running, done, locked
}

struct LSTaskTick: View {
    let state: LSTaskState

    var body: some View {
        Group {
            switch state {
            case .todo:
                Rectangle().stroke(DS.Palette.hairline, lineWidth: 1)
            case .running:
                Rectangle()
                    .stroke(DS.Palette.accent, lineWidth: 1)
                    .overlay(Rectangle().stroke(DS.Palette.accent.opacity(0.18), lineWidth: 4).padding(1))
            case .done:
                ZStack {
                    Rectangle().fill(DS.Palette.accent)
                    Image(systemName: "checkmark")
                        .font(.system(size: 8, weight: .bold))
                        .foregroundStyle(.white)
                }
            case .locked:
                Rectangle().fill(Color(hex: 0x191D23))
                    .overlay(Rectangle().stroke(DS.Palette.separator, lineWidth: 1))
            }
        }
        .frame(width: 16, height: 16)
    }
}

struct LSTaskRow: View {
    let title: String
    var chips: [(String, Color)] = []
    var state: LSTaskState = .todo
    var tail: String? = nil

    var body: some View {
        HStack(alignment: .top, spacing: 9) {
            LSTaskTick(state: state)
                .padding(.top, 2)
            VStack(alignment: .leading, spacing: 6) {
                Text(title)
                    .font(DS.Typography.body)
                    .foregroundStyle(state == .done ? DS.Palette.text4 : DS.Palette.text1)
                    .strikethrough(state == .done)
                    .lineLimit(2)
                if !chips.isEmpty {
                    HStack(spacing: 5) {
                        ForEach(chips.indices, id: \.self) { i in
                            Chip(text: chips[i].0, tint: chips[i].1)
                        }
                    }
                }
            }
            Spacer(minLength: 4)
            if let tail {
                Text(tail)
                    .font(DS.Typography.label)
                    .foregroundStyle(state == .running ? DS.Palette.brass : DS.Palette.text4)
                    .padding(.top, 2)
            }
        }
        .padding(.vertical, 9)
        .overlay(alignment: .bottom) {
            Rectangle().fill(DS.Palette.separator).frame(height: 1)
        }
    }
}

/// 功能入口的统一微缩图标：同尺寸方框、同粗细描边、左上角一道红刻度。
/// 所有入口（仪表盘快捷、Hub 列表、我的路由）共用，避免出现大小不一的杂牌图标。
struct LSIconBadge: View {
    let systemName: String
    var size: CGFloat = 26
    var tint: Color = DS.Palette.accent

    var body: some View {
        Image(systemName: systemName)
            // 统一线性描边：只用空心 SF Symbol，不加 .fill，字重固定 regular。
            .font(.system(size: size * 0.46, weight: .regular))
            .symbolRenderingMode(.monochrome)
            .foregroundStyle(tint)
            .frame(width: size, height: size)
            .background(DS.Palette.card3.opacity(0.55))
            .overlay(Rectangle().stroke(DS.Palette.separator, lineWidth: 1))
            .overlay(alignment: .topLeading) {
                Rectangle()
                    .fill(tint)
                    .frame(width: size * 0.22, height: 1)
            }
            .accessibilityHidden(true)
    }
}

struct LSNavRow<Destination: View>: View {
    let icon: String
    let title: String
    var subtitle: String? = nil
    var trailing: String? = nil
    @ViewBuilder var destination: Destination

    var body: some View {
        NavigationLink {
            destination
        } label: {
            HStack(spacing: 11) {
                LSIconBadge(systemName: icon, size: 28)
                VStack(alignment: .leading, spacing: 4) {
                    Text(title)
                        .font(DS.Typography.bodyStrong)
                        .foregroundStyle(DS.Palette.text1)
                    if let subtitle, !subtitle.isEmpty {
                        Text(subtitle)
                            .font(DS.Typography.small)
                            .foregroundStyle(DS.Palette.text4)
                            .lineLimit(1)
                    }
                }
                Spacer(minLength: 4)
                if let trailing {
                    Text(trailing)
                        .font(DS.Typography.label)
                        .foregroundStyle(DS.Palette.text4)
                }
                Text("›")
                    .font(.system(size: 14))
                    .foregroundStyle(DS.Palette.text5)
            }
            .padding(.vertical, 11)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

// MARK: - 入口磁贴与折叠（按钮做减法）

/// 两列入口磁贴：图标 + 标题 + 一行副标题。
/// 用于各 Hub 与主页的「常用」区，替代一长串并列的行内按钮。
struct LSEntryTile<Destination: View>: View {
    let icon: String
    let title: String
    var subtitle: String? = nil
    var trailing: String? = nil
    @ViewBuilder var destination: Destination

    var body: some View {
        NavigationLink {
            destination
        } label: {
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .top, spacing: 8) {
                    LSIconBadge(systemName: icon, size: 26)
                    Spacer(minLength: 0)
                    if let trailing {
                        Text(trailing)
                            .font(DS.Typography.tag)
                            .tracking(1)
                            .foregroundStyle(DS.Palette.text5)
                    }
                }
                VStack(alignment: .leading, spacing: 3) {
                    Text(title)
                        .font(DS.Typography.bodyStrong)
                        .foregroundStyle(DS.Palette.text1)
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                    if let subtitle, !subtitle.isEmpty {
                        Text(subtitle)
                            .font(DS.Typography.small)
                            .foregroundStyle(DS.Palette.text4)
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                    }
                }
            }
            .padding(11)
            .frame(maxWidth: .infinity, minHeight: 84, alignment: .topLeading)
            .background { CutCornerShape(cut: DS.Radius.cutSmall).fill(DS.Palette.card) }
            .overlay {
                CutCornerShape(cut: DS.Radius.cutSmall).stroke(DS.Palette.separator, lineWidth: 1)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

/// 折叠行：把同类次要入口收起来，默认只露出主要操作。
struct LSExpandRow: View {
    let title: String
    var count: Int? = nil
    let expanded: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: expanded ? "chevron.up" : "chevron.down")
                    .font(.system(size: 9, weight: .bold))
                    .foregroundStyle(DS.Palette.text4)
                Text(title)
                    .font(DS.Typography.label)
                    .tracking(1.2)
                    .foregroundStyle(DS.Palette.text3)
                if let count, !expanded {
                    Text("+\(count)")
                        .font(DS.Typography.tag)
                        .foregroundStyle(DS.Palette.accent)
                }
                Spacer(minLength: 0)
                Text(expanded ? "收起" : "展开")
                    .font(DS.Typography.tag)
                    .tracking(1)
                    .foregroundStyle(DS.Palette.text5)
            }
            .padding(.vertical, 10)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

/// 卡片内的分组小标题：把一长串入口切成 2–3 段，保持页面节奏。
struct LSCardGroupLabel: View {
    let text: String

    var body: some View {
        HStack(spacing: 7) {
            Rectangle()
                .fill(DS.Palette.accent.opacity(0.65))
                .frame(width: 2, height: 9)
            Text(text)
                .font(DS.Typography.label)
                .tracking(1.4)
                .foregroundStyle(DS.Palette.text4)
            Rectangle()
                .fill(DS.Palette.separator)
                .frame(height: 1)
        }
        .padding(.top, 10)
        .padding(.bottom, 2)
    }
}

struct LSRouteRow<Destination: View>: View {
    let title: String
    var subtitle: String? = nil
    var value: String? = nil
    var icon: String? = nil
    @ViewBuilder var destination: Destination

    var body: some View {
        NavigationLink {
            destination
        } label: {
            HStack(spacing: 10) {
                if let icon {
                    LSIconBadge(systemName: icon, size: 24)
                }
                VStack(alignment: .leading, spacing: 3) {
                    Text(title)
                        .font(DS.Typography.body)
                        .foregroundStyle(DS.Palette.text2)
                    if let subtitle, !subtitle.isEmpty {
                        Text(subtitle)
                            .font(DS.Typography.small)
                            .foregroundStyle(DS.Palette.text5)
                    }
                }
                Spacer()
                if let value {
                    Text(value)
                        .font(DS.Typography.label)
                        .foregroundStyle(DS.Palette.text4)
                }
                Text("›")
                    .font(.system(size: 13))
                    .foregroundStyle(DS.Palette.text5)
            }
            .padding(.vertical, 10)
            .overlay(alignment: .bottom) {
                Rectangle().fill(DS.Palette.separator).frame(height: 1)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

// MARK: - 旧组件兼容（Focus / Health / Sync 页仍在用）

struct SectionHeader: View {
    let title: String
    var subtitle: String? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title)
                .font(DS.Typography.sectionTitle)
                .tracking(0.8)
                .foregroundStyle(DS.Palette.text2)
            if let subtitle, !subtitle.isEmpty {
                Text(subtitle)
                    .font(DS.Typography.label)
                    .tracking(1)
                    .foregroundStyle(DS.Palette.text4)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct StatTile: View {
    let title: String
    let value: String
    var unit: String? = nil
    var icon: String
    var tint: Color = DS.Palette.accent

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 5) {
                Image(systemName: icon).font(.system(size: 9))
                Text(title)
                    .font(DS.Typography.label)
                    .tracking(1)
            }
            .foregroundStyle(tint.opacity(0.9))

            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text(value).font(DS.Typography.numeric)
                if let unit {
                    Text(unit).font(DS.Typography.label).foregroundStyle(DS.Palette.text4)
                }
            }
        }
        .padding(11)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(DS.Palette.card)
        .overlay(Rectangle().stroke(DS.Palette.separator, lineWidth: 1))
    }
}

struct EmptyStateView: View {
    let icon: String
    let title: String
    var message: String? = nil

    var body: some View {
        VStack(spacing: 10) {
            ZStack {
                Rectangle()
                    .stroke(DS.Palette.hairline, lineWidth: 1)
                    .frame(width: 34, height: 34)
                    .rotationEffect(.degrees(45))
                Image(systemName: icon)
                    .font(.system(size: 13))
                    .foregroundStyle(DS.Palette.text4)
            }
            .padding(.bottom, 4)
            Text(title)
                .font(DS.Typography.bodyStrong)
                .foregroundStyle(DS.Palette.text3)
            if let message {
                Text(message)
                    .font(DS.Typography.small)
                    .foregroundStyle(DS.Palette.text5)
                    .multilineTextAlignment(.center)
                    .lineSpacing(3)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 26)
        .overlay {
            Rectangle()
                .stroke(style: StrokeStyle(lineWidth: 1, dash: [4, 4]))
                .foregroundStyle(DS.Palette.hairline.opacity(0.6))
        }
    }
}

struct ErrorBanner: View {
    let message: String
    var onRetry: (() -> Void)? = nil

    var body: some View {
        HStack(alignment: .top, spacing: 9) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 11))
                .foregroundStyle(DS.Palette.danger)
            Text(message)
                .font(DS.Typography.small)
                .foregroundStyle(DS.Palette.text3)
                .frame(maxWidth: .infinity, alignment: .leading)
            if let onRetry {
                Button("重试", action: onRetry)
                    .font(DS.Typography.label)
                    .buttonStyle(.plain)
                    .foregroundStyle(DS.Palette.danger)
            }
        }
        .padding(11)
        .background(DS.Palette.danger.opacity(0.07))
        .overlay(Rectangle().stroke(DS.Palette.danger.opacity(0.34), lineWidth: 1))
    }
}

/// 未实现页的占位，保持旧签名。
struct PhasePlaceholder: View {
    let page: String
    let icon: String
    let phase: String
    var note: String?

    var body: some View {
        LSPage(no: "—", en: "PLACEHOLDER", title: page, subtitle: note ?? "原生页面骨架已就位，功能按阶段落地。") {
            EmptyStateView(icon: icon, title: page, message: note)
            LSTag(text: phase, tone: .ghost)
        }
    }
}

// MARK: - 1.1.0 克制主行动卡 & 轻触觉

/// 每屏至多一张的主行动卡：保留 PRTS 切角与深墨底，仅用单侧强调条拉出权重，不堆砌多层光效。
struct DSHeroCard<Content: View>: View {
    @Environment(\.studyUIStyle) private var uiStyle
    var accent: Color = DS.Palette.accent
    var padding: CGFloat = 16
    @ViewBuilder let content: () -> Content

    var body: some View {
        let bento = uiStyle == .bento
        let shape = bento ? AnyShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
                          : AnyShape(CutCornerShape(cut: DS.Radius.cut))
        VStack(alignment: .leading, spacing: 0) {
            content()
        }
        .padding(padding)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(bento ? DS.Palette.card : DS.Palette.card3)
        .overlay(alignment: .leading) {
            if !bento { Rectangle().fill(accent).frame(width: 3) }
        }
        .clipShape(shape)
        .overlay {
            shape.stroke(bento ? DS.Palette.separator : DS.Palette.hairline, lineWidth: 1)
        }
    }
}

enum DSHaptics {
    static func tap() {
        #if canImport(UIKit)
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        #endif
    }

    static func light() {
        tap()
    }

    static func success() {
        #if canImport(UIKit)
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        #endif
    }
}

/// 只有动作词使用下划线。整句共用一个点击区域，换行后仍能直接操作。
struct GuideSentence: View {
    let before: String
    let link: String
    var after = ""
    let action: () -> Void

    var body: some View {
        let word = Text(link).bold().underline().foregroundColor(DS.Palette.accent)
        Button(action: action) {
            Text("\(before)\(word)\(after)")
                .font(.subheadline).lineSpacing(4).monospacedDigit()
                .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                .foregroundStyle(DS.Palette.text2)
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                .contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityHint(link)
    }
}
