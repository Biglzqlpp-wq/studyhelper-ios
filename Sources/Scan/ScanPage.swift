import SwiftUI
import UIKit

/// 扫描会话：相机连拍 → 拖角校正 → 页面管理 → 导出 PDF / 图片 / 云盘 / 笔记。
/// 扫描件本身只是图片；需要文字时存进笔记后复用现有 OCR。
struct ScanPage: View {
    @EnvironmentObject private var store: LocalStore
    @EnvironmentObject private var sync: SyncEngine

    @State private var pages: [ScannedPage] = []
    @State private var numberPDF = true
    private var selectedPages: [ScannedPage] { pages.filter(\.included) }
    @State private var cover: ScanCover?
    @State private var replaceIndex: Int?
    @State private var previewPage: ScannedPage?
    @State private var previewImage: UIImage?
    @State private var shareFile: ScanShareFile?
    @State private var pendingDelete: Int?
    @State private var busyText: String?
    @State private var processingPages: Set<UUID> = []
    @State private var errorText: String?
    @State private var message: String?
    @State private var alertTitle = "扫描"
    @State private var inkDocument: InkDocumentMeta?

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
               subtitle: pages.isEmpty ? "拍下整张试卷，先检查题号和图例。" : "按勾选顺序整理原稿，彩色图表优先保色。",
               sideTop: pages.isEmpty ? "NO PAGE" : "\(pages.count) PAGES",
               sideBottom: "LOCAL") {

            if let errorText {
                ErrorBanner(message: errorText)
            }

            if pages.isEmpty {
                emptyCard
            } else {
                pagesCard.disabled(busyText != nil)
                exportCard
            }

            if let text = busyHint {
                HStack(spacing: DS.Spacing.sm) {
                    ProgressView().tint(DS.Palette.text2)
                    Text(text)
                        .font(DS.Typography.small)
                        .foregroundStyle(DS.Palette.text4)
                }
            }
        }
        .fullScreenCover(item: $cover) { item in
            coverContent(item)
        }
        .fullScreenCover(item: $inkDocument) { meta in
            NavigationStack {
                InkEditorPage(documentID: meta.id)
            }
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
            VStack(alignment: .leading, spacing: DS.Spacing.md) {
                LSCardHeader(kicker: "SCAN / 扫描", tag: "LOCAL")

                HStack(alignment: .top, spacing: DS.Spacing.control) {
                    Image(systemName: "doc.viewfinder")
                        .font(DS.Typography.display.weight(.light))
                        .foregroundStyle(DS.Palette.accentBright)
                    VStack(alignment: .leading, spacing: DS.Spacing.xs) {
                        Text("连续拍摄多页纸张")
                            .font(DS.Typography.bodyStrong)
                            .foregroundStyle(DS.Palette.text2)
                        Text("每页自动找四角，识别不准可手动拖角；校正后自动压平纸面、提亮白底，并尝试去掉手写笔迹。")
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

                Text("去手写：蓝 / 红 / 绿彩笔基本可全去；黑笔只处理长笔画与涂改，手写小字会保留。含印刷图表长线的页面若发现误删，可关掉该页「去手写」。")
                    .font(DS.Typography.small)
                    .foregroundStyle(DS.Palette.text5)
                    .lineSpacing(3)
            }
        }
    }

    private var pagesCard: some View {
        DSCard(padding: DS.Spacing.md) {
            VStack(alignment: .leading, spacing: 0) {
                LSCardHeader(kicker: "PAGES / 页面", tag: "已选 \(selectedPages.count) / \(pages.count)")
                HStack {
                    Text("按页面顺序导出")
                        .font(DS.Typography.small)
                        .foregroundStyle(DS.Palette.text3)
                    Spacer()
                    Button(selectedPages.count == pages.count ? "取消全选" : "全选") {
                        let next = selectedPages.count != pages.count
                        for i in pages.indices { pages[i].included = next }
                    }
                    .font(DS.Typography.bodyStrong)
                    .foregroundStyle(DS.Palette.accentBright)
                }
                    .padding(.bottom, DS.Spacing.sm)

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
                .padding(.top, DS.Spacing.control)
            }
        }
    }

    private func pageRow(index: Int, page: ScannedPage) -> some View {
        HStack(alignment: .top, spacing: DS.Spacing.control) {
            Button {
                previewPage = page
            } label: {
                ZStack(alignment: .topLeading) {
                    Image(uiImage: page.thumbnail)
                        .resizable()
                        .scaledToFit()
                        .frame(width: 74, height: 100)
                        .clipped()
                        .overlay(Rectangle().stroke(DS.Palette.separator, lineWidth: 1))
                    Text(String(format: "%02d", index + 1))
                        .font(DS.Typography.tag)
                        .foregroundStyle(.white)
                        .padding(.horizontal, DS.Spacing.xs)
                        .padding(.vertical, DS.Spacing.xxs)
                        .background(Color.black.opacity(0.65))
                }
            }
            .buttonStyle(.plain)
            .accessibilityLabel("预览第 \(index + 1) 页")

            VStack(alignment: .leading, spacing: DS.Spacing.tight) {
                HStack(spacing: DS.Spacing.tight) {
                    Button {
                        guard pages.indices.contains(index), pages[index].id == page.id else { return }
                        pages[index].included.toggle()
                    } label: {
                        Image(systemName: page.included ? "checkmark.square.fill" : "square")
                            .foregroundStyle(page.included ? DS.Palette.accentBright : DS.Palette.text4)
                            .frame(width: 30, height: 32)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(page.included ? "第 \(index + 1) 页已选，轻点取消" : "选入第 \(index + 1) 页")
                    Text("第 \(index + 1) 页")
                        .font(DS.Typography.bodyStrong)
                        .foregroundStyle(DS.Palette.text2)
                    Text(page.sizeText)
                        .font(DS.Typography.label)
                        .foregroundStyle(DS.Palette.text5)
                    Spacer(minLength: 4)
                }

                if !page.assessment.advice.isEmpty {
                    Text(page.assessment.advice.joined(separator: " · "))
                        .font(DS.Typography.small).foregroundStyle(DS.Palette.accentBright)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if page.assessment.diagram {
                    Text(page.removeHandwriting ? "去手写可能擦除图例，请对照原图。" : "检测到彩色图线，已保留笔迹。")
                        .font(DS.Typography.small).foregroundStyle(DS.Palette.text3)
                }
                ScrollView(.horizontal, showsIndicators: false) {
                    filterChips(index: index, page: page)
                }

                ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: DS.Spacing.tight) {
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
                            .font(DS.Typography.micro.weight(.semibold))
                            .foregroundStyle(DS.Palette.danger)
                            .padding(DS.Spacing.tight)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("删除第 \(index + 1) 页")
                }
                }
            }
        }
        .padding(.vertical, DS.Spacing.sm)
        .overlay(alignment: .bottom) {
            Rectangle().fill(DS.Palette.separator).frame(height: 1)
        }
    }

    private func filterChips(index: Int, page: ScannedPage) -> some View {
        HStack(spacing: DS.Spacing.xs) {
            ForEach(ScanFilter.allCases) { filter in
                Button {
                    guard pages.indices.contains(index) else { return }
                    pages[index].setFilter(filter)
                } label: {
                    Text(filter.title)
                        .font(DS.Typography.micro.weight(.semibold))
                        .foregroundStyle(page.filter == filter ? DS.Palette.text1 : DS.Palette.text4)
                        .padding(.horizontal, DS.Spacing.sm)
                        .padding(.vertical, DS.Spacing.xs)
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

            Button {
                toggleHandwriting(index: index)
            } label: {
                HStack(spacing: DS.Spacing.xxs) {
                    Image(systemName: page.removeHandwriting ? "eraser.fill" : "eraser")
                        .font(.system(size: 8))
                    Text("去手写")
                        .font(DS.Typography.micro.weight(.semibold))
                }
                .foregroundStyle(page.removeHandwriting ? DS.Palette.text1 : DS.Palette.text4)
                .padding(.horizontal, DS.Spacing.tight)
                .padding(.vertical, DS.Spacing.xs)
                .background(page.removeHandwriting
                            ? DS.Palette.accentSoft
                            : Color.white.opacity(0.02))
                .overlay {
                    Rectangle().stroke(page.removeHandwriting
                                       ? DS.Palette.accent.opacity(0.5)
                                       : DS.Palette.separator,
                                       lineWidth: 1)
                }
            }
            .buttonStyle(.plain)

            Spacer(minLength: 2)
        }
    }

    private func smallButton(_ title: String,
                             icon: String,
                             action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: DS.Spacing.xxs) {
                Image(systemName: icon)
                    .font(.system(size: 8))
                Text(title)
                    .font(DS.Typography.micro.weight(.semibold))
            }
            .foregroundStyle(DS.Palette.text3)
            .padding(.horizontal, DS.Spacing.tight)
            .padding(.vertical, DS.Spacing.xs)
            .overlay(Rectangle().stroke(DS.Palette.separator, lineWidth: 1))
        }
        .buttonStyle(.plain)
        .disabled(busyText != nil)
    }

    // MARK: - 导出

    private var exportCard: some View {
        DSCard {
            VStack(alignment: .leading, spacing: DS.Spacing.control) {
                LSCardHeader(kicker: "EXPORT / 导出", tag: "A4 · \(selectedPages.count) 页")
                Toggle("PDF 页码", isOn: $numberPDF)
                    .font(DS.Typography.small)
                    .tint(DS.Palette.accent)

                Button {
                    Task { await exportPDF() }
                } label: {
                    Label(selectedPages.isEmpty ? "请先勾选页面" : "导出 \(selectedPages.count) 页 PDF", systemImage: "doc.richtext")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(LSButtonStyle())

                HStack(spacing: DS.Spacing.sm) {
                    secondaryButton("导出图片", icon: "photo.on.rectangle") {
                        exportImages()
                    }
                    secondaryButton("存云盘", icon: "externaldrive.badge.icloud") {
                        Task { await saveToDrive() }
                    }
                }

                Button {
                    openInkAnnotation()
                } label: {
                    Label("继续手写批注（Apple Pencil）", systemImage: "pencil.tip.crop.circle")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(LSButtonStyle(kind: .ghost))

                Button {
                    Task { await saveToNotes() }
                } label: {
                    Label("存进笔记（原件附件）", systemImage: "note.text")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(LSButtonStyle(kind: .ghost))

                Text("仅使用勾选页。存云盘会上传所选页面合成的 PDF。")
                    .font(DS.Typography.small)
                    .foregroundStyle(DS.Palette.text5)
                    .lineSpacing(3)
            }
        }
        .disabled(selectedPages.isEmpty || busyText != nil || !processingPages.isEmpty)
    }

    private func secondaryButton(_ title: String,
                                 icon: String,
                                 action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: DS.Spacing.xs) {
                Image(systemName: icon)
                    .font(DS.Typography.micro)
                Text(title)
                    .font(DS.Typography.micro.weight(.semibold))
            }
            .foregroundStyle(DS.Palette.text2)
            .frame(maxWidth: .infinity)
            .padding(.vertical, DS.Spacing.sm)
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
                                                            rotation: old.rotation,
                                                            removeHandwriting: old.removeHandwriting)
                                 pages[index].included = old.included
                                 replaceIndex = nil
                                 cover = nil
                                 if old.removeHandwriting {
                                     prepareHandwriting(at: index)
                                 }
                             } else {
                                 pages.append(ScannedPage(base: corrected))
                                 cover = .camera
                                 prepareHandwriting(at: pages.count - 1)
                             }
                         })
                .ignoresSafeArea()
        }
    }

    private func previewSheet(_ page: ScannedPage) -> some View {
        ZStack {
            Color.black.ignoresSafeArea()
            VStack(spacing: DS.Spacing.md) {
                HStack {
                    Text("\(page.filter.title) · \(page.sizeText)")
                        .font(DS.Typography.label)
                        .foregroundStyle(DS.Palette.text3)
                    Spacer()
                    Button("关闭") { previewPage = nil }
                        .font(DS.Typography.label)
                        .foregroundStyle(DS.Palette.text3)
                }
                .padding(.horizontal, DS.Layout.gutter)
                .padding(.top, DS.Spacing.md)

                Image(uiImage: previewImage ?? page.thumbnail)
                    .resizable()
                    .scaledToFit()
                    .padding(.horizontal, DS.Spacing.md)

                Spacer(minLength: 0)
            }
        }
        .studyToneColorScheme()
        .task(id: page.id) {
            previewImage = nil
            let snapshot = page
            previewImage = await withCheckedContinuation { continuation in
                DispatchQueue.global(qos: .userInitiated).async {
                    continuation.resume(returning: snapshot.rendered())
                }
            }
        }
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

    private func toggleHandwriting(index: Int) {
        guard pages.indices.contains(index) else { return }
        if pages[index].removeHandwriting {
            pages[index].setRemoveHandwriting(false)
            return
        }
        pages[index].setRemoveHandwriting(true)
        prepareHandwriting(at: index)
    }

    /// 后台生成去手写底图；同一页只处理一次，失败则保持 nil 退回原底图。
    private func prepareHandwriting(at index: Int) {
        guard pages.indices.contains(index),
              pages[index].removeHandwriting,
              pages[index].prepared == nil else { return }

        let id = pages[index].id
        guard !processingPages.contains(id) else { return }
        let base = pages[index].base
        processingPages.insert(id)

        ScanProcessor.prepareHandwriting(base) { image in
            processingPages.remove(id)
            guard let current = pages.firstIndex(where: { $0.id == id }) else { return }
            pages[current].applyPrepared(image)
        }
    }

    private func openInkAnnotation() {
        guard !pages.isEmpty else {
            alertTitle = "手写批注"
            errorText = "先扫描至少一页，再进入批注。"
            return
        }
        let images = selectedPages.map { $0.rendered() }
        guard let doc = InkDocumentStore.shared.create(title: "扫描批注", images: images) else {
            alertTitle = "手写批注"
            errorText = InkDocumentStore.shared.errorText ?? "批注稿创建失败。"
            return
        }
        inkDocument = InkDocumentMeta(id: doc.id, title: doc.title, createdAt: doc.createdAt,
                                      updatedAt: doc.updatedAt, pageCount: doc.pages.count,
                                      strokeCount: doc.strokeCount)
    }

    @MainActor
    private func exportPDF() async {
        let snapshot = selectedPages
        guard !snapshot.isEmpty, busyText == nil, processingPages.isEmpty else { return }
        busyText = "正在合成 \(snapshot.count) 页 PDF…"
        defer { busyText = nil }
        errorText = nil
        let name = "扫描件-\(Self.stamp()).pdf"
        do {
            let data = try await makePDFData(snapshot, title: name)
            let url = try ScanProcessor.writeTemporaryPDF(data, name: name)
            shareFile = ScanShareFile(urls: [url])
        } catch {
            errorText = error.localizedDescription
        }
    }

    private func exportImages() {
        guard !pages.isEmpty else { return }
        guard processingPages.isEmpty else {
            errorText = "还在生成干净文档，等这一页处理完再导出。"
            return
        }
        errorText = nil
        busyText = "正在导出图片…"
        let snapshot = selectedPages
        let stamp = Self.stamp()

        DispatchQueue.global(qos: .userInitiated).async {
            do {
                let urls = try ScanProcessor.writeTemporaryImages(snapshot, prefix: "scan-\(stamp)")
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
        guard processingPages.isEmpty else {
            errorText = "还在生成干净文档，等这一页处理完再上传。"
            return
        }
        errorText = nil
        busyText = "正在生成 PDF…"

        let name = "扫描件-\(Self.stamp()).pdf"
        let data: Data
        let owner = store.spaceFileToken
        do { data = try await makePDFData(selectedPages, title: name) }
        catch {
            busyText = nil
            errorText = error.localizedDescription
            return
        }
        guard owner == store.spaceFileToken else {
            busyText = nil
            errorText = "账号已切换，未上传扫描件。"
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
            guard chunkSize > 0, !data.isEmpty, (data.count - 1) / chunkSize + 1 == initResult.chunks else {
                throw APIError.server("分片数量和文件大小不符，已停止上传。")
            }
            for index in 0..<initResult.chunks {
                try Task.checkCancellation()
                guard owner == store.spaceFileToken else { throw APIError.server("账号已切换，已停止上传。") }
                let start = index * chunkSize
                let end = min(start + chunkSize, data.count)
                let receipt = try await service.uploadChunk(uploadId: uploadId,
                                                  index: index,
                                                  data: data.subdata(in: start..<end))
                guard receipt.ok else { throw APIError.server(receipt.error ?? "服务端未确认分片，请重试。") }
            }
            guard owner == store.spaceFileToken else { throw APIError.server("账号已切换，已停止上传。") }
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
        guard processingPages.isEmpty else {
            errorText = "还在生成干净文档，等这一页处理完再存。"
            return
        }
        errorText = nil
        busyText = "正在存入笔记…"

        let noteId = UUID().uuidString
        var attachments: [[String: Any]] = []
        var savedFiles: [String] = []
        let owner = store.spaceFileToken
        let images = await renderAllPages()
        guard owner == store.spaceFileToken else {
            busyText = nil
            errorText = "账号已切换，未写入笔记。"
            return
        }
        do {
            for (index, image) in images.enumerated() {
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

    private var busyHint: String? {
        if let busyText { return busyText }
        return processingPages.isEmpty ? nil : "正在生成白底文档 / 去手写…"
    }

    /// 多页成品图离主线程渲染，避免白底处理把界面卡住。
    private func renderAllPages() async -> [UIImage] {
        let snapshot = selectedPages
        return await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                let images = snapshot.map { $0.rendered() }
                continuation.resume(returning: images)
            }
        }
    }

    private func makePDFData(_ snapshot: [ScannedPage], title: String) async throws -> Data {
        let numbered = numberPDF
        return try await withCheckedThrowingContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                continuation.resume(with: Result {
                    try ScanProcessor.pdfData(pages: snapshot, title: title, numbered: numbered)
                })
            }
        }
    }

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
