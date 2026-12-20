import SwiftUI
import UIKit

/// 图表原色与三种纸稿效果。
enum ScanFilter: String, CaseIterable, Identifiable {
    case clean, enhanced, mono, original

    var id: String { rawValue }

    var title: String {
        switch self {
        case .clean: return "白底"
        case .enhanced: return "柔和"
        case .mono: return "黑白"
        case .original: return "原色"
        }
    }

    var hint: String {
        switch self {
        case .clean: return "纸面纯白、文字加深，适合阅读"
        case .enhanced: return "去阴影、保留淡彩，接近原件"
        case .mono: return "二值化，适合打印与复印"
        case .original: return "保留原色和图例，适合地理图和实验图"
        }
    }

    var icon: String {
        switch self {
        case .clean: return "doc.plaintext"
        case .enhanced: return "wand.and.stars"
        case .mono: return "circle.lefthalf.filled"
        case .original: return "photo"
        }
    }
}

/// 一次扫描会话里的一页。`base` 是透视校正后的彩色底图；
/// `prepared` 是去手写之后的彩色底图缓存（可能尚未生成）。
/// 三档效果与旋转只影响展示/导出，底图始终保留，方便随时切换或关掉去手写。
struct ScannedPage: Identifiable {
    let id: UUID
    var base: UIImage
    var filter: ScanFilter
    var rotation: Int
    var removeHandwriting: Bool
    private(set) var prepared: UIImage?
    private(set) var thumbnail: UIImage
    let createdAt: Date
    var included = true
    let assessment: ScanAssessment

    init(id: UUID = UUID(),
         base: UIImage,
         filter: ScanFilter? = nil,
         rotation: Int = 0,
         removeHandwriting: Bool? = nil,
         prepared: UIImage? = nil) {
        self.id = id
        self.base = base
        let inspection = ScanAssessment.inspect(base)
        self.assessment = inspection
        let effect = filter ?? (inspection.diagram ? .original : .clean)
        self.filter = effect
        self.rotation = rotation
        self.removeHandwriting = removeHandwriting ?? !inspection.diagram
        self.prepared = prepared
        self.thumbnail = ScanProcessor.thumbnail(base, filter: effect, rotation: rotation)
        self.createdAt = Date()
    }

    var sizeText: String {
        "\(Int(base.size.width)) × \(Int(base.size.height))"
    }

    /// 当前实际参与渲染的底图：开了去手写且已处理完就用处理结果，否则用原底图。
    var renderSource: UIImage {
        removeHandwriting ? (prepared ?? base) : base
    }

    mutating func setFilter(_ newValue: ScanFilter) {
        guard newValue != filter else { return }
        if newValue == .original { removeHandwriting = false }
        filter = newValue
        refreshThumbnail()
    }

    mutating func rotate() {
        rotation = (rotation + 90) % 360
        refreshThumbnail()
    }

    mutating func setRemoveHandwriting(_ enabled: Bool) {
        guard enabled != removeHandwriting else { return }
        removeHandwriting = enabled
        refreshThumbnail()
    }

    /// 去手写完成（或失败）后回填；失败时保持 nil，渲染自动退回原底图。
    mutating func applyPrepared(_ image: UIImage?) {
        prepared = image
        refreshThumbnail()
    }

    /// 导出用的成品图。
    func rendered() -> UIImage {
        ScanProcessor.render(renderSource, filter: filter, rotation: rotation)
    }

    private mutating func refreshThumbnail() {
        thumbnail = ScanProcessor.thumbnail(renderSource, filter: filter, rotation: rotation)
    }
}
