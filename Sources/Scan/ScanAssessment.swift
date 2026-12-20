import UIKit

/// Use the corrected original, before paper whitening can conceal blur or colored legends.
struct ScanAssessment {
    let diagram: Bool
    let advice: [String]

    static func inspect(_ image: UIImage) -> ScanAssessment {
        guard let source = image.cgImage else {
            return ScanAssessment(diagram: false, advice: ["无法检查清晰度，请预览原图"])
        }
        let scale = min(1, 800.0 / Double(max(source.width, source.height)))
        let w = Int(Double(source.width) * scale)
        let h = Int(Double(source.height) * scale)
        guard w > 5, h > 5 else {
            return ScanAssessment(diagram: false, advice: ["分辨率过低，请重拍"])
        }
        var pixels = [UInt8](repeating: 0, count: w * h * 4)
        let drawn = pixels.withUnsafeMutableBytes { buffer -> Bool in
            guard let ctx = CGContext(data: buffer.baseAddress, width: w, height: h,
                                      bitsPerComponent: 8, bytesPerRow: w * 4,
                                      space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue |
                                          CGBitmapInfo.byteOrder32Big.rawValue) else { return false }
            ctx.interpolationQuality = .medium
            ctx.draw(source, in: CGRect(x: 0, y: 0, width: w, height: h))
            return true
        }
        guard drawn else { return ScanAssessment(diagram: false, advice: ["请放大预览后再导出"]) }
        var gray = [Int](repeating: 0, count: w * h)
        var ink = 0, edge = 0, red = 0, other = 0
        let band = max(2, min(w, h) / 150)
        for index in gray.indices {
            let i = index * 4
            let r = Int(pixels[i]), g = Int(pixels[i + 1]), b = Int(pixels[i + 2])
            let value = (77 * r + 150 * g + 29 * b) >> 8
            gray[index] = value
            if max(r, g, b) - min(r, g, b) > 54 && max(r, g, b) > 70 {
                if r > max(b, g) { red += 1 } else { other += 1 }
            }
            if value < 185 {
                ink += 1
                let x = index % w, y = index / w
                if x < band || y < band || x >= w - band || y >= h - band { edge += 1 }
            }
        }
        var detail = 0.0
        for y in 1..<(h - 1) {
            for x in 1..<(w - 1) {
                let i = y * w + x
                if gray[i] >= 185 { continue }
                let lap = 4 * gray[i] - gray[i - 1] - gray[i + 1] - gray[i - w] - gray[i + w]
                detail += Double(lap * lap)
            }
        }
        var warnings: [String] = []
        let area = w * h
        if ink < max(1, area / 1000) {
            warnings.append("内容很少，核对是否为空白背面")
        } else {
            if detail / Double(ink) < 380 { warnings.append("文字可能模糊，放大检查下标") }
            if edge * 100 > 2 * (w + h) * band { warnings.append("内容贴边，核对题号与图例") }
        }
        if min(source.width, source.height) < 650 { warnings.append("分辨率较低，建议靠近重拍") }
        let diagram = (red + other) * 1000 > 18 * area || other * 400 > area ||
            (red * 1300 > area && other * 1300 > area)
        return ScanAssessment(diagram: diagram, advice: warnings)
    }
}
