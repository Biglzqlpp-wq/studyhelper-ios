import SwiftUI

/// 渐进式功能微引导条：按功能键持久化，首次进入展示 1 句人话说明，点击「知道了」永久收起。
struct CoachMarkBanner: View {
    let key: String
    let icon: String
    let title: String
    let message: String
    var tint: Color = DS.Palette.brass

    @State private var dismissed: Bool = false

    private var storageKey: String { "todayos.coachmark.seen.\(key)" }

    var body: some View {
        if !dismissed && !UserDefaults.standard.bool(forKey: storageKey) {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: icon)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(tint)
                    .frame(width: 28, height: 28)
                    .background(tint.opacity(0.14))
                    .overlay(Rectangle().stroke(tint.opacity(0.35), lineWidth: 1))

                VStack(alignment: .leading, spacing: 3) {
                    Text(title)
                        .font(.caption.weight(.bold))
                        .foregroundStyle(DS.Palette.text1)
                    Text(message)
                        .font(.system(size: 11.5))
                        .foregroundStyle(DS.Palette.text2)
                        .lineSpacing(3)
                }
                Spacer(minLength: 4)
                Button("知道了") {
                    DSHaptics.tap()
                    UserDefaults.standard.set(true, forKey: storageKey)
                    withAnimation(.easeOut(duration: 0.2)) {
                        dismissed = true
                    }
                }
                .font(.system(size: 11, weight: .bold))
                .foregroundStyle(tint)
                .padding(.horizontal, 8).padding(.vertical, 5)
                .background(tint.opacity(0.12))
                .buttonStyle(.plain)
            }
            .padding(11)
            .background(DS.Palette.card)
            .overlay(Rectangle().stroke(tint.opacity(0.32), lineWidth: 1))
            .overlay(alignment: .leading) {
                Rectangle().fill(tint).frame(width: 2.5)
            }
            .transition(.opacity.combined(with: .move(edge: .top)))
        }
    }
}
