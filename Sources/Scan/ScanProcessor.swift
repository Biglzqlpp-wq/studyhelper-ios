import CoreImage
import CoreImage.CIFilterBuiltins
import PDFKit
import UIKit
import Vision

/// 扫描件处理链：Vision 找纸边 → Core Image 透视校正 → 三档滤镜 → PDFKit 合 PDF。
/// 只用系统框架，不依赖第三方 SDK。
enum ScanProcessor {
    static let maxLongEdge: CGFloat = 2000
    static let thumbnailEdge: CGFloat = 480

    private static let context = CIContext(options: [.useSoftwareRenderer: false])

    // MARK: - 纸张四角

    /// 返回归一化四角（左上、右上、右下、左下），原点在图片左上；识别不到返回 nil。
    static func detectCorners(in image: UIImage) -> [CGPoint]? {
        // 找边不需要全分辨率，先降到 1600px，明显更快。
        let upright = downscaled(normalized(image), maxEdge: 1600)
        guard let cgImage = upright.cgImage else { return nil }

        let request = VNDetectRectanglesRequest()
        request.maximumObservations = 1
        request.minimumConfidence = 0.35
        request.minimumSize = 0.12
        request.quadratureTolerance = 35
        request.minimumAspectRatio = 0.1
        request.maximumAspectRatio = 1.0

        let handler = VNImageRequestHandler(cgImage: cgImage, orientation: .up, options: [:])
        guard (try? handler.perform([request])) != nil,
              let observation = request.results?.first else { return nil }

        return [observation.topLeft, observation.topRight,
                observation.bottomRight, observation.bottomLeft].map {
            CGPoint(x: $0.x, y: 1 - $0.y)
        }
    }

    // MARK: - 透视校正

    /// 按归一化四角裁切并拉正。CI 坐标原点在左下，这里统一做 y 翻转。
    static func correct(_ image: UIImage, corners: [CGPoint]) -> UIImage? {
        guard corners.count == 4 else { return nil }
        let upright = normalized(image)
        guard let source = CIImage(image: upright) else { return nil }
        let extent = source.extent
        guard extent.width > 1, extent.height > 1 else { return nil }

        let vectors = corners.map { point in
            CIVector(x: extent.minX + point.x * extent.width,
                     y: extent.minY + (1 - point.y) * extent.height)
        }

        guard let filter = CIFilter(name: "CIPerspectiveCorrection") else { return nil }
        filter.setValue(source, forKey: kCIInputImageKey)
        filter.setValue(vectors[0], forKey: "inputTopLeft")
        filter.setValue(vectors[1], forKey: "inputTopRight")
        filter.setValue(vectors[2], forKey: "inputBottomRight")
        filter.setValue(vectors[3], forKey: "inputBottomLeft")

        guard let output = filter.outputImage else { return nil }
        let rect = output.extent.integral
        guard rect.width > 16, rect.height > 16,
              let cgImage = context.createCGImage(output, from: rect) else { return nil }
        return downscaled(UIImage(cgImage: cgImage, scale: 1, orientation: .up))
    }

    // MARK: - 效果

    static func render(_ image: UIImage, filter: ScanFilter, rotation: Int) -> UIImage {
        let filtered: UIImage
        switch filter {
        case .original:
            filtered = image
        case .enhanced:
            filtered = enhanced(image) ?? image
        case .mono:
            filtered = mono(image) ?? image
        }
        return rotated(filtered, degrees: rotation)
    }

    static func thumbnail(_ image: UIImage, filter: ScanFilter, rotation: Int) -> UIImage {
        downscaled(render(image, filter: filter, rotation: rotation), maxEdge: thumbnailEdge)
    }

    /// 去阴影 + 提对比：先把暗部抬起来，再统一加对比。
    private static func enhanced(_ image: UIImage) -> UIImage? {
        guard let source = CIImage(image: image) else { return nil }

        let shadow = CIFilter.highlightShadowAdjust()
        shadow.inputImage = source
        shadow.shadowAmount = 0.85
        shadow.highlightAmount = 0.9
        shadow.radius = 6

        let controls = CIFilter.colorControls()
        controls.inputImage = shadow.outputImage ?? source
        controls.brightness = 0.03
        controls.contrast = 1.16
        controls.saturation = 1.04
        return rasterize(controls.outputImage)
    }

    /// 黑白二值：先转灰度提对比，再走 CIColorThreshold；
    /// 系统没有该滤镜时回退为高对比灰度，保证仍然可用。
    private static func mono(_ image: UIImage) -> UIImage? {
        guard let source = CIImage(image: image) else { return nil }

        let gray = CIFilter.colorControls()
        gray.inputImage = source
        gray.brightness = 0.05
        gray.contrast = 1.2
        gray.saturation = 0
        guard let grayImage = gray.outputImage else { return nil }

        if let threshold = CIFilter(name: "CIColorThreshold") {
            threshold.setValue(grayImage, forKey: kCIInputImageKey)
            threshold.setValue(0.52, forKey: "inputThreshold")
            if let output = threshold.outputImage, let result = rasterize(output) {
                return result
            }
        }
        return rasterize(grayImage)
    }

    private static func rasterize(_ image: CIImage?) -> UIImage? {
        guard let image else { return nil }
        let rect = image.extent.integral
        guard rect.width > 0, rect.height > 0,
              let cgImage = context.createCGImage(image, from: rect) else { return nil }
        return UIImage(cgImage: cgImage, scale: 1, orientation: .up)
    }

    // MARK: - 缩放 / 旋转

    /// 把相机/相册带来的方向烤进像素，后续 Vision 与 CI 都按 .up 处理。
    static func normalized(_ image: UIImage) -> UIImage {
        guard image.imageOrientation != .up else { return image }
        let format = UIGraphicsImageRendererFormat.default()
        format.scale = 1
        return UIGraphicsImageRenderer(size: image.size, format: format).image { _ in
            image.draw(in: CGRect(origin: .zero, size: image.size))
        }
    }

    static func downscaled(_ image: UIImage, maxEdge: CGFloat = maxLongEdge) -> UIImage {
        let size = image.size
        let longEdge = max(size.width, size.height)
        guard longEdge > maxEdge, longEdge > 0 else { return image }

        let ratio = maxEdge / longEdge
        let target = CGSize(width: (size.width * ratio).rounded(),
                            height: (size.height * ratio).rounded())
        let format = UIGraphicsImageRendererFormat.default()
        format.scale = 1
        return UIGraphicsImageRenderer(size: target, format: format).image { _ in
            image.draw(in: CGRect(origin: .zero, size: target))
        }
    }

    static func rotated(_ image: UIImage, degrees: Int) -> UIImage {
        let normalizedDegrees = ((degrees % 360) + 360) % 360
        guard normalizedDegrees != 0 else { return image }

        let radians = CGFloat(normalizedDegrees) * .pi / 180
        let size = image.size
        let swaps = normalizedDegrees == 90 || normalizedDegrees == 270
        let canvas = swaps ? CGSize(width: size.height, height: size.width) : size

        let format = UIGraphicsImageRendererFormat.default()
        format.scale = 1
        return UIGraphicsImageRenderer(size: canvas, format: format).image { context in
            let cg = context.cgContext
            cg.translateBy(x: canvas.width / 2, y: canvas.height / 2)
            cg.rotate(by: radians)
            image.draw(in: CGRect(x: -size.width / 2,
                                  y: -size.height / 2,
                                  width: size.width,
                                  height: size.height))
        }
    }

    // MARK: - 导出

    /// 每页先按 A4 排版渲染成单页 PDF，再用 PDFKit 合并，保证 PDF 是标准 A4 尺寸。
    static func pdfData(from images: [UIImage], title: String) -> Data? {
        guard !images.isEmpty else { return nil }
        let document = PDFDocument()
        let pageSize = CGSize(width: 595.2, height: 841.8)

        for image in images {
            autoreleasepool {
                let renderer = UIGraphicsPDFRenderer(bounds: CGRect(origin: .zero, size: pageSize))
                let pageData = renderer.pdfData { context in
                    context.beginPage()
                    context.cgContext.setFillColor(UIColor.white.cgColor)
                    context.cgContext.fill(CGRect(origin: .zero, size: pageSize))
                    image.draw(in: aspectFitRect(image.size,
                                                 in: CGRect(origin: .zero, size: pageSize)))
                }
                if let single = PDFDocument(data: pageData),
                   let page = single.page(at: 0) {
                    document.insert(page, at: document.pageCount)
                }
            }
        }

        guard document.pageCount > 0 else { return nil }
        document.documentAttributes = [
            PDFDocumentAttribute.titleAttribute: title,
            PDFDocumentAttribute.creatorAttribute: "StudyHelper"
        ]
        return document.dataRepresentation()
    }

    private static func aspectFitRect(_ imageSize: CGSize, in bounds: CGRect) -> CGRect {
        let inset: CGFloat = 18
        let available = bounds.insetBy(dx: inset, dy: inset)
        guard imageSize.width > 0, imageSize.height > 0 else { return available }
        let scale = min(available.width / imageSize.width,
                        available.height / imageSize.height)
        let size = CGSize(width: imageSize.width * scale,
                          height: imageSize.height * scale)
        return CGRect(x: available.midX - size.width / 2,
                      y: available.midY - size.height / 2,
                      width: size.width,
                      height: size.height)
    }

    static func writeTemporaryPDF(_ data: Data, name: String) throws -> URL {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("ScanExports", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let url = directory.appendingPathComponent(name)
        if FileManager.default.fileExists(atPath: url.path) {
            try FileManager.default.removeItem(at: url)
        }
        try data.write(to: url, options: .atomic)
        return url
    }

    static func writeTemporaryImages(_ images: [UIImage], prefix: String) throws -> [URL] {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("ScanExports/\(prefix)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)

        var urls: [URL] = []
        for (index, image) in images.enumerated() {
            guard let data = image.jpegData(compressionQuality: 0.92) else { continue }
            let url = directory.appendingPathComponent(String(format: "scan-%02d.jpg", index + 1))
            try data.write(to: url, options: .atomic)
            urls.append(url)
        }
        return urls
    }
}
