import CoreImage
import Foundation
import UIKit

enum ScanSharpnessLevel: Equatable {
    case empty
    case blurred
    case soft
    case good
}

struct ScanSharpnessReport {
    let level: ScanSharpnessLevel
    /// 灰度 Laplacian 方差；数值越低，边缘越糊。
    let score: Double
    /// 灰度标准差；过低说明页面上几乎没有内容。
    let contrast: Double

    var warning: String? {
        switch level {
        case .empty:
            return "图片内容偏少或接近空白；请确认拍到了完整题目。"
        case .blurred:
            return "图片清晰度偏低；已减少锐化并优先按原图识别，建议重拍。"
        case .soft:
            return "图片略糊，公式和小字可能识别不稳；可重拍后再核对。"
        case .good:
            return nil
        }
    }
}

/// 只生成 OCR / 预览用的增强副本，绝不写回原图。
/// 不使用二值化，也不把照片铺到白底：淡字、公式和彩色标注不会被硬阈值直接删掉。
enum ScanEnhancer {
    private static let context = CIContext(options: [.cacheIntermediates: false])

    static func enhancedImage(from image: UIImage,
                              maxSide: CGFloat = 3200,
                              preserveContrast: Bool = false) -> UIImage? {
        guard let source = CIImage(image: image) else { return nil }
        let report = assessSharpness(image)

        var output = source
        let longest = max(output.extent.width, output.extent.height)
        if longest > maxSide, longest > 0 {
            let scale = maxSide / longest
            guard let transform = CIFilter(name: "CILanczosScaleTransform") else { return nil }
            transform.setValue(output, forKey: kCIInputImageKey)
            transform.setValue(scale, forKey: kCIInputScaleKey)
            transform.setValue(1.0, forKey: kCIInputAspectRatioKey)
            output = transform.outputImage ?? output
        }

        // 轻度去色保留墨色层次；高光/阴影只轻拉，避免把淡字和彩色印刷压平。
        if let filter = CIFilter(name: "CIColorControls") {
            filter.setValue(output, forKey: kCIInputImageKey)
            filter.setValue(0.12, forKey: kCIInputSaturationKey)
            filter.setValue(preserveContrast ? 1.04 : 1.08, forKey: kCIInputContrastKey)
            filter.setValue(0.010, forKey: kCIInputBrightnessKey)
            output = filter.outputImage ?? output
        }
        if let filter = CIFilter(name: "CIHighlightShadowAdjust") {
            filter.setValue(output, forKey: kCIInputImageKey)
            filter.setValue(preserveContrast ? 0.12 : 0.18, forKey: "inputHighlightAmount")
            filter.setValue(preserveContrast ? 0.16 : 0.24, forKey: "inputShadowAmount")
            output = filter.outputImage ?? output
        }
        if !preserveContrast, let filter = CIFilter(name: "CIGammaAdjust") {
            filter.setValue(output, forKey: kCIInputImageKey)
            filter.setValue(0.97, forKey: kCIInputPowerKey)
            output = filter.outputImage ?? output
        }
        if let filter = CIFilter(name: "CIUnsharpMask") {
            filter.setValue(output, forKey: kCIInputImageKey)
            // 只做约 1px 的轻锐化；严重模糊时进一步收力，不输出“假清晰”。
            let radius = max(0.8, min(1.2, min(output.extent.width, output.extent.height) / 1800))
            let intensity: CGFloat
            switch report.level {
            case .blurred: intensity = 0.12
            case .soft: intensity = 0.30
            case .empty, .good: intensity = 0.42
            }
            filter.setValue(radius, forKey: kCIInputRadiusKey)
            filter.setValue(intensity, forKey: kCIInputIntensityKey)
            filter.setValue(0.020, forKey: kCIInputThresholdKey)
            output = filter.outputImage ?? output
        }

        guard !output.extent.isEmpty, !output.extent.isInfinite else { return nil }
        guard let rendered = context.createCGImage(output,
                                                   from: output.extent,
                                                   format: CIFormat.RGBA8,
                                                   colorSpace: CGColorSpaceCreateDeviceRGB()) else {
            return nil
        }
        return UIImage(cgImage: rendered, scale: image.scale, orientation: .up)
    }

    static func enhancedImageAsync(from image: UIImage,
                                   preserveContrast: Bool = false) async -> UIImage? {
        await withCheckedContinuation { (continuation: CheckedContinuation<UIImage?, Never>) in
            DispatchQueue.global(qos: .userInitiated).async {
                continuation.resume(returning: enhancedImage(from: image,
                                                            preserveContrast: preserveContrast))
            }
        }
    }

    /// 在缩小到 900px 的灰度副本上做 Laplacian 方差检测：
    /// 足够发现明显失焦，又不把纸张纹理当成“清晰”。
    static func assessSharpness(_ image: UIImage) -> ScanSharpnessReport {
        let metrics = sharpnessMetrics(image)
        let level: ScanSharpnessLevel
        if metrics.contrast < 7 {
            level = .empty
        } else if metrics.score < 35 {
            level = .blurred
        } else if metrics.score < 110 {
            level = .soft
        } else {
            level = .good
        }
        return ScanSharpnessReport(level: level, score: metrics.score, contrast: metrics.contrast)
    }

    static func assessSharpnessAsync(_ image: UIImage) async -> ScanSharpnessReport {
        await withCheckedContinuation { (continuation: CheckedContinuation<ScanSharpnessReport, Never>) in
            DispatchQueue.global(qos: .userInitiated).async {
                continuation.resume(returning: assessSharpness(image))
            }
        }
    }

    private static func sharpnessMetrics(_ image: UIImage) -> (score: Double, contrast: Double) {
        let pixelSize = image.cgImage.map { CGSize(width: $0.width, height: $0.height) } ?? image.size
        let longest = max(pixelSize.width, pixelSize.height)
        guard longest > 2 else { return (0, 0) }
        let scale = min(1, 900 / longest)
        let size = CGSize(width: max(2, (pixelSize.width * scale).rounded()),
                          height: max(2, (pixelSize.height * scale).rounded()))
        let format = UIGraphicsImageRendererFormat.default()
        format.scale = 1
        format.opaque = true
        let small = UIGraphicsImageRenderer(size: size, format: format).image { _ in
            image.draw(in: CGRect(origin: .zero, size: size))
        }
        guard let cg = small.cgImage else { return (0, 0) }
        let width = cg.width
        let height = cg.height
        guard width > 2, height > 2 else { return (0, 0) }

        var pixels = [UInt8](repeating: 0, count: width * height)
        guard let context = CGContext(data: &pixels,
                                      width: width,
                                      height: height,
                                      bitsPerComponent: 8,
                                      bytesPerRow: width,
                                      space: CGColorSpaceCreateDeviceGray(),
                                      bitmapInfo: CGImageAlphaInfo.none.rawValue) else {
            return (0, 0)
        }
        context.interpolationQuality = .high
        context.draw(cg, in: CGRect(x: 0, y: 0, width: width, height: height))

        let total = Double(width * height)
        var sum = 0.0
        var sumSquares = 0.0
        for value in pixels {
            let sample = Double(value)
            sum += sample
            sumSquares += sample * sample
        }
        let mean = sum / total
        let contrast = sqrt(max(0, sumSquares / total - mean * mean))

        var lapSum = 0.0
        var lapSquares = 0.0
        var lapCount = 0.0
        for y in 1..<(height - 1) {
            let row = y * width
            for x in 1..<(width - 1) {
                let index = row + x
                let value = 4 * Int(pixels[index])
                    - Int(pixels[index - 1])
                    - Int(pixels[index + 1])
                    - Int(pixels[index - width])
                    - Int(pixels[index + width])
                let sample = Double(value)
                lapSum += sample
                lapSquares += sample * sample
                lapCount += 1
            }
        }
        guard lapCount > 0 else { return (0, contrast) }
        let lapMean = lapSum / lapCount
        let score = max(0, lapSquares / lapCount - lapMean * lapMean)
        return (score, contrast)
    }
}