import PhotosUI
import SwiftUI
import UIKit

/// #9 手机无线高清高拍仪：连拍考卷/板书，自动找边拉平后一键推给电脑端 Node 3.0 核心。
/// 电脑关机时安全暂存本机队列，联网后自动幂等补发。
struct WirelessScannerSheet: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var sync: SyncEngine
    @ObservedObject private var core = TodayOSCoreMonitor.shared

    private let subjects = ["数学", "物理", "化学", "语文", "英语", "生物", "历史", "地理", "政治"]

    @State private var pages: [UIImage] = []
    @State private var subject: String = "数学"
    @State private var titleText: String = ""
    @State private var noteText: String = ""
    @State private var showScanner = false
    @State private var pickerItems: [PhotosPickerItem] = []
    @State private var sending = false

    var body: some View {
        NavigationStack {
            LSPage(no: "SCAN", en: "WIRELESS", title: "无线高清高拍仪",
                   subtitle: "手机连拍纸质卷子，直传电脑大屏「考后复盘」与「闪电收件箱」。",
                   sideTop: "\(pages.count) P", sideBottom: core.status.isNodeV3 ? "V3" : "LOCAL", back: false) {

                FlowStepHeader(
                    steps: ["连拍或选图", "选科目与备注", "一键推到电脑"],
                    currentIndex: pages.isEmpty ? 0 : (titleText.isEmpty ? 1 : 2),
                    accent: DS.Palette.accent
                )

                // 1. 拍摄与导入动作
                DSCard(padding: DS.Layout.gutter) {
                    VStack(alignment: .leading, spacing: DS.Spacing.control) {
                        LSCardHeader(kicker: "CAPTURE · 采图", tag: core.status.badgeText)
                        HStack(spacing: DS.Spacing.sm) {
                            Button {
                                DSHaptics.tap()
                                showScanner = true
                            } label: {
                                Label("系统找边连拍", systemImage: "doc.viewfinder")
                                    .frame(maxWidth: .infinity, minHeight: 46)
                            }
                            .buttonStyle(LSButtonStyle(kind: .primary))
                            .disabled(!DocumentScanner.isAvailable)

                            PhotosPicker(selection: $pickerItems, maxSelectionCount: 8, matching: .images) {
                                Label("从相册选图", systemImage: "photo.on.rectangle.angled")
                                    .font(DS.Typography.bodyStrong)
                                    .foregroundStyle(DS.Palette.text1)
                                    .frame(maxWidth: .infinity, minHeight: 46)
                                    .studyPanel(DS.Palette.card3)
                            }
                        }

                        if !pages.isEmpty {
                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: DS.Spacing.control) {
                                    ForEach(Array(pages.enumerated()), id: \.offset) { idx, img in
                                        ZStack(alignment: .topTrailing) {
                                            Image(uiImage: img)
                                                .resizable()
                                                .scaledToFill()
                                                .frame(width: 92, height: 124)
                                                .clipped()
                                                .overlay(Rectangle().stroke(DS.Palette.hairline, lineWidth: 1))
                                            Button {
                                                pages.remove(at: idx)
                                            } label: {
                                                Image(systemName: "xmark.circle.fill")
                                                    .foregroundStyle(Color.white, DS.Palette.danger)
                                                    .padding(DS.Spacing.xs)
                                            }
                                        }
                                    }
                                }
                            }
                        } else {
                            Text("支持一次连拍多页月考卷或作业页，自动去畸变透视矫正。")
                                .font(DS.Typography.caption)
                                .foregroundStyle(DS.Palette.text3)
                        }
                    }
                }

                // 2. 科目与备注
                DSCard(padding: DS.Layout.gutter) {
                    VStack(alignment: .leading, spacing: DS.Spacing.control) {
                        LSCardHeader(kicker: "TAG · 归类信息", tag: subject)
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: DS.Spacing.tight) {
                                ForEach(subjects, id: \.self) { sub in
                                    Button(sub) {
                                        DSHaptics.tap()
                                        subject = sub
                                    }
                                    .font(.system(size: 12, weight: subject == sub ? .bold : .medium))
                                    .foregroundStyle(subject == sub ? Color.white : DS.Palette.text2)
                                    .padding(.horizontal, DS.Spacing.md)
                                    .padding(.vertical, DS.Spacing.tight)
                                    .background(subject == sub ? DS.Palette.subject(sub) : DS.Palette.card3)
                                    .overlay(Rectangle().stroke(DS.Palette.separator, lineWidth: 1))
                                }
                            }
                        }

                        TextField("卷子名称（如：12月数学月考错题页）", text: $titleText)
                            .font(DS.Typography.body)
                            .padding(DS.Spacing.control)
                            .background(DS.Palette.canvas)
                            .overlay(Rectangle().stroke(DS.Palette.separator, lineWidth: 1))

                        TextField("简短备注（可选，如：第12、19题压轴）", text: $noteText)
                            .font(DS.Typography.body)
                            .padding(DS.Spacing.control)
                            .background(DS.Palette.canvas)
                            .overlay(Rectangle().stroke(DS.Palette.separator, lineWidth: 1))
                    }
                }

                // 3. 最近传输记录
                if !core.pendingWirelessScans.isEmpty {
                    DSCard(padding: DS.Spacing.md) {
                        VStack(alignment: .leading, spacing: DS.Spacing.sm) {
                            LSCardHeader(kicker: "RECENT · 最近高拍记录", tag: "\(core.pendingWirelessScans.count)")
                            ForEach(core.pendingWirelessScans.prefix(4)) { row in
                                HStack {
                                    VStack(alignment: .leading, spacing: DS.Spacing.xxs) {
                                        Text(row.title)
                                            .font(DS.Typography.bodyStrong)
                                            .foregroundStyle(DS.Palette.text1)
                                            .lineLimit(1)
                                        Text("\(row.subject) · \(row.imageFilenames.count) 页")
                                            .font(DS.Typography.small)
                                            .foregroundStyle(DS.Palette.text3)
                                    }
                                    Spacer()
                                    Text(row.pushed ? "已到电脑" : "待联网补发")
                                        .font(DS.Typography.tag)
                                        .foregroundStyle(row.pushed ? DS.Palette.success : DS.Palette.warning)
                                }
                                .padding(.vertical, DS.Spacing.xs)
                            }
                        }
                    }
                }
            }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                StickyBottomActionBar(
                    primaryTitle: sending ? "推送中…" : "推送 \(pages.count) 页到电脑",
                    primaryIcon: "paperplane.fill",
                    primaryDisabled: pages.isEmpty,
                    primaryBusy: sending,
                    primaryAction: { pushNow() },
                    secondaryTitle: "清空",
                    secondaryAction: pages.isEmpty ? nil : { pages.removeAll() }
                )
            }
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("关闭") { dismiss() }
                        .foregroundStyle(DS.Palette.brass)
                }
            }
        }
        .sheet(isPresented: $showScanner) {
            DocumentScanner { scanned in
                pages.append(contentsOf: scanned)
            }
        }
        .onChange(of: pickerItems) { _, items in
            guard !items.isEmpty else { return }
            Task {
                for item in items {
                    if let data = try? await item.loadTransferable(type: Data.self),
                       let img = UIImage(data: data) {
                        pages.append(img)
                    }
                }
                pickerItems = []
            }
        }
    }

    private func pushNow() {
        guard !pages.isEmpty, !sending else { return }
        sending = true
        Task {
            let ok = await core.pushWirelessScan(
                images: pages,
                title: titleText,
                subject: subject,
                note: noteText,
                sync: sync
            )
            sending = false
            if ok {
                GlobalToastCenter.shared.show("已推送 \(pages.count) 页到电脑端闪电收件箱与解析队列")
                pages.removeAll()
                titleText = ""
                noteText = ""
                dismiss()
            } else {
                GlobalToastCenter.shared.show("电脑当前离线，已安全暂存本机，联网自动补发")
                pages.removeAll()
                dismiss()
            }
        }
    }
}
