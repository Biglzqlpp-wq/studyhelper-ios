import SwiftUI

/// 5 个 Tab + 自定义底部导航。
/// 主站是 6 组导航，这里收敛为：概览 / 学习 / 练习 / 提高 / 我的。
struct RootTabView: View {
    @State private var selection: Int = 0

    var body: some View {
        Group {
            switch selection {
            case 0:
                NavigationStack { OverviewPage() }
            case 1:
                NavigationStack { LearningHub() }
            case 2:
                NavigationStack { PracticeHub() }
            case 3:
                NavigationStack { BoostHub() }
            default:
                NavigationStack { MePage() }
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            LSTabBar(selection: $selection)
        }
        .preferredColorScheme(.dark)
        .tint(DS.Palette.accent)
    }
}

struct LSTabBar: View {
    @Binding var selection: Int

    private struct Item {
        let name: String
        let en: String
        let icon: String
    }

    private let items: [Item] = [
        .init(name: "概览", en: "HOME", icon: "house"),
        .init(name: "学习", en: "STUDY", icon: "book.closed"),
        .init(name: "练习", en: "DRILL", icon: "square.and.pencil"),
        .init(name: "提高", en: "BOOST", icon: "chart.line.uptrend.xyaxis"),
        .init(name: "我的", en: "ME", icon: "person")
    ]

    var body: some View {
        HStack(spacing: 0) {
            ForEach(items.indices, id: \.self) { i in
                let active = selection == i
                Button {
                    selection = i
                } label: {
                    VStack(spacing: 4) {
                        Image(systemName: items[i].icon)
                            .font(.system(size: 18, weight: active ? .semibold : .regular))
                            .foregroundStyle(active ? DS.Palette.accent : DS.Palette.text4)
                            .shadow(color: active ? DS.Palette.accent.opacity(0.5) : .clear, radius: 6)
                        Text(items[i].name)
                            .font(.system(size: 8.5, weight: .medium))
                            .tracking(0.8)
                            .foregroundStyle(active ? DS.Palette.text1 : DS.Palette.text4)
                        Text(items[i].en)
                            .font(.system(size: 6, weight: .medium, design: .monospaced))
                            .tracking(1.2)
                            .foregroundStyle(active ? DS.Palette.accent : DS.Palette.text5)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.top, 11)
                    .padding(.bottom, 10)
                    .contentShape(Rectangle())
                    .overlay(alignment: .top) {
                        if active {
                            Rectangle()
                                .fill(DS.Palette.accent)
                                .frame(width: 24, height: 2)
                                .shadow(color: DS.Palette.accent.opacity(0.7), radius: 5)
                        }
                    }
                }
                .buttonStyle(.plain)
            }
        }
        .background {
            ZStack {
                Color(hex: 0x07090C).opacity(0.97)
                LinearGradient(colors: [.clear, Color.black.opacity(0.45)],
                               startPoint: .top, endPoint: .bottom)
            }
        }
        .overlay(alignment: .top) {
            Rectangle().fill(DS.Palette.separator).frame(height: 1)
        }
    }
}
