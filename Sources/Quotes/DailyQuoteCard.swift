import SwiftUI
import UIKit

/// 首页「每日名句」卡：一天一条，轻点看出处，长按复制。
///
/// 句子来源见 `QuoteLibrary`：服务端内容更新优先，内置古诗文兜底。
struct DailyQuoteCard: View {
    var compact: Bool = false
    @State private var quote: DailyQuote = QuoteLibrary.today()
    @State private var showDetail = false
    @State private var copied = false
    @State private var lastLongPress: Date?

    var body: some View {
        Group {
            if compact {
                HStack(alignment: .top, spacing: DS.Spacing.control) {
                    RoundedRectangle(cornerRadius: 1.5)
                        .fill(DS.Palette.brass)
                        .frame(width: 2.5)
                        .padding(.vertical, DS.Spacing.xxs)
                    VStack(alignment: .leading, spacing: DS.Spacing.xs) {
                        Text("“\(quote.text)”")
                            .font(.system(size: 14.5, weight: .medium, design: .serif))
                            .foregroundStyle(DS.Palette.text1)
                            .lineSpacing(3.5)
                            .fixedSize(horizontal: false, vertical: true)
                        HStack(spacing: DS.Spacing.sm) {
                            Text(quote.sourceLine.isEmpty ? "每日名句" : "—— \(quote.sourceLine)")
                                .font(DS.Typography.micro)
                                .foregroundStyle(DS.Palette.text3)
                                .lineLimit(1)
                            Spacer(minLength: 4)
                            Text(copied ? "已复制" : "轻点看出处 · 长按复制")
                                .font(DS.Typography.micro)
                                .foregroundStyle(copied ? DS.Palette.success : DS.Palette.text4)
                                .lineLimit(1)
                        }
                    }
                }
                .padding(.horizontal, DS.Spacing.md)
                .padding(.vertical, DS.Spacing.control)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(DS.Palette.card.opacity(0.92))
                .overlay(
                    RoundedRectangle(cornerRadius: DS.Layout.control, style: .continuous)
                        .stroke(DS.Palette.brass.opacity(0.28), lineWidth: 0.9)
                )
                .clipShape(RoundedRectangle(cornerRadius: DS.Layout.control, style: .continuous))
            } else {
                DSCard {
                    VStack(alignment: .leading, spacing: DS.Spacing.control) {
                        LSCardHeader(kicker: "QUOTE / 每日名句",
                                     tag: quote.fromServer ? "在线更新" : "内置")

                        Text("“\(quote.text)”")
                            .font(.system(size: 17, weight: .medium, design: .serif))
                            .foregroundStyle(DS.Palette.text1)
                            .lineSpacing(5)
                            .fixedSize(horizontal: false, vertical: true)

                        HStack(alignment: .bottom, spacing: DS.Spacing.sm) {
                            Text("—— \(quote.sourceLine)")
                                .font(DS.Typography.small)
                                .foregroundStyle(DS.Palette.text4)
                                .lineLimit(1)
                                .minimumScaleFactor(0.8)

                            Spacer(minLength: 0)

                            Text(copied ? "已复制" : "轻点看出处 · 长按复制")
                                .font(DS.Typography.label)
                                .foregroundStyle(copied ? DS.Palette.success : DS.Palette.text5)
                                .lineLimit(1)
                                .minimumScaleFactor(0.8)
                        }
                    }
                }
            }
        }
        .contentShape(Rectangle())
        .onTapGesture {
            if let at = lastLongPress, Date().timeIntervalSince(at) < 0.8 { return }
            showDetail = true
        }
        .onLongPressGesture(minimumDuration: 0.45) {
            lastLongPress = Date()
            copyQuote()
        }
        .onAppear {
            let latest = QuoteLibrary.today()
            if latest != quote { quote = latest }
        }
        .sheet(isPresented: $showDetail) {
            QuoteDetailSheet(quote: quote)
        }
    }

    private var copyText: String {
        quote.sourceLine.isEmpty ? quote.text : quote.text + "\n—— " + quote.sourceLine
    }

    private func copyQuote() {
        UIPasteboard.general.string = copyText
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        withAnimation(.easeOut(duration: 0.15)) { copied = true }
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 1_600_000_000)
            withAnimation(.easeOut(duration: 0.2)) { copied = false }
        }
    }
}

// MARK: - 出处详情

struct QuoteDetailSheet: View {
    let quote: DailyQuote

    @Environment(\.dismiss) private var dismiss
    @State private var copied = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: DS.Layout.gutter) {
                    Text("每日名句")
                        .font(DS.Typography.reading.weight(.bold))
                        .foregroundStyle(DS.Palette.text1)

                    Text("“\(quote.text)”")
                        .font(.system(size: 19, weight: .medium, design: .serif))
                        .foregroundStyle(DS.Palette.text1)
                        .lineSpacing(6)
                        .fixedSize(horizontal: false, vertical: true)

                    VStack(alignment: .leading, spacing: DS.Spacing.sm) {
                        Text("出处")
                            .font(DS.Typography.label)
                            .tracking(1.2)
                            .foregroundStyle(DS.Palette.text4)

                        Text(quote.sourceLine.isEmpty ? "出处未收录" : quote.sourceLine)
                            .font(DS.Typography.caption.weight(.semibold))
                            .foregroundStyle(DS.Palette.text2)

                        if !quote.detail.isEmpty {
                            Text(quote.detail)
                                .font(DS.Typography.small)
                                .foregroundStyle(DS.Palette.text4)
                                .lineSpacing(3)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(DS.Spacing.md)
                    .background(DS.Palette.card3)

                    Button {
                        UIPasteboard.general.string = quote.sourceLine.isEmpty
                            ? quote.text
                            : quote.text + "\n—— " + quote.sourceLine
                        UIImpactFeedbackGenerator(style: .light).impactOccurred()
                        copied = true
                        Task { @MainActor in
                            try? await Task.sleep(nanoseconds: 1_600_000_000)
                            copied = false
                        }
                    } label: {
                        Text(copied ? "已复制" : "复制名句").frame(maxWidth: .infinity)
                    }
                    .buttonStyle(LSButtonStyle(kind: .ghost))

                    Text("语料来源：\(quote.fromServer ? "内容热更新下发" : "App 内置名句库")")
                        .font(DS.Typography.label)
                        .foregroundStyle(DS.Palette.text5)
                }
                .padding(DS.Spacing.lg)
            }
            .background(DS.Palette.canvas)
            .scrollIndicators(.hidden)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("关闭") { dismiss() }
                        .foregroundStyle(DS.Palette.text3)
                }
            }
        }
        .studyToneColorScheme()
    }
}
