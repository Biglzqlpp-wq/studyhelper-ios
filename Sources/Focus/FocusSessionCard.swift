import SwiftUI
import Combine

/// 专注会话卡：倒计时、暂停/继续、提前结束。灵动岛状态与这里同源。
struct FocusSessionCard: View {
    @EnvironmentObject private var store: LocalStore
    @ObservedObject private var engine = FocusSessionEngine.shared

    @State private var now = Date()
    private let ticker = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    var body: some View {
        if let snap = engine.snapshot {
            DSCard {
                VStack(alignment: .leading, spacing: DS.Spacing.control) {
                    LSCardHeader(kicker: snap.isPaused ? "本轮暂停" : "本轮专注",
                                 tag: "\(snap.totalMinutes) MIN")

                    Text(snap.title)
                        .font(DS.Typography.cardTitle)
                        .foregroundStyle(DS.Palette.text1)
                        .lineLimit(2)

                    HStack(alignment: .firstTextBaseline, spacing: DS.Spacing.sm) {
                        Text(timeText(snap.remaining(at: now)))
                            .font(DS.Typography.numericLarge)
                            .foregroundStyle(snap.isPaused ? DS.Palette.warning : DS.Palette.accent)
                            .monospacedDigit()
                        Text(snap.subject)
                            .font(DS.Typography.label)
                            .foregroundStyle(DS.Palette.text4)
                    }

                    VStack(spacing: DS.Spacing.tight) {
                        LSProgressBar(value: progress(snap))
                        LSProgressMeta(left: snap.isPaused ? "已暂停，继续后顺延" : "剩余时间",
                                       right: "\(Int(progress(snap) * 100))%")
                    }

                    HStack(spacing: DS.Spacing.sm) {
                        if snap.isPaused {
                            Button {
                                engine.resume(store: store)
                            } label: {
                                Text("继续").frame(maxWidth: .infinity)
                            }
                            .buttonStyle(LSButtonStyle())
                        } else {
                            Button {
                                engine.pause(store: store)
                            } label: {
                                Text("暂停").frame(maxWidth: .infinity)
                            }
                            .buttonStyle(LSButtonStyle(kind: .ghost))
                        }

                        Button {
                            engine.finish(store: store, completed: true, reason: "本轮结束，保留任务")
                        } label: {
                            Text("结束本轮")
                        }
                        .buttonStyle(LSButtonStyle())
                    }

                    if let error = engine.lastError {
                        Text(error)
                            .font(DS.Typography.small)
                            .foregroundStyle(DS.Palette.warning)
                    }
                }
            }
            .onReceive(ticker) { now = $0 }
        }
    }

    private func progress(_ snap: FocusSessionSnapshot) -> Double {
        let total = Double(max(1, snap.totalMinutes * 60))
        let used = total - Double(snap.remaining(at: now))
        return min(1, max(0, used / total))
    }

    private func timeText(_ seconds: Int) -> String {
        let s = max(0, seconds)
        let h = s / 3600, m = (s % 3600) / 60, sec = s % 60
        if h > 0 { return String(format: "%d:%02d:%02d", h, m, sec) }
        return String(format: "%02d:%02d", m, sec)
    }
}
