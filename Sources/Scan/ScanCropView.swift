import SwiftUI

/// 拍完一张后的四角修正页：拖动四个圆点贴合纸张边缘，确认后做透视校正。
struct ScanCropView: View {
    let image: UIImage
    var onCancel: () -> Void
    var onConfirm: (UIImage) -> Void

    @State private var corners: [CGPoint] = [
        CGPoint(x: 0.06, y: 0.06),
        CGPoint(x: 0.94, y: 0.06),
        CGPoint(x: 0.94, y: 0.94),
        CGPoint(x: 0.06, y: 0.94)
    ]
    @State private var detected = false
    @State private var busy = false
    @State private var errorText: String?

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            VStack(spacing: 0) {
                header
                    .padding(.horizontal, DS.Layout.gutter)
                    .padding(.top, DS.Spacing.control)

                GeometryReader { geo in
                    canvas(size: geo.size)
                }

                footer
                    .padding(.horizontal, DS.Layout.gutter)
                    .padding(.bottom, DS.Spacing.control)
            }

            if busy {
                Color.black.opacity(0.55).ignoresSafeArea()
                VStack(spacing: DS.Spacing.control) {
                    ProgressView().tint(.white)
                    Text("正在透视校正…")
                        .font(DS.Typography.small)
                        .foregroundStyle(DS.Palette.text2)
                }
            }
        }
        .preferredColorScheme(.dark)
        .onAppear(perform: startDetection)
    }

    private var header: some View {
        ZStack {
            VStack(spacing: DS.Spacing.xxs) {
                Text("调整四角")
                    .font(DS.Typography.cardTitle)
                    .foregroundStyle(DS.Palette.text1)
                Text(detected ? "已自动找边，可拖动圆点微调" : "未识别到纸张，请手动拖四个角")
                    .font(DS.Typography.small)
                    .foregroundStyle(DS.Palette.text4)
            }
            HStack {
                Button {
                    onCancel()
                } label: {
                    HStack(spacing: DS.Spacing.xs) {
                        Image(systemName: "arrow.counterclockwise")
                            .font(DS.Typography.micro.weight(.bold))
                        Text("重拍")
                            .font(DS.Typography.label)
                    }
                    .foregroundStyle(DS.Palette.text3)
                    .padding(.vertical, DS.Spacing.tight)
                }
                .buttonStyle(.plain)
                Spacer()
            }
        }
        .padding(.bottom, DS.Spacing.sm)
    }

    private func canvas(size: CGSize) -> some View {
        let rect = fittedRect(in: size)
        return ZStack {
            Image(uiImage: image)
                .resizable()
                .scaledToFit()
                .frame(width: size.width, height: size.height)

            ScanDimShape(rect: rect, points: corners)
                .fill(Color.black.opacity(0.55), style: FillStyle(eoFill: true))

            ScanQuadShape(rect: rect, points: corners)
                .stroke(DS.Palette.accentBright, lineWidth: 1.5)

            ForEach(0..<4, id: \.self) { index in
                handle(index: index, rect: rect)
            }
        }
        .coordinateSpace(name: "scanCropCanvas")
    }

    private func handle(index: Int, rect: CGRect) -> some View {
        let point = corners[index]
        return Circle()
            .fill(DS.Palette.accentBright)
            .overlay(Circle().stroke(.white, lineWidth: 2))
            .frame(width: 26, height: 26)
            .position(x: rect.minX + point.x * rect.width,
                      y: rect.minY + point.y * rect.height)
            .gesture(
                DragGesture(minimumDistance: 0, coordinateSpace: .named("scanCropCanvas"))
                    .onChanged { value in
                        guard rect.width > 1, rect.height > 1 else { return }
                        let nx = min(max((value.location.x - rect.minX) / rect.width, 0.01), 0.99)
                        let ny = min(max((value.location.y - rect.minY) / rect.height, 0.01), 0.99)
                        corners[index] = CGPoint(x: nx, y: ny)
                    }
            )
    }

    private var footer: some View {
        VStack(spacing: DS.Spacing.control) {
            if let errorText {
                Text(errorText)
                    .font(DS.Typography.small)
                    .foregroundStyle(DS.Palette.danger)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }

            HStack(spacing: DS.Spacing.control) {
                Button {
                    onCancel()
                } label: {
                    Text("重拍")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(LSButtonStyle(kind: .ghost))

                Button {
                    confirm()
                } label: {
                    Text(busy ? "校正中…" : "使用这张")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(LSButtonStyle())
                .disabled(busy)
            }

            Text("确认后立即做透视校正，回到相机可继续拍下一页。")
                .font(DS.Typography.small)
                .foregroundStyle(DS.Palette.text5)
        }
        .padding(.top, DS.Spacing.control)
    }

    private func fittedRect(in size: CGSize) -> CGRect {
        guard image.size.width > 0, image.size.height > 0,
              size.width > 0, size.height > 0 else {
            return CGRect(origin: .zero, size: size)
        }
        let scale = min(size.width / image.size.width, size.height / image.size.height)
        let width = image.size.width * scale
        let height = image.size.height * scale
        return CGRect(x: (size.width - width) / 2,
                      y: (size.height - height) / 2,
                      width: width,
                      height: height)
    }

    private func startDetection() {
        guard !detected else { return }
        let source = image
        DispatchQueue.global(qos: .userInitiated).async {
            let result = ScanProcessor.detectCorners(in: source)
            DispatchQueue.main.async {
                guard let result, result.count == 4 else { return }
                corners = result
                detected = true
            }
        }
    }

    private func confirm() {
        guard !busy else { return }
        guard isConvex(corners) else {
            errorText = "四个角顺序或位置异常，请拖动圆点重新贴合纸张四角。"
            return
        }
        errorText = nil
        busy = true

        let source = image
        let points = corners
        DispatchQueue.global(qos: .userInitiated).async {
            let corrected = ScanProcessor.correct(source, corners: points)
            DispatchQueue.main.async {
                busy = false
                if let corrected {
                    onConfirm(corrected)
                } else {
                    errorText = "透视校正失败，请调整四角后重试。"
                }
            }
        }
    }

    /// 四角必须构成一个不交叉的凸四边形，避免拖出蝴蝶结后裁出黑图。
    private func isConvex(_ points: [CGPoint]) -> Bool {
        guard points.count == 4 else { return false }
        var signs: [CGFloat] = []
        for index in 0..<4 {
            let a = points[index]
            let b = points[(index + 1) % 4]
            let c = points[(index + 2) % 4]
            let cross = (b.x - a.x) * (c.y - b.y) - (b.y - a.y) * (c.x - b.x)
            signs.append(cross)
        }
        let hasPositive = signs.contains { $0 > 0.0001 }
        let hasNegative = signs.contains { $0 < -0.0001 }
        return !(hasPositive && hasNegative)
    }
}

private struct ScanQuadShape: Shape {
    var rect: CGRect
    var points: [CGPoint]

    func path(in _: CGRect) -> Path {
        var path = Path()
        guard points.count == 4 else { return path }
        let mapped = points.map {
            CGPoint(x: rect.minX + $0.x * rect.width,
                    y: rect.minY + $0.y * rect.height)
        }
        path.move(to: mapped[0])
        for point in mapped.dropFirst() {
            path.addLine(to: point)
        }
        path.closeSubpath()
        return path
    }
}

/// 外框整块压暗 + 中间四边形挖空（even-odd）。
private struct ScanDimShape: Shape {
    var rect: CGRect
    var points: [CGPoint]

    func path(in _: CGRect) -> Path {
        var path = Path(CGRect(x: rect.minX - 4000,
                               y: rect.minY - 4000,
                               width: rect.width + 8000,
                               height: rect.height + 8000))
        guard points.count == 4 else { return path }
        let mapped = points.map {
            CGPoint(x: rect.minX + $0.x * rect.width,
                    y: rect.minY + $0.y * rect.height)
        }
        path.move(to: mapped[0])
        for point in mapped.dropFirst() {
            path.addLine(to: point)
        }
        path.closeSubpath()
        return path
    }
}
