import CoreImage
import CoreImage.CIFilterBuiltins
import PhotosUI
import SwiftUI
import UIKit

// MARK: - #1 旧卷 3 秒去手写还原空白新卷 + #13 黑板/反光 PPT 拉平反色变白纸黑字 A4 PDF（100% 端侧离线）

struct PaperWashCleanPage: View {
    enum WashMode: String, CaseIterable, Identifiable {
        case removeInk = "旧卷去手写"
        case blackboard = "黑板/PPT变白纸"
        var id: String { rawValue }
    }

    struct WashPageItem: Identifiable {
        let id = UUID()
        let original: UIImage
        var cleaned: UIImage
        var eraseStrokes: [[CGPoint]] = []
    }

    @State private var mode: WashMode
    @State private var pages: [WashPageItem] = []
    @State private var selectedIndex: Int = 0
    @State private var removeColorStrength: Double = 0.65
    @State private var whitePaperThreshold: Double = 0.72
    @State private var eraserEnabled: Bool = false
    @State private var activeStroke: [CGPoint] = []
    @State private var canvasSize: CGSize = CGSize(width: 320, height: 440)
    @State private var showScanner = false
    @State private var pickerItems: [PhotosPickerItem] = []
    @State private var processing = false
    @State private var exportedPDFURL: URL?

    init(initialMode: WashMode = .removeInk) {
        _mode = State(initialValue: initialMode)
    }

    var body: some View {
        LSPage(no: "WASH", en: "CLEAN PAPER", title: mode == .removeInk ? "旧卷去手写洗白" : "黑板/PPT 变白纸",
               subtitle: mode == .removeInk
                   ? "去红/蓝/铅笔手写迹 + 指尖白橡皮抹黑笔答案，3 秒出干净空白 A4 新卷。"
                   : "自动反色拉白底，把黑板/绿板粉笔字洗成省墨清晰的 A4 课堂笔记 PDF。",
               sideTop: "\(pages.count) 页", sideBottom: "OFFLINE", back: true) {

            // 模式切换
            HStack(spacing: DS.Spacing.sm) {
                ForEach(WashMode.allCases) { m in
                    let on = mode == m
                    Button(m.rawValue) {
                        DSHaptics.tap()
                        mode = m
                        reprocessCurrentIfNeeded()
                    }
                    .font(DS.Typography.bodyStrong)
                    .foregroundStyle(on ? Color.black : DS.Palette.text2)
                    .frame(maxWidth: .infinity, minHeight: 42)
                    .background(on ? DS.Palette.brass : DS.Palette.card)
                    .overlay(Rectangle().stroke(on ? DS.Palette.brass : DS.Palette.separator, lineWidth: 1))
                }
            }

            // 采图入口
            DSCard(padding: DS.Spacing.md) {
                HStack(spacing: DS.Spacing.sm) {
                    Button {
                        DSHaptics.tap()
                        showScanner = true
                    } label: {
                        Label("自动找边连拍", systemImage: "doc.viewfinder")
                            .frame(maxWidth: .infinity, minHeight: 46)
                    }
                    .buttonStyle(LSButtonStyle(kind: .primary))
                    .disabled(!DocumentScanner.isAvailable)

                    PhotosPicker(selection: $pickerItems, maxSelectionCount: 8, matching: .images) {
                        Label("相册选多页", systemImage: "photo.on.rectangle.angled")
                            .font(DS.Typography.bodyStrong)
                            .foregroundStyle(DS.Palette.text1)
                            .frame(maxWidth: .infinity, minHeight: 46)
                            .studyPanel(DS.Palette.card3)
                    }
                }
            }

            if pages.indices.contains(selectedIndex) {
                let item = pages[selectedIndex]

                // 多页缩略图切换
                if pages.count > 1 {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: DS.Spacing.sm) {
                            ForEach(Array(pages.enumerated()), id: \.element.id) { idx, pg in
                                Button {
                                    DSHaptics.tap()
                                    selectedIndex = idx
                                } label: {
                                    VStack(spacing: DS.Spacing.xxs) {
                                        Image(uiImage: pg.cleaned)
                                            .resizable()
                                            .scaledToFill()
                                            .frame(width: 56, height: 74)
                                            .clipped()
                                            .overlay(Rectangle().stroke(idx == selectedIndex ? DS.Palette.brass : DS.Palette.separator, lineWidth: idx == selectedIndex ? 2 : 1))
                                        Text("第 \(idx + 1) 页")
                                            .font(DS.Typography.tag)
                                            .foregroundStyle(idx == selectedIndex ? DS.Palette.brass : DS.Palette.text3)
                                    }
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }

                // 预览与指尖白橡皮擦（专门用于抹掉黑笔手写解答）
                DSCard(padding: DS.Spacing.control) {
                    VStack(alignment: .leading, spacing: DS.Spacing.control) {
                        HStack {
                            Text(eraserEnabled ? "白橡皮已开启：手指涂抹即可抹掉黑笔答案" : "洗白效果预览（第 \(selectedIndex + 1)/\(pages.count) 页）")
                                .font(DS.Typography.caption.weight(.semibold))
                                .foregroundStyle(eraserEnabled ? DS.Palette.brass : DS.Palette.text2)
                            Spacer()
                            if processing {
                                ProgressView().controlSize(.small)
                            }
                        }

                        GeometryReader { geo in
                            ZStack {
                                Image(uiImage: item.cleaned)
                                    .resizable()
                                    .scaledToFit()
                                    .frame(width: geo.size.width, height: geo.size.height)

                                Canvas { ctx, _ in
                                    let all = item.eraseStrokes + (activeStroke.isEmpty ? [] : [activeStroke])
                                    for stroke in all where stroke.count > 1 {
                                        var path = Path()
                                        path.move(to: stroke[0])
                                        for pt in stroke.dropFirst() { path.addLine(to: pt) }
                                        ctx.stroke(path, with: .color(.white), style: StrokeStyle(lineWidth: 20, lineCap: .round, lineJoin: .round))
                                    }
                                }
                                .allowsHitTesting(eraserEnabled)
                                .gesture(
                                    DragGesture(minimumDistance: 0)
                                        .onChanged { val in
                                            guard eraserEnabled else { return }
                                            activeStroke.append(val.location)
                                        }
                                        .onEnded { _ in
                                            guard eraserEnabled else { return }
                                            if activeStroke.count > 1 {
                                                pages[selectedIndex].eraseStrokes.append(activeStroke)
                                            }
                                            activeStroke = []
                                        }
                                )
                            }
                            .onAppear { canvasSize = geo.size }
                            .onChange(of: geo.size) { _, sz in canvasSize = sz }
                        }
                        .frame(height: 360)
                        .background(Color.white)
                        .overlay(Rectangle().stroke(DS.Palette.hairline, lineWidth: 1))

                        // 参数调节与橡皮擦
                        VStack(spacing: DS.Spacing.sm) {
                            if mode == .removeInk {
                                HStack {
                                    Text("去红/蓝彩笔强度")
                                        .font(DS.Typography.small)
                                        .foregroundStyle(DS.Palette.text3)
                                    Slider(value: $removeColorStrength, in: 0.2...0.95)
                                        .tint(DS.Palette.brass)
                                        .onChange(of: removeColorStrength) { _, _ in reprocessCurrentIfNeeded() }
                                }
                            }
                            HStack {
                                Text("纸底漂白与去阴影")
                                    .font(DS.Typography.small)
                                    .foregroundStyle(DS.Palette.text3)
                                Slider(value: $whitePaperThreshold, in: 0.4...0.92)
                                    .tint(DS.Palette.brass)
                                    .onChange(of: whitePaperThreshold) { _, _ in reprocessCurrentIfNeeded() }
                            }

                            HStack(spacing: DS.Spacing.sm) {
                                Button {
                                    DSHaptics.tap()
                                    eraserEnabled.toggle()
                                } label: {
                                    Label(eraserEnabled ? "完成涂抹" : "指尖白橡皮抹黑笔", systemImage: "eraser.fill")
                                        .font(DS.Typography.caption.weight(.semibold))
                                        .frame(maxWidth: .infinity, minHeight: 40)
                                }
                                .buttonStyle(LSButtonStyle(kind: eraserEnabled ? .primary : .ghost))

                                Button("撤一笔") {
                                    _ = pages[selectedIndex].eraseStrokes.popLast()
                                }
                                .font(DS.Typography.caption)
                                .frame(minHeight: 40)
                                .buttonStyle(LSButtonStyle(kind: .ghost))
                                .disabled(pages[selectedIndex].eraseStrokes.isEmpty)
                            }
                        }
                    }
                }

                if let exportedPDFURL {
                    ShareLink(item: exportedPDFURL) {
                        Label("分享 / 发打印店 A4 干净 PDF", systemImage: "paperplane.circle.fill")
                            .font(DS.Typography.bodyStrong)
                            .foregroundStyle(DS.Palette.success)
                            .frame(maxWidth: .infinity, minHeight: 46)
                            .background(DS.Palette.success.opacity(0.14))
                            .overlay(Rectangle().stroke(DS.Palette.success.opacity(0.5), lineWidth: 1))
                    }
                }
            } else {
                DSCard(padding: DS.Layout.gutter) {
                    VStack(alignment: .leading, spacing: DS.Spacing.sm) {
                        Text(mode == .removeInk ? "旧卷变空白新卷 · 3 步即得" : "黑板/PPT 变白纸黑字 · 3 步即得")
                            .font(DS.Typography.cardTitle)
                            .foregroundStyle(DS.Palette.text1)
                        Text(mode == .removeInk
                             ? "1. 拍下写满字的月考卷或作业页\n2. 自动洗掉红笔/蓝笔/铅笔字迹与阴影；黑笔手写区可用指尖白橡皮 2 秒抹净\n3. 一键导出 A4 PDF 打印重做（全程离线免费）"
                             : "1. 课间连拍歪斜反光的绿板/黑板或投影 PPT\n2. 自动反色去暗底，转成白纸清晰黑字省墨易读\n3. 多页一键拼成 A4 课堂笔记 PDF 归档或打印")
                            .font(DS.Typography.caption)
                            .foregroundStyle(DS.Palette.text3)
                            .lineSpacing(4)
                    }
                }
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            StickyBottomActionBar(
                primaryTitle: pages.isEmpty ? "开始连拍卷子 / 黑板" : "导出 \(pages.count) 页 A4 PDF 打印",
                primaryIcon: pages.isEmpty ? "camera.viewfinder" : "printer.fill",
                primaryAction: {
                    if pages.isEmpty {
                        showScanner = true
                    } else {
                        exportPDFAndPrint(directPrint: false)
                    }
                },
                secondaryTitle: pages.isEmpty ? nil : "直接 AirPrint",
                secondaryAction: pages.isEmpty ? nil : { exportPDFAndPrint(directPrint: true) }
            )
        }
        .sheet(isPresented: $showScanner) {
            DocumentScanner { imgs in
                appendRawImages(imgs)
            }
        }
        .onChange(of: pickerItems) { _, items in
            guard !items.isEmpty else { return }
            Task {
                var loaded: [UIImage] = []
                for item in items {
                    if let data = try? await item.loadTransferable(type: Data.self),
                       let img = UIImage(data: data) {
                        loaded.append(img)
                    }
                }
                pickerItems = []
                appendRawImages(loaded)
            }
        }
    }

    private func appendRawImages(_ imgs: [UIImage]) {
        guard !imgs.isEmpty else { return }
        processing = true
        let curMode = mode
        let colorStr = removeColorStrength
        let whiteTh = whitePaperThreshold
        Task.detached(priority: .userInitiated) {
            let processed: [WashPageItem] = imgs.map { raw in
                let out = Self.washImage(raw, mode: curMode, colorStrength: colorStr, whiteThreshold: whiteTh)
                return WashPageItem(original: raw, cleaned: out)
            }
            await MainActor.run {
                pages.append(contentsOf: processed)
                selectedIndex = max(0, pages.count - processed.count)
                processing = false
                GlobalToastCenter.shared.show("已完成 \(processed.count) 页洗白处理")
            }
        }
    }

    private func reprocessCurrentIfNeeded() {
        guard pages.indices.contains(selectedIndex) else { return }
        let idx = selectedIndex
        let raw = pages[idx].original
        let curMode = mode
        let colorStr = removeColorStrength
        let whiteTh = whitePaperThreshold
        processing = true
        Task.detached(priority: .userInitiated) {
            let out = Self.washImage(raw, mode: curMode, colorStrength: colorStr, whiteThreshold: whiteTh)
            await MainActor.run {
                if pages.indices.contains(idx) {
                    pages[idx].cleaned = out
                }
                processing = false
            }
        }
    }

    /// 端侧快速像素洗白管线：去红蓝彩笔迹 / 去铅笔浅灰阴影 / 黑板智能反色变白底黑字。
    private nonisolated static func washImage(_ input: UIImage,
                                              mode: WashMode,
                                              colorStrength: Double,
                                              whiteThreshold: Double) -> UIImage {
        let maxEdge: CGFloat = 1500
        let sz = input.size
        let scale = min(1.0, maxEdge / max(1, max(sz.width, sz.height)))
        let target = CGSize(width: max(1, floor(sz.width * scale)), height: max(1, floor(sz.height * scale)))

        let renderer = UIGraphicsImageRenderer(size: target)
        let normalized = renderer.image { _ in
            input.draw(in: CGRect(origin: .zero, size: target))
        }
        guard let cg = normalized.cgImage else { return normalized }

        if mode == .blackboard {
            let ci = CIImage(cgImage: cg)
            let inv = CIFilter.colorInvert()
            inv.inputImage = ci
            let mono = CIFilter.colorControls()
            mono.inputImage = inv.outputImage
            mono.saturation = 0.0
            mono.contrast = Float(1.35 + whiteThreshold * 0.55)
            mono.brightness = Float(0.08 + (whiteThreshold - 0.5) * 0.25)
            let ctx = CIContext()
            if let outCI = mono.outputImage, let outCG = ctx.createCGImage(outCI, from: outCI.extent) {
                return UIImage(cgImage: outCG)
            }
            return normalized
        }

        // 旧卷去红/蓝彩笔 + 漂白纸底（RGBA 逐像素快速过滤，1500px 耗时 ~120ms）
        let w = cg.width
        let h = cg.height
        var buf = [UInt8](repeating: 0, count: w * h * 4)
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: &buf,
            width: w,
            height: h,
            bitsPerComponent: 8,
            bytesPerRow: w * 4,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return normalized }
        ctx.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h))

        let chromaCutoff = Int(52.0 - colorStrength * 34.0) // 越强，彩色判定越敏感
        let whiteCut = Int(255.0 * whiteThreshold)

        for i in stride(from: 0, to: buf.count, by: 4) {
            let r = Int(buf[i])
            let g = Int(buf[i + 1])
            let b = Int(buf[i + 2])
            let mx = max(r, max(g, b))
            let mn = min(r, min(g, b))
            let chroma = mx - mn
            let luma = (r * 299 + g * 587 + b * 114) / 1000

            // 红/蓝/紫/绿彩色手写笔迹 OR 浅灰铅笔/纸底阴影 -> 直接洗成纯白
            if chroma > chromaCutoff || luma > whiteCut {
                buf[i] = 255
                buf[i + 1] = 255
                buf[i + 2] = 255
            } else {
                // 印刷黑色题干加深锐利对比
                let dark = max(0, min(255, Int(Double(luma) * 0.72)))
                let v = UInt8(dark)
                buf[i] = v
                buf[i + 1] = v
                buf[i + 2] = v
            }
            buf[i + 3] = 255
        }

        if let outCG = ctx.makeImage() {
            return UIImage(cgImage: outCG)
        }
        return normalized
    }

    private func compositePageWithEraser(_ item: WashPageItem) -> UIImage {
        guard !item.eraseStrokes.isEmpty else { return item.cleaned }
        let imgSize = item.cleaned.size
        let viewSize = canvasSize.width > 10 && canvasSize.height > 10 ? canvasSize : CGSize(width: 320, height: 440)
        // 计算 scaledToFit 在 view 中的实际绘制框
        let ratio = min(viewSize.width / max(1, imgSize.width), viewSize.height / max(1, imgSize.height))
        let fittedW = imgSize.width * ratio
        let fittedH = imgSize.height * ratio
        let offX = (viewSize.width - fittedW) * 0.5
        let offY = (viewSize.height - fittedH) * 0.5

        let renderer = UIGraphicsImageRenderer(size: imgSize)
        return renderer.image { ctx in
            item.cleaned.draw(in: CGRect(origin: .zero, size: imgSize))
            let cg = ctx.cgContext
            cg.setStrokeColor(UIColor.white.cgColor)
            cg.setLineCap(.round)
            cg.setLineJoin(.round)
            cg.setLineWidth(20.0 / max(0.05, ratio))
            for stroke in item.eraseStrokes where stroke.count > 1 {
                let mapped = stroke.map { pt in
                    CGPoint(x: (pt.x - offX) / max(0.05, ratio), y: (pt.y - offY) / max(0.05, ratio))
                }
                cg.beginPath()
                cg.move(to: mapped[0])
                for pt in mapped.dropFirst() { cg.addLine(to: pt) }
                cg.strokePath()
            }
        }
    }

    private func exportPDFAndPrint(directPrint: Bool) {
        let a4 = StudyPrintService.a4
        let renderer = UIGraphicsPDFRenderer(bounds: a4)
        let data = renderer.pdfData { ctx in
            for pg in pages {
                ctx.beginPage()
                UIColor.white.setFill()
                ctx.fill(a4)
                let finalImg = compositePageWithEraser(pg)
                let inset = a4.insetBy(dx: 18, dy: 18)
                let r = min(inset.width / max(1, finalImg.size.width), inset.height / max(1, finalImg.size.height))
                let dw = finalImg.size.width * r
                let dh = finalImg.size.height * r
                let rect = CGRect(x: inset.midX - dw / 2, y: inset.midY - dh / 2, width: dw, height: dh)
                finalImg.draw(in: rect)
            }
        }
        let name = mode == .removeInk ? "空白重做新卷" : "白底课堂笔记"
        guard let url = StudyPrintService.writeTemporary(data, title: name) else { return }
        exportedPDFURL = url
        if directPrint {
            StudyPrintService.print(url: url, jobName: name)
        } else {
            GlobalToastCenter.shared.show("A4 PDF 已生成（\(pages.count) 页），可分享或发打印店")
        }
    }
}
