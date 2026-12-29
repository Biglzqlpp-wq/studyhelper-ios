import SwiftUI
import PhotosUI
import UniformTypeIdentifiers

struct InkLibraryPage: View {
    @StateObject private var store = InkDocumentStore.shared
    @State private var editing: InkDocumentMeta?
    @State private var photoItems: [PhotosPickerItem] = []
    @State private var showFileImporter = false
    @State private var importing = false
    @State private var message: String?
    @State private var pendingDelete: InkDocumentMeta?
    @State private var renameTarget: InkDocumentMeta?
    @State private var renameText = ""

    var body: some View {
        LSPage(no: "INK", en: "PENCIL ANNOTATION", title: "手写批注",
               subtitle: "试卷、扫描件、错题都能圈画写推导；笔迹分层，可撤销与隐藏。",
               sideTop: "\(store.documents.count) 份", sideBottom: "PENCIL") {

            importCard

            if store.documents.isEmpty {
                EmptyStateView(icon: "pencil.tip.crop.circle",
                               title: "还没有批注稿",
                               message: "从相册选照片，或导入扫描 PDF / 图片，就能开始圈画。")
            } else {
                ForEach(store.documents) { meta in
                    documentCard(meta)
                }
            }

            DSCard {
                VStack(alignment: .leading, spacing: DS.Spacing.tight) {
                    Text("怎么用")
                        .font(DS.Typography.label)
                        .foregroundStyle(DS.Palette.text4)
                    Text("1. 导入试卷或扫描件；2. 用 Apple Pencil 或手指圈画、写推导；3. 图层可隐藏，撤销按「最后一笔」；4. 导出带批注 PDF，可直接 AirPrint 或存到「文件」。")
                        .font(DS.Typography.small)
                        .foregroundStyle(DS.Palette.text3)
                        .lineSpacing(3)
                }
            }

            if let error = store.errorText {
                Text(error)
                    .font(DS.Typography.small)
                    .foregroundStyle(DS.Palette.warning)
            }
        }
        .onAppear { store.reload() }
        .onChange(of: photoItems) { _, items in
            guard !items.isEmpty else { return }
            Task { await importPhotos(items) }
        }
        .fileImporter(isPresented: $showFileImporter,
                      allowedContentTypes: [.pdf, .image],
                      allowsMultipleSelection: true) { result in
            switch result {
            case .success(let urls):
                Task { await importFiles(urls) }
            case .failure(let error):
                message = "导入失败：\(error.localizedDescription)"
            }
        }
        .fullScreenCover(item: $editing) { meta in
            NavigationStack {
                InkEditorPage(documentID: meta.id)
            }
        }
        .sheet(item: $renameTarget) { meta in
            RenameInkSheet(title: meta.title) { text in
                store.rename(meta, title: text)
            }
        }
        .confirmationDialog("删除这份批注？",
                            isPresented: Binding(get: { pendingDelete != nil },
                                                 set: { if !$0 { pendingDelete = nil } }),
                            titleVisibility: .visible) {
            Button("删除", role: .destructive) {
                if let meta = pendingDelete {
                    store.delete(meta)
                }
                pendingDelete = nil
            }
            Button("取消", role: .cancel) { pendingDelete = nil }
        } message: {
            Text("图片与笔迹会一起删除，无法恢复。")
        }
        .alert("手写批注", isPresented: Binding(get: { message != nil },
                                              set: { if !$0 { message = nil } })) {
            Button("好", role: .cancel) { message = nil }
        } message: {
            Text(message ?? "")
        }
    }

    private var importCard: some View {
        DSCard {
            VStack(alignment: .leading, spacing: DS.Spacing.sm) {
                LSCardHeader(kicker: "IMPORT / 新建批注", tag: importing ? "处理中" : "PDF / 图片")
                HStack(spacing: DS.Spacing.sm) {
                    PhotosPicker(selection: $photoItems, maxSelectionCount: 20, matching: .images) {
                        Label("从相册", systemImage: "photo.on.rectangle")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(LSButtonStyle(kind: .ghost))

                    Button {
                        showFileImporter = true
                    } label: {
                        Label("导入文件", systemImage: "folder")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(LSButtonStyle(kind: .ghost))
                    .disabled(importing)
                }
                if importing {
                    HStack(spacing: DS.Spacing.sm) {
                        ProgressView().scaleEffect(0.7).tint(DS.Palette.accent)
                        Text("正在栅格化页面…")
                            .font(DS.Typography.small)
                            .foregroundStyle(DS.Palette.text3)
                    }
                }
                Text("PDF 会按页转成可批注底图；单次最多 30 页。")
                    .font(DS.Typography.small)
                    .foregroundStyle(DS.Palette.text5)
            }
        }
    }

    private func documentCard(_ meta: InkDocumentMeta) -> some View {
        DSCard(padding: DS.Spacing.md) {
            HStack(spacing: DS.Spacing.control) {
                Button {
                    editing = meta
                } label: {
                    HStack(spacing: DS.Spacing.control) {
                        LSIconBadge(systemName: "pencil.and.outline", size: 32)
                        VStack(alignment: .leading, spacing: DS.Spacing.xxs) {
                            Text(meta.title)
                                .font(DS.Typography.bodyStrong)
                                .foregroundStyle(DS.Palette.text1)
                                .lineLimit(1)
                            Text("\(meta.pageCount) 页 · \(meta.strokeCount) 笔 · \(meta.dateText)")
                                .font(DS.Typography.small)
                                .foregroundStyle(DS.Palette.text4)
                        }
                        Spacer(minLength: 2)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                Menu {
                    Button("重命名") {
                        renameText = meta.title
                        renameTarget = meta
                    }
                    Button("删除", role: .destructive) {
                        pendingDelete = meta
                    }
                } label: {
                    Image(systemName: "ellipsis")
                        .font(DS.Typography.caption.weight(.semibold))
                        .foregroundStyle(DS.Palette.text3)
                        .frame(width: 30, height: 30)
                }
            }
        }
    }

    private func importPhotos(_ items: [PhotosPickerItem]) async {
        importing = true
        defer {
            importing = false
            photoItems = []
        }
        var images: [UIImage] = []
        for item in items {
            if let data = try? await item.loadTransferable(type: Data.self),
               let image = UIImage(data: data) {
                images.append(image)
            }
        }
        guard !images.isEmpty else {
            message = "没有读到可用图片。"
            return
        }
        makeDocument(images: images, title: "相册批注")
    }

    private func importFiles(_ urls: [URL]) async {
        importing = true
        defer { importing = false }
        var images: [UIImage] = []
        for url in urls {
            let accessed = url.startAccessingSecurityScopedResource()
            defer { if accessed { url.stopAccessingSecurityScopedResource() } }
            if url.pathExtension.lowercased() == "pdf" {
                images.append(contentsOf: InkDocumentStore.images(fromPDF: url))
            } else if let image = UIImage(contentsOfFile: url.path) {
                images.append(image)
            }
        }
        guard !images.isEmpty else {
            message = "没有读到可批注的页面。"
            return
        }
        makeDocument(images: images, title: urls.first?.deletingPathExtension().lastPathComponent ?? "导入批注")
    }

    private func makeDocument(images: [UIImage], title: String) {
        guard let doc = store.create(title: title, images: images) else {
            message = store.errorText ?? "创建批注稿失败。"
            return
        }
        editing = InkDocumentMeta(id: doc.id, title: doc.title, createdAt: doc.createdAt,
                                  updatedAt: doc.updatedAt, pageCount: doc.pages.count,
                                  strokeCount: doc.strokeCount)
    }
}

private struct RenameInkSheet: View {
    let title: String
    let onSave: (String) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var text: String

    init(title: String, onSave: @escaping (String) -> Void) {
        self.title = title
        self.onSave = onSave
        _text = State(initialValue: title)
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: DS.Spacing.md) {
                TextField("批注名称", text: $text)
                    .font(DS.Typography.body)
                    .padding(DS.Spacing.md)
                    .background(DS.Palette.card3)
                Button("保存") {
                    onSave(text)
                    dismiss()
                }
                .buttonStyle(LSButtonStyle())
                Spacer()
            }
            .padding(DS.Spacing.lg)
            .background(LSBackground())
            .navigationTitle("重命名")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
            }
        }
        .presentationDetents([.height(220)])
    }
}