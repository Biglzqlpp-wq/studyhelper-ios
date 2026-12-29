import CoreImage
import CoreImage.CIFilterBuiltins
import SwiftUI
import UIKit
import Vision
import VisionKit

// MARK: - #8 指尖辅助线 / 受力分析涂鸦层（独立透明层保存，绝不破坏原图留档）

struct SketchStroke: Identifiable {
    let id = UUID()
    var color: Color
    var lineWidth: CGFloat
    var points: [CGPoint]
}

struct SketchAnnotationSheet: View {
    @Environment(\.dismiss) private var dismiss

    let baseImage: UIImage
    let initialOverlay: UIImage?
    let onSaveOverlay: (UIImage) -> Void

    @State private var strokes: [SketchStroke] = []
    @State private var activeStroke: SketchStroke?
    @State private var selectedColor: Color = Color(hex: 0xFF3B52)
    @State private var lineWidth: CGFloat = 3.0
    @State private var canvasSize: CGSize = CGSize(width: 320, height: 420)

    private let palette: [(String, Color)] = [
        ("红笔", Color(hex: 0xFF3B52)),
        ("蓝笔", Color(hex: 0x4EA3FF)),
        ("荧光黄", Color(hex: 0xF5D042)),
        ("绿笔", Color(hex: 0x56D492))
    ]

    var body: some View {
        NavigationStack {
            VStack(spacing: DS.Spacing.md) {
                Text("手指直接在错题原图上画辅助线、圈审题陷阱；保存为独立透明批注层，绝不改动原图。")
                    .font(DS.Typography.caption)
                    .foregroundStyle(DS.Palette.text3)
                    .padding(.horizontal, DS.Layout.gutter)

                GeometryReader { geo in
                    ZStack {
                        Image(uiImage: baseImage)
                            .resizable()
                            .scaledToFit()
                            .frame(width: geo.size.width, height: geo.size.height)

                        if let initialOverlay {
                            Image(uiImage: initialOverlay)
                                .resizable()
                                .scaledToFit()
                                .frame(width: geo.size.width, height: geo.size.height)
                        }

                        Canvas { ctx, _ in
                            for stroke in strokes + (activeStroke.map { [$0] } ?? []) {
                                guard stroke.points.count > 1 else { continue }
                                var path = Path()
                                path.move(to: stroke.points[0])
                                for pt in stroke.points.dropFirst() {
                                    path.addLine(to: pt)
                                }
                                ctx.stroke(
                                    path,
                                    with: .color(stroke.color),
                                    style: StrokeStyle(lineWidth: stroke.lineWidth, lineCap: .round, lineJoin: .round)
                                )
                            }
                        }
                        .gesture(
                            DragGesture(minimumDistance: 0)
                                .onChanged { val in
                                    if activeStroke == nil {
                                        activeStroke = SketchStroke(color: selectedColor, lineWidth: lineWidth, points: [val.location])
                                    } else {
                                        activeStroke?.points.append(val.location)
                                    }
                                }
                                .onEnded { _ in
                                    if let finished = activeStroke {
                                        strokes.append(finished)
                                    }
                                    activeStroke = nil
                                }
                        )
                    }
                    .onAppear { canvasSize = geo.size }
                    .onChange(of: geo.size) { _, newSize in canvasSize = newSize }
                }
                .background(Color.black)
                .overlay(Rectangle().stroke(DS.Palette.hairline, lineWidth: 1))
                .padding(.horizontal, DS.Spacing.md)

                HStack(spacing: DS.Spacing.control) {
                    ForEach(palette, id: \.0) { name, color in
                        Button {
                            DSHaptics.tap()
                            selectedColor = color
                        } label: {
                            HStack(spacing: DS.Spacing.xs) {
                                Circle().fill(color).frame(width: 12, height: 12)
                                Text(name).font(DS.Typography.small)
                            }
                            .foregroundStyle(DS.Palette.text1)
                            .padding(.horizontal, DS.Spacing.control)
                            .padding(.vertical, DS.Spacing.tight)
                            .background(selectedColor == color ? color.opacity(0.22) : DS.Palette.card3)
                            .overlay(Rectangle().stroke(selectedColor == color ? color : DS.Palette.separator, lineWidth: 1))
                        }
                        .buttonStyle(.plain)
                    }
                    Spacer()
                    Button("撤一步") {
                        _ = strokes.popLast()
                    }
                    .font(DS.Typography.caption)
                    .foregroundStyle(DS.Palette.brass)
                    .disabled(strokes.isEmpty)
                }
                .padding(.horizontal, DS.Layout.gutter)
            }
            .padding(.top, DS.Spacing.control)
            .background(DS.Palette.canvas)
            .safeAreaInset(edge: .bottom, spacing: 0) {
                StickyBottomActionBar(
                    primaryTitle: "保存独立批注层",
                    primaryIcon: "pencil.tip",
                    primaryAction: {
                        let rendered = renderTransparentOverlay()
                        onSaveOverlay(rendered)
                        dismiss()
                    },
                    secondaryTitle: "清空",
                    secondaryAction: { strokes.removeAll() }
                )
            }
            .navigationTitle("指尖辅助线批注")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("取消") { dismiss() }
                }
            }
        }
        .studyToneColorScheme()
    }

    private func renderTransparentOverlay() -> UIImage {
        let size = canvasSize.width > 10 && canvasSize.height > 10 ? canvasSize : CGSize(width: 640, height: 840)
        let format = UIGraphicsImageRendererFormat()
        format.opaque = false
        format.scale = 2.0
        let renderer = UIGraphicsImageRenderer(size: size, format: format)
        return renderer.image { ctx in
            if let initialOverlay {
                initialOverlay.draw(in: CGRect(origin: .zero, size: size))
            }
            let cg = ctx.cgContext
            cg.setLineCap(.round)
            cg.setLineJoin(.round)
            for stroke in strokes {
                guard stroke.points.count > 1 else { continue }
                cg.setStrokeColor(UIColor(stroke.color).cgColor)
                cg.setLineWidth(stroke.lineWidth)
                cg.beginPath()
                cg.move(to: stroke.points[0])
                for pt in stroke.points.dropFirst() {
                    cg.addLine(to: pt)
                }
                cg.strokePath()
            }
        }
    }
}

// MARK: - #10 红膜遮盖抽背视图（一键隐藏红笔/答案区，点按掀开核对）

struct RedFilmRecallView: View {
    let image: UIImage?
    let stemText: String
    let answerText: String

    @State private var redFilmOn = true
    @State private var revealAnswer = false

    var body: some View {
        DSCard(padding: DS.Spacing.md) {
            VStack(alignment: .leading, spacing: DS.Spacing.control) {
                HStack {
                    Text("RED FILM · 红膜遮盖独立回忆")
                        .font(DS.Typography.label)
                        .foregroundStyle(DS.Palette.accent)
                    Spacer()
                    Toggle("红膜", isOn: $redFilmOn)
                        .labelsHidden()
                        .tint(DS.Palette.accent)
                }

                if let image {
                    ZStack {
                        Image(uiImage: image)
                            .resizable()
                            .scaledToFit()
                            .frame(maxHeight: 220)
                            .colorMultiply(redFilmOn ? Color(red: 1.0, green: 0.28, blue: 0.28) : Color.white)
                            .contrast(redFilmOn ? 1.25 : 1.0)
                        if redFilmOn {
                            VStack {
                                Spacer()
                                Text("红膜已开启：红笔订正区域视觉隐身，先独立默想解法")
                                    .font(DS.Typography.tag)
                                    .foregroundStyle(Color.white)
                                    .padding(.horizontal, DS.Spacing.sm)
                                    .padding(.vertical, DS.Spacing.xs)
                                    .background(Color.black.opacity(0.68))
                                    .padding(DS.Spacing.tight)
                            }
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .background(Color.black)
                }

                if !stemText.isEmpty {
                    Text(stemText)
                        .font(DS.Typography.reading)
                        .foregroundStyle(DS.Palette.text1)
                }

                Button {
                    DSHaptics.tap()
                    withAnimation(.easeInOut(duration: 0.2)) {
                        revealAnswer.toggle()
                    }
                } label: {
                    VStack(alignment: .leading, spacing: DS.Spacing.tight) {
                        HStack {
                            Image(systemName: revealAnswer ? "eye.fill" : "eye.slash.fill")
                                .foregroundStyle(DS.Palette.brass)
                            Text(revealAnswer ? "参考答案与解析（点此重新遮盖）" : "答案遮罩中 · 先在脑中走完过程，点击掀开核对")
                                .font(DS.Typography.caption.weight(.semibold))
                                .foregroundStyle(DS.Palette.text1)
                            Spacer()
                        }
                        if revealAnswer {
                            Text(answerText.isEmpty ? "暂无文字解析，请对照原卷订正区。" : answerText)
                                .font(DS.Typography.body)
                                .foregroundStyle(DS.Palette.text2)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                    .padding(DS.Spacing.md)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(revealAnswer ? DS.Palette.card3 : DS.Palette.accentSoft)
                    .overlay(Rectangle().stroke(revealAnswer ? DS.Palette.hairline : DS.Palette.accent.opacity(0.55), lineWidth: 1))
                }
                .buttonStyle(.plain)
            }
        }
    }
}

// MARK: - #21 我的手写解 ↔ 标准步骤左右滑动对比镜

struct SolutionCompareSliderView: View {
    let myAttemptImage: UIImage
    let standardText: String

    @State private var splitRatio: CGFloat = 0.52

    var body: some View {
        DSCard(padding: DS.Spacing.md) {
            VStack(alignment: .leading, spacing: DS.Spacing.sm) {
                LSCardHeader(kicker: "COMPARE MIRROR · 手写过程 ↔ 标准步骤对比镜", tag: "\(Int(splitRatio * 100))%")
                GeometryReader { geo in
                    let cutX = max(32, min(geo.size.width - 32, geo.size.width * splitRatio))
                    ZStack(alignment: .leading) {
                        // 右侧底层：标准步骤文字卡
                        ScrollView {
                            VStack(alignment: .leading, spacing: DS.Spacing.tight) {
                                Text("标准解答 / 得分点")
                                    .font(DS.Typography.tag)
                                    .foregroundStyle(DS.Palette.success)
                                Text(standardText.isEmpty ? "请先在右侧编辑标准解答要点，或拍照对比原解析。" : standardText)
                                    .font(DS.Typography.body)
                                    .foregroundStyle(DS.Palette.text1)
                            }
                            .padding(DS.Spacing.md)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .frame(width: geo.size.width, height: geo.size.height)
                        .background(DS.Palette.canvas)

                        // 左侧裁切层：我的手写解答图
                        Image(uiImage: myAttemptImage)
                            .resizable()
                            .scaledToFit()
                            .frame(width: geo.size.width, height: geo.size.height)
                            .background(Color.black)
                            .mask(
                                HStack(spacing: 0) {
                                    Rectangle().frame(width: cutX)
                                    Spacer(minLength: 0)
                                }
                            )

                        // 可拖拽中轴分隔条
                        Rectangle()
                            .fill(DS.Palette.brass)
                            .frame(width: 2.5, height: geo.size.height)
                            .offset(x: cutX - 1.25)

                        Circle()
                            .fill(DS.Palette.brass)
                            .frame(width: 28, height: 28)
                            .overlay(
                                Image(systemName: "arrow.left.and.right")
                                    .font(DS.Typography.micro.weight(.bold))
                                    .foregroundStyle(Color.black)
                            )
                            .offset(x: cutX - 14)
                    }
                    .contentShape(Rectangle())
                    .gesture(
                        DragGesture(minimumDistance: 0)
                            .onChanged { val in
                                splitRatio = max(0.12, min(0.88, val.location.x / max(1, geo.size.width)))
                            }
                    )
                }
                .frame(height: 240)
                .overlay(Rectangle().stroke(DS.Palette.hairline, lineWidth: 1))

                Text("左右拖动金色中轴：左侧是你的手写过程，右侧是标准得分点，一眼锁定失误步骤。")
                    .font(DS.Typography.small)
                    .foregroundStyle(DS.Palette.text3)
            }
        }
    }
}

// MARK: - #18 Live Text 实况文本划词/划单题（苹果相册同款端侧引擎，0 权限）

struct LiveTextCaptureSheet: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var store: LocalStore

    let image: UIImage
    let onPickedSnippet: (String) -> Void

    @State private var fallbackText: String = ""
    @State private var manualSelection: String = ""
    @State private var scanning = false

    var body: some View {
        NavigationStack {
            VStack(spacing: DS.Spacing.md) {
                Text("像在苹果相册一样，长按照片里的任意生词或单道题干复制，再用下方免弹窗粘贴按钮一键收进复盘或闪电收件箱。")
                    .font(DS.Typography.caption)
                    .foregroundStyle(DS.Palette.text3)
                    .padding(.horizontal, DS.Layout.gutter)

                LiveTextImageView(image: image)
                    .frame(maxHeight: 320)
                    .background(Color.black)
                    .overlay(Rectangle().stroke(DS.Palette.hairline, lineWidth: 1))
                    .padding(.horizontal, DS.Spacing.md)

                VStack(alignment: .leading, spacing: DS.Spacing.sm) {
                    HStack {
                        Text("已划选片段")
                            .font(DS.Typography.label)
                            .foregroundStyle(DS.Palette.brass)
                        Spacer()
                        PasteButton(payloadType: String.self) { items in
                            if let first = items.first {
                                manualSelection = first.trimmingCharacters(in: .whitespacesAndNewlines)
                            }
                        }
                        .tint(DS.Palette.brass)
                    }

                    TextEditor(text: $manualSelection)
                        .font(DS.Typography.body)
                        .frame(height: 92)
                        .scrollContentBackground(.hidden)
                        .padding(DS.Spacing.sm)
                        .studyPanel(DS.Palette.card,radius:DS.Layout.tile)

                    HStack(spacing: DS.Spacing.sm) {
                        Button(scanning ? "识别中…" : "按题号智能提取全文") {
                            extractByQuestionBlocks()
                        }
                        .frame(maxWidth: .infinity, minHeight: 42)
                        .buttonStyle(LSButtonStyle(kind: .ghost))
                        .disabled(scanning)

                        Button("存入闪电收件箱") {
                            let clean = manualSelection.trimmingCharacters(in: .whitespacesAndNewlines)
                            guard !clean.isEmpty else { return }
                            InboxStore.add(text: clean, source: "livetext", store: store)
                            GlobalToastCenter.shared.show("已将划选片段存入闪电收件箱")
                        }
                        .frame(maxWidth: .infinity, minHeight: 42)
                        .buttonStyle(LSButtonStyle(kind: .ghost))
                        .disabled(manualSelection.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                }
                .padding(.horizontal, DS.Layout.gutter)

                Spacer(minLength: 0)
            }
            .padding(.top, DS.Spacing.control)
            .background(DS.Palette.canvas)
            .safeAreaInset(edge: .bottom, spacing: 0) {
                StickyBottomActionBar(
                    primaryTitle: "带回当前复盘题目",
                    primaryIcon: "checkmark",
                    primaryDisabled: manualSelection.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                    primaryAction: {
                        onPickedSnippet(manualSelection.trimmingCharacters(in: .whitespacesAndNewlines))
                        dismiss()
                    },
                    secondaryTitle: "关闭",
                    secondaryAction: { dismiss() }
                )
            }
            .navigationTitle("Live Text 实况划词")
            .navigationBarTitleDisplayMode(.inline)
        }
        .studyToneColorScheme()
    }

    /// 端侧 Apple Vision 按行坐标提取，遇到题号（1./2./(1)）自动分块换行，0 Token。
    private func extractByQuestionBlocks() {
        guard let cg = image.cgImage else { return }
        scanning = true
        Task.detached(priority: .userInitiated) {
            let req = VNRecognizeTextRequest()
            req.recognitionLevel = .accurate
            req.recognitionLanguages = ["zh-Hans", "en-US"]
            req.usesLanguageCorrection = true
            let handler = VNImageRequestHandler(cgImage: cg, options: [:])
            try? handler.perform([req])
            let observations = req.results ?? []
            let sorted = observations.sorted { $0.boundingBox.midY > $1.boundingBox.midY }
            var blocks: [String] = []
            for obs in sorted {
                guard let line = obs.topCandidates(1).first?.string.trimmingCharacters(in: .whitespacesAndNewlines),
                      !line.isEmpty else { continue }
                let startsNewQ = line.range(of: "^([0-9]{1,2}[\\.、\\)]|（[0-9]{1,2}）|\\([0-9]{1,2}\\))", options: .regularExpression) != nil
                if startsNewQ && !blocks.isEmpty {
                    blocks.append("\n" + line)
                } else {
                    blocks.append(line)
                }
            }
            let joined = blocks.joined(separator: "\n").replacingOccurrences(of: "\n\n\n", with: "\n\n")
            await MainActor.run {
                manualSelection = joined
                scanning = false
            }
        }
    }
}

private struct LiveTextImageView: UIViewRepresentable {
    let image: UIImage

    func makeUIView(context: Context) -> UIImageView {
        let iv = UIImageView(image: image)
        iv.contentMode = .scaleAspectFit
        iv.isUserInteractionEnabled = true
        if ImageAnalyzer.isSupported {
            let interaction = ImageAnalysisInteraction()
            interaction.preferredInteractionTypes = [.textSelection]
            iv.addInteraction(interaction)
            context.coordinator.interaction = interaction
            context.coordinator.analyze(image: image)
        }
        return iv
    }

    func updateUIView(_ uiView: UIImageView, context: Context) {
        uiView.image = image
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    final class Coordinator {
        var interaction: ImageAnalysisInteraction?
        private let analyzer = ImageAnalyzer()

        func analyze(image: UIImage) {
            Task { @MainActor in
                let cfg = ImageAnalyzer.Configuration([.text])
                if let analysis = try? await analyzer.analyze(image, configuration: cfg) {
                    interaction?.analysis = analysis
                }
            }
        }
    }
}
