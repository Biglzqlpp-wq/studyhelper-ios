import UIKit

/// 运行时生成地球纹理与流动箭头贴图，避免往包里塞大图。
enum GlobeTextureFactory {
    static func earth(land: GeoLandFile?, size: Int = 2048) -> UIImage {
        let side = max(512, min(size, 4096))
        let width = CGFloat(side)
        let height = width / 2
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true

        return UIGraphicsImageRenderer(size: CGSize(width: width, height: height), format: format).image { renderer in
            let ctx = renderer.cgContext
            let bounds = CGRect(x: 0, y: 0, width: width, height: height)

            let oceanTop = UIColor(red: 0.031, green: 0.055, blue: 0.078, alpha: 1)
            let oceanBottom = UIColor(red: 0.016, green: 0.027, blue: 0.043, alpha: 1)
            if let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
                                         colors: [oceanTop.cgColor, oceanBottom.cgColor] as CFArray,
                                         locations: [0, 1]) {
                ctx.drawLinearGradient(gradient,
                                       start: CGPoint(x: 0, y: 0),
                                       end: CGPoint(x: 0, y: height),
                                       options: [])
            } else {
                oceanTop.setFill()
                ctx.fill(bounds)
            }

            // 经纬网：每 15° 一条，赤道与本初子午线略亮。
            func x(for lon: Double) -> CGFloat { CGFloat((lon + 180) / 360) * width }
            func y(for lat: Double) -> CGFloat { CGFloat((90 - lat) / 180) * height }

            ctx.setLineWidth(1)
            ctx.setStrokeColor(UIColor.white.withAlphaComponent(0.055).cgColor)
            var lon = -180.0
            while lon <= 180 {
                ctx.move(to: CGPoint(x: x(for: lon), y: 0))
                ctx.addLine(to: CGPoint(x: x(for: lon), y: height))
                lon += 15
            }
            var lat = -90.0
            while lat <= 90 {
                ctx.move(to: CGPoint(x: 0, y: y(for: lat)))
                ctx.addLine(to: CGPoint(x: width, y: y(for: lat)))
                lat += 15
            }
            ctx.strokePath()

            ctx.setStrokeColor(UIColor(red: 0.886, green: 0.753, blue: 0.471, alpha: 0.14).cgColor)
            ctx.setLineWidth(1.2)
            for special in [0.0, 23.5, -23.5, 66.5, -66.5] {
                ctx.move(to: CGPoint(x: 0, y: y(for: special)))
                ctx.addLine(to: CGPoint(x: width, y: y(for: special)))
            }
            ctx.move(to: CGPoint(x: x(for: 0), y: 0))
            ctx.addLine(to: CGPoint(x: x(for: 0), y: height))
            ctx.strokePath()

            guard let polygons = land?.polygons else { return }

            for polygon in polygons {
                for ring in polygon.resolvedRings where ring.count >= 3 {
                    let path = UIBezierPath()
                    var first = true
                    for point in ring {
                        guard point.count >= 2 else { continue }
                        let px = x(for: point[0])
                        let py = y(for: point[1])
                        if first {
                            path.move(to: CGPoint(x: px, y: py))
                            first = false
                        } else {
                            path.addLine(to: CGPoint(x: px, y: py))
                        }
                    }
                    guard !first else { continue }
                    path.close()

                    // 外圈微光 + 陆地填充 + 海岸线。
                    path.lineWidth = 5
                    UIColor(red: 0.310, green: 0.478, blue: 0.376, alpha: 0.10).setStroke()
                    path.stroke()

                    UIColor(red: 0.086, green: 0.133, blue: 0.106, alpha: 1).setFill()
                    path.fill()

                    path.lineWidth = 1.4
                    UIColor(red: 0.267, green: 0.376, blue: 0.298, alpha: 0.95).setStroke()
                    path.stroke()
                }
            }

            // 极淡扫描线，贴近 PRTS 视觉。
            ctx.setStrokeColor(UIColor.white.withAlphaComponent(0.012).cgColor)
            ctx.setLineWidth(1)
            var scan = 0.0
            while scan < Double(height) {
                ctx.move(to: CGPoint(x: 0, y: scan))
                ctx.addLine(to: CGPoint(x: width, y: scan))
                scan += 3
            }
            ctx.strokePath()
        }
    }

    /// 洋流/风带用的箭头贴图。透明底，横向可平铺。
    static func chevrons(color: UIColor) -> UIImage {
        let width: CGFloat = 256
        let height: CGFloat = 32
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = false

        return UIGraphicsImageRenderer(size: CGSize(width: width, height: height), format: format).image { renderer in
            let ctx = renderer.cgContext
            ctx.setStrokeColor(color.withAlphaComponent(0.35).cgColor)
            ctx.setLineWidth(1)
            ctx.move(to: CGPoint(x: 0, y: height / 2))
            ctx.addLine(to: CGPoint(x: width, y: height / 2))
            ctx.strokePath()

            ctx.setStrokeColor(color.cgColor)
            ctx.setLineWidth(3.4)
            ctx.setLineCap(.round)
            ctx.setLineJoin(.round)

            var x = -height
            while x < width + height {
                ctx.move(to: CGPoint(x: x, y: 7))
                ctx.addLine(to: CGPoint(x: x + 10, y: height / 2))
                ctx.addLine(to: CGPoint(x: x, y: height - 7))
                x += 32
            }
            ctx.strokePath()
        }
    }

    static func color(hex: String, alpha: CGFloat = 1) -> UIColor {
        var value = hex.trimmingCharacters(in: .whitespacesAndNewlines)
        if value.hasPrefix("#") { value.removeFirst() }
        if value.count == 3 {
            value = value.map { "\($0)\($0)" }.joined()
        }
        guard value.count == 6, let number = UInt32(value, radix: 16) else {
            return UIColor(white: 1, alpha: alpha)
        }
        return UIColor(red: CGFloat((number >> 16) & 0xFF) / 255,
                       green: CGFloat((number >> 8) & 0xFF) / 255,
                       blue: CGFloat(number & 0xFF) / 255,
                       alpha: alpha)
    }
}
