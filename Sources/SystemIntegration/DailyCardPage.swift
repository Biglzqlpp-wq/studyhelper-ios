import SwiftUI

/// 锁屏每日一卡的全文页。Widget 点开落到这里，方便看完整解析与来源。
struct DailyCardPage: View {
    @EnvironmentObject private var store: LocalStore
    @State private var card: DailyCardContent?
    @State private var history: [DailyCardContent] = []

    var body: some View {
        LSPage(no: "14", en: "DAILY CARD", title: "每日一卡",
               subtitle: "公式 / 易错点 / 单词，一天一张，全部来自你自己的记录。",
               sideTop: card?.kind.title ?? "TODAY", sideBottom: "LOCK SCREEN") {

            if let card {
                DSCard {
                    VStack(alignment: .leading, spacing: DS.Spacing.md) {
                        HStack(spacing: DS.Spacing.tight) {
                            Image(systemName: card.kind.icon)
                                .font(DS.Typography.small.weight(.semibold))
                                .foregroundStyle(DS.Palette.accent)
                            Text(card.kind.title.uppercased())
                                .font(DS.Typography.label)
                                .tracking(1.6)
                                .foregroundStyle(DS.Palette.text4)
                            Spacer()
                            Text(card.dateKey)
                                .font(DS.Typography.label)
                                .foregroundStyle(DS.Palette.text5)
                        }

                        Text(card.title)
                            .font(DS.Typography.pageTitle)
                            .foregroundStyle(DS.Palette.text1)
                            .lineLimit(3)
                            .minimumScaleFactor(0.82)

                        Text(card.body)
                            .font(DS.Typography.body)
                            .foregroundStyle(DS.Palette.text2)
                            .lineSpacing(4)

                        Text(card.detail)
                            .font(DS.Typography.small)
                            .foregroundStyle(DS.Palette.text3)
                            .lineSpacing(4)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(DS.Spacing.control)
                            .background(Color.white.opacity(0.025))
                            .overlay(Rectangle().stroke(DS.Palette.separator, lineWidth: 1))

                        Text("来源：\(card.source)")
                            .font(DS.Typography.label)
                            .foregroundStyle(DS.Palette.text5)
                    }
                }
            } else {
                EmptyStateView(icon: "rectangle.on.rectangle",
                               title: "今天的卡片还没生成",
                               message: "回到首页刷新一次；内容会从错题、笔记和到期单词里挑。")
            }

            HStack(spacing: DS.Spacing.sm) {
                Button {
                    refresh()
                } label: {
                    Text("刷新").frame(maxWidth: .infinity)
                }
                .buttonStyle(LSButtonStyle(kind: .ghost))

                NavigationLink {
                    InboxPage()
                } label: {
                    Text("去收集箱").frame(maxWidth: .infinity)
                }
                .buttonStyle(LSButtonStyle())
            }

            if history.count > 1 {
                LSSection(index: "01", title: "最近卡片", trailing: "\(history.count) 天")
                VStack(spacing: DS.Spacing.tight) {
                    ForEach(history.dropFirst()) { row in
                        HStack(alignment: .top, spacing: DS.Spacing.sm) {
                            Image(systemName: row.kind.icon)
                                .font(DS.Typography.micro)
                                .foregroundStyle(DS.Palette.text4)
                                .frame(width: 16)
                            VStack(alignment: .leading, spacing: DS.Spacing.xxs) {
                                Text(row.title)
                                    .font(DS.Typography.bodyStrong)
                                    .foregroundStyle(DS.Palette.text2)
                                    .lineLimit(1)
                                Text(row.dateKey)
                                    .font(DS.Typography.label)
                                    .foregroundStyle(DS.Palette.text5)
                            }
                            Spacer(minLength: 0)
                        }
                        .padding(.vertical, DS.Spacing.sm)
                        .overlay(alignment: .bottom) {
                            Rectangle().fill(DS.Palette.separator).frame(height: 1)
                        }
                    }
                }
            }

            Text("锁屏卡片点击后落到这一页；小组件本身不能展开，这是系统限制。")
                .font(DS.Typography.small)
                .foregroundStyle(DS.Palette.text5)
                .lineSpacing(3)
                .padding(.horizontal, DS.Spacing.xxs)
        }
        .onAppear { load() }
        .onChange(of: store.dataVersion) { _, _ in load() }
    }

    private func load() {
        card = DailyCardBuilder.today(store: store)
        history = DailyCardBuilder.history(store: store)
    }

    private func refresh() {
        // 同一天已经有卡时，「换一张」只刷新展示，不写入第二条。
        card = DailyCardBuilder.today(store: store)
        history = DailyCardBuilder.history(store: store)
    }
}