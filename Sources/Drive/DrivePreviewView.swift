import SwiftUI
import AVKit
import UIKit
import PDFKit

struct DrivePreviewTarget: Identifiable {
    let file: DriveFile
    var id: String { file.id }
}

/// 图片 / 视频 / PDF / 音频预览，底部统一提供「下载并分享」。
/// 图片和 PDF 经过登录与文件长度校验后再预览。
struct DrivePreviewView: View {
    let target: DrivePreviewTarget
    let service: DriveService

    @Environment(\.dismiss) private var dismiss

    @State private var image: UIImage?
    @State private var imageLoading = false
    @State private var imageError: String?
    @State private var player: AVPlayer?
    @State private var isPlaying = false
    @State private var pdfDocument: PDFDocument?
    @State private var pdfLoading = false
    @State private var pdfError: String?
    @State private var downloading = false
    @State private var shareFile: DriveShareFile?
    @State private var errorText: String?

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            VStack(spacing: 0) {
                topBar
                if let errorText {
                    errorBanner(errorText)
                }
                content
                bottomBar
            }
        }
        .task { await prepare() }
        .onDisappear {
            player?.pause()
            isPlaying = false
        }
        .sheet(item: $shareFile) { item in
            DriveActivityView(url: item.url)
        }
        .studyToneColorScheme()
    }

    private var topBar: some View {
        HStack(spacing: DS.Spacing.md) {
            Button {
                dismiss()
            } label: {
                Image(systemName: "chevron.left")
                    .font(DS.Typography.body.weight(.semibold))
                    .frame(width: 32, height: 32)
            }
            .accessibilityLabel("返回")

            VStack(alignment: .leading, spacing: DS.Spacing.xxs) {
                Text(target.file.name)
                    .font(DS.Typography.caption.weight(.semibold))
                    .lineLimit(1)
                Text("\(target.file.kind.label) · \(target.file.sizeText)")
                    .font(DS.Typography.label)
                    .foregroundStyle(DS.Palette.text4)
            }

            Spacer(minLength: 6)
            Chip(text: target.file.kind.label, tint: DS.Palette.text3)
        }
        .foregroundStyle(DS.Palette.text1)
        .padding(.horizontal, DS.Layout.gutter)
        .padding(.vertical, DS.Spacing.sm)
        .background(Color(hex: 0x0A0B0E))
        .overlay(alignment: .bottom) {
            Rectangle().fill(DS.Palette.separator).frame(height: 1)
        }
    }

    @ViewBuilder
    private var content: some View {
        switch target.file.kind {
        case .image:
            imageContent
        case .video:
            videoContent
        case .pdf:
            pdfContent
        case .audio:
            audioContent
        default:
            hintContent(icon: "doc",
                        title: "暂不支持在线预览",
                        message: "可以下载到本机后用系统应用打开，或在文件列表里重命名 / 删除。")
        }
    }

    // MARK: - 图片

    private var imageContent: some View {
        ZStack {
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFit()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if imageLoading {
                ProgressView().tint(DS.Palette.accent)
            } else if let imageError {
                VStack(spacing: DS.Spacing.md) {
                    Text(imageError)
                        .font(DS.Typography.small)
                        .foregroundStyle(DS.Palette.text3)
                        .multilineTextAlignment(.center)
                        .lineSpacing(3)
                    Button {
                        Task { await loadImage() }
                    } label: {
                        Text("重新加载").frame(maxWidth: .infinity)
                    }
                    .buttonStyle(LSButtonStyle(kind: .ghost))
                }
                .padding(DS.Layout.section)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: - 视频

    private var videoContent: some View {
        Group {
            if let player {
                VideoPlayer(player: player)
            } else {
                ProgressView().tint(DS.Palette.accent)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.black)
    }

    // MARK: - PDF

    private var pdfContent: some View {
        Group {
            if let pdfDocument {
                DrivePDFView(document: pdfDocument)
            } else if pdfLoading {
                ProgressView().tint(DS.Palette.accent)
            } else if let pdfError {
                VStack(spacing: DS.Spacing.md) {
                    Text(pdfError)
                        .font(DS.Typography.small)
                        .foregroundStyle(DS.Palette.text3)
                        .multilineTextAlignment(.center)
                    Button {
                        Task { await loadPDF() }
                    } label: {
                        Text("重新加载").frame(maxWidth: .infinity)
                    }
                    .buttonStyle(LSButtonStyle(kind: .ghost))
                }
                .padding(DS.Layout.section)
            } else {
                hintContent(icon: "doc.richtext",
                            title: "PDF 地址无效",
                            message: "返回列表后重试。")
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: - 音频

    private var audioContent: some View {
        VStack(spacing: DS.Layout.section) {
            ZStack {
                Circle()
                    .fill(DS.Palette.accentSoft)
                    .frame(width: 108, height: 108)
                Image(systemName: "waveform")
                    .font(.system(size: 40, weight: .light))
                    .foregroundStyle(DS.Palette.accent)
            }

            Text(target.file.name)
                .font(DS.Typography.body.weight(.semibold))
                .foregroundStyle(DS.Palette.text1)
                .multilineTextAlignment(.center)
                .lineLimit(2)
                .padding(.horizontal, DS.Layout.section)

            Button {
                toggleAudio()
            } label: {
                HStack(spacing: DS.Spacing.sm) {
                    Image(systemName: isPlaying ? "pause.fill" : "play.fill")
                        .font(DS.Typography.caption)
                    Text(isPlaying ? "暂停" : "播放")
                }
                .frame(width: 150)
            }
            .buttonStyle(LSToolbarPrimaryButtonStyle())

            Text("音频走系统播放器，支持服务端 Range 请求。")
                .font(DS.Typography.label)
                .foregroundStyle(DS.Palette.text5)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func hintContent(icon: String, title: String, message: String) -> some View {
        VStack(spacing: DS.Spacing.md) {
            Image(systemName: icon)
                .font(DS.Typography.feature.weight(.light))
                .foregroundStyle(DS.Palette.text4)
            Text(title)
                .font(DS.Typography.bodyStrong)
                .foregroundStyle(DS.Palette.text2)
            Text(message)
                .font(DS.Typography.small)
                .foregroundStyle(DS.Palette.text4)
                .multilineTextAlignment(.center)
                .lineSpacing(3)
                .padding(.horizontal, 32)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: - 底栏

    private var bottomBar: some View {
        HStack(spacing: DS.Spacing.control) {
            Text("\(target.file.sizeText) · \(target.file.timeText)")
                .font(DS.Typography.label)
                .foregroundStyle(DS.Palette.text4)
                .lineLimit(1)

            Spacer(minLength: 8)

            Button {
                Task { await download() }
            } label: {
                HStack(spacing: DS.Spacing.tight) {
                    if downloading {
                        ProgressView().tint(DS.Palette.text2)
                    } else {
                        Image(systemName: "square.and.arrow.down")
                            .font(DS.Typography.small)
                    }
                    Text(downloading ? "下载中…" : "下载并分享")
                }
            }
            .buttonStyle(LSButtonStyle(kind: .ghost, compact: true))
            .disabled(downloading)
        }
        .padding(.horizontal, DS.Layout.gutter)
        .frame(height: 58)
        .background(Color(hex: 0x0A0B0E))
        .overlay(alignment: .top) {
            Rectangle().fill(DS.Palette.separator).frame(height: 1)
        }
    }

    private func errorBanner(_ message: String) -> some View {
        HStack(alignment: .top, spacing: DS.Spacing.sm) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(DS.Typography.micro)
                .foregroundStyle(DS.Palette.danger)
            Text(message)
                .font(DS.Typography.small)
                .foregroundStyle(DS.Palette.text3)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(DS.Spacing.control)
        .background(DS.Palette.danger.opacity(0.10))
    }

    // MARK: - 动作

    @MainActor
    private func prepare() async {
        switch target.file.kind {
        case .image:
            await loadImage()
        case .video, .audio:
            if player == nil, let url = service.streamURL(id: target.file.id) {
                player = AVPlayer(url: url)
            }
        case .pdf:
            await loadPDF()
        default:
            break
        }
    }

    @MainActor
    private func loadImage() async {
        imageLoading = true
        imageError = nil
        do {
            let data = try await service.previewData(target.file)
            try Task.checkCancellation()
            guard let decoded = UIImage(data: data) else { throw APIError.badPayload }
            image = decoded
        } catch {
            imageError = "图片加载失败：\(DriveErrorText.describe(error))"
        }
        imageLoading = false
    }

    @MainActor
    private func loadPDF() async {
        pdfLoading = true
        pdfError = nil
        do {
            let data = try await service.previewData(target.file)
            try Task.checkCancellation()
            guard let doc = PDFDocument(data: data) else { throw APIError.badPayload }
            pdfDocument = doc
        } catch {
            pdfError = "PDF 加载失败：\(DriveErrorText.describe(error))"
        }
        pdfLoading = false
    }

    private func toggleAudio() {
        guard let player else { return }
        if isPlaying {
            player.pause()
            isPlaying = false
        } else {
            player.play()
            isPlaying = true
        }
    }

    @MainActor
    private func download() async {
        guard !downloading else { return }
        downloading = true
        errorText = nil
        do {
            let url = try await service.download(target.file)
            shareFile = DriveShareFile(url: url)
        } catch {
            errorText = "下载失败：\(DriveErrorText.describe(error))"
        }
        downloading = false
    }
}

// MARK: - PDFKit 包装

private struct DrivePDFView: UIViewRepresentable {
    let document: PDFDocument

    func makeUIView(context: Context) -> PDFView {
        let view = PDFView()
        view.autoScales = true
        view.displayMode = .singlePageContinuous
        view.displayDirection = .vertical
        view.backgroundColor = .black
        view.document = document
        return view
    }

    func updateUIView(_ view: PDFView, context: Context) {
        if view.document !== document {
            view.document = document
        }
    }
}
