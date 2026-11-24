import ActivityKit
import SwiftUI
import WidgetKit

@main
struct StudyHelperWidgetBundle: WidgetBundle {
    var body: some Widget {
        FocusLiveActivityWidget()
    }
}

/// 专注计时实时活动：锁屏卡片 + 灵动岛（展开 / 紧凑 / 最小）。
struct FocusLiveActivityWidget: Widget {
    private let accent = Color(red: 0.82, green: 0.25, blue: 0.22)

    var body: some WidgetConfiguration {
        ActivityConfiguration(for: FocusActivityAttributes.self) { context in
            HStack(alignment: .center, spacing: 12) {
                Rectangle()
                    .fill(accent)
                    .frame(width: 3, height: 34)

                VStack(alignment: .leading, spacing: 3) {
                    Text(context.attributes.title)
                        .font(.system(size: 14, weight: .semibold, design: .monospaced))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                    Text("\(context.attributes.subject) · \(context.attributes.totalMinutes) 分钟")
                        .font(.system(size: 10, weight: .medium, design: .monospaced))
                        .foregroundStyle(.white.opacity(0.55))
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                }

                Spacer(minLength: 4)

                CountdownLabel(endAt: context.state.endAt,
                               paused: context.state.paused,
                               pausedRemaining: context.state.pausedRemaining,
                               size: 22)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .activityBackgroundTint(Color(red: 0.045, green: 0.05, blue: 0.06))
            .activitySystemActionForegroundColor(.white)
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    HStack(spacing: 6) {
                        Rectangle()
                            .fill(accent)
                            .frame(width: 2, height: 14)
                        Text(context.attributes.subject)
                            .font(.system(size: 11, weight: .semibold, design: .monospaced))
                            .foregroundStyle(.white.opacity(0.8))
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                    }
                }
                DynamicIslandExpandedRegion(.trailing) {
                    CountdownLabel(endAt: context.state.endAt,
                                   paused: context.state.paused,
                                   pausedRemaining: context.state.pausedRemaining,
                                   size: 16,
                                   maxWidth: 96)
                }
                DynamicIslandExpandedRegion(.center) {
                    Text(context.attributes.title)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    Text(context.state.paused ? "已暂停 · 回到 App 继续" : "专注进行中，切后台不会中断")
                        .font(.system(size: 10))
                        .foregroundStyle(.white.opacity(0.5))
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                }
            } compactLeading: {
                Rectangle()
                    .fill(accent)
                    .frame(width: 3, height: 12)
            } compactTrailing: {
                // 紧凑尾部可用宽度约 44–50pt（各机型接近）；
                // 最坏要容纳 "10:59:59" / 三位数小时，11pt 圆体 + 50pt 上限留足缩放下限。
                CountdownLabel(endAt: context.state.endAt,
                               paused: context.state.paused,
                               pausedRemaining: context.state.pausedRemaining,
                               size: 11,
                               maxWidth: 50,
                               compactStyle: true)
            } minimal: {
                // 最小态只有约 22pt 圆区，放图标；字号收小避免顶到岛边。
                Image(systemName: "timer")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(accent)
                    .frame(width: 22, height: 22)
            }
            .keylineTint(accent)
        }
    }
}

/// 倒计时文本：运行中交给系统自更新，暂停时显示静态剩余时间。
/// - maxWidth: 显式宽度上限，防止长文本被容器挤压后溢出岛形 / 卡片。
/// - compactStyle: 紧凑态专用，圆体 + 更低的缩放下限，优先保证不截断。
private struct CountdownLabel: View {
    let endAt: Date?
    let paused: Bool
    let pausedRemaining: Int?
    let size: CGFloat
    var maxWidth: CGFloat? = nil
    var compactStyle: Bool = false

    var body: some View {
        Group {
            if paused, let pausedRemaining {
                Text(text(pausedRemaining))
            } else if let endAt {
                let now = Date()
                let upper = endAt > now ? endAt : now
                Text(timerInterval: now...upper, countsDown: true)
            } else {
                Text("—")
            }
        }
        .font(.system(size: size,
                      weight: .semibold,
                      design: compactStyle ? .rounded : .monospaced))
        .monospacedDigit()
        .foregroundStyle(.white)
        .lineLimit(1)
        .allowsTightening(true)
        // 紧凑态最坏 "10:59:59"（8 字符）在 11pt 下约 53pt，超出 50pt 上限时靠缩放下限兜底。
        .minimumScaleFactor(compactStyle ? 0.6 : 0.72)
        .frame(maxWidth: maxWidth, alignment: .trailing)
        .layoutPriority(1)
    }

    /// 小时优先：100 分钟显示成 `1:40:00` 而不是 `100:00`，最长 8 字符。
    private func text(_ seconds: Int) -> String {
        let s = max(0, seconds)
        let h = s / 3600
        let m = (s % 3600) / 60
        let sec = s % 60
        if h > 0 {
            return String(format: "%d:%02d:%02d", h, m, sec)
        }
        return String(format: "%02d:%02d", m, sec)
    }
}
