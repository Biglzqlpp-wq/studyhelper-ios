import SwiftUI
import UIKit

/// 扫描会话：相机连拍 → 拖角校正 → 页面管理 → 导出 PDF / 图片 / 云盘 / 笔记。
/// 扫描件本身只是图片；需要文字时存进笔记后复用现有 OCR。
struct ScanPage: View {
    @EnvironmentObject private var store: LocalStore
    @EnvironmentObject private var sync: SyncEngine

    @State private var pages: [ScannedPage] = []
    @State private var cover: ScanCover?
    @State private var replaceIndex: Int?
    @State private var previewPage: ScannedPage?
    @State private var shareFile: ScanShareFile?
    @State private var pendingDelete: Int?
    @State private var busyText: String?
    @State private var errorText: String?
    @State private var message: String?
    @State private var alertTitle = "扫描"

    private enum ScanCover: Identifiable {
        case camera
        case crop(UIImage)

        var id: String {
            switch self {
            case .camera: return "camera"
            case .crop: return "crop"
            }
        }
    }

    var body: some View {
        LSPage(no: "09", en: "SCAN", title: "扫描",
               subtitle: "连拍多页，自动找纸边、透视校正；导出 PDF 或存进笔记。",
               sideTop: pages.isEmpty ? "NO PAGE" : "\(pages.count) PAGES",
               sideBottom: "LOCAL") {

            if let errorText {
                ErrorBanner(message: errorText)
            }

            if pages.isEmpty {
                emptyCard
            } else {
                pagesCard
                exportCard
            }

            if let busyText {
                HStack(spacing: 8) {
                    ProgressView().tint(DS.Palette.text2)
                    Text(busyText)
                        .font(DS.Typography.small)
                        .foregroundStyle(DS.Palette.text4)
                }
            }
        }
        .fullScreenCover(item: $cover) { item in
            coverContent(item)
        }
        .sheet(item: $previewPage) { page in
            previewSheet(page)
        }
        .sheet(item: $shareFile) { file in
            ScanActivityView(urls: file.urls)
                .ignoresSafeArea()
        }
        .confirmationDialog("删除这一页？", isPresented: deleteBinding, titleVisibility: .visible) {
            Button("删除", role: .destructive) {
                if let index = pendingDelete, pages.indices.contains(index) {
                    pages.remove(at: index)
                }
                pendingDelete = nil
            }
            Button("取消", role: .cancel) { pendingDelete = nil }
        }
        .alert(alertTitle, isPresented: messageBinding) {
            Button("好", role: .cancel) { message = nil }
        } message: {
            Text(message ?? "")
        }
    }

    // MARK: - 空态与页面列表

    private var emptyCard: some View {
        DSCard {
            VStack(alignment: .leading, spacing: 12) {
                LSCardHeader(kicker: "SCAN / 扫描", tag: "LOCAL")

                HStack(alignment: .top, spacing: 10) {
                    Image(systemName: "doc.viewfinder")
                        .font(.system(size: 26, weight: .light))
                        .foregroundStyle(DS.Palette.accentBright)
                    VStack(alignment: .leading, spacing: 4) {
                        Text("连续拍摄多页纸张")
                            .font(DS.Typography.bodyStrong)
                            .foregroundStyle(DS.Palette.text2)
                        Text("每页自动找四角，识别不准可手动拖角；校正后可选原色 / 增强 / 黑白。")
                            .font(DS.Typography.small)
                            .foregroundStyle(DS.Palette.text4)
                            .lineSpacing(3)
                    }
                }

                Button {
                    startScan()
                } label: {
                    Label("开始扫描", systemImage: "camera.viewfinder")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(LSButtonStyle())

                Text("只做图像：需要文字时，把扫描件存进笔记后在笔记页补 OCR。")
                    .font(DS.Typography.small)
                    .foregroundStyle(DS.Palette.text5)
                    .lineSpacing(3)
            }
        }
    }

    private var pagesCard: some View {
        DSCard(padding: 12) {
            VStack(alignment: .leading, spacing: 0) {
                LSCardHeader(kicker: "PAGES / 页面", tag: "\(pages.count) SHEET")
                    .padding(.bottom, 8)

                ForEach(Array(pages.enumerated()), id: \.element.id) { index, page in
                    pageRow(index: index, page: page)
                }

                Button {
                    startScan()
                } label: {
                    Label("继续扫描", systemImage: "camera.viewfinder")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(LSButtonStyle(kind: .ghost))
                .padding(.top, 10)
            }
        }
    }

    private func pageRow(index: Int, page: ScannedPage) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Button {
                previewPage = page
            } label: {
                ZStack(alignment: .topLeading) {
                    Image(uiImage: page.thumbnail)
                        .resizable()
                        .scaledToFill()
                        .frame(width: 74, height: 100)
                        .clipped()
                        .overlay(Rectangle().stroke(DS.Palette.separator, lineWidth: 1))
                    Text(String(format: "%02d", index + 1))
                        .font(DS.Typography.tag)
                        .foregroundStyle(.white)
                        .padding(.horizontal, 4)
                        .padding(.vertical, 2)
                        .background(Color.black.opacity(0.65))
                }
            }
            .buttonStyle(.plain)
            .accessibilityLabel("预览第 \(index + 1) 页")

            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) {
                    Text("第 \(index + 1) 页")
                        .font(DS.Typography.bodyStrong)
                        .foregroundStyle(DS.Palette.text2)
                    Text(page.sizeText)
                        .font(DS.Typography.label)
                        .foregroundStyle(DS.Palette.text5)
                    Spacer(minLength: 4)
                }

                filterChips(index: index, page: page)

                HStack(spacing: 6) {
                    smallButton("旋转", icon: "rotate.right") {
                        guard pages.indices.contains(index) else { return }
                        pages[index].rotate()
                    }
                    smallButton("重拍", icon: "camera") {
                        retake(index: index)
                    }
                    smallButton("上移", icon: "arrow.up") {
                        move(from: index, to: index - 1)
                    }
                    smallButton("下移", icon: "arrow.down") {
                        move(from: index, to: index + 1)
                    }
                    Spacer(minLength: 2)
                    Button {
                        pendingDelete = index
                    } label: {
                        Image(systemName: "trash")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(DS.Palette.danger)
                            .padding(6)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("删除第 \(index + 1) 页")
                }
            }
        }
        .padding(.vertical, 9)
        .overlay(alignment: .bottom) {
            Rectangle().fill(DS.Palette.separator).frame(height: 1)
        }
    }

    private func filterChips(index: Int, page: ScannedPage) -> some View {
        HStack(spacing: 5) {
            ForEach(ScanFilter.allCases) { filter in
                Button {
                    guard pages.indices.contains(index) else { return }
                    pages[index].setFilter(filter)
                } label: {
                    Text(filter.title)
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(page.filter == filter ? DS.Palette.text1 : DS.Palette.text4)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(page.filter == filter
                                    ? DS.Palette.accentSoft
                                    : Color.white.opacity(0.02))
                        .overlay {
                            Rectangle().stroke(page.filter == filter
                                               ? DS.Palette.accent.opacity(0.5)
                                               : DS.Palette.separator,
                                               lineWidth: 1)
                        }
                }
                .buttonStyle(.plain)
            }
            Spacer(minLength: 2)
        }
    }

    private func smallButton(_ title: String,
                             icon: String,
                             action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 3) {
                Image(systemName: icon)
                    .font(.system(size: 8))
                Text(title)
                    .font(.system(size: 9.5, weight: .semibold))
            }
            .foregroundStyle(DS.Palette.text3)
            .padding(.horizontal, 7)
            .padding(.vertical, 5)
            .overlay(Rectangle().stroke(DS.Palette.separator, lineWidth: 1))
        }
        .buttonStyle(.plain)
        .disabled(busyText != nil)
    }

    // MARK: - 导出

    private var exportCard: some View {
        DSCard {
            VStack(alignment: .leading, spacing: 10) {
                LSCardHeader(kicker: "EXPORT / 导出", tag: "\(pages.count) PAGES")

                Button {
                    exportPDF()
                } label: {
                    Label("导出 PDF（多页合并）", systemImage: "doc.richtext")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(LSButtonStyle())

                HStack(spacing: 8) {
                    secondaryButton("导出图片", icon: "photo.on.rectangle") {
                        exportImages()
                    }
                    secondaryButton("存云盘", icon: "externaldrive.badge.icloud") {
                        Task { await saveToDrive() }
                    }
                }

                Button {
                    Task { await saveToNotes() }
                } label: {
                    Label("存进笔记（原件附件）", systemImage: "note.text")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(LSButtonStyle(kind: .ghost))

                Text("PDF / 图片走系统分享面板，可存到「文件」或 iCloud Drive；存云盘直接上传到当前账号的云盘根目录。")
                    .font(DS.Typography.small)
                    .foregroundStyle(DS.Palette.text5)
                    .lineSpacing(3)
            }
        }
        .disabled(busyText != nil)
    }

    private func secondaryButton(_ title: String,
                                 icon: String,
                                 action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Image(systemName: icon)
                    .font(.system(size: 10))
                Text(title)
                    .font(.system(size: 10.5, weight: .semibold))
            }
            .foregroundStyle(DS.Palette.text2)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 9)
            .background(Color.white.opacity(0.02))
            .overlay(Rectangle().stroke(DS.Palette.separator, lineWidth: 1))
        }
        .buttonStyle(.plain)
    }

    // MARK: - 相机 / 校正浮层

    @ViewBuilder
    private func coverContent(_ item: ScanCover) -> some View {
        switch item {
        case .camera:
            ScanCameraView(pageCount: pages.count,
                           onCapture: { image in
                               cover = .crop(image)
                           },
                           onClose: {
                               replaceIndex = nil
                               cover = nil
                           })
                .ignoresSafeArea()

        case .crop(let image):
            ScanCropView(image: image,
                         onCancel: {
                             // 放弃这张，直接回到取景继续拍；重拍时保留 replaceIndex。
                             cover = .camera
                         },
                         onConfirm: { corrected in
                             if let index = replaceIndex, pages.indices.contains(index) {
                                 let old = pages[index]
                                 pages[index] = ScannedPage(base: corrected,
                                                            filter: old.filter,
                                                            rotation: old.rotation)
                                 replaceIndex = nil
                                 cover = nil
                             } else {
                                 pages.append(ScannedPage(base: corrected))
                                 cover = .camera
                             }
                         })
                .ignoresSafeArea()
        }
    }

    private func previewSheet(_ page: ScannedPage) -> some View {
        ZStack {
            Color.black.ignoresSafeArea()
            VStack(spacing: 12) {
                HStack {
                    Text("\(page.filter.title) · \(page.sizeText)")
                        .font(DS.Typography.label)
                        .foregroundStyle(DS.Palette.text3)
                    Spacer()
                    Button("关闭") { previewPage = nil }
                        .font(DS.Typography.label)
                        .foregroundStyle(DS.Palette.text3)
                }
                .padding(.horizontal, 18)
                .padding(.top, 14)

                Image(uiImage: page.rendered())
                    .resizable()
                    .scaledToFit()
                    .padding(.horizontal, 12)

                Spacer(minLength: 0)
            }
        }
        .preferredColorScheme(.dark)
    }

    // MARK: - 动作

    private func startScan() {
        errorText = nil
        replaceIndex = nil
        cover = .camera
    }

    private func retake(index: Int) {
        guard pages.indices.contains(index) else { return }
        replaceIndex = index
        cover = .camera
    }

    private func move(from index: Int, to target: Int) {
        guard pages.indices.contains(index), pages.indices.contains(target) else { return }
        pages.swapAt(index, target)
    }

    private func exportPDF() {
        guard !pages.isEmpty else { return }
        errorText = nil
        busyText = "正在合成 PDF…"
        let images = pages.map { $0.rendered() }
        let name = "扫描件-\(Self.stamp()).pdf"

        DispatchQueue.global(qos: .userInitiated).async {
            let data = ScanProcessor.pdfData(from: images, title: name)
            DispatchQueue.main.async {
                busyText = nil
                guard let data else {
                    errorText = "PDF 合成失败，请重试。"
                    return
                }
                do {
                    let url = try ScanProcessor.writeTemporaryPDF(data, name: name)
                    shareFile = ScanShareFile(urls: [url])
                } catch {
                    errorText = "PDF 写入失败：\(error.localizedDescription)"
                }
            }
        }
    }

    private func exportImages() {
        guard !pages.isEmpty else { return }
        errorText = nil
        busyText = "正在导出图片…"
        let images = pages.map { $0.rendered() }
        let stamp = Self.stamp()

        DispatchQueue.global(qos: .userInitiated).async {
            do {
                let urls = try ScanProcessor.writeTemporaryImages(images, prefix: "scan-\(stamp)")
                DispatchQueue.main.async {
                    busyText = nil
                    if urls.isEmpty {
                        errorText = "没有可导出的图片。"
                    } else {
                        shareFile = ScanShareFile(urls: urls)
                    }
                }
            } catch {
                DispatchQueue.main.async {
                    busyText = nil
                    errorText = "图片导出失败：\(error.localizedDescription)"
                }
            }
        }
    }

    @MainActor
    private func saveToDrive() async {
        guard !pages.isEmpty, busyText == nil else { return }
        errorText = nil
        busyText = "正在生成 PDF…"

        let images = pages.map { $0.rendered() }
        let name = "扫描件-\(Self.stamp()).pdf"
        guard let data = ScanProcessor.pdfData(from: images, title: name) else {
            busyText = nil
            errorText = "PDF 合成失败，请重试。"
            return
        }
        guard let endpoint = await sync.examEndpoint() else {
            busyText = nil
            errorText = "没有可用的服务端地址，请到「我的 → 设置」检查服务端与登录状态。"
            return
        }

        let service = DriveService(baseURL: endpoint.baseURL,
                                   user: endpoint.user,
                                   token: endpoint.token)
        do {
            busyText = "正在上传到云盘…"
            let initResult = try await service.uploadInit(name: name,
                                                          size: Int64(data.count),
                                                          mime: "application/pdf",
                                                          folder: "root")
            guard let uploadId = initResult.uploadId, initResult.chunks > 0 else {
                throw APIError.server(initResult.error ?? "服务端没有返回上传会话")
            }
            let chunkSize = initResult.chunkBytes > 0 ? initResult.chunkBytes : 4 * 1024 * 1024
            for index in 0..<initResult.chunks {
                let start = index * chunkSize
                let end = min(start + chunkSize, data.count)
                guard start < end else { break }
                _ = try await service.uploadChunk(uploadId: uploadId,
                                                  index: index,
                                                  data: data.subdata(in: start..<end))
            }
            let finish = try await service.uploadFinish(uploadId: uploadId)
            guard finish.ok else {
                throw APIError.server(finish.error ?? "上传收尾失败")
            }
            busyText = nil
            alertTitle = "已存到云盘"
            message = "\(finish.file?.name ?? name) 已上传到云盘根目录。"
        } catch {
            busyText = nil
            errorText = "存云盘失败：\(DriveErrorText.describe(error))"
        }
    }

    @MainActor
    private func saveToNotes() async {
        guard !pages.isEmpty, busyText == nil else { return }
        errorText = nil
        busyText = "正在存入笔记…"

        let noteId = UUID().uuidString
        var attachments: [[String: Any]] = []
        var savedFiles: [String] = []

        do {
            for (index, page) in pages.enumerated() {
                let image = page.rendered()
                guard let data = image.jpegData(compressionQuality: 0.9) else {
                    throw NoteAttachmentError.emptyImage
                }
                let meta = try NoteAttachmentStore.save(data: data,
                                                        noteId: noteId,
                                                        index: index,
                                                        name: "scan-\(index + 1).jpg",
                                                        space: store.spaceFileToken)
                attachments.append(meta)
                if let file = meta["file"] as? String {
                    savedFiles.append(file)
                }
            }

            store.mutate { root in
                var notes = root["ios.notes"] as? [[String: Any]] ?? []
                notes.insert([
                    "id": noteId,
                    "text": "",
                    "source": "original",
                    "mode": "original",
                    "attachments": attachments,
                    "at": TaskDate.stampFormatter.string(from: Date())
                ], at: 0)
                if notes.count > 300 {
                    notes.removeLast(notes.count - 300)
                }
                root["ios.notes"] = notes
            }

            busyText = nil
            alertTitle = "已存入笔记"
            message = "\(attachments.count) 页扫描件已作为原件存入笔记；需要文字时到「学习 → 笔记」补 OCR。"
        } catch {
            for file in savedFiles {
                try? FileManager.default.removeItem(
                    at: NoteAttachmentStore.url(for: file, space: store.spaceFileToken)
                )
            }
            busyText = nil
            errorText = "存入笔记失败：\(error.localizedDescription)"
        }
    }

    // MARK: - 辅助

    private var deleteBinding: Binding<Bool> {
        Binding(get: { pendingDelete != nil },
                set: { if !$0 { pendingDelete = nil } })
    }

    private var messageBinding: Binding<Bool> {
        Binding(get: { message != nil },
                set: { if !$0 { message = nil } })
    }

    private static func stamp() -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        return formatter.string(from: Date())
    }
}

private struct ScanShareFile: Identifiable {
    let urls: [URL]
    var id: String { urls.map(\.absoluteString).joined(separator: "|") }
}

private struct ScanActivityView: UIViewControllerRepresentable {
    let urls: [URL]

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: urls, applicationActivities: nil)
    }

    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}
