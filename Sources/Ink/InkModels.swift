import UIKit
import PDFKit
import Combine

// MARK: - 手写批注数据
//
// 笔迹坐标按页面宽高归一化保存，导出 PDF 或换屏幕尺寸都不会错位。
// 每页独立分层，图层可隐藏；撤销以「最后一笔」为单位。

struct InkPoint: Codable, Equatable {
    var x: CGFloat
    var y: CGFloat
    var pressure: CGFloat
}

struct InkStroke: Codable, Identifiable, Equatable {
    var id: String
    var layerID: String
    var colorHex: UInt32
    var alpha: CGFloat
    /// 参考宽度：按 1000pt 页宽换算，实际渲染时按当前页宽缩放。
    var width: CGFloat
    var points: [InkPoint]
    var highlighter: Bool
    var createdAt: Date

    var isDot: Bool { points.count <= 1 }
}

struct InkLayer: Codable, Identifiable, Equatable {
    var id: String
    var name: String
    var visible: Bool
    var strokes: [InkStroke]
}

struct InkPage: Codable, Identifiable, Equatable {
    var id: String
    var imageFile: String
    var pixelWidth: CGFloat
    var pixelHeight: CGFloat
    var layers: [InkLayer]
    var activeLayerID: String

    var aspect: CGFloat {
        guard pixelHeight > 0 else { return 0.707 }
        return pixelWidth / pixelHeight
    }

    var visibleStrokes: [InkStroke] {
        layers.filter(\.visible).flatMap(\.strokes)
    }

    var allStrokes: [InkStroke] {
        layers.flatMap(\.strokes)
    }
}

struct InkDocument: Codable, Identifiable, Equatable {
    var id: String
    var title: String
    var createdAt: Date
    var updatedAt: Date
    var pages: [InkPage]

    var strokeCount: Int {
        pages.reduce(0) { $0 + $1.allStrokes.count }
    }
}

struct InkDocumentMeta: Identifiable, Equatable {
    var id: String
    var title: String
    var createdAt: Date
    var updatedAt: Date
    var pageCount: Int
    var strokeCount: Int

    var dateText: String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateFormat = "MM-dd HH:mm"
        return formatter.string(from: updatedAt)
    }
}

// MARK: - 工具

struct InkTool: Equatable {
    var colorHex: UInt32 = 0xC8102E
    var width: CGFloat = 3
    var highlighter = false

    static let palette: [(name: String, hex: UInt32)] = [
        ("红", 0xC8102E),
        ("蓝", 0x3F7FE0),
        ("绿", 0x2FA36B),
        ("橙", 0xE08A2E),
        ("白", 0xF2F3F5)
    ]
}

// MARK: - 存储

@MainActor
final class InkDocumentStore: ObservableObject {
    static let shared = InkDocumentStore()

    @Published private(set) var documents: [InkDocumentMeta] = []
    @Published private(set) var errorText: String?

    private let fileManager = FileManager.default
    private let encoder: JSONEncoder = {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        return encoder
    }()
    private let decoder: JSONDecoder = {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }()

    private init() { reload() }

    var baseDirectory: URL {
        let docs = fileManager.urls(for: .documentDirectory, in: .userDomainMask)[0]
        return docs
            .appendingPathComponent("StudyHelper", isDirectory: true)
            .appendingPathComponent("Annotations", isDirectory: true)
    }

    func directory(_ id: String) -> URL {
        baseDirectory.appendingPathComponent(id, isDirectory: true)
    }

    func imageURL(documentID: String, page: InkPage) -> URL? {
        let url = directory(documentID).appendingPathComponent(page.imageFile)
        return fileManager.fileExists(atPath: url.path) ? url : nil
    }

    func image(document: InkDocument, page: InkPage) -> UIImage? {
        guard let url = imageURL(documentID: document.id, page: page) else { return nil }
        return UIImage(contentsOfFile: url.path)
    }

    func reload() {
        guard let names = try? fileManager.contentsOfDirectory(atPath: baseDirectory.path) else {
            documents = []
            return
        }
        var metas: [InkDocumentMeta] = []
        for name in names {
            let dir = baseDirectory.appendingPathComponent(name, isDirectory: true)
            let file = dir.appendingPathComponent("doc.json")
            guard let data = try? Data(contentsOf: file),
                  let doc = try? decoder.decode(InkDocument.self, from: data) else { continue }
            metas.append(InkDocumentMeta(id: doc.id,
                                       title: doc.title,
                                       createdAt: doc.createdAt,
                                       updatedAt: doc.updatedAt,
                                       pageCount: doc.pages.count,
                                       strokeCount: doc.strokeCount))
        }
        documents = metas.sorted { $0.updatedAt > $1.updatedAt }
    }

    func load(_ id: String) -> InkDocument? {
        let file = directory(id).appendingPathComponent("doc.json")
        guard let data = try? Data(contentsOf: file) else { return nil }
        return try? decoder.decode(InkDocument.self, from: data)
    }

    func create(title: String, images: [UIImage]) -> InkDocument? {
        guard !images.isEmpty else {
            errorText = "没有可批注的图片。"
            return nil
        }
        let id = "ink-" + UUID().uuidString
        let dir = directory(id)
        do {
            try fileManager.createDirectory(at: dir, withIntermediateDirectories: true)
            var pages: [InkPage] = []
            for (index, original) in images.prefix(30).enumerated() {
                let image = Self.downscaled(original, maxEdge: 2200)
                guard let data = image.jpegData(compressionQuality: 0.88) else { continue }
                let name = "p\(index).jpg"
                try data.write(to: dir.appendingPathComponent(name), options: .atomic)
                let layer = InkLayer(id: "layer-" + UUID().uuidString, name: "笔迹 1",
                                     visible: true, strokes: [])
                pages.append(InkPage(id: "page-" + UUID().uuidString,
                                     imageFile: name,
                                     pixelWidth: image.size.width,
                                     pixelHeight: image.size.height,
                                     layers: [layer],
                                     activeLayerID: layer.id))
            }
            guard !pages.isEmpty else {
                errorText = "图片读取失败。"
                return nil
            }
            let now = Date()
            let doc = InkDocument(id: id, title: title.isEmpty ? "手写批注" : title,
                                  createdAt: now, updatedAt: now, pages: pages)
            try saveToDisk(doc)
            reload()
            return doc
        } catch {
            errorText = error.localizedDescription
            return nil
        }
    }

    @discardableResult
    func save(_ document: InkDocument) -> Bool {
        var next = document
        next.updatedAt = Date()
        do {
            try saveToDisk(next)
            reload()
            return true
        } catch {
            errorText = error.localizedDescription
            return false
        }
    }

    func delete(_ meta: InkDocumentMeta) {
        try? fileManager.removeItem(at: directory(meta.id))
        reload()
    }

    func rename(_ meta: InkDocumentMeta, title: String) {
        guard var doc = load(meta.id) else { return }
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        doc.title = trimmed
        save(doc)
    }

    private func saveToDisk(_ document: InkDocument) throws {
        let dir = directory(document.id)
        try fileManager.createDirectory(at: dir, withIntermediateDirectories: true)
        let data = try encoder.encode(document)
        try data.write(to: dir.appendingPathComponent("doc.json"), options: .atomic)
    }

    static func downscaled(_ image: UIImage, maxEdge: CGFloat) -> UIImage {
        let size = image.size
        guard max(size.width, size.height) > maxEdge else { return image }
        let scale = maxEdge / max(size.width, size.height)
        let target = CGSize(width: size.width * scale, height: size.height * scale)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let renderer = UIGraphicsImageRenderer(size: target, format: format)
        return renderer.image { _ in
            image.draw(in: CGRect(origin: .zero, size: target))
        }
    }

    /// 把 PDF 每页栅格化成图片，供批注画布使用。
    static func images(fromPDF url: URL, maxPages: Int = 30) -> [UIImage] {
        guard let doc = PDFDocument(url: url) else { return [] }
        var images: [UIImage] = []
        for index in 0..<min(doc.pageCount, maxPages) {
            guard let page = doc.page(at: index) else { continue }
            let bounds = page.bounds(for: .mediaBox)
            let scale: CGFloat = 2.0
            let size = CGSize(width: bounds.width * scale, height: bounds.height * scale)
            let format = UIGraphicsImageRendererFormat()
            format.scale = 1
            format.opaque = true
            let renderer = UIGraphicsImageRenderer(size: size, format: format)
            let image = renderer.image { context in
                UIColor.white.setFill()
                context.fill(CGRect(origin: .zero, size: size))
                context.cgContext.translateBy(x: 0, y: size.height)
                context.cgContext.scaleBy(x: scale, y: -scale)
                page.draw(with: .mediaBox, to: context.cgContext)
            }
            images.append(image)
        }
        return images
    }
}

// MARK: - 渲染

enum InkRenderer {
    static func pageRect(imageSize: CGSize, in bounds: CGRect) -> CGRect {
        guard imageSize.width > 0, imageSize.height > 0 else { return bounds }
        let scale = min(bounds.width / imageSize.width, bounds.height / imageSize.height)
        let size = CGSize(width: imageSize.width * scale, height: imageSize.height * scale)
        return CGRect(x: bounds.midX - size.width / 2,
                      y: bounds.midY - size.height / 2,
                      width: size.width,
                      height: size.height)
    }

    static func draw(strokes: [InkStroke], in rect: CGRect, context: CGContext) {
        guard rect.width > 0 else { return }
        context.saveGState()
        context.clip(to: rect)
        for stroke in strokes {
            guard !stroke.points.isEmpty else { continue }
            let color = UIColor(hex: stroke.colorHex)
            let widthScale = rect.width / 1000
            for index in 1..<max(1, stroke.points.count) {
                let previous = stroke.points[index - 1]
                let current = stroke.points[index]
                let start = CGPoint(x: rect.minX + previous.x * rect.width,
                                    y: rect.minY + previous.y * rect.height)
                let end = CGPoint(x: rect.minX + current.x * rect.width,
                                  y: rect.minY + current.y * rect.height)
                let pressure = max(0.25, min(1.6, (previous.pressure + current.pressure) / 2))
                let lineWidth = max(0.6, stroke.width * widthScale * pressure)
                context.setStrokeColor(color.withAlphaComponent(stroke.alpha).cgColor)
                context.setLineWidth(lineWidth)
                context.setLineCap(.round)
                context.setLineJoin(.round)
                context.move(to: start)
                context.addLine(to: end)
                context.strokePath()
            }
            if stroke.points.count == 1, let point = stroke.points.first {
                let center = CGPoint(x: rect.minX + point.x * rect.width,
                                     y: rect.minY + point.y * rect.height)
                let radius = max(0.8, stroke.width * widthScale * point.pressure / 2)
                context.setFillColor(color.withAlphaComponent(stroke.alpha).cgColor)
                context.fillEllipse(in: CGRect(x: center.x - radius, y: center.y - radius,
                                               width: radius * 2, height: radius * 2))
            }
        }
        context.restoreGState()
    }
}

extension UIColor {
    convenience init(hex: UInt32, alpha: CGFloat = 1) {
        self.init(red: CGFloat((hex >> 16) & 0xFF) / 255,
                  green: CGFloat((hex >> 8) & 0xFF) / 255,
                  blue: CGFloat(hex & 0xFF) / 255,
                  alpha: alpha)
    }
}

/// 把一道错题排成可圈画的纸张底图，不需要生成式模型，也不需要联网。
enum MistakeInkPage {
    static func image(record: ExamMistakeRecord) -> UIImage {
        let size = CGSize(width: 1000, height: 1400)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let renderer = UIGraphicsImageRenderer(size: size, format: format)
        return renderer.image { _ in
            UIColor.white.setFill()
            UIRectFill(CGRect(origin: .zero, size: size))

            let headerAttrs: [NSAttributedString.Key: Any] = [
                .font: UIFont.systemFont(ofSize: 24, weight: .semibold),
                .foregroundColor: UIColor.darkGray
            ]
            let meta = "\(record.subjectText) · \(record.pointText) · \(record.typeText) · \(MistakeReasonTag.resolve(record.reasonTag).title)"
            (meta as NSString).draw(at: CGPoint(x: 60, y: 54), withAttributes: headerAttrs)

            let paragraph = NSMutableParagraphStyle()
            paragraph.lineSpacing = 9
            let bodyAttrs: [NSAttributedString.Key: Any] = [
                .font: UIFont.systemFont(ofSize: 30, weight: .regular),
                .foregroundColor: UIColor.black,
                .paragraphStyle: paragraph
            ]
            var text = record.stem
            if !record.options.isEmpty {
                text += "\n\n" + record.options.map { "\($0.k). \($0.v)" }.joined(separator: "\n")
            }
            let bodyRect = CGRect(x: 60, y: 110, width: 880, height: 620)
            (text as NSString).draw(with: bodyRect,
                                    options: [.usesLineFragmentOrigin, .usesFontLeading],
                                    attributes: bodyAttrs,
                                    context: nil)

            let lineColor = UIColor(white: 0.82, alpha: 1)
            lineColor.setStroke()
            let path = UIBezierPath()
            for index in 0..<12 {
                let y = 780 + CGFloat(index) * 46
                path.move(to: CGPoint(x: 60, y: y))
                path.addLine(to: CGPoint(x: 940, y: y))
            }
            path.lineWidth = 1
            path.stroke()

            let hintAttrs: [NSAttributedString.Key: Any] = [
                .font: UIFont.systemFont(ofSize: 18, weight: .regular),
                .foregroundColor: UIColor.lightGray
            ]
            ("在这里写推导、画辅助线；导出 PDF 时会连笔迹一起带走。" as NSString)
                .draw(at: CGPoint(x: 60, y: 1340), withAttributes: hintAttrs)
        }
    }
}