//
//  PRTSLaunchView.swift
//  StudyHelper · PRTS 启封启动页
//
//  设计基准：1179 × 2556 @3x = 393 × 852 pt，总时长 2.72 s，结束硬切主页。
//  主视觉：项目既有 PRTS 标识 PRTSMark（源文件 prts-bot.png，取自 FocusLock/app）。
//  副标：STUDYHELPER，紧字距，只作副标。
//

import SwiftUI
import Foundation

// MARK: - 设计常量

enum PRTS {
    static let bone = Color(red: 0xE8 / 255, green: 0xE5 / 255, blue: 0xDE / 255)
    static let red  = Color(red: 0xC8 / 255, green: 0x10 / 255, blue: 0x2E / 255)
    static let ink  = Color(red: 0x07 / 255, green: 0x07 / 255, blue: 0x08 / 255)
    static let warm = Color(red: 1.0, green: 0.975, blue: 0.93)
    static let dayPaper = Color(red: 0xF4 / 255, green: 0xF6 / 255, blue: 0xF7 / 255)
    static let dayPaperEdge = Color(red: 0xE7 / 255, green: 0xEC / 255, blue: 0xF0 / 255)
    static let dayInk = Color(red: 0x13 / 255, green: 0x1E / 255, blue: 0x28 / 255)
    static let dayGold = Color(red: 0x9A / 255, green: 0x6B / 255, blue: 0x12 / 255)

    static let canvasW: CGFloat = 393
    static let canvasH: CGFloat = 852
    static let margin: CGFloat = 36
    static let duration: Double = 2.72
    static let markSize: CGFloat = 160          // 480px / 3
    static let markCenterY: CGFloat = 343.33    // 1030px / 3
}

/// 启动初始化同步协调器：让启动页真正等待核心数据同步与资源预热完成后再进入主页（附弱网超时兜底）。
@MainActor
final class AppBootstrapCoordinator: ObservableObject {
    static let shared = AppBootstrapCoordinator()

    @Published var progress: Double = 0.08
    @Published var statusText: String = "正在唤醒本地档案..."
    @Published var isReady: Bool = false
    @Published var localCount: Int?
    @Published var entered = false
    var trendShown = false

    func update(progress: Double, status: String) {
        self.progress = min(1.0, max(self.progress, progress))
        self.statusText = status
    }

    func markReady() {
        self.progress = 1.0
        self.statusText = "初始化已完成"
        self.isReady = true
    }
}

// MARK: - 入口

struct PRTSLaunchView: View {
    var onFinish: () -> Void

    @AppStorage(AppSettingKey.studyTone) private var tone = StudyTone.night
    @ObservedObject private var bootstrap = AppBootstrapCoordinator.shared
    @Environment(\.colorScheme) private var systemScheme
    @Environment(\.studyAllowsMotion) private var allowsMotion
    @State private var start = Date()
    @State private var didFinish = false

    private var isDay: Bool {
        switch tone {
        case .day: return true
        case .night: return false
        case .system: return systemScheme == .light
        }
    }

    var body: some View {
        ZStack {
            RadialGradient(
                colors: isDay
                    ? [Color.white, PRTS.dayPaper, PRTS.dayPaperEdge]
                    : [Color(red: 0x0D / 255, green: 0x0D / 255, blue: 0x0F / 255), PRTS.ink],
                center: .init(x: 0.5, y: 0.36),
                startRadius: 0, endRadius: 420
            )
            .ignoresSafeArea()

            TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: !allowsMotion)) { ctx in
                let t = !allowsMotion ? 2.56
                                    : min(PRTS.duration, ctx.date.timeIntervalSince(start) * 2.4)
                PRTSCanvas(t: t, isDay: isDay)
            }
            .ignoresSafeArea()

            PRTSGrain(isDay: isDay).opacity(isDay ? 0.035 : 0.05).blendMode(isDay ? .multiply : .overlay).allowsHitTesting(false)
            RadialGradient(
                colors: [.clear, isDay ? PRTS.dayInk.opacity(0.08) : .black.opacity(0.55)],
                center: .center, startRadius: 150, endRadius: 560
            )
            .allowsHitTesting(false)

            // 底部实时同步状态条
            VStack {
                Spacer()
                VStack(spacing: DS.Spacing.sm) {
                    if let count = bootstrap.localCount {
                        Text(count == 0 ? "今天还没有安排" : "今天有 \(count) 项安排")
                            .font(.headline).foregroundStyle(isDay ? PRTS.dayInk : PRTS.bone)
                        Text("轻触进入总览 · 其余内容在后台载入")
                            .font(.footnote).foregroundStyle(isDay ? PRTS.dayGold : PRTS.bone)
                            .padding(.bottom,DS.Spacing.md)
                    }
                    HStack {
                        Text(bootstrap.statusText)
                            .font(DS.Typography.micro.monospaced().weight(.semibold))
                            .foregroundStyle((isDay ? PRTS.dayInk : PRTS.bone).opacity(0.82))
                        Spacer()
                        Text("\(Int(bootstrap.progress * 100))%")
                            .font(DS.Typography.micro.monospaced().weight(.bold))
                            .foregroundStyle(isDay ? PRTS.dayGold : DS.Palette.accent)
                    }
                    GeometryReader { g in
                        ZStack(alignment: .leading) {
                            Capsule().fill((isDay ? PRTS.dayInk : Color.white).opacity(0.12))
                            Capsule()
                                .fill(isDay ? PRTS.dayGold : DS.Palette.accent)
                                .frame(width: max(8, g.size.width * bootstrap.progress))
                                .animation(allowsMotion ? .easeOut(duration: 0.22) : nil, value: bootstrap.progress)
                        }
                    }
                    .frame(height: 3.5)
                }
                .padding(.horizontal, 36)
                .padding(.bottom, 52)
            }
        }
        .background(isDay ? PRTS.dayPaper : PRTS.ink)
        .contentShape(Rectangle())
        .onTapGesture {
            if bootstrap.isReady || bootstrap.localCount != nil {
                finish()
            }
        }
        .task {
            if allowsMotion { try? await Task.sleep(nanoseconds: 1_080_000_000) }
            let deadline = Date().addingTimeInterval(9.0)
            while bootstrap.localCount == nil && !bootstrap.isReady && Date() < deadline {
                guard !Task.isCancelled else { return }
                try? await Task.sleep(nanoseconds: 80_000_000)
            }
            guard !Task.isCancelled else { return }
            finish()
        }
    }

    private func finish() {
        guard !didFinish else { return }
        didFinish = true
        bootstrap.entered = true
        var tx = Transaction()
        tx.disablesAnimations = true
        withTransaction(tx) { onFinish() }
    }
}

// MARK: - 画布

struct PRTSCanvas: View {
    let t: Double
    var isDay: Bool = false

    private var fg: Color { isDay ? PRTS.dayInk : PRTS.bone }
    private var accent: Color { isDay ? PRTS.dayGold : PRTS.red }

    var body: some View {
        GeometryReader { geo in
            let s = min(geo.size.width / PRTS.canvasW, geo.size.height / PRTS.canvasH)
            ZStack(alignment: .topLeading) {
                scanBand
                metaTop
                markBlock
                subBlock
                cutLine
            }
            .frame(width: PRTS.canvasW, height: PRTS.canvasH)
            .scaleEffect(s)
            .frame(width: geo.size.width, height: geo.size.height)
        }
    }

    // 扫描光带
    private var scanBand: some View {
        LinearGradient(colors: [.clear, fg.opacity(isDay ? 0.025 : 0.02),
                                fg.opacity(isDay ? 0.065 : 0.055), fg.opacity(isDay ? 0.025 : 0.02), .clear],
                       startPoint: .top, endPoint: .bottom)
            .frame(height: 173)
            .frame(width: PRTS.canvasW)
            .offset(y: -62 + CGFloat(easeOutCubic(min(max(t / PRTS.duration, 0), 1))) * 380)
            .blendMode(isDay ? .multiply : .plusLighter)
    }

    private var metaTop: some View {
        HStack {
            Text("RHODES ISLAND")
            Spacer()
            Text("PRTS · TERMINAL 04").opacity(0.76)
        }
        .font(.system(size: 8, weight: .regular))
        .tracking(3.2)
        .foregroundStyle(fg.opacity(isDay ? 0.56 : 0.42))
        .frame(width: PRTS.canvasW - PRTS.margin * 2)
        .position(x: PRTS.canvasW / 2, y: 95.3)
        .opacity(0.18 + 0.30 * smoothstep(seg(t, 0.30, 1.10)))
    }

    // 主视觉：PRTS 标识，自上而下描线 + 收尾点亮
    private var markBlock: some View {
        let p = easeOutCubic(seg(t, 0.04, 0.98))
        let ign = smoothstep(seg(t, 2.34, 2.52))
        return ZStack {
            // 收尾晕染
            RadialGradient(colors: [accent.opacity(isDay ? 0.24 : 0.42), accent.opacity(0.08), .clear],
                           center: .center, startRadius: 0, endRadius: 217)
                .frame(width: 433, height: 433)
                .blur(radius: 10)
                .opacity(0.24 * smoothstep(seg(t, 2.26, 2.60)))
                .allowsHitTesting(false)

            // 首帧淡影（与 LaunchScreen 衔接）
            markImage
                .opacity(0.10 * (1 - p))

            // 描线层
            markImage
                .mask(revealMask(p))

            // 点亮层
            markImage
                .brightness(isDay ? -0.08 : 0.32)
                .opacity((isDay ? 0.22 : 0.34) * ign)

            // 推进亮边
            Rectangle()
                .fill(LinearGradient(colors: [.clear, fg.opacity(0.75),
                                              (isDay ? PRTS.dayGold : Color.white).opacity(0.92), fg.opacity(0.75), .clear],
                                     startPoint: .leading, endPoint: .trailing))
                .frame(width: PRTS.markSize, height: 0.67)
                .offset(y: -PRTS.markSize / 2 + p * PRTS.markSize)
                .opacity(p > 0 && p < 1 ? 0.9 * sin(Double.pi * p) : 0)
        }
        .frame(width: PRTS.markSize, height: PRTS.markSize)
        .position(x: PRTS.canvasW / 2, y: PRTS.markCenterY)
    }

    @ViewBuilder
    private var markImage: some View {
        if isDay {
            Image("PRTSMarkDay")
                .resizable()
                .interpolation(.high)
                .scaledToFit()
                .frame(width: PRTS.markSize, height: PRTS.markSize)
        } else {
            Image("PRTSMark")
                .resizable()
                .interpolation(.high)
                .scaledToFit()
                .frame(width: PRTS.markSize, height: PRTS.markSize)
                .colorMultiply(PRTS.warm)
        }
    }

    private func revealMask(_ p: Double) -> LinearGradient {
        let a = CGFloat(min(max(p, 0), 0.986))
        let b = min(1, a + 0.014)
        return LinearGradient(stops: [
            .init(color: .black, location: 0),
            .init(color: .black, location: a),
            .init(color: .clear, location: b)
        ], startPoint: .top, endPoint: .bottom)
    }

    // 副标 STUDYHELPER
    private var subBlock: some View {
        let p = easeOutCubic(seg(t, 0.52, 1.22))
        let em = 0.36 - 0.14 * easeOutCubic(seg(t, 0.52, 1.42))
        let size: CGFloat = 11.33
        let tracking = size * CGFloat(em)
        return VStack(spacing: 7.33) {
            Text("TODAY OS")
                .font(.system(size: size, weight: isDay ? .medium : .light))
                .tracking(tracking)
                .offset(x: tracking / 2)
                .foregroundStyle(fg.opacity(isDay ? 0.88 : 0.80))
                .offset(y: (1 - p) * 13)
                .opacity(p)
            Rectangle()
                .fill(accent.opacity(0.88))
                .frame(width: 8 * easeOutCubic(seg(t, 0.94, 1.38)), height: 0.67)
        }
        .frame(width: PRTS.canvasW)
        .position(x: PRTS.canvasW / 2, y: 455)
    }

    // 启封切线
    private var cutLine: some View {
        let p = easeOutCubic(seg(t, 2.38, 2.56))
        return LinearGradient(colors: [fg.opacity(0), fg.opacity(0.75),
                                       accent.opacity(0.95), fg.opacity(0.75),
                                       fg.opacity(0)],
                              startPoint: .leading, endPoint: .trailing)
            .frame(width: PRTS.canvasW * p, height: 0.5)
            .position(x: PRTS.canvasW / 2, y: PRTS.markCenterY)
            .opacity(0.62 * sin(Double.pi * seg(t, 2.38, 2.70)))
    }
}

// MARK: - 噪点

struct PRTSGrain: View {
    var isDay: Bool = false
    var body: some View {
        Canvas { ctx, size in
            var rng = SystemRandomNumberGenerator()
            for _ in 0..<1400 {
                let x = CGFloat.random(in: 0..<size.width, using: &rng)
                let y = CGFloat.random(in: 0..<size.height, using: &rng)
                let a = Double.random(in: 0.04...0.16, using: &rng)
                ctx.fill(Path(CGRect(x: x, y: y, width: 1, height: 1)),
                         with: .color((isDay ? PRTS.dayInk : Color.white).opacity(a)))
            }
        }
        .allowsHitTesting(false)
    }
}

// MARK: - 时间函数

private func seg(_ t: Double, _ a: Double, _ b: Double) -> Double {
    min(max((t - a) / (b - a), 0), 1)
}
private func smoothstep(_ x: Double) -> Double {
    let c = min(max(x, 0), 1); return c * c * (3 - 2 * c)
}
private func easeOutCubic(_ x: Double) -> Double {
    1 - pow(1 - min(max(x, 0), 1), 3)
}
