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

    static let canvasW: CGFloat = 393
    static let canvasH: CGFloat = 852
    static let margin: CGFloat = 36
    static let duration: Double = 2.72
    static let markSize: CGFloat = 160          // 480px / 3
    static let markCenterY: CGFloat = 343.33    // 1030px / 3
}

// MARK: - 入口

struct PRTSLaunchView: View {
    var onFinish: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var start = Date()

    var body: some View {
        ZStack {
            RadialGradient(colors: [Color(red: 0x0D / 255, green: 0x0D / 255, blue: 0x0F / 255),
                                    PRTS.ink],
                           center: .init(x: 0.5, y: 0.36),
                           startRadius: 0, endRadius: 420)
                .ignoresSafeArea()

            TimelineView(.animation(minimumInterval: 1.0 / 60.0, paused: reduceMotion)) { ctx in
                let t = reduceMotion ? 2.56
                                    : min(PRTS.duration, ctx.date.timeIntervalSince(start))
                PRTSCanvas(t: t)
            }
            .ignoresSafeArea()

            PRTSGrain().opacity(0.05).blendMode(.overlay).allowsHitTesting(false)
            RadialGradient(colors: [.clear, .black.opacity(0.55)],
                           center: .center, startRadius: 150, endRadius: 560)
                .allowsHitTesting(false)
        }
        .background(PRTS.ink)
        .contentShape(Rectangle())
        .onTapGesture { finish() }
        .task {
            let delay = reduceMotion ? 0.4 : PRTS.duration
            try? await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
            finish()
        }
    }

    private func finish() {
        var tx = Transaction()
        tx.disablesAnimations = true
        withTransaction(tx) { onFinish() }
    }
}

// MARK: - 画布

struct PRTSCanvas: View {
    let t: Double

    var body: some View {
        GeometryReader { geo in
            let s = min(geo.size.width / PRTS.canvasW, geo.size.height / PRTS.canvasH)
            ZStack(alignment: .topLeading) {
                scanBand
                metaTop
                markBlock
                subBlock
                streamBlock
                progressBlock
                metaBottom
                cutLine
            }
            .frame(width: PRTS.canvasW, height: PRTS.canvasH)
            .scaleEffect(s)
            .frame(width: geo.size.width, height: geo.size.height)
        }
    }

    // 扫描光带
    private var scanBand: some View {
        LinearGradient(colors: [.clear, PRTS.bone.opacity(0.02),
                                PRTS.bone.opacity(0.055), PRTS.bone.opacity(0.02), .clear],
                       startPoint: .top, endPoint: .bottom)
            .frame(height: 173)
            .frame(width: PRTS.canvasW)
            .offset(y: -62 + CGFloat(easeOutCubic(min(max(t / PRTS.duration, 0), 1))) * 380)
            .blendMode(.plusLighter)
    }

    private var metaTop: some View {
        HStack {
            Text("RHODES ISLAND")
            Spacer()
            Text("PRTS · TERMINAL 04").opacity(0.72)
        }
        .font(.system(size: 8, weight: .regular))
        .tracking(3.2)
        .foregroundStyle(PRTS.bone.opacity(0.42))
        .frame(width: PRTS.canvasW - PRTS.margin * 2)
        .position(x: PRTS.canvasW / 2, y: 95.3)
        .opacity(0.18 + 0.30 * smoothstep(seg(t, 0.30, 1.10)))
    }

    // 主视觉：PRTS 标识，自上而下描线 + 收尾点亮
    private var markBlock: some View {
        let p = easeOutCubic(seg(t, 0.04, 0.98))
        let ign = smoothstep(seg(t, 2.34, 2.52))
        return ZStack {
            // 收尾红晕
            RadialGradient(colors: [PRTS.red.opacity(0.42), PRTS.red.opacity(0.10), .clear],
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
                .brightness(0.32)
                .opacity(0.34 * ign)

            // 推进亮边
            Rectangle()
                .fill(LinearGradient(colors: [.clear, PRTS.bone.opacity(0.85),
                                              .white.opacity(0.95), PRTS.bone.opacity(0.85), .clear],
                                     startPoint: .leading, endPoint: .trailing))
                .frame(width: PRTS.markSize, height: 0.67)
                .offset(y: -PRTS.markSize / 2 + p * PRTS.markSize)
                .opacity(p > 0 && p < 1 ? 0.9 * sin(Double.pi * p) : 0)
        }
        .frame(width: PRTS.markSize, height: PRTS.markSize)
        .position(x: PRTS.canvasW / 2, y: PRTS.markCenterY)
    }

    private var markImage: some View {
        Image("PRTSMark")
            .resizable()
            .interpolation(.high)
            .scaledToFit()
            .frame(width: PRTS.markSize, height: PRTS.markSize)
            .colorMultiply(PRTS.warm)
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
            Text("STUDYHELPER")
                .font(.system(size: size, weight: .light))
                .tracking(tracking)
                .offset(x: tracking / 2)
                .foregroundStyle(PRTS.bone.opacity(0.80))
                .offset(y: (1 - p) * 13)
                .opacity(p)
            Rectangle()
                .fill(PRTS.red.opacity(0.85))
                .frame(width: 8 * easeOutCubic(seg(t, 0.94, 1.38)), height: 0.67)
        }
        .frame(width: PRTS.canvasW)
        .position(x: PRTS.canvasW / 2, y: 455)
    }

    // 两行字符流
    private var streamBlock: some View {
        VStack(spacing: 0) {
            streamRow(0, key: "LINK", value: "signal locked", ms: "216 ms")
            streamRow(1, key: "SYNC", value: "15 channels · silent", ms: "588 ms")
        }
        .frame(width: PRTS.canvasW - PRTS.margin * 2)
        .position(x: PRTS.canvasW / 2, y: 608.7)
    }

    private func streamRow(_ i: Int, key: String, value: String, ms: String) -> some View {
        let s0 = 1.14 + Double(i) * 0.34
        let p = smoothstep(seg(t, s0, s0 + 0.32))
        let active = Int(floor(max(0, t - 1.14) / 0.34))
        let dim = (i < active && t > s0 + 0.34 + 0.24) ? 0.32 : 1.0
        return HStack(spacing: 0) {
            Rectangle().fill(i == active && p > 0.6 ? PRTS.red : PRTS.bone.opacity(0.34))
                .frame(width: 2.3, height: 2.3).rotationEffect(.degrees(45))
                .frame(width: 11)
            Text(key).font(.system(size: 6.7, weight: .regular)).tracking(1.3)
                .foregroundStyle(PRTS.bone.opacity(0.56))
                .frame(width: 50, alignment: .leading)
            Text(value).font(.system(size: 7.3, weight: .regular))
                .foregroundStyle(PRTS.bone.opacity(0.78))
            Spacer()
            Text(ms).font(.system(size: 6.3, weight: .regular))
                .foregroundStyle(PRTS.bone.opacity(0.32))
        }
        .frame(height: 18.7)
        .opacity(p * dim)
        .offset(y: (1 - p) * 4)
    }

    // 进度
    private var progressBlock: some View {
        let p = progressAt(t)
        let phase = phaseOf(p)
        return VStack(spacing: 8) {
            HStack(alignment: .lastTextBaseline) {
                HStack(spacing: 6) {
                    if phase == "READY" {
                        Rectangle().fill(PRTS.red).frame(width: 3, height: 3)
                            .rotationEffect(.degrees(45))
                    }
                    Text(phase)
                        .font(.system(size: 8, weight: .regular)).tracking(2.9)
                        .foregroundStyle(PRTS.bone.opacity(phase == "READY" ? 1 : 0.55))
                }
                Spacer()
                HStack(alignment: .lastTextBaseline, spacing: 2) {
                    Text(String(format: "%03d", Int((p * 100).rounded())))
                        .font(.system(size: 11.3, weight: .light).monospacedDigit())
                        .foregroundStyle(PRTS.bone.opacity(0.86))
                    Text("%").font(.system(size: 6.7)).foregroundStyle(PRTS.red.opacity(0.85))
                }
            }
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Rectangle().fill(PRTS.bone.opacity(0.13)).frame(height: 0.67)
                    Rectangle().fill(PRTS.bone.opacity(0.82))
                        .frame(width: geo.size.width * p, height: 0.67)
                    Rectangle().fill(PRTS.red)
                        .frame(width: 5.3, height: 3.3)
                        .offset(x: max(0, geo.size.width * p - 5.3))
                        .opacity(p > 0.012 ? 1 : 0)
                }
            }
            .frame(height: 3.3)
            HStack {
                Text("BOOT SEQUENCE · PRTS")
                Spacer()
                Text("SECURE CHANNEL")
            }
            .font(.system(size: 6, weight: .regular)).tracking(1.6)
            .foregroundStyle(PRTS.bone.opacity(0.30))
            .padding(.top, 4)
        }
        .frame(width: PRTS.canvasW - PRTS.margin * 2)
        .position(x: PRTS.canvasW / 2, y: 712)
    }

    private var metaBottom: some View {
        HStack {
            Text("RHODES ISLAND · LOCAL ARCHIVE")
            Spacer()
            Text("BUILD 2026.11")
        }
        .font(.system(size: 6.3, weight: .regular)).tracking(1.6)
        .foregroundStyle(PRTS.bone.opacity(0.26))
        .frame(width: PRTS.canvasW - PRTS.margin * 2)
        .position(x: PRTS.canvasW / 2, y: 800.7)
        .opacity(smoothstep(seg(t, 1.20, 1.60)))
    }

    // 启封切线
    private var cutLine: some View {
        let p = easeOutCubic(seg(t, 2.38, 2.56))
        return LinearGradient(colors: [PRTS.bone.opacity(0), PRTS.bone.opacity(0.75),
                                       PRTS.bone.opacity(0.95), PRTS.bone.opacity(0.75),
                                       PRTS.bone.opacity(0)],
                              startPoint: .leading, endPoint: .trailing)
            .frame(width: PRTS.canvasW * p, height: 0.5)
            .position(x: PRTS.canvasW / 2, y: PRTS.markCenterY)
            .opacity(0.62 * sin(Double.pi * seg(t, 2.38, 2.70)))
    }
}

// MARK: - 噪点

struct PRTSGrain: View {
    var body: some View {
        Canvas { ctx, size in
            var rng = SystemRandomNumberGenerator()
            for _ in 0..<1400 {
                let x = CGFloat.random(in: 0..<size.width, using: &rng)
                let y = CGFloat.random(in: 0..<size.height, using: &rng)
                let a = Double.random(in: 0.04...0.16, using: &rng)
                ctx.fill(Path(CGRect(x: x, y: y, width: 1, height: 1)),
                         with: .color(.white.opacity(a)))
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
private func progressAt(_ t: Double) -> Double {
    let x = seg(t, 1.24, 2.36)
    let keys: [(Double, Double)] = [(0,0),(0.30,0.27),(0.40,0.295),(0.62,0.62),
                                    (0.71,0.645),(0.87,0.93),(1,1)]
    for i in 1..<keys.count where x <= keys[i].0 {
        let (ax, ay) = keys[i-1], (bx, by) = keys[i]
        let k = (x - ax) / max(bx - ax, 0.0001)
        return ay + (by - ay) * smoothstep(k)
    }
    return 1
}
private func phaseOf(_ p: Double) -> String {
    if p >= 1 { return "READY" }
    if p >= 0.87 { return "SEAL" }
    if p >= 0.62 { return "INDEX" }
    if p >= 0.30 { return "VERIFY" }
    return "CONNECT"
}
