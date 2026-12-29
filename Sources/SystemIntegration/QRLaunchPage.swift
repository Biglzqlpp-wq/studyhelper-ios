import SwiftUI
import UIKit

/// 桌面二维码启动卡：选一个固定流程，生成可打印 / 可分享的二维码。
struct QRLaunchPage: View {
    private let flows: [SystemDeepLink] = [.math25, .dictation, .mistakes, .daily3, .review]

    @State private var selected: SystemDeepLink = .math25
    @State private var shareURL: URL?
    @State private var message: String?

    private var qrImage: UIImage? {
        QRCodeRenderer.paddedImage(for: selected.url.absoluteString, size: 640, quiet: 48)
    }

    var body: some View {
        LSPage(no: "17", en: "QR CARD", title: "二维码启动卡",
               subtitle: "打印一张贴在桌上，扫码直接进固定流程。",
               sideTop: "PRINT", sideBottom: "STANDBY") {

            LSSection(index: "01", title: "选择流程", trailing: "05")

            VStack(spacing: DS.Spacing.tight) {
                ForEach(flows) { flow in
                    Button {
                        selected = flow
                        shareURL = nil
                        message = nil
                    } label: {
                        HStack(spacing: DS.Spacing.control) {
                            Image(systemName: flow.icon)
                                .font(DS.Typography.caption.weight(.semibold))
                                .foregroundStyle(selected == flow ? DS.Palette.accent : DS.Palette.text4)
                                .frame(width: 24)
                            VStack(alignment: .leading, spacing: DS.Spacing.xxs) {
                                Text(flow.title)
                                    .font(DS.Typography.bodyStrong)
                                    .foregroundStyle(selected == flow ? DS.Palette.text1 : DS.Palette.text3)
                                Text(flow.subtitle)
                                    .font(DS.Typography.small)
                                    .foregroundStyle(DS.Palette.text5)
                            }
                            Spacer(minLength: 4)
                            if selected == flow {
                                Text("SELECTED")
                                    .font(DS.Typography.tag)
                                    .foregroundStyle(DS.Palette.accent)
                            }
                        }
                        .padding(DS.Spacing.control)
                        .background(selected == flow ? DS.Palette.accentSoft : Color.white.opacity(0.015))
                        .overlay(Rectangle().stroke(selected == flow ? DS.Palette.accent.opacity(0.6) : DS.Palette.separator,
                                                    lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                }
            }

            LSSection(index: "02", title: "预览", trailing: "SCAN")

            DSCard {
                VStack(spacing: DS.Spacing.md) {
                    if let qrImage {
                        Image(uiImage: qrImage)
                            .interpolation(.none)
                            .resizable()
                            .scaledToFit()
                            .frame(width: 210, height: 210)
                            .background(Color.white)
                            .padding(DS.Spacing.sm)
                    } else {
                        Text("二维码生成失败，请重试。")
                            .font(DS.Typography.small)
                            .foregroundStyle(DS.Palette.warning)
                    }
                    Text(selected.title)
                        .font(DS.Typography.heroTitle)
                        .foregroundStyle(DS.Palette.text1)
                    Text(selected.url.absoluteString)
                        .font(DS.Typography.micro.monospaced())
                        .foregroundStyle(DS.Palette.text4)
                        .textSelection(.enabled)
                    Text("用系统相机扫码；同尺寸打印后建议贴在书桌边缘，离屏幕 20–30cm 最稳。")
                        .font(DS.Typography.small)
                        .foregroundStyle(DS.Palette.text5)
                        .multilineTextAlignment(.center)
                        .lineSpacing(3)
                }
                .frame(maxWidth: .infinity)
            }

            HStack(spacing: DS.Spacing.sm) {
                Button {
                    printCard()
                } label: {
                    Text("打印 A4 卡片").frame(maxWidth: .infinity)
                }
                .buttonStyle(LSButtonStyle())

                Button {
                    makeShareFile()
                } label: {
                    Text("生成 PNG").frame(maxWidth: .infinity)
                }
                .buttonStyle(LSButtonStyle(kind: .ghost))
            }

            if let shareURL {
                ShareLink(item: shareURL) {
                    HStack(spacing: DS.Spacing.tight) {
                        Image(systemName: "square.and.arrow.up")
                        Text("分享 / 保存到文件")
                    }
                    .frame(maxWidth: .infinity)
                    .font(DS.Typography.small.weight(.semibold))
                    .foregroundStyle(DS.Palette.text2)
                    .padding(.vertical, DS.Spacing.control)
                    .studyPanel(DS.Palette.card3)
                }
                .buttonStyle(.plain)
            }

            if let message {
                Text(message)
                    .font(DS.Typography.small)
                    .foregroundStyle(DS.Palette.success)
                    .padding(.horizontal, DS.Spacing.xxs)
            }

            DSCard(padding: DS.Spacing.md) {
                VStack(alignment: .leading, spacing: DS.Spacing.tight) {
                    LSCardHeader(kicker: "HOW / 使用方式")
                    Text("1. 打印后贴桌面；2. 锁屏或主屏用系统相机扫码；3. App 会直接进入对应流程。\n\nWidget 里的二维码卡是同一套地址，屏幕亮度调高即可扫。")
                        .font(DS.Typography.small)
                        .foregroundStyle(DS.Palette.text4)
                        .lineSpacing(3)
                }
            }
        }
    }

    // MARK: - 导出

    @MainActor
    private func makeShareFile() {
        guard let image = renderCard() else { return }
        guard let data = image.pngData() else { return }
        let name = "StudyHelper-QR-\(selected.rawValue.replacingOccurrences(of: "/", with: "-")).png"
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(name)
        do {
            try data.write(to: url, options: .atomic)
            shareURL = url
            message = "PNG 已生成，可直接分享或存到文件。"
        } catch {
            message = "PNG 写入失败：\(error.localizedDescription)"
        }
    }

    @MainActor
    private func printCard() {
        guard let image = renderCard() else {
            message = "打印图生成失败。"
            return
        }
        let controller = UIPrintInteractionController.shared
        let info = UIPrintInfo.printInfo()
        info.outputType = .general
        info.jobName = "学习助手 · \(selected.title)"
        controller.printInfo = info
        controller.printingItem = image
        guard let scene = UIApplication.shared.connectedScenes
            .compactMap({ $0 as? UIWindowScene })
            .first,
              let root = scene.keyWindow?.rootViewController else {
            message = "找不到可用的打印窗口。"
            return
        }
        controller.present(from: root.view.bounds, in: root.view, animated: true)
        message = "已打开系统打印面板；选 A4、100% 缩放即可。"
    }

    @MainActor
    private func renderCard() -> UIImage? {
        guard let qr = qrImage else { return nil }
        let renderer = ImageRenderer(content: PrintableQRCard(flow: selected, qr: qr)
            .frame(width: 595, height: 842))
        renderer.scale = 2
        return renderer.uiImage
    }
}

/// A4 打印版：白底黑字，二维码足够大。
private struct PrintableQRCard: View {
    let flow: SystemDeepLink
    let qr: UIImage

    var body: some View {
        VStack(spacing: DS.Layout.section) {
            Text("STUDY HELPER")
                .font(DS.Typography.small.monospaced().weight(.bold))
                .tracking(5)
                .foregroundStyle(.black.opacity(0.55))
            Text(flow.title)
                .font(DS.Typography.display.weight(.bold))
                .foregroundStyle(.black)
            Text(flow.subtitle)
                .font(DS.Typography.small)
                .foregroundStyle(.black.opacity(0.6))
            Image(uiImage: qr)
                .interpolation(.none)
                .resizable()
                .scaledToFit()
                .frame(width: 360, height: 360)
                .padding(DS.Layout.gutter)
                .background(Color.white)
                .overlay(Rectangle().stroke(Color.black.opacity(0.15), lineWidth: 1))
            Text("扫码直接进入 · \(flow.url.absoluteString)")
                .font(DS.Typography.micro.monospaced())
                .foregroundStyle(.black.opacity(0.45))
            Spacer(minLength: 0)
            HStack {
                Text("学习助手 · 系统集成")
                    .font(DS.Typography.micro.weight(.semibold))
                    .foregroundStyle(.black.opacity(0.55))
                Spacer()
                Text("PRINT AT 100%")
                    .font(.system(size: 8, weight: .bold, design: .monospaced))
                    .foregroundStyle(.black.opacity(0.35))
            }
        }
        .padding(34)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.white)
    }
}