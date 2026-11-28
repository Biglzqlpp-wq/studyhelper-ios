import CoreImage
import CoreImage.CIFilterBuiltins
import UIKit

/// 固定流程二维码。App 与 Widget 共用，保证扫出来的地址一致。
enum QRCodeRenderer {
    static func image(for text: String, size: CGFloat = 240) -> UIImage? {
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(text.utf8)
        // 打印卡会贴在桌面，容错级别用 Q，轻微折痕/反光也能扫。
        filter.correctionLevel = "Q"
        guard let output = filter.outputImage else { return nil }

        let extent = output.extent
        let scale = size / max(1, extent.width)
        let scaled = output.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
        let context = CIContext(options: [.useSoftwareRenderer: false])
        guard let cgImage = context.createCGImage(scaled, from: scaled.extent) else { return nil }
        return UIImage(cgImage: cgImage)
    }

    /// 带白边（静区）的二维码，直接用于打印和分享。
    static func paddedImage(for text: String, size: CGFloat = 240, quiet: CGFloat = 18) -> UIImage? {
        guard let code = image(for: text, size: size) else { return nil }
        let canvas = CGSize(width: size + quiet * 2, height: size + quiet * 2)
        let format = UIGraphicsImageRendererFormat.default()
        format.opaque = true
        return UIGraphicsImageRenderer(size: canvas, format: format).image { _ in
            UIColor.white.setFill()
            UIBezierPath(rect: CGRect(origin: .zero, size: canvas)).fill()
            code.draw(in: CGRect(x: quiet, y: quiet, width: size, height: size))
        }
    }
}