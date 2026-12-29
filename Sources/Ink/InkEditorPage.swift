import SwiftUI
import UIKit

struct InkEditorPage: View {
    let documentID: String

    @Environment(\.dismiss) private var dismiss
    @StateObject private var store = InkDocumentStore.shared

    @State private var doc: InkDocument?
    @State private var pageIndex = 0
    @State private var tool = InkTool()
    @State private var showLayers = false
    @State private var shareFile: InkShareFile?
    @State private var message: String?
    @State private var busy = false

    private var currentPage: InkPage? {
        guard let doc, doc.pages.indices.contains(pageIndex) else { return nil }
        return doc.pages[pageIndex]
    }

    private var currentImage: UIImage? {
        guard let doc, let page = currentPage else { return nil }
        return store.image(document: doc, page: page)
    }

    var body: some View {
        ZStack {
            LSBackground()
            VStack(spacing: 0) {
                header
                canvasArea
                pageBar
                toolBar
            }
        }
        .task {
            if doc == nil {
                doc = store.load(documentID)
                pageIndex = 0
            }
        }
        .onDisappear {
            if let doc { store.save(doc) }
        }
        .sheet(isPresented: $showLayers) {
            if let page = currentPage {
                InkLayerPanel(layers: page.layers,
                              activeID: page.activeLayerID,
                              onSelect: { id in
                                  mutatePage { $0.activeLayerID = id }
                              },
                              onToggle: { id, visible in
                                  mutatePage { page in
                                      if let index = page.layers.firstIndex(where: { $0.id == id }) {
                                          page.layers[index].visible = visible
                                      }
                                  }
                              },
                              onAdd: addLayer,
                              onDelete: deleteLayer)
            }
        }
        .sheet(item: $shareFile) { file in
            InkActivityView(url: file.url)
        }
        .alert("手写批注", isPresented: Binding(get: { message != nil },
                                              set: { if !$0 { message = nil } })) {
            Button("好", role: .cancel) { message = nil }
        } message: {
            Text(message ?? "")
        }
        .toolbar(.hidden, for: .navigationBar)
    }

    // MARK: - 顶栏

    private var header: some View {
        HStack(spacing: DS.Spacing.control) {
            Button {
                if let doc { store.save(doc) }
                dismiss()
            } label: {
                Image(systemName: "chevron.down")
                    .font(DS.Typography.caption.weight(.semibold))
                    .frame(width: 32, height: 32)
            }
            .accessibilityLabel("完成并返回")

            VStack(alignment: .leading, spacing: DS.Spacing.xxs) {
                Text(doc?.title ?? "手写批注")
                    .font(DS.Typography.caption.weight(.semibold))
                    .foregroundStyle(DS.Palette.text1)
                    .lineLimit(1)
                Text("\(doc?.pages.count ?? 0) 页 · \(doc?.strokeCount ?? 0) 笔")
                    .font(DS.Typography.label)
                    .foregroundStyle(DS.Palette.text4)
            }

            Spacer(minLength: 4)

            Button {
                undo()
            } label: {
                Image(systemName: "arrow.uturn.backward")
                    .font(DS.Typography.caption.weight(.semibold))
                    .frame(width: 32, height: 32)
            }
            .accessibilityLabel("撤销最后一笔")
            .disabled((currentPage?.allStrokes.isEmpty ?? true))

            Button {
                showLayers = true
            } label: {
                Image(systemName: "square.3.layers.3d")
                    .font(DS.Typography.caption.weight(.semibold))
                    .frame(width: 32, height: 32)
            }
            .accessibilityLabel("图层")

            Menu {
                Button("导出带批注 PDF") { exportPDF(printAfter: false) }
                Button("AirPrint 打印") { exportPDF(printAfter: true) }
            } label: {
                Image(systemName: "square.and.arrow.up")
                    .font(DS.Typography.caption.weight(.semibold))
                    .frame(width: 32, height: 32)
            }
            .disabled(busy)
        }
        .foregroundStyle(DS.Palette.text1)
        .padding(.horizontal, DS.Layout.gutter)
        .padding(.vertical, DS.Spacing.sm)
        .background(Color(hex: 0x0A0B0E))
        .overlay(alignment: .bottom) {
            Rectangle().fill(DS.Palette.separator).frame(height: 1)
        }
    }

    // MARK: - 画布

    private var canvasArea: some View {
        GeometryReader { geo in
            ZStack {
                Color(hex: 0x07090C)
                if let page = currentPage, let image = currentImage {
                    let aspect = max(0.2, min(5, page.aspect))
                    let maxWidth = max(40, geo.size.width - 26)
                    let maxHeight = max(40, geo.size.height - 26)
                    let width = min(maxWidth, maxHeight * aspect)
                    let height = width / aspect
                    InkCanvas(image: image,
                              strokes: page.visibleStrokes,
                              tool: tool,
                              layerID: page.activeLayerID) { stroke in
                        add(stroke)
                    }
                    .frame(width: width, height: height)
                    .shadow(color: .black.opacity(0.5), radius: 12, y: 4)
                } else if doc == nil {
                    VStack(spacing: DS.Spacing.control) {
                        ProgressView().tint(DS.Palette.accent)
                        Text("正在读取批注稿…")
                            .font(DS.Typography.small)
                            .foregroundStyle(DS.Palette.text4)
                    }
                } else {
                    EmptyStateView(icon: "photo", title: "这一页没有底图",
                                   message: "回到批注列表重新导入页面。")
                }
            }
        }
    }

    // MARK: - 翻页

    private var pageBar: some View {
        HStack(spacing: DS.Spacing.md) {
            Button {
                pageIndex = max(0, pageIndex - 1)
            } label: {
                Image(systemName: "chevron.left").frame(width: 34, height: 30)
            }
            .disabled(pageIndex <= 0)

            Text("\(pageIndex + 1) / \(max(1, doc?.pages.count ?? 1))")
                .font(DS.Typography.numericSmall)
                .foregroundStyle(DS.Palette.text2)
                .frame(minWidth: 64)

            Button {
                pageIndex = min(max(0, (doc?.pages.count ?? 1) - 1), pageIndex + 1)
            } label: {
                Image(systemName: "chevron.right").frame(width: 34, height: 30)
            }
            .disabled(pageIndex >= max(0, (doc?.pages.count ?? 1) - 1))

            Spacer()

            Text(activeLayerName)
                .font(DS.Typography.small)
                .foregroundStyle(DS.Palette.text4)
        }
        .foregroundStyle(DS.Palette.text2)
        .padding(.horizontal, DS.Layout.gutter)
        .padding(.vertical, DS.Spacing.tight)
        .background(Color(hex: 0x0A0B0E))
        .overlay(alignment: .top) {
            Rectangle().fill(DS.Palette.separator).frame(height: 1)
        }
    }

    private var activeLayerName: String {
        guard let page = currentPage,
              let layer = page.layers.first(where: { $0.id == page.activeLayerID }) else {
            return "笔迹层"
        }
        return layer.name + (layer.visible ? "" : "（已隐藏）")
    }

    // MARK: - 工具条

    private var toolBar: some View {
        VStack(spacing: DS.Spacing.control) {
            HStack(spacing: DS.Spacing.md) {
                ForEach(Array(InkTool.palette.enumerated()), id: \.offset) { _, item in
                    Button {
                        tool.colorHex = item.hex
                        tool.highlighter = false
                    } label: {
                        Circle()
                            .fill(Color(hex: item.hex))
                            .frame(width: 24, height: 24)
                            .overlay {
                                Circle().stroke(tool.colorHex == item.hex && !tool.highlighter
                                                ? DS.Palette.text1 : DS.Palette.hairline,
                                                lineWidth: tool.colorHex == item.hex && !tool.highlighter ? 2 : 1)
                            }
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(item.name)
                }

                Divider().frame(height: 20).background(DS.Palette.separator)

                ForEach([1.5, 3.0, 5.0, 8.0], id: \.self) { width in
                    Button {
                        tool.width = CGFloat(width)
                    } label: {
                        Circle()
                            .fill(DS.Palette.text2)
                            .frame(width: CGFloat(width) + 8, height: CGFloat(width) + 8)
                            .opacity(tool.width == CGFloat(width) ? 1 : 0.4)
                    }
                    .buttonStyle(.plain)
                }

                Spacer(minLength: 0)

                Button {
                    tool.highlighter.toggle()
                } label: {
                    Image(systemName: "highlighter")
                        .font(DS.Typography.caption.weight(.semibold))
                        .foregroundStyle(tool.highlighter ? DS.Palette.brass : DS.Palette.text4)
                        .frame(width: 32, height: 30)
                        .background(tool.highlighter ? DS.Palette.brass.opacity(0.14) : .clear)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("荧光笔")
            }
        }
        .padding(.horizontal, DS.Layout.gutter)
        .padding(.top, DS.Spacing.control)
        .padding(.bottom, DS.Spacing.lg)
        .background(Color(hex: 0x0A0B0E))
        .overlay(alignment: .top) {
            Rectangle().fill(DS.Palette.separator).frame(height: 1)
        }
    }

    // MARK: - 操作

    private func add(_ stroke: InkStroke) {
        mutatePage { page in
            let activeID = page.activeLayerID
            guard let index = page.layers.firstIndex(where: { $0.id == activeID })
                ?? page.layers.indices.first else { return }
            page.layers[index].strokes.append(stroke)
        }
    }

    private func undo() {
        guard var doc, doc.pages.indices.contains(pageIndex) else { return }
        var latest: (layer: Int, stroke: Int, date: Date)?
        for (layerIndex, layer) in doc.pages[pageIndex].layers.enumerated() {
            for (strokeIndex, stroke) in layer.strokes.enumerated() {
                if latest == nil || stroke.createdAt > latest!.date {
                    latest = (layerIndex, strokeIndex, stroke.createdAt)
                }
            }
        }
        guard let latest else {
            message = "这一页还没有可撤销的笔迹。"
            return
        }
        doc.pages[pageIndex].layers[latest.layer].strokes.remove(at: latest.stroke)
        self.doc = doc
        store.save(doc)
    }

    private func addLayer() {
        let count = (currentPage?.layers.count ?? 0) + 1
        let layer = InkLayer(id: "layer-" + UUID().uuidString,
                             name: "笔迹 \(count)",
                             visible: true,
                             strokes: [])
        mutatePage { page in
            page.layers.append(layer)
            page.activeLayerID = layer.id
        }
    }

    private func deleteLayer(_ id: String) {
        mutatePage { page in
            guard page.layers.count > 1 else { return }
            page.layers.removeAll { $0.id == id }
            if page.activeLayerID == id {
                page.activeLayerID = page.layers.first?.id ?? ""
            }
        }
    }

    private func mutatePage(_ body: (inout InkPage) -> Void) {
        guard var doc, doc.pages.indices.contains(pageIndex) else { return }
        body(&doc.pages[pageIndex])
        self.doc = doc
        store.save(doc)
    }

    private func exportPDF(printAfter: Bool) {
        guard let doc else { return }
        busy = true
        message = nil
        Task { @MainActor in
            defer { busy = false }
            guard let data = InkPDFExporter.pdfData(document: doc, store: store),
                  let url = InkPDFExporter.writeTemporary(data, title: doc.title) else {
                message = "批注 PDF 生成失败。"
                return
            }
            if printAfter {
                StudyPrintService.print(url: url, jobName: "\(doc.title)-批注")
            } else {
                shareFile = InkShareFile(url: url)
            }
        }
    }
}

// MARK: - 图层面板

private struct InkLayerPanel: View {
    let activeID: String
    let onSelect: (String) -> Void
    let onToggle: (String, Bool) -> Void
    let onAdd: () -> Void
    let onDelete: (String) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var rows: [InkLayer]

    init(layers: [InkLayer],
         activeID: String,
         onSelect: @escaping (String) -> Void,
         onToggle: @escaping (String, Bool) -> Void,
         onAdd: @escaping () -> Void,
         onDelete: @escaping (String) -> Void) {
        self.activeID = activeID
        self.onSelect = onSelect
        self.onToggle = onToggle
        self.onAdd = onAdd
        self.onDelete = onDelete
        _rows = State(initialValue: layers)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: DS.Spacing.sm) {
                    ForEach(rows) { layer in
                        HStack(spacing: DS.Spacing.control) {
                            Button {
                                onSelect(layer.id)
                                dismiss()
                            } label: {
                                HStack(spacing: DS.Spacing.sm) {
                                    Image(systemName: layer.id == activeID ? "largecircle.fill.circle" : "circle")
                                        .foregroundStyle(layer.id == activeID ? DS.Palette.accent : DS.Palette.text4)
                                    VStack(alignment: .leading, spacing: DS.Spacing.xxs) {
                                        Text(layer.name)
                                            .font(DS.Typography.bodyStrong)
                                            .foregroundStyle(DS.Palette.text1)
                                        Text("\(layer.strokes.count) 笔")
                                            .font(DS.Typography.small)
                                            .foregroundStyle(DS.Palette.text4)
                                    }
                                    Spacer()
                                }
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)

                            Toggle("", isOn: Binding(get: { layer.visible },
                                                     set: { value in
                                                         onToggle(layer.id, value)
                                                         if let index = rows.firstIndex(where: { $0.id == layer.id }) {
                                                             rows[index].visible = value
                                                         }
                                                     }))
                                .labelsHidden()
                                .tint(DS.Palette.accent)

                            if rows.count > 1 {
                                Button {
                                    onDelete(layer.id)
                                    rows.removeAll { $0.id == layer.id }
                                } label: {
                                    Image(systemName: "trash")
                                        .font(DS.Typography.small.weight(.semibold))
                                        .foregroundStyle(DS.Palette.danger)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(DS.Spacing.md)
                        .background(DS.Palette.card3)
                    }

                    Button {
                        onAdd()
                        dismiss()
                    } label: {
                        Label("新增笔迹层", systemImage: "plus")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(LSButtonStyle())
                    .padding(.top, DS.Spacing.tight)
                }
                .padding(DS.Layout.gutter)
            }
            .background(LSBackground())
            .navigationTitle("笔迹图层")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("完成") { dismiss() }
                }
            }
        }
        .presentationDetents([.medium])
    }
}

private struct InkShareFile: Identifiable {
    let url: URL
    var id: String { url.path }
}

private struct InkActivityView: UIViewControllerRepresentable {
    let url: URL

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: [url], applicationActivities: nil)
    }

    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}