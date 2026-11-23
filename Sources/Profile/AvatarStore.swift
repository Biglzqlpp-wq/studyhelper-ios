import UIKit

/// 头像存取：本地 512×512 JPEG 优先，主存档里再放一份 base64 小图用于跨端。
///
/// 体积上限 60 KB（PRD FR-05），超过就降质量重压；本地文件读写失败时只影响头像，
/// 不影响主页其它卡片。
@MainActor
enum AvatarStore {
    static let outputSize: CGFloat = 512
    static let maxBytes = 60_000
    static let snapshotKey = "ios.profile"

    private static var directory: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("StudyHelper", isDirectory: true)
    }

    /// 头像文件也按存档空间分开：换账号不会看到上一个账号的本机头像。
    static func fileURL(store: LocalStore) -> URL {
        directory.appendingPathComponent("avatar-\(store.spaceFileToken).jpg")
    }

    static func loadLocalImage(store: LocalStore) -> UIImage? {
        let url = fileURL(store: store)
        if !FileManager.default.fileExists(atPath: url.path),
           store.spaceID == LocalStore.anonymousSpace {
            // 升级前只有一张全局 avatar.jpg，归到匿名空间继续可用。
            let legacy = directory.appendingPathComponent("avatar.jpg")
            if FileManager.default.fileExists(atPath: legacy.path) {
                try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
                try? FileManager.default.copyItem(at: legacy, to: url)
            }
        }
        guard let data = try? Data(contentsOf: url) else { return nil }
        return UIImage(data: data)
    }

    static func loadSnapshotImage(_ raw: Any?) -> UIImage? {
        guard let dict = raw as? [String: Any],
              let text = dict["avatar"] as? String,
              let data = Data(base64Encoded: text) else { return nil }
        return UIImage(data: data)
    }

    static func save(_ jpeg: Data, store: LocalStore) {
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try? jpeg.write(to: fileURL(store: store), options: .atomic)

        var profile = store.rawValue(forKey: snapshotKey) as? [String: Any] ?? [:]
        profile["avatar"] = jpeg.base64EncodedString()
        profile["avatarUpdatedAt"] = TaskDate.stampFormatter.string(from: Date())
        store.setRawValue(profile, forKey: snapshotKey)
    }

    static func reset(store: LocalStore) {
        try? FileManager.default.removeItem(at: fileURL(store: store))
        var profile = store.rawValue(forKey: snapshotKey) as? [String: Any] ?? [:]
        profile.removeValue(forKey: "avatar")
        profile.removeValue(forKey: "avatarUpdatedAt")
        store.setRawValue(profile, forKey: snapshotKey)
    }

    // MARK: - 图像处理

    /// 统一方向并把长边压到 2048 以内，避免超大原图参与裁剪。
    static func normalize(_ image: UIImage, maxSide: CGFloat = 2048) -> UIImage {
        let width = image.size.width
        let height = image.size.height
        guard width > 1, height > 1 else { return image }
        let ratio = min(1, maxSide / max(width, height))
        let target = CGSize(width: (width * ratio).rounded(), height: (height * ratio).rounded())
        let format = UIGraphicsImageRendererFormat.default()
        format.scale = 1
        format.opaque = true
        return UIGraphicsImageRenderer(size: target, format: format).image { _ in
            image.draw(in: CGRect(origin: .zero, size: target))
        }
    }

    /// 把裁剪框里的可见区域渲染成方形头像。
    /// - Parameters:
    ///   - viewSide: 裁剪框边长（pt）
    ///   - userScale: 用户捏合倍数，最小 1
    ///   - offset: 用户拖拽位移（pt，相对居中）
    static func cropSquare(_ image: UIImage,
                           viewSide: CGFloat,
                           userScale: CGFloat,
                           offset: CGSize,
                           output: CGFloat = AvatarStore.outputSize) -> UIImage? {
        guard let cg = image.cgImage, viewSide > 1 else { return nil }
        let pointW = image.size.width
        let pointH = image.size.height
        guard pointW > 1, pointH > 1 else { return nil }

        let pixelScale = CGFloat(cg.width) / pointW
        let base = max(viewSide / pointW, viewSide / pointH)
        let effective = base * max(1, userScale)
        let half = viewSide / 2

        let originX = pointW / 2 - (half + offset.width) / effective
        let originY = pointH / 2 - (half + offset.height) / effective
        let cropSide = viewSide / effective

        let raw = CGRect(x: originX * pixelScale,
                         y: originY * pixelScale,
                         width: cropSide * pixelScale,
                         height: cropSide * pixelScale)
        let bounds = CGRect(x: 0, y: 0, width: CGFloat(cg.width), height: CGFloat(cg.height))
        let clipped = raw.intersection(bounds)
        guard clipped.width > 2, clipped.height > 2,
              let cropped = cg.cropping(to: clipped.integral) else { return nil }

        let format = UIGraphicsImageRendererFormat.default()
        format.scale = 1
        format.opaque = true
        return UIGraphicsImageRenderer(size: CGSize(width: output, height: output), format: format).image { _ in
            UIImage(cgImage: cropped, scale: 1, orientation: .up)
                .draw(in: CGRect(x: 0, y: 0, width: output, height: output))
        }
    }

    /// 逐级降质量，压到 60 KB 以内。
    static func jpegUnderLimit(_ image: UIImage, maxBytes: Int = AvatarStore.maxBytes) -> Data? {
        var quality: CGFloat = 0.9
        var data = image.jpegData(compressionQuality: quality)
        while let current = data, current.count > maxBytes, quality > 0.3 {
            quality -= 0.1
            data = image.jpegData(compressionQuality: quality)
        }
        return data
    }
}
