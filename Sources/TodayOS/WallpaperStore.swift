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

    private(set) var space = ""
    private(set) var wallpaperDataURL = ""
    private(set) var coverDataURL = ""
    private(set) var profileUpdatedAt = "2020-01-01T00:00:00.000Z"
    @Published private(set) var wallpaperImage: UIImage?
    @Published private(set) var coverImage: UIImage?
    @Published private(set) var dimOpacity: Double = 0.76
    private var backgroundWork: Task<Void,Never>?
    private var coverWork: Task<Void,Never>?

    private init() {}
    private func key(_ name:String) -> String { name+"."+space }

    func activate(_ next:String) {
        guard space != next, !next.isEmpty else {return}
        space=next
        let defaults=UserDefaults.standard
        let dim=defaults.double(forKey:key(Self.dimKey))
        dimOpacity=(0.25...0.95).contains(dim) ? dim : 0.76
        profileUpdatedAt=defaults.string(forKey:key(Self.profileUpdatedKey)) ?? "2020-01-01T00:00:00.000Z"
        apply(defaults.string(forKey:key(Self.wallpaperKey)) ?? "",cover:false)
        apply(defaults.string(forKey:key(Self.coverKey)) ?? "",cover:true)
    }

    // The old device-wide keys have no provable owner. Never include them in a profile automatically.
    var canReuseLegacy:Bool {
        let defaults=UserDefaults.standard
        return !space.isEmpty && coverDataURL.isEmpty && wallpaperDataURL.isEmpty &&
            defaults.string(forKey:"todayos.background.legacyOwner") == nil &&
            (defaults.object(forKey:Self.wallpaperKey) != nil || defaults.object(forKey:Self.coverKey) != nil)
    }
    func reuseLegacy() {
        guard canReuseLegacy else {return}
        let defaults=UserDefaults.standard
        defaults.set(space,forKey:"todayos.background.legacyOwner")
        if let url=defaults.string(forKey:Self.wallpaperKey) { setWallpaperDataURL(url) }
        if let url=defaults.string(forKey:Self.coverKey) { setCoverDataURL(url) }
        if let dim=defaults.object(forKey:Self.dimKey) as? Double {setDimOpacity(dim)}
        touchProfileUpdatedAt()
    }

    private func apply(_ raw:String,cover:Bool) {
        if cover {
            coverWork?.cancel()
            coverDataURL=raw
            coverImage=nil
        } else {
            backgroundWork?.cancel()
            wallpaperDataURL=raw
            wallpaperImage=nil
        }
        guard !raw.isEmpty else {return}
        let owner=space
        let work=Task { [weak self] in
            let image = await Task.detached(priority:.utility) {
                TodayOSWallpaperStore.decodeDataURL(raw)
            }.value
            guard !Task.isCancelled, let self, owner == self.space else {return}
            if cover { self.coverImage=image } else { self.wallpaperImage=image }
        }
        if cover { coverWork=work } else { backgroundWork=work }
    }

    func touchProfileUpdatedAt(_ iso:String? = nil) {
        guard !space.isEmpty else {return}
        let ts = iso ?? ISO8601DateFormatter().string(from:.now)
        profileUpdatedAt=ts
        UserDefaults.standard.set(ts,forKey:key(Self.profileUpdatedKey))
    }
    func setWallpaper(_ image: UIImage) {
        if let url=Self.compressToDataURL(image,maxSide:1440,quality:0.76) {
            setWallpaperDataURL(url)
            touchProfileUpdatedAt()
        }
    }
    func setCover(_ image: UIImage) {
        if let url=Self.compressToDataURL(image,maxSide:1280,quality:0.76) {
            setCoverDataURL(url)
            touchProfileUpdatedAt()
        }
    }
    func setWallpaperDataURL(_ url:String) {
        guard !space.isEmpty, url != wallpaperDataURL else {return}
        apply(url,cover:false)
        UserDefaults.standard.set(url,forKey:key(Self.wallpaperKey))
    }
    func setCoverDataURL(_ url:String) {
        guard !space.isEmpty, url != coverDataURL else {return}
        apply(url,cover:true)
        UserDefaults.standard.set(url,forKey:key(Self.coverKey))
    }
    func clearWallpaper() { setWallpaperDataURL(""); touchProfileUpdatedAt() }
    func clearCover() { setCoverDataURL(""); touchProfileUpdatedAt() }
    func setDimOpacity(_ val: Double) {
        let clamped=min(0.95,max(0.25,val))
        guard dimOpacity != clamped, !space.isEmpty else {return}
        dimOpacity=clamped
        UserDefaults.standard.set(clamped,forKey:key(Self.dimKey))
    }

    static func compressToDataURL(_ image: UIImage, maxSide: CGFloat, quality: CGFloat) -> String? {
        let maxDim = max(image.size.width, image.size.height)
        let sc = maxDim > 0 ? min(1, maxSide / maxDim) : 1
        let sz = CGSize(width: max(1, image.size.width * sc), height: max(1, image.size.height * sc))
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let renderer = UIGraphicsImageRenderer(size: sz,format:format)
        let resized = renderer.image { _ in image.draw(in: CGRect(origin: .zero, size: sz)) }
        guard let jpeg = resized.jpegData(compressionQuality: quality) else { return nil }
        return "data:image/jpeg;base64," + jpeg.base64EncodedString()
    }

    nonisolated static func decodeDataURL(_ dataURL: String) -> UIImage? {
        guard !dataURL.isEmpty, dataURL.utf8.count <= 12_000_000 else { return nil }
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
            if wp.canReuseLegacy {
                DSCard {
                    VStack(alignment:.leading,spacing:DS.Layout.inset) {
                        Text("旧版背景未标记账号。仅在确认属于自己时导入，之后会随当前账号同步。").font(.callout)
                        Button("导入旧版背景与封面") { wp.reuseLegacy() }.buttonStyle(LSButtonStyle(kind:.ghost))
                    }
                }
            }
            globalWallpaperCard
            momentsCoverCard
            if let msg {
                DSCard(padding: DS.Spacing.control) {
                    Text(msg)
                        .font(DS.Typography.small)
                        .foregroundStyle(DS.Palette.brass)
                }
            }
        }
        .onChange(of: bgPicker) { _, item in
            guard let item else { return }
            let owner=wp.space
            Task {
                if let data = try? await item.loadTransferable(type: Data.self),
                   owner==wp.space, bgPicker == item, let ui=UIImage(data:data) {
                    wp.setWallpaper(ui)
                    msg = "全局背景图已更新，返回任意页面即刻生效"
                }
                if wp.space==owner && bgPicker == item { bgPicker = nil }
            }
        }
        .onChange(of: coverPicker) { _, item in
            guard let item else { return }
            let owner=wp.space
            Task {
                if let data = try? await item.loadTransferable(type: Data.self),
                   owner==wp.space, coverPicker == item, let ui=UIImage(data:data) {
                    wp.setCover(ui)
                    msg = "朋友圈封面背景图已更新"
                }
                if wp.space==owner && coverPicker == item { coverPicker = nil }
            }
        }
    }

    private var globalWallpaperCard: some View {
        DSCard(padding: DS.Layout.gutter) {
            VStack(alignment: .leading, spacing: DS.Spacing.md) {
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

                HStack(spacing: DS.Spacing.control) {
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

                VStack(alignment: .leading, spacing: DS.Spacing.xs) {
                    HStack {
                        Text("背景暗度遮罩（保证文字清晰）")
                            .font(DS.Typography.caption)
                            .foregroundStyle(DS.Palette.text3)
                        Spacer()
                        Text("\(Int(wp.dimOpacity * 100))%")
                            .font(DS.Typography.small.monospaced().weight(.bold))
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
        DSCard(padding: DS.Layout.gutter) {
            VStack(alignment: .leading, spacing: DS.Spacing.md) {
                LSCardHeader(kicker: "MOMENTS · 朋友圈封面背景图", tag: wp.coverImage == nil ? "默认" : "自定义")

                if let cImg = wp.coverImage {
                    Image(uiImage: cImg)
                        .resizable()
                        .scaledToFill()
                        .frame(height: 120)
                        .clipped()
                        .overlay(Rectangle().stroke(DS.Palette.separator, lineWidth: 1))
                }

                HStack(spacing: DS.Spacing.control) {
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
