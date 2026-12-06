import SwiftUI
import PhotosUI
import UIKit

/// Today OS 全局背景图与朋友圈封面图管理（本地持久化 + 支持 E2EE profile 跨端同步）
@MainActor
final class TodayOSWallpaperStore: ObservableObject {
    static let shared = TodayOSWallpaperStore()

    private static let wallpaperKey = "todayos.wallpaper.v1"
    private static let dimKey = "todayos.wallpaper.dim.v1"
    private static let coverKey = "todayos.cover.v1"
    private static let profileUpdatedKey = "todayos.profile.updatedAt.v1"

    @Published var wallpaperDataURL: String = ""
    @Published var dimOpacity: Double = 0.76
    @Published var coverDataURL: String = ""
    @Published var profileUpdatedAt: String = "2020-01-01T00:00:00.000Z"

    private init() {
        wallpaperDataURL = UserDefaults.standard.string(forKey: Self.wallpaperKey) ?? ""
        let savedDim = UserDefaults.standard.double(forKey: Self.dimKey)
        dimOpacity = (savedDim >= 0.25 && savedDim <= 0.95) ? savedDim : 0.76
        coverDataURL = UserDefaults.standard.string(forKey: Self.coverKey) ?? ""
        profileUpdatedAt = UserDefaults.standard.string(forKey: Self.profileUpdatedKey) ?? "2020-01-01T00:00:00.000Z"
    }

    func touchProfileUpdatedAt(_ iso: String? = nil) {
        let ts = iso ?? ISO8601DateFormatter().string(from: .now)
        profileUpdatedAt = ts
        UserDefaults.standard.set(ts, forKey: Self.profileUpdatedKey)
    }

    var wallpaperImage: UIImage? { Self.decodeDataURL(wallpaperDataURL) }
    var coverImage: UIImage? { Self.decodeDataURL(coverDataURL) }

    func setWallpaper(_ image: UIImage) {
        if let du = Self.compressToDataURL(image, maxSide: 1440, quality: 0.76) {
            wallpaperDataURL = du
            UserDefaults.standard.set(du, forKey: Self.wallpaperKey)
            touchProfileUpdatedAt()
        }
    }

    func setWallpaperDataURL(_ dataURL: String) {
        wallpaperDataURL = dataURL
        UserDefaults.standard.set(dataURL, forKey: Self.wallpaperKey)
    }

    func clearWallpaper() {
        wallpaperDataURL = ""
        UserDefaults.standard.removeObject(forKey: Self.wallpaperKey)
    }

    func setDimOpacity(_ val: Double) {
        let clamped = min(0.95, max(0.25, val))
        dimOpacity = clamped
        UserDefaults.standard.set(clamped, forKey: Self.dimKey)
    }

    func setCover(_ image: UIImage) {
        if let du = Self.compressToDataURL(image, maxSide: 1280, quality: 0.76) {
            coverDataURL = du
            UserDefaults.standard.set(du, forKey: Self.coverKey)
            touchProfileUpdatedAt()
        }
    }

    func setCoverDataURL(_ dataURL: String) {
        coverDataURL = dataURL
        UserDefaults.standard.set(dataURL, forKey: Self.coverKey)
    }

    func clearCover() {
        coverDataURL = ""
        UserDefaults.standard.removeObject(forKey: Self.coverKey)
    }

    static func compressToDataURL(_ image: UIImage, maxSide: CGFloat, quality: CGFloat) -> String? {
        let maxDim = max(image.size.width, image.size.height)
        let sc = maxDim > 0 ? min(1, maxSide / maxDim) : 1
        let sz = CGSize(width: max(1, image.size.width * sc), height: max(1, image.size.height * sc))
        let renderer = UIGraphicsImageRenderer(size: sz)
        let resized = renderer.image { _ in image.draw(in: CGRect(origin: .zero, size: sz)) }
        guard let jpeg = resized.jpegData(compressionQuality: quality) else { return nil }
        return "data:image/jpeg;base64," + jpeg.base64EncodedString()
    }

    static func decodeDataURL(_ dataURL: String) -> UIImage? {
        guard !dataURL.isEmpty else { return nil }
        let b64 = dataURL.components(separatedBy: ",").last ?? dataURL
        guard let data = Data(base64Encoded: b64) else { return nil }
        return UIImage(data: data)
    }
}

/// 跨端同步的个人外观与头像资料（与 Win 端 profile 命名空间字段一致）
struct TodayOSProfileItem: E2EESyncable {
    let id: String
    var name: String
    var avatar: String
    var cover: String
    var wallpaper: String
    var updatedAt: String
}

/// 自定义全局背景图与朋友圈封面设置页
struct WallpaperSettingsPage: View {
    @ObservedObject private var wp = TodayOSWallpaperStore.shared
    @State private var bgPicker: PhotosPickerItem?
    @State private var coverPicker: PhotosPickerItem?
    @State private var msg: String?

    var body: some View {
        LSPage(no: "05.B", en: "WALLPAPER", title: "背景图与封面",
               subtitle: "自定义 App 全局背景图与朋友圈封面，支持 E2EE 跨端同步。") {
            globalWallpaperCard
            momentsCoverCard
            if let msg {
                DSCard(padding: 10) {
                    Text(msg)
                        .font(DS.Typography.small)
                        .foregroundStyle(DS.Palette.brass)
                }
            }
        }
        .onChange(of: bgPicker) { _, item in
            guard let item else { return }
            Task {
                if let data = try? await item.loadTransferable(type: Data.self),
                   let ui = UIImage(data: data) {
                    wp.setWallpaper(ui)
                    msg = "全局背景图已更新，返回任意页面即刻生效"
                }
                bgPicker = nil
            }
        }
        .onChange(of: coverPicker) { _, item in
            guard let item else { return }
            Task {
                if let data = try? await item.loadTransferable(type: Data.self),
                   let ui = UIImage(data: data) {
                    wp.setCover(ui)
                    msg = "朋友圈封面背景图已更新"
                }
                coverPicker = nil
            }
        }
    }

    private var globalWallpaperCard: some View {
        DSCard(padding: 14) {
            VStack(alignment: .leading, spacing: 12) {
                LSCardHeader(kicker: "GLOBAL · App 全局背景图", tag: wp.wallpaperImage == nil ? "默认" : "自定义")

                if let img = wp.wallpaperImage {
                    Image(uiImage: img)
                        .resizable()
                        .scaledToFill()
                        .frame(height: 140)
                        .clipped()
                        .overlay(Color.black.opacity(wp.dimOpacity))
                        .overlay(alignment: .center) {
                            Text("预览效果（当前暗度 \(Int(wp.dimOpacity * 100))%）")
                                .font(DS.Typography.caption)
                                .foregroundStyle(DS.Palette.text1)
                        }
                        .overlay(Rectangle().stroke(DS.Palette.separator, lineWidth: 1))
                }

                HStack(spacing: 10) {
                    PhotosPicker(selection: $bgPicker, matching: .images) {
                        Label("选择全局背景图", systemImage: "photo.on.rectangle")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(LSButtonStyle())

                    if wp.wallpaperImage != nil {
                        Button("恢复默认") {
                            wp.clearWallpaper()
                            msg = "已恢复默认 PRTS 暗黑背景"
                        }
                        .buttonStyle(LSButtonStyle(kind: .ghost))
                    }
                }

                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text("背景暗度遮罩（保证文字清晰）")
                            .font(DS.Typography.caption)
                            .foregroundStyle(DS.Palette.text3)
                        Spacer()
                        Text("\(Int(wp.dimOpacity * 100))%")
                            .font(.system(size: 12, weight: .bold, design: .monospaced))
                            .foregroundStyle(DS.Palette.brass)
                    }
                    Slider(value: Binding(
                        get: { wp.dimOpacity },
                        set: { wp.setDimOpacity($0) }
                    ), in: 0.30...0.92, step: 0.02)
                    .tint(DS.Palette.brass)
                }
            }
        }
    }

    private var momentsCoverCard: some View {
        DSCard(padding: 14) {
            VStack(alignment: .leading, spacing: 12) {
                LSCardHeader(kicker: "MOMENTS · 朋友圈封面背景图", tag: wp.coverImage == nil ? "默认" : "自定义")

                if let cImg = wp.coverImage {
                    Image(uiImage: cImg)
                        .resizable()
                        .scaledToFill()
                        .frame(height: 120)
                        .clipped()
                        .overlay(Rectangle().stroke(DS.Palette.separator, lineWidth: 1))
                }

                HStack(spacing: 10) {
                    PhotosPicker(selection: $coverPicker, matching: .images) {
                        Label("更换朋友圈封面", systemImage: "photo")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(LSButtonStyle(kind: .ghost))

                    if wp.coverImage != nil {
                        Button("恢复默认") {
                            wp.clearCover()
                            msg = "已恢复默认朋友圈封面"
                        }
                        .buttonStyle(LSButtonStyle(kind: .ghost))
                    }
                }
            }
        }
    }
}
