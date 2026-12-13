import SwiftUI
import UIKit

// =========================================================
// 设计令牌 · 拉普兰德 / PRTS
// 视觉基准：outputs/08-视觉样张-拉普兰德.html（V1）
// 规则：页面只引用 DS 里的颜色/字号/间距/组件，不写裸值。
// =========================================================

enum DS {
    enum Palette {
        private static func pair(_ night: UInt32, _ day: UInt32) -> Color {
            Color(uiColor: UIColor { trait in
                let hex = trait.userInterfaceStyle == .light ? day : night
                return UIColor(red:CGFloat(hex >> 16) / 255,green:CGFloat((hex >> 8) & 255) / 255,
                               blue:CGFloat(hex & 255) / 255,alpha:1)
            })
        }
        static let void = pair(0x05060A,0xEFF2F3)
        static let canvas = pair(0x080A0D,0xF5F6F4)
        static let card = pair(0x0C0E12,0xFFFFFF)
        static let card3 = pair(0x151920,0xEBF0F2)
        static let raised = pair(0x1A1F26,0xE3E9ED)

        static let accent = Color(hex: 0xC8102E)
        static let accentDeep = Color(hex: 0x7C0A1C)
        static let accentBright = pair(0xFF3B52,0xA61030)
        static let accentSoft = Color(hex: 0xC8102E, opacity: 0.10)
        static let rust = Color(hex: 0xA8492F)
        static let rustSoft = Color(hex: 0xA8492F, opacity: 0.14)
        static let brass = pair(0xE2C078,0x815600)

        static let success = pair(0x56D492,0x136648)
        static let warning = pair(0xE0A33E,0x894E00)
        static let danger = pair(0xE2504B,0xAD2131)
        static let cold = pair(0x8FA3AD,0x3E606D)

        static let text1 = pair(0xF5F6F8,0x17232C)
        static let text2 = pair(0xCFD4DC,0x31404D)
        static let text3 = pair(0x9BA3AF,0x435563)
        static let text4 = pair(0x747D8A,0x536471)
        static let text5 = pair(0x525A66,0x596A77)

        static let separator = Color.primary.opacity(0.08)
        static let hairline = Color.primary.opacity(0.16)
        static let grid = Color.primary.opacity(0.025)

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
        static let page: CGFloat = 18
    }

    enum Radius {
        static let card: CGFloat = 2
        static let button: CGFloat = 2
        static let chip: CGFloat = 0
        static let cut: CGFloat = 14
        static let cutSmall: CGFloat = 9
    }

    enum Typography {
        static let pageTitle = Font.system(size: 20, weight: .bold)
        static let cardTitle = Font.system(size: 15, weight: .bold)
        static let heroTitle = Font.system(size: 16.5, weight: .bold)
        static let sectionTitle = Font.system(size: 12.5, weight: .bold)
        /// 题干、解析、古诗文等长阅读正文（15pt 紧凑清晰）
        static let reading = Font.system(size: 15, weight: .regular)
        /// 卡片摘要与常规正文（13.5pt）
        static let body = Font.system(size: 13.5, weight: .regular)
        static let bodyStrong = Font.system(size: 13.5, weight: .medium)
        /// 次要元信息（12pt）
        static let caption = Font.system(size: 12, weight: .regular)
        static let small = Font.system(size: 11, weight: .regular)
        static let label = Font.system(size: 9.5, weight: .semibold, design: .monospaced)
        static let tag = Font.system(size: 8.5, weight: .bold, design: .monospaced)
        static let numeric = Font.system(size: 24, weight: .semibold, design: .monospaced).monospacedDigit()
        static let numericLarge = Font.system(size: 34, weight: .semibold, design: .monospaced).monospacedDigit()
        static let numericSmall = Font.system(size: 16, weight: .semibold, design: .monospaced).monospacedDigit()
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

// MARK: - 背景

/// 近黑底 + 自定义全局背景图（可选）+ 26pt 细网格 + 顶部红晕 + 极淡扫描线。
struct LSBackground: View {
    @Environment(\.colorScheme) private var scheme
    @ObservedObject private var wp = TodayOSWallpaperStore.shared
    @ObservedObject private var appearance = TodayOSAppearanceStore.shared

    var body: some View {
        ZStack {
            (scheme == .dark && appearance.isOLEDNightActive ? Color.black : DS.Palette.canvas)
            if let img = wp.wallpaperImage, scheme == .light || !appearance.isOLEDNightActive {
                Image(uiImage: img)
                    .resizable()
                    .scaledToFill()
                    .ignoresSafeArea()
                (scheme == .light ? Color.white.opacity(max(0.78,wp.dimOpacity)) : Color.black.opacity(wp.dimOpacity))
                    .ignoresSafeArea()
            }
            Canvas { ctx, size in
                var p = Path()
                var x: CGFloat = 0
                while x <= size.width {
                    p.move(to: CGPoint(x: x, y: 0))
                    p.addLine(to: CGPoint(x: x, y: size.height))
                    x += 26
                }
                var y: CGFloat = 0
                while y <= size.height {
                    p.move(to: CGPoint(x: 0, y: y))
                    p.addLine(to: CGPoint(x: size.width, y: y))
                    y += 26
                }
                ctx.stroke(p, with: .color(DS.Palette.grid), lineWidth: 1)
            }
            RadialGradient(colors: [DS.Palette.accent.opacity(0.10), .clear],
                           center: .topTrailing,
                           startRadius: 8,
                           endRadius: 430)
            if scheme == .dark {
                LinearGradient(colors: [Color.black.opacity(0.18), .clear, Color.black.opacity(0.28)],
                               startPoint: .top, endPoint: .bottom)
            }
        }
        .ignoresSafeArea()
    }
}

// MARK: - 页面骨架

struct LSPageHeader: View {
    let no: String
    let en: String
    let title: String
    var subtitle: String? = nil
    var sideTop: String? = nil
    var sideBottom: String? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 7) {
                Rectangle()
                    .fill(DS.Palette.accent)
                    .frame(width: 4, height: 4)
                    .rotationEffect(.degrees(45))
                Text("\(en) / \(no)")
                    .font(DS.Typography.label)
                    .tracking(2.2)
                    .foregroundStyle(DS.Palette.accent)
            }
            HStack(alignment: .bottom) {
                VStack(alignment: .leading, spacing: 7) {
                    Text(title)
                        .font(DS.Typography.pageTitle)
                        .foregroundStyle(DS.Palette.text1)
                        .lineLimit(2)
                        .minimumScaleFactor(0.82)
                    if let subtitle {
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
                            .foregroundStyle(DS.Palette.text4)
                        if let sideBottom {
                            Text(sideBottom)
                                .font(DS.Typography.label)
                                .foregroundStyle(DS.Palette.brass)
                        }
                    }
                    .padding(.bottom, 2)
                }
            }
            .padding(.top, 9)
            Rectangle()
                .fill(DS.Palette.separator)
                .frame(height: 1)
                .padding(.top, 13)
        }
        .padding(.bottom, 12)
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
        ZStack {
            LSBackground()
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
                                    Text("BACK")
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
                    VStack(alignment: .leading, spacing: DS.Spacing.md) {
                        content
                    }
                }
                .padding(.horizontal, DS.Spacing.page)
                .padding(.top, back ? 2 : 14)
                .padding(.bottom, 30)
            }
            .scrollIndicators(.hidden)
            // 底部导航是浮层。即使某些系统版本没把它的高度算进滚动安全区，
            // 也留出这段余量，保证最后一屏内容（如主页快捷入口）不会被挡住、点不到。
            .contentMargins(.bottom, 32, for: .scrollContent)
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
    var padding: CGFloat = 14
    var cut: CGFloat = DS.Radius.cut
    @ViewBuilder var content: Content

    var body: some View {
        content
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background {
                ZStack {
                    CutCornerShape(cut: cut).fill(DS.Palette.card)
                    CutCornerShape(cut: cut).fill(
                        LinearGradient(colors: [Color.white.opacity(0.025), .clear],
                                       startPoint: .topLeading, endPoint: .bottomTrailing)
                    )
                }
            }
            .overlay {
                CutCornerShape(cut: cut).stroke(DS.Palette.separator, lineWidth: 1)
            }
            .overlay(alignment: .topLeading) {
                CornerTick()
            }
            .clipShape(CutCornerShape(cut: cut))
    }
}

struct CornerTick: View {
    var body: some View {
        Path { p in
            p.move(to: CGPoint(x: 0, y: 15))
            p.addLine(to: CGPoint(x: 0, y: 0))
            p.addLine(to: CGPoint(x: 15, y: 0))
        }
        .stroke(DS.Palette.brass.opacity(0.55), lineWidth: 1)
        .frame(width: 15, height: 15)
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
            Text(index)
                .font(DS.Typography.label)
                .foregroundStyle(DS.Palette.accent)
            Text(title)
                .font(DS.Typography.sectionTitle)
                .tracking(0.8)
                .foregroundStyle(DS.Palette.text2)
            Rectangle()
                .fill(LinearGradient(colors: [DS.Palette.separator, .clear],
                                     startPoint: .leading, endPoint: .trailing))
                .frame(height: 1)
            if let trailing {
                Text(trailing)
                    .font(DS.Typography.label)
                    .foregroundStyle(DS.Palette.text4)
            }
        }
        .padding(.top, 4)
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
    let text: String
    var tone: LSTagTone = .red

    var body: some View {
        Text(text)
            .font(DS.Typography.tag)
            .tracking(1.5)
            .foregroundStyle(tone.text)
            .padding(.horizontal, 9)
            .padding(.vertical, 5)
            .background { ParallelogramShape().fill(tone.fill) }
            .overlay {
                if tone == .ghost {
                    ParallelogramShape().stroke(DS.Palette.hairline, lineWidth: 1)
                }
            }
            .clipShape(ParallelogramShape())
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
        case .primary: return .white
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
        configuration.label
            .font(.system(size: compact ? 10.5 : 12, weight: .semibold))
            .foregroundStyle(kind.foreground)
            .padding(.horizontal, compact ? 10 : 14)
            .padding(.vertical, compact ? 8 : 11)
            .background { CutCornerShape(cut: DS.Radius.cutSmall).fill(kind.background) }
            .overlay {
                CutCornerShape(cut: DS.Radius.cutSmall).stroke(kind.border, lineWidth: 1)
            }
            .clipShape(CutCornerShape(cut: DS.Radius.cutSmall))
            .opacity(configuration.isPressed ? 0.82 : 1)
            .animation(.easeOut(duration: 0.18), value: configuration.isPressed)
    }
}

/// 禁用态样式（配对 `disabled` 使用）。
struct LSDisabledButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 12, weight: .semibold))
            .foregroundStyle(DS.Palette.text5)
            .padding(.horizontal, 14)
            .padding(.vertical, 11)
            .background { CutCornerShape(cut: DS.Radius.cutSmall).fill(Color(hex: 0x20242B)) }
            .overlay {
                CutCornerShape(cut: DS.Radius.cutSmall).stroke(DS.Palette.separator, lineWidth: 1)
            }
            .clipShape(CutCornerShape(cut: DS.Radius.cutSmall))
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

/// 工具条主行动：红实心，高 44pt，宽度随文案（不强制全宽）。
struct LSToolbarPrimaryButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 12, weight: .semibold))
            .foregroundStyle(.white)
            .padding(.horizontal, 18)
            .frame(height: 44)
            .background { CutCornerShape(cut: DS.Radius.cutSmall).fill(DS.Palette.accent) }
            .overlay {
                CutCornerShape(cut: DS.Radius.cutSmall)
                    .stroke(Color.white.opacity(0.08), lineWidth: 1)
            }
            .clipShape(CutCornerShape(cut: DS.Radius.cutSmall))
            .opacity(configuration.isPressed ? 0.82 : 1)
            .animation(.easeOut(duration: 0.18), value: configuration.isPressed)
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
                    if let subtitle {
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
                    if let subtitle {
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
                    if let subtitle {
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
            if let subtitle {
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
    var accent: Color = DS.Palette.accent
    var padding: CGFloat = 16
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            content()
        }
        .padding(padding)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(DS.Palette.card3)
        .overlay(alignment: .leading) {
            Rectangle().fill(accent).frame(width: 3)
        }
        .clipShape(CutCornerShape(cut: DS.Radius.cut))
        .overlay {
            CutCornerShape(cut: DS.Radius.cut)
                .stroke(DS.Palette.hairline, lineWidth: 1)
        }
    }
}

enum DSHaptics {
    static func tap() {
        #if canImport(UIKit)
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        #endif
    }

    static func success() {
        #if canImport(UIKit)
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        #endif
    }
}
