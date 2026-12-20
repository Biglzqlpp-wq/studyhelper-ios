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

    /// 去手写等重活放串行队列，避免连拍多页时同时抢占 CPU。
    private static let workQueue = DispatchQueue(label: "scan.process", qos: .userInitiated)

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

    /// 渲染成品：白底 / 柔和 / 黑白三档统一走文档化渲染，输出都是干净纸面。
    static func render(_ image: UIImage, filter: ScanFilter, rotation: Int) -> UIImage {
        let rendered = ScanDocumentRenderer.renderDocument(image,
                                                           filter: filter,
                                                           maxEdge: maxLongEdge) ?? image
        return rotated(rendered, degrees: rotation)
    }

    static func thumbnail(_ image: UIImage, filter: ScanFilter, rotation: Int) -> UIImage {
        let rendered = ScanDocumentRenderer.renderDocument(image,
                                                           filter: filter,
                                                           maxEdge: thumbnailEdge) ?? image
        return rotated(rendered, degrees: rotation)
    }

    /// 后台去手写：返回带彩色的底图，结果回主线程。
    static func prepareHandwriting(_ image: UIImage, completion: @escaping (UIImage?) -> Void) {
        workQueue.async {
            let result = ScanDocumentRenderer.removeHandwriting(image, maxEdge: maxLongEdge)
            DispatchQueue.main.async { completion(result) }
        }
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

    enum ExportError: LocalizedError {
        case page(Int)
        case count(Int)
        var errorDescription: String? {
            switch self {
            case .page(let n): return "第 \(n) 页无法生成，请检查该页或重拍。原稿已保留。"
            case .count(let n): return "未生成完整的 \(n) 页文档，请预览选中页后重试。"
            }
        }
    }

    /// Render and release one processed image at a time. Never share a partial document.
    static func pdfData(pages: [ScannedPage], title: String, numbered: Bool) throws -> Data {
        guard !pages.isEmpty else { throw ExportError.count(0) }
        let rect = CGRect(x: 0, y: 0, width: 595.28, height: 841.89)
        let format = UIGraphicsPDFRendererFormat()
        format.documentInfo = [kCGPDFContextTitle as String: title,
                               kCGPDFContextCreator as String: "StudyHelper"]
        let renderer = UIGraphicsPDFRenderer(bounds: rect, format: format)
        var failure: Int?
        let data = renderer.pdfData { context in
            for (index, page) in pages.enumerated() {
                let rendered = autoreleasepool { () -> Bool in
                    let image = page.rendered()
                    guard image.size.width.isFinite, image.size.height.isFinite,
                          image.size.width > 0, image.size.height > 0,
                          image.cgImage != nil || image.ciImage != nil else { return false }
                    context.beginPage()
                    context.cgContext.setFillColor(UIColor.white.cgColor)
                    context.cgContext.fill(rect)
                    var body = rect
                    if numbered { body.size.height -= 18 }
                    image.draw(in: aspectFitRect(image.size, in: body))
                    if numbered {
                        let mark = "\(index + 1)  /  \(pages.count)" as NSString
                        let style: [NSAttributedString.Key: Any] = [
                            .font: UIFont.monospacedDigitSystemFont(ofSize: 9, weight: .medium),
                            .foregroundColor: UIColor.darkGray
                        ]
                        mark.draw(at: CGPoint(x: rect.midX - mark.size(withAttributes: style).width / 2,
                                              y: rect.maxY - 24), withAttributes: style)
                    }
                    return true
                }
                if !rendered { failure = index + 1; break }
            }
        }
        if let failure { throw ExportError.page(failure) }
        guard let pdf = PDFDocument(data: data), pdf.pageCount == pages.count else {
            throw ExportError.count(pages.count)
        }
        for index in pages.indices where pdf.page(at: index) == nil { throw ExportError.page(index + 1) }
        return data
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
            .appendingPathComponent("ScanExports/\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let url = directory.appendingPathComponent(name)
        try data.write(to: url, options: .atomic)
        return url
    }

    static func writeTemporaryImages(_ pages: [ScannedPage], prefix: String) throws -> [URL] {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("ScanExports/\(prefix)-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)

        var urls: [URL] = []
        for (index, page) in pages.enumerated() {
            guard let data = autoreleasepool(invoking: { page.rendered().jpegData(compressionQuality: 0.92) }) else {
                throw ExportError.page(index + 1)
            }
            let url = directory.appendingPathComponent(String(format: "scan-%02d.jpg", index + 1))
            try data.write(to: url, options: .atomic)
            urls.append(url)
        }
        return urls
    }
}
