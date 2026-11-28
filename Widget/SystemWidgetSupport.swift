import AppIntents
import SwiftUI
import UIKit
import WidgetKit

/// Widget 扩展里的统一配色，跟 App 的暗色 PRTS 风格对齐。
enum WidgetSystemColor {
    static let background = Color(red: 0.031, green: 0.039, blue: 0.055)
    static let card = Color(red: 0.075, green: 0.09, blue: 0.12)
    static let accent = Color(red: 0.78, green: 0.06, blue: 0.18)
    static let accentSoft = Color(red: 0.78, green: 0.06, blue: 0.18).opacity(0.16)
    static let mint = Color(red: 0.34, green: 0.83, blue: 0.57)
    static let brass = Color(red: 0.89, green: 0.75, blue: 0.47)
    static let text1 = Color.white
    static let text2 = Color.white.opacity(0.72)
    static let text3 = Color.white.opacity(0.48)
    static let text4 = Color.white.opacity(0.32)
    static let hairline = Color.white.opacity(0.10)
}

/// 与 App 内一致的倒计时格式；运行中交给系统自更新。
struct SystemWidgetCountdown: View {
    let endAt: Date?
    let paused: Bool
    let pausedRemaining: Int?
    var size: CGFloat = 22
    var compact = false

    var body: some View {
        Group {
            if paused, let pausedRemaining {
                Text(text(pausedRemaining))
            } else if let endAt, endAt > Date() {
                Text(timerInterval: Date()...endAt, countsDown: true)
            } else {
                Text("00:00")
            }
        }
        .font(.system(size: size, weight: .semibold,
                      design: compact ? .rounded : .monospaced))
        .monospacedDigit()
        .foregroundStyle(WidgetSystemColor.text1)
        .lineLimit(1)
        .minimumScaleFactor(compact ? 0.6 : 0.72)
    }

    private func text(_ seconds: Int) -> String {
        let s = max(0, seconds)
        let h = s / 3600
        let m = (s % 3600) / 60
        let sec = s % 60
        if h > 0 { return String(format: "%d:%02d:%02d", h, m, sec) }
        return String(format: "%02d:%02d", m, sec)
    }
}

/// 小组件里的专注控制：开始/暂停 + 完成下一项。
struct WidgetFocusActions: View {
    let snapshot: WidgetSnapshot
    var compact = false

    var body: some View {
        HStack(spacing: 6) {
            Button(intent: ToggleFocusWidgetIntent()) {
                Label(snapshot.focusPaused ? "继续" : (snapshot.hasFocus ? "暂停" : "开始"),
                      systemImage: snapshot.focusPaused ? "play.fill" : (snapshot.hasFocus ? "pause.fill" : "play.fill"))
                    .font(.system(size: compact ? 9 : 10, weight: .semibold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, compact ? 5 : 7)
                    .background(WidgetSystemColor.accent)
                    .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                    .foregroundStyle(.white)
            }
            .buttonStyle(.plain)

            Button(intent: CompleteNextTaskWidgetIntent()) {
                Label("完成", systemImage: "checkmark")
                    .font(.system(size: compact ? 9 : 10, weight: .semibold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, compact ? 5 : 7)
                    .background(WidgetSystemColor.card)
                    .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .stroke(WidgetSystemColor.hairline, lineWidth: 1))
                    .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                    .foregroundStyle(WidgetSystemColor.text2)
            }
            .buttonStyle(.plain)
        }
    }
}

struct WidgetMetric: View {
    let icon: String
    let value: String
    let label: String
    var tint: Color = WidgetSystemColor.text2

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            HStack(spacing: 3) {
                Image(systemName: icon).font(.system(size: 8))
                Text(value)
                    .font(.system(size: 13, weight: .bold, design: .rounded))
            }
            .foregroundStyle(tint)
            Text(label)
                .font(.system(size: 7.5, weight: .medium))
                .foregroundStyle(WidgetSystemColor.text4)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// 锁屏二维码在 Widget 里直接绘制，不依赖 App 启动。
struct WidgetQRImage: View {
    let link: SystemDeepLink
    var size: CGFloat = 96

    var body: some View {
        Group {
            if let image = QRCodeRenderer.paddedImage(for: link.url.absoluteString,
                                                     size: size * 2,
                                                     quiet: size * 0.12) {
                Image(uiImage: image)
                    .interpolation(.none)
                    .resizable()
                    .scaledToFit()
                    .background(Color.white)
                    .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
            } else {
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(WidgetSystemColor.card)
                    .overlay {
                        Image(systemName: "qrcode")
                            .foregroundStyle(WidgetSystemColor.text4)
                    }
            }
        }
        .frame(width: size, height: size)
    }
}

/// 灵动岛 / 锁屏实时活动的暂停、继续、结束按钮。
struct FocusLiveActivityButtons: View {
    let paused: Bool

    var body: some View {
        HStack(spacing: 6) {
            if paused {
                Button(intent: ResumeFocusLiveActivityIntent()) {
                    Label("继续", systemImage: "play.fill")
                        .font(.system(size: 9, weight: .semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 5)
                        .background(WidgetSystemColor.accent)
                        .clipShape(Capsule())
                        .foregroundStyle(.white)
                }
                .buttonStyle(.plain)
            } else {
                Button(intent: PauseFocusLiveActivityIntent()) {
                    Label("暂停", systemImage: "pause.fill")
                        .font(.system(size: 9, weight: .semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 5)
                        .background(WidgetSystemColor.card)
                        .clipShape(Capsule())
                        .foregroundStyle(WidgetSystemColor.text1)
                }
                .buttonStyle(.plain)
            }

            Button(intent: EndFocusLiveActivityIntent()) {
                Label("结束", systemImage: "stop.fill")
                    .font(.system(size: 9, weight: .semibold))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 5)
                    .background(Color.white.opacity(0.10))
                    .clipShape(Capsule())
                    .foregroundStyle(WidgetSystemColor.text2)
            }
            .buttonStyle(.plain)
        }
    }
}

struct WidgetSectionLabel: View {
    let text: String
    var body: some View {
        Text(text)
            .font(.system(size: 7.5, weight: .bold, design: .monospaced))
            .tracking(1.2)
            .foregroundStyle(WidgetSystemColor.text4)
    }
}