import SwiftUI
import UIKit

// MARK: - #16 一键生成「本周真实学习证据周报长图」（默认隐藏具体考分，暗黑/纯白双风格）

struct WeeklyEvidencePosterSheet: View {
    var inStack = false
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var store: LocalStore
    @ObservedObject private var studio = StudyStudioStore.shared
    @State private var week: StudioWeek?
    @ObservedObject private var reviewStore = ExamReviewV3Store.shared
    @ObservedObject private var eventStore = LearningEventStore.shared

    @State private var lightTheme = false
    @State private var hideExactScores = true
    @State private var renderedURL: URL?

    private func refreshWeek() {
        renderedURL = nil
        week = try? StudySchedule.week(store)
    }

    private var independentTotal: Int {
        eventStore.events.filter(\.isIndependentAnswerEvidence).count
    }

    private var independentCorrectRate: Int {
        let indep = eventStore.events.filter(\.isIndependentAnswerEvidence)
        guard !indep.isEmpty else { return 0 }
        let ok = indep.filter { $0.result == "correct" }.count
        return Int(round(Double(ok) / Double(indep.count) * 100.0))
    }

    private var topReasons: [String] {
        reviewStore.topRecentReasons(limit: 3).map(\.tag)
    }

    var body: some View {
        if inStack { reportPage } else { NavigationStack { reportPage } }
    }
    private var reportPage: some View {
        Group {
            LSPage(no: "WEEK", en: "EVIDENCE POSTER", title: "本周学习证据周报",
                   subtitle: "不晒考分不制造焦虑，用真实投入、攻克的漏洞和独立做题证据给自己正反馈。",
                   sideTop: hideExactScores ? "隐分" : "完整", sideBottom: "PNG", back: inStack) {

                DSCard(padding: 12) {
                    VStack(spacing: 8) {
                        Toggle("隐藏具体考分（发给家长/朋友保护隐私）", isOn: $hideExactScores)
                            .font(DS.Typography.caption)
                            .tint(DS.Palette.success)
                        Toggle("清爽白底风格（适合打印或微信分享）", isOn: $lightTheme)
                            .font(DS.Typography.caption)
                            .tint(DS.Palette.brass)
                    }
                }

                posterCardView
                    .clipShape(RoundedRectangle(cornerRadius: 8))
                    .overlay(RoundedRectangle(cornerRadius: 8).stroke(DS.Palette.hairline, lineWidth: 1))

                if let renderedURL {
                    ShareLink(item: renderedURL) {
                        Label("分享 / 保存高清周报长图 PNG", systemImage: "square.and.arrow.up")
                            .font(DS.Typography.bodyStrong)
                            .foregroundStyle(DS.Palette.success)
                            .frame(maxWidth: .infinity, minHeight: 46)
                            .background(DS.Palette.success.opacity(0.14))
                            .overlay(Rectangle().stroke(DS.Palette.success.opacity(0.5), lineWidth: 1))
                    }
                }
            }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                StickyBottomActionBar(
                    primaryTitle: "生成高清周报长图 PNG",
                    primaryIcon: "photo.badge.arrow.down",
                    primaryAction: { renderPosterPNG() },
                    secondaryTitle: "关闭",
                    secondaryAction: { dismiss() }
                )
            }
        }
        .studyToneColorScheme()
        .onAppear { studio.activate(store); refreshWeek() }
        .onChange(of: store.dataVersion) { _, _ in refreshWeek() }
        .onChange(of: studio.snapshot.records.first?.id) { _, _ in refreshWeek() }
        .onChange(of: store.spaceID) { _, _ in renderedURL = nil; dismiss() }
    }

    private var posterCardView: some View {
        let bg = lightTheme ? Color(red: 0.97, green: 0.97, blue: 0.98) : Color(hex: 0x0B0E14)
        let cardBg = lightTheme ? Color.white : Color(hex: 0x131822)
        let fg1 = lightTheme ? Color(hex: 0x14171F) : Color(hex: 0xF4F6F9)
        let fg2 = lightTheme ? Color(hex: 0x525A68) : Color(hex: 0x9BA3AF)

        return VStack(alignment: .leading, spacing: 14) {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text("STUDYHELPER · 本周真实学习证据")
                        .font(.system(size: 10, weight: .bold, design: .monospaced))
                        .foregroundStyle(DS.Palette.brass)
                    Text("稳扎稳打的一周")
                        .font(.system(size: 20, weight: .bold))
                        .foregroundStyle(fg1)
                }
                Spacer()
                Text(hideExactScores ? "隐分模式" : "完整档案")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(DS.Palette.success)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(DS.Palette.success.opacity(0.15))
            }

            HStack(spacing: 8) {
                metricBox(title: "本周有效专注", value: week.map { StudioSession.shortTime($0.total) } ?? "读取失败", bg: cardBg, fg1: fg1, fg2: fg2)
                metricBox(title: "独立作答正确率", value: independentTotal > 0 ? "\(independentCorrectRate)%" : "积累中", bg: cardBg, fg1: fg1, fg2: fg2)
                metricBox(title: "完成考后复盘", value: "\(reviewStore.sessions.count) 场", bg: cardBg, fg1: fg1, fg2: fg2)
            }

            VStack(alignment: .leading, spacing: 6) {
                Text("本周重点攻克与盯防的漏洞")
                    .font(.system(size: 12.5, weight: .bold))
                    .foregroundStyle(fg1)
                if topReasons.isEmpty {
                    Text("• 保持每日晚自习稳定推进，已开启考后靶向巩固闭环")
                        .font(.system(size: 12))
                        .foregroundStyle(fg2)
                } else {
                    ForEach(topReasons, id: \.self) { r in
                        Text("• 盯防失因：\(r)")
                            .font(.system(size: 12))
                            .foregroundStyle(fg2)
                    }
                }
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(cardBg)

            Text("所有数据均来自本机真实计时与独立答题记录，不虚标掌握，不制造焦虑。")
                .font(.system(size: 10.5))
                .foregroundStyle(fg2)
        }
        .padding(18)
        .background(bg)
    }

    private func metricBox(title: String, value: String, bg: Color, fg1: Color, fg2: Color) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.system(size: 10))
                .foregroundStyle(fg2)
                .lineLimit(1)
            Text(value)
                .font(.system(size: 16, weight: .bold, design: .monospaced))
                .foregroundStyle(fg1)
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(bg)
    }

    private func renderPosterPNG() {
        let renderer = ImageRenderer(content: posterCardView.frame(width: 390))
        renderer.scale = 3.0
        guard let img = renderer.uiImage, let data = img.pngData() else { return }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("StudyHelper-Weekly-Poster.png")
        try? data.write(to: url, options: .atomic)
        renderedURL = url
        GlobalToastCenter.shared.show("高清周报长图 PNG 已生成，可直接保存或发微信")
    }
}
