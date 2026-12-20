import CoreGraphics
import UIKit

/// 扫描件「文档化」渲染：把透视校正后的照片变成干净的白底文档，并按需去掉手写笔迹。
///
/// 流程（纯 CoreGraphics 像素处理，不依赖第三方库）：
/// 1. 转灰度，用积分图求局部背景亮度，做光照归一化（纸面 → 白，阴影与色偏被压平）；
/// 2. 可选去手写：先按颜色挑出蓝/红/绿等彩墨，再对黑白墨迹做连通域分析，
///    只擦掉明显不是印刷字形的长笔画与涂改块，印刷字（小连通域）一律保留；
/// 3. 按档位输出：白底（灰度 + 白场裁切）/ 柔和（保留淡彩）/ 黑白（二值）。
///
/// 已知边界：彩墨去手写很可靠；黑笔手写的小字与印刷字在二值图上无法可靠区分，
/// 因此只处理长笔画；含大量印刷线条（图表、函数图像）的页面可能被误删，需要用户关掉该页的「去手写」。
enum ScanDocumentRenderer {

    // MARK: - 可调参数

    /// 背景估计窗口半径（相对短边，1/60），并设下限避免小图窗口过小。
    private static let backgroundDivisor = 60
    private static let minBackgroundRadius = 8

    /// 彩墨判定：通道最大最小差 ≥ 30，亮度 < 185，且某个通道明显领先（红/蓝/绿笔）。
    /// 黄色荧光笔亮度高、通道差集中在红绿之间，不会被误判。
    private static let chromaThreshold = 30
    private static let coloredLuminanceLimit = 185
    private static let channelLead = 30

    /// 墨迹判定：光照归一化后的灰度低于该值视为有墨。
    private static let inkThreshold = 150

    /// 白底档位的白场 / 黑场：≥235 全白，≤12 全黑，中间线性拉伸。
    private static let whiteClip = 235
    private static let blackClip = 12

    /// 黑白档位的二值阈值。
    private static let monoThreshold = 150

    /// 去手写保守度：连通域至少这么多像素才可能被判定为手写。
    private static let minHandwritingPixels = 25

    // MARK: - 对外入口

    /// 生成干净文档（白底 / 柔和 / 黑白）。
    static func renderDocument(_ image: UIImage,
                               filter: ScanFilter,
                               maxEdge: CGFloat) -> UIImage? {
        switch filter {
        case .original: return ScanProcessor.downscaled(image, maxEdge: maxEdge)
        case .clean: return process(image, mode: .clean, maxEdge: maxEdge)
        case .enhanced: return process(image, mode: .enhanced, maxEdge: maxEdge)
        case .mono: return process(image, mode: .mono, maxEdge: maxEdge)
        }
    }

    /// 只做去手写，返回仍带彩色的底图，供后续各档位二次渲染。
    static func removeHandwriting(_ image: UIImage, maxEdge: CGFloat) -> UIImage? {
        process(image, mode: .handwriting, maxEdge: maxEdge)
    }

    // MARK: - 主流程

    private enum Mode {
        case clean
        case enhanced
        case mono
        case handwriting
    }

    private static func process(_ image: UIImage, mode: Mode, maxEdge: CGFloat) -> UIImage? {
        let source = ScanProcessor.downscaled(ScanProcessor.normalized(image), maxEdge: maxEdge)
        guard let cgImage = source.cgImage else { return nil }

        let width = cgImage.width
        let height = cgImage.height
        let pixelCount = width * height
        guard width > 8, height > 8, pixelCount > 0 else { return nil }

        // 1. 画进 RGBA 缓冲，后续所有分析都在同一坐标系里做。
        let pixels = UnsafeMutablePointer<UInt8>.allocate(capacity: pixelCount * 4)
        pixels.initialize(repeating: 255, count: pixelCount * 4)
        defer { pixels.deallocate() }

        guard let context = CGContext(data: pixels,
                                      width: width,
                                      height: height,
                                      bitsPerComponent: 8,
                                      bytesPerRow: width * 4,
                                      space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return nil }
        context.interpolationQuality = .high
        context.draw(cgImage, in: CGRect(x: 0, y: 0, width: width, height: height))

        // 2. 灰度 + 局部背景估计 + 光照归一化。
        var gray = [UInt8](repeating: 0, count: pixelCount)
        for index in 0..<pixelCount {
            let offset = index * 4
            let r = Int(pixels[offset])
            let g = Int(pixels[offset + 1])
            let b = Int(pixels[offset + 2])
            let luminance = (r * 77 + g * 150 + b * 29) >> 8
            gray[index] = UInt8(clamping: luminance)
        }

        let illumination = buildIllumination(gray: gray, width: width, height: height)

        var normalized = [UInt8](repeating: 255, count: pixelCount)
        for index in 0..<pixelCount {
            let base = max(Int(illumination[index]), 1)
            let value = Int(gray[index]) * 255 / base
            normalized[index] = UInt8(clamping: value)
        }

        // 3. 去手写掩码（只在 handwriting 档位生成）。
        var removal = [Bool](repeating: false, count: pixelCount)
        if mode == .handwriting {
            removal = handwritingMask(pixels: pixels,
                                      normalized: normalized,
                                      width: width,
                                      height: height)
        }

        // 4. 输出。
        switch mode {
        case .handwriting:
            // 彩色底图：手写掩码处涂白，其余保持原像素。
            for index in 0..<pixelCount where removal[index] {
                let offset = index * 4
                pixels[offset] = 255
                pixels[offset + 1] = 255
                pixels[offset + 2] = 255
                pixels[offset + 3] = 255
            }
            guard let output = context.makeImage() else { return nil }
            return UIImage(cgImage: output, scale: 1, orientation: .up)

        case .clean:
            var output = [UInt8](repeating: 255, count: pixelCount)
            for index in 0..<pixelCount {
                output[index] = removal[index] ? 255 : UInt8(clamping: tone(Int(normalized[index])))
            }
            return grayImage(output, width: width, height: height)

        case .mono:
            var output = [UInt8](repeating: 255, count: pixelCount)
            for index in 0..<pixelCount {
                if removal[index] {
                    output[index] = 255
                } else {
                    output[index] = Int(normalized[index]) < monoThreshold ? 0 : 255
                }
            }
            return grayImage(output, width: width, height: height)

        case .enhanced:
            for index in 0..<pixelCount {
                let offset = index * 4
                if removal[index] {
                    pixels[offset] = 255
                    pixels[offset + 1] = 255
                    pixels[offset + 2] = 255
                    continue
                }
                let lineGain = 255.0 / Double(max(Int(illumination[index]), 1))
                pixels[offset] = UInt8(clamping: enhancedClip(Int(Double(Int(pixels[offset])) * lineGain)))
                pixels[offset + 1] = UInt8(clamping: enhancedClip(Int(Double(Int(pixels[offset + 1])) * lineGain)))
                pixels[offset + 2] = UInt8(clamping: enhancedClip(Int(Double(Int(pixels[offset + 2])) * lineGain)))
            }
            guard let output = context.makeImage() else { return nil }
            return UIImage(cgImage: output, scale: 1, orientation: .up)
        }
    }

    // MARK: - 光照归一化

    /// 积分图求局部均值，得到每个像素所在位置的纸面亮度。
    private static func buildIllumination(gray: [UInt8], width: Int, height: Int) -> [UInt8] {
        let rowStride = width + 1
        var integral = [UInt32](repeating: 0, count: rowStride * (height + 1))
        for y in 0..<height {
            var rowSum: UInt32 = 0
            let row = (y + 1) * rowStride
            let previous = y * rowStride
            let grayRow = y * width
            for x in 0..<width {
                rowSum &+= UInt32(gray[grayRow + x])
                integral[row + x + 1] = integral[previous + x + 1] &+ rowSum
            }
        }

        let radius = max(minBackgroundRadius, min(width, height) / backgroundDivisor)
        var illumination = [UInt8](repeating: 255, count: width * height)
        for y in 0..<height {
            let top = max(0, y - radius)
            let bottom = min(height, y + radius + 1)
            let topRow = top * rowStride
            let bottomRow = bottom * rowStride
            for x in 0..<width {
                let left = max(0, x - radius)
                let right = min(width, x + radius + 1)
                let sum = integral[bottomRow + right] &- integral[topRow + right]
                    &- integral[bottomRow + left] &+ integral[topRow + left]
                let area = UInt32((bottom - top) * (right - left))
                illumination[y * width + x] = UInt8(clamping: Int(sum / max(area, 1)))
            }
        }
        return illumination
    }

    // MARK: - 去手写

    /// 生成「需要擦掉」的像素掩码：彩墨 + 明显不是印刷字形的黑笔长笔画。
    private static func handwritingMask(pixels: UnsafeMutablePointer<UInt8>,
                                        normalized: [UInt8],
                                        width: Int,
                                        height: Int) -> [Bool] {
        let pixelCount = width * height
        var mask = [Bool](repeating: false, count: pixelCount)

        // 彩墨：通道差明显且偏暗，蓝色/红色/绿色笔基本都能覆盖。
        for index in 0..<pixelCount {
            let offset = index * 4
            let r = Int(pixels[offset])
            let g = Int(pixels[offset + 1])
            let b = Int(pixels[offset + 2])
            let maxChannel = max(r, max(g, b))
            let minChannel = min(r, min(g, b))
            guard maxChannel - minChannel >= chromaThreshold else { continue }
            let luminance = (r * 77 + g * 150 + b * 29) >> 8
            guard luminance < coloredLuminanceLimit else { continue }
            if r - max(g, b) >= channelLead
                || b - max(r, g) >= channelLead
                || g - max(r, b) >= channelLead {
                mask[index] = true
            }
        }

        // 黑白墨迹：连通域分析。
        var ink = [Bool](repeating: false, count: pixelCount)
        for index in 0..<pixelCount {
            if !mask[index] && Int(normalized[index]) < inkThreshold {
                ink[index] = true
            }
        }

        if let strokes = strokeMask(ink: ink, width: width, height: height) {
            for index in 0..<pixelCount where strokes[index] {
                mask[index] = true
            }
        }

        return dilated(mask, width: width, height: height)
    }

    private struct Component {
        let minX: Int
        let maxX: Int
        let minY: Int
        let maxY: Int
        let area: Int

        var width: Int { maxX - minX + 1 }
        var height: Int { maxY - minY + 1 }
    }

    /// 8 连通域分析，挑出「长笔画 / 涂改块」并返回掩码；无法建立字形基线时返回 nil（宁可不擦）。
    private static func strokeMask(ink: [Bool], width: Int, height: Int) -> [Bool]? {
        let pixelCount = width * height
        var labels = [Int32](repeating: -1, count: pixelCount)
        var stack: [Int] = []
        stack.reserveCapacity(1024)
        var components: [Component] = []

        for start in 0..<pixelCount {
            guard ink[start], labels[start] < 0 else { continue }
            // 噪点极多时连通域数量会爆炸，直接放弃黑笔处理，避免吃满内存。
            guard components.count < 120_000 else { return nil }
            let label = Int32(components.count)
            labels[start] = label
            stack.removeAll(keepingCapacity: true)
            stack.append(start)

            var minX = width, maxX = 0, minY = height, maxY = 0, area = 0
            while let index = stack.popLast() {
                let x = index % width
                let y = index / width
                area += 1
                if x < minX { minX = x }
                if x > maxX { maxX = x }
                if y < minY { minY = y }
                if y > maxY { maxY = y }

                for dy in -1...1 {
                    let ny = y + dy
                    guard ny >= 0, ny < height else { continue }
                    for dx in -1...1 {
                        let nx = x + dx
                        guard nx >= 0, nx < width else { continue }
                        let neighbor = ny * width + nx
                        guard ink[neighbor], labels[neighbor] < 0 else { continue }
                        labels[neighbor] = label
                        stack.append(neighbor)
                    }
                }
            }
            components.append(Component(minX: minX, maxX: maxX,
                                        minY: minY, maxY: maxY, area: area))
        }

        guard !components.isEmpty else { return nil }

        // 用「像印刷单字」的连通域建立高度/面积基线；样本太少就不做黑笔处理。
        let longEdge = max(width, height)
        let maxGlyphSpan = max(12, longEdge / 15)
        let maxGlyphArea = max(64, pixelCount / 1500)
        let glyphs = components.filter { component in
            component.area >= 12
                && component.area <= maxGlyphArea
                && max(component.width, component.height) <= maxGlyphSpan
                && min(component.width, component.height) >= 2
        }
        guard glyphs.count >= 20 else { return nil }

        let medianHeight = max(6, median(glyphs.map { $0.height }))
        let medianArea = max(24, median(glyphs.map { $0.area }))

        let spanLimit = max(Int(Double(longEdge) * 0.10), medianHeight * 8)
        let maxSpan = Int(Double(longEdge) * 0.55)
        let blobSpanLimit = Int(Double(longEdge) * 0.32)
        let maxBlobArea = pixelCount / 8

        var remove = [Bool](repeating: false, count: pixelCount)
        var removable = [Bool](repeating: false, count: components.count)

        for (index, component) in components.enumerated() {
            let w = component.width
            let h = component.height
            let span = max(w, h)
            let thinSide = min(w, h)
            let bboxArea = max(w * h, 1)
            let fill = Double(component.area) / Double(bboxArea)
            let thickness = Double(component.area) / Double(max(span, 1))

            guard component.area >= minHandwritingPixels, span <= maxSpan else { continue }

            // 印刷表格线 / 直线边框：细而长且横平竖直，保留。
            let printedRule = thinSide <= max(8, medianHeight / 2) && span >= spanLimit

            // 手写长笔画：跨度足够大、细长、填充率低（斜线、圈、连笔）。
            let longStroke = span >= spanLimit
                && fill < 0.22
                && thickness <= 6.5

            // 涂改块：面积明显大于单字，但还不到整幅插图 / 照片的规模。
            let blob = component.area >= medianArea * 30
                && component.area <= maxBlobArea
                && span >= medianHeight * 5
                && span <= blobSpanLimit
                && fill < 0.6
                && thickness <= 10

            guard !printedRule, longStroke || blob else { continue }
            removable[index] = true
        }

        guard removable.contains(true) else { return nil }

        for index in 0..<pixelCount {
            let label = labels[index]
            guard label >= 0, removable[Int(label)] else { continue }
            remove[index] = true
        }
        return remove
    }

    // MARK: - 输出辅助

    private static func tone(_ value: Int) -> Int {
        if value >= whiteClip { return 255 }
        if value <= blackClip { return 0 }
        return (value - blackClip) * 255 / (whiteClip - blackClip)
    }

    /// 柔和档只把接近纯白的纸面拉到纯白，保留淡彩与浅灰。
    private static func enhancedClip(_ value: Int) -> Int {
        value >= 245 ? 255 : value
    }

    private static func grayImage(_ bytes: [UInt8], width: Int, height: Int) -> UIImage? {
        let data = bytes.withUnsafeBufferPointer { Data(buffer: $0) }
        guard let provider = CGDataProvider(data: data as CFData),
              let cgImage = CGImage(width: width,
                                    height: height,
                                    bitsPerComponent: 8,
                                    bitsPerPixel: 8,
                                    bytesPerRow: width,
                                    space: CGColorSpaceCreateDeviceGray(),
                                    bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.none.rawValue),
                                    provider: provider,
                                    decode: nil,
                                    shouldInterpolate: false,
                                    intent: .defaultIntent)
        else { return nil }
        return UIImage(cgImage: cgImage, scale: 1, orientation: .up)
    }

    /// 3×3 膨胀一圈，把笔画边缘的抗锯齿残色一起擦掉。
    private static func dilated(_ mask: [Bool], width: Int, height: Int) -> [Bool] {
        var output = mask
        for y in 0..<height {
            let row = y * width
            for x in 0..<width where mask[row + x] {
                if x > 0 { output[row + x - 1] = true }
                if x + 1 < width { output[row + x + 1] = true }
                if y > 0 { output[row - width + x] = true }
                if y + 1 < height { output[row + width + x] = true }
            }
        }
        return output
    }

    private static func median(_ values: [Int]) -> Int {
        guard !values.isEmpty else { return 0 }
        let sorted = values.sorted()
        return sorted[sorted.count / 2]
    }
}
