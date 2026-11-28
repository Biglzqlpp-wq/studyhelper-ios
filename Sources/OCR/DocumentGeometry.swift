import CoreImage
import UIKit
import Vision

/// 只针对相册照片 / 普通拍照做纸张四角检测与透视矫正。
/// VisionKit 文档扫描的输出已经矫正过，调用方应跳过这里。
enum DocumentGeometry {
    struct Rectified {
        let image: UIImage
        let confidence: Float
    }

    private static let context = CIContext(options: [.cacheIntermediates: false])

    static func rectifiedImage(from image: UIImage, maxSide: CGFloat = 3600) async -> Rectified? {
        await withCheckedContinuation { (continuation: CheckedContinuation<Rectified?, Never>) in
            DispatchQueue.global(qos: .userInitiated).async {
                continuation.resume(returning: rectify(image, maxSide: maxSide))
            }
        }
    }

    private static func rectify(_ image: UIImage, maxSide: CGFloat) -> Rectified? {
        let prepared = preparedImage(image, maxSide: maxSide)
        guard let cg = prepared.cgImage else { return nil }
        let handler = VNImageRequestHandler(cgImage: cg, orientation: .up, options: [:])

        var quad: VNRectangleObservation?
        var confidence: Float = 0
        if #available(iOS 15.0, *) {
            let request = VNDetectDocumentSegmentationRequest()
            if (try? handler.perform([request])) != nil {
                quad = request.results?.first
                confidence = quad?.confidence ?? 1
            }
        }
        if quad == nil {
            let request = VNDetectRectanglesRequest()
            request.maximumObservations = 1
            request.minimumConfidence = 0.6
            request.minimumAspectRatio = 0.35
            request.quadratureTolerance = 30
            if (try? handler.perform([request])) != nil {
                quad = request.results?.first
                confidence = quad?.confidence ?? 0
            }
        }
        guard let quad else { return nil }

        let width = CGFloat(cg.width)
        let height = CGFloat(cg.height)
        // Vision 与 Core Image 都使用左下角原点，直接按比例映射。
        let topLeft = CGPoint(x: quad.topLeft.x * width, y: quad.topLeft.y * height)
        let topRight = CGPoint(x: quad.topRight.x * width, y: quad.topRight.y * height)
        let bottomRight = CGPoint(x: quad.bottomRight.x * width, y: quad.bottomRight.y * height)
        let bottomLeft = CGPoint(x: quad.bottomLeft.x * width, y: quad.bottomLeft.y * height)
        let area = abs(polygonArea([topLeft, topRight, bottomRight, bottomLeft])) / max(1, width * height)
        guard area > 0.12 else { return nil }

        let source = CIImage(cgImage: cg)
        guard let filter = CIFilter(name: "CIPerspectiveCorrection") else { return nil }
        filter.setValue(source, forKey: kCIInputImageKey)
        filter.setValue(CIVector(cgPoint: topLeft), forKey: "inputTopLeft")
        filter.setValue(CIVector(cgPoint: topRight), forKey: "inputTopRight")
        filter.setValue(CIVector(cgPoint: bottomRight), forKey: "inputBottomRight")
        filter.setValue(CIVector(cgPoint: bottomLeft), forKey: "inputBottomLeft")
        guard let output = filter.outputImage else { return nil }
        let extent = output.extent.integral
        guard !extent.isEmpty, !extent.isInfinite else { return nil }
        guard let rectified = context.createCGImage(output,
                                                    from: extent,
                                                    format: CIFormat.RGBA8,
                                                    colorSpace: CGColorSpaceCreateDeviceRGB()) else {
            return nil
        }
        return Rectified(image: UIImage(cgImage: rectified, scale: 1, orientation: .up),
                         confidence: confidence)
    }

    /// 统一方向并限制长边，避免对 12MP 原图做全尺寸透视变换。
    private static func preparedImage(_ image: UIImage, maxSide: CGFloat) -> UIImage {
        let pixelSize = image.cgImage.map { CGSize(width: $0.width, height: $0.height) } ?? image.size
        let longest = max(pixelSize.width, pixelSize.height)
        guard longest > 2 else { return image }
        if image.imageOrientation == .up, longest <= maxSide, image.cgImage != nil {
            return image
        }
        let scale = min(1, maxSide / longest)
        let size = CGSize(width: max(2, (pixelSize.width * scale).rounded()),
                          height: max(2, (pixelSize.height * scale).rounded()))
        let format = UIGraphicsImageRendererFormat.default()
        format.scale = 1
        format.opaque = true
        return UIGraphicsImageRenderer(size: size, format: format).image { _ in
            image.draw(in: CGRect(origin: .zero, size: size))
        }
    }

    private static func polygonArea(_ points: [CGPoint]) -> CGFloat {
        guard points.count > 2 else { return 0 }
        var value: CGFloat = 0
        for index in points.indices {
            let next = points[(index + 1) % points.count]
            value += points[index].x * next.y - next.x * points[index].y
        }
        return value * 0.5
    }
}