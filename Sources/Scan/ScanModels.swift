import SwiftUI
import UIKit

/// 扫描页的三档效果：原色 / 增强 / 黑白二值。
enum ScanFilter: String, CaseIterable, Identifiable {
    case original, enhanced, mono

    var id: String { rawValue }

    var title: String {
        switch self {
        case .original: return "原色"
        case .enhanced: return "增强"
        case .mono: return "黑白"
        }
    }

    var hint: String {
        switch self {
        case .original: return "保留纸张与墨色原样"
        case .enhanced: return "去阴影、提对比"
        case .mono: return "二值化，适合打印"
        }
    }

    var icon: String {
        switch self {
        case .original: return "photo"
        case .enhanced: return "wand.and.stars"
        case .mono: return "circle.lefthalf.filled"
        }
    }
}

/// 一次扫描会话里的一页。`base` 是透视校正后的原色底图，
/// 三档效果与旋转只影响展示/导出，底图始终保留，方便随时切换。
struct ScannedPage: Identifiable {
    let id: UUID
    var base: UIImage
    var filter: ScanFilter
    var rotation: Int
    private(set) var thumbnail: UIImage
    let createdAt: Date

    init(id: UUID = UUID(), base: UIImage, filter: ScanFilter = .original, rotation: Int = 0) {
        self.id = id
        self.base = base
        self.filter = filter
        self.rotation = rotation
        self.thumbnail = ScanProcessor.thumbnail(base, filter: filter, rotation: rotation)
        self.createdAt = Date()
    }

    var sizeText: String {
        "\(Int(base.size.width)) × \(Int(base.size.height))"
    }

    mutating func setFilter(_ newValue: ScanFilter) {
        guard newValue != filter else { return }
        filter = newValue
        thumbnail = ScanProcessor.thumbnail(base, filter: newValue, rotation: rotation)
    }

    mutating func rotate() {
        rotation = (rotation + 90) % 360
        thumbnail = ScanProcessor.thumbnail(base, filter: filter, rotation: rotation)
    }

    /// 导出用的成品图。
    func rendered() -> UIImage {
        ScanProcessor.render(base, filter: filter, rotation: rotation)
    }
}
