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
                }

                Spacer(minLength: 4)

                CountdownLabel(endAt: context.state.endAt,
                               paused: context.state.paused,
                               pausedRemaining: context.state.pausedRemaining,
                               size: 24)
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
                    }
                }
                DynamicIslandExpandedRegion(.trailing) {
                    CountdownLabel(endAt: context.state.endAt,
                                   paused: context.state.paused,
                                   pausedRemaining: context.state.pausedRemaining,
                                   size: 18)
                }
                DynamicIslandExpandedRegion(.center) {
                    Text(context.attributes.title)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    Text(context.state.paused ? "已暂停 · 回到 App 继续" : "专注进行中，切后台不会中断")
                        .font(.system(size: 10))
                        .foregroundStyle(.white.opacity(0.5))
                }
            } compactLeading: {
                Rectangle()
                    .fill(accent)
                    .frame(width: 3, height: 12)
            } compactTrailing: {
                CountdownLabel(endAt: context.state.endAt,
                               paused: context.state.paused,
                               pausedRemaining: context.state.pausedRemaining,
                               size: 12)
            } minimal: {
                Image(systemName: "timer")
                    .foregroundStyle(accent)
            }
            .keylineTint(accent)
        }
    }
}

/// 倒计时文本：运行中交给系统自更新，暂停时显示静态剩余时间。
private struct CountdownLabel: View {
    let endAt: Date?
    let paused: Bool
    let pausedRemaining: Int?
    let size: CGFloat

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
        .font(.system(size: size, weight: .semibold, design: .monospaced))
        .monospacedDigit()
        .foregroundStyle(.white)
        .lineLimit(1)
        .minimumScaleFactor(0.7)
    }

    private func text(_ seconds: Int) -> String {
        let s = max(0, seconds)
        return String(format: "%02d:%02d", s / 60, s % 60)
    }
}
