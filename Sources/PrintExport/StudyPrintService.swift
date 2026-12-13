import UIKit

/// HTML → A4 PDF / AirPrint。
/// 用系统 UIMarkupTextPrintFormatter，不引入第三方排版库；PDF 与打印共用同一份 HTML。
@MainActor
enum StudyPrintService {
    static let a4 = CGRect(x: 0, y: 0, width: 595.2, height: 841.8)

    static let a5 = CGRect(x: 0, y: 0, width: 419.53, height: 595.28)

    final class A4PrintRenderer: UIPrintPageRenderer {
        var sheetSize = CGRect(x: 0, y: 0, width: 595.2, height: 841.8)
        override var paperRect: CGRect { sheetSize }
        override var printableRect: CGRect { sheetSize.insetBy(dx: sheetSize.width < 500 ? 16 : 28, dy: sheetSize.width < 500 ? 16 : 28) }
    }

    static func pdfData(from document: StudyPrintDocument, compact: Bool = false) -> Data? {
        let formatter = UIMarkupTextPrintFormatter(markupText: document.html)
        formatter.perPageContentInsets = UIEdgeInsets(top: 18, left: 18, bottom: 18, right: 18)
        let renderer = A4PrintRenderer()
        renderer.sheetSize = compact ? a5 : a4
        renderer.addPrintFormatter(formatter, startingAtPageAt: 0)

        let data = NSMutableData()
        UIGraphicsBeginPDFContextToData(data, renderer.sheetSize, nil)
        defer { UIGraphicsEndPDFContext() }

        renderer.prepare(forDrawingPages: NSRange(location: 0, length: renderer.numberOfPages))
        let pages = renderer.numberOfPages
        guard pages > 0 else { return nil }
        for page in 0..<pages {
            UIGraphicsBeginPDFPage()
            renderer.drawPage(at: page, in: UIGraphicsGetPDFContextBounds())
        }
        return data as Data
    }

    static func writeTemporary(_ data: Data, title: String) -> URL? {
        let safe = title
            .replacingOccurrences(of: "/", with: "-")
            .replacingOccurrences(of: ":", with: "-")
        let stamp = DateFormatter()
        stamp.locale = Locale(identifier: "en_US_POSIX")
        stamp.dateFormat = "yyyyMMdd-HHmm"
        let name = "\(safe)-\(stamp.string(from: Date())).pdf"
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(name)
        do {
            try? FileManager.default.removeItem(at: url)
            try data.write(to: url, options: .atomic)
            return url
        } catch {
            return nil
        }
    }

    static func print(url: URL, jobName: String) {
        let info = UIPrintInfo(dictionary: nil)
        info.jobName = jobName
        info.outputType = .general
        let controller = UIPrintInteractionController.shared
        controller.printInfo = info
        controller.printingItem = url
        controller.present(animated: true, completionHandler: nil)
    }

    static func print(document: StudyPrintDocument) {
        guard let data = pdfData(from: document),
              let url = writeTemporary(data, title: document.title) else { return }
        print(url: url, jobName: document.title)
    }
}
