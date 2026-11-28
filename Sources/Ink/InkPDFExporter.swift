import UIKit

@MainActor
enum InkPDFExporter {
    static let a4 = CGRect(x: 0, y: 0, width: 595.2, height: 841.8)

    static func pdfData(document: InkDocument, store: InkDocumentStore) -> Data? {
        let renderer = UIGraphicsPDFRenderer(bounds: a4)
        return renderer.pdfData { context in
            for (index, page) in document.pages.enumerated() {
                context.beginPage()
                UIColor.white.setFill()
                context.fill(a4)
                let image = store.image(document: document, page: page)
                let contentRect = a4.insetBy(dx: 22, dy: 26)
                let rect = image.map { InkRenderer.pageRect(imageSize: $0.size, in: contentRect) } ?? contentRect
                image?.draw(in: rect)
                InkRenderer.draw(strokes: page.visibleStrokes, in: rect, context: context.cgContext)

                let label = "\(index + 1) / \(document.pages.count)"
                let attributes: [NSAttributedString.Key: Any] = [
                    .font: UIFont.monospacedSystemFont(ofSize: 8, weight: .regular),
                    .foregroundColor: UIColor.gray
                ]
                let size = (label as NSString).size(withAttributes: attributes)
                (label as NSString).draw(at: CGPoint(x: a4.midX - size.width / 2, y: a4.maxY - 16),
                                         withAttributes: attributes)
            }
        }
    }

    static func writeTemporary(_ data: Data, title: String) -> URL? {
        let safe = title
            .replacingOccurrences(of: "/", with: "-")
            .replacingOccurrences(of: ":", with: "-")
        let stamp = DateFormatter()
        stamp.locale = Locale(identifier: "en_US_POSIX")
        stamp.dateFormat = "yyyyMMdd-HHmm"
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("\(safe)-批注-\(stamp.string(from: Date())).pdf")
        do {
            try? FileManager.default.removeItem(at: url)
            try data.write(to: url, options: .atomic)
            return url
        } catch {
            return nil
        }
    }
}