import SwiftUI
import PhotosUI

/// 方形头像按钮：点一下选相册，选完直接进裁剪，保存后本地与主存档同时更新。
struct AvatarButton: View {
    @EnvironmentObject private var store: LocalStore
    @EnvironmentObject private var auth: AuthStore

    var size: CGFloat = 46

    @State private var image: UIImage?
    @State private var pickerPresented = false
    @State private var pickedItem: PhotosPickerItem?
    @State private var cropSource: UIImage?
    @State private var errorText: String?

    var body: some View {
        Button {
            pickerPresented = true
        } label: {
            face
        }
        .buttonStyle(.plain)
        .photosPicker(isPresented: $pickerPresented, selection: $pickedItem, matching: .images)
        .onChange(of: pickedItem) { _, item in
            guard let item else { return }
            Task {
                defer { pickedItem = nil }
                guard let data = try? await item.loadTransferable(type: Data.self),
                      let ui = UIImage(data: data) else {
                    errorText = "这张图片读取失败，换一张试试。"
                    return
                }
                cropSource = AvatarStore.normalize(ui)
            }
        }
        .sheet(isPresented: Binding(get: { cropSource != nil },
                                    set: { if !$0 { cropSource = nil } })) {
            if let source = cropSource {
                AvatarCropView(source: source) { jpeg in
                    AvatarStore.save(jpeg, store: store)
                    image = UIImage(data: jpeg)
                    TodayOSWallpaperStore.shared.touchProfileUpdatedAt()
                    // 登录后同一张头像上传云端，各端同步；未登录只留本机。
                    guard auth.isSignedIn else { return }
                    Task {
                        if let failure = await auth.uploadAvatar(jpeg) {
                            errorText = failure
                        }
                    }
                }
            }
        }
        .alert("头像提示", isPresented: Binding(get: { errorText != nil },
                                              set: { if !$0 { errorText = nil } })) {
            Button("知道了", role: .cancel) { errorText = nil }
        } message: {
            Text(errorText ?? "")
        }
        .contextMenu {
            Button("恢复默认头像", role: .destructive) {
                AvatarStore.reset(store: store)
                image = nil
                if auth.isSignedIn {
                    Task { await auth.deleteRemoteAvatar() }
                }
            }
        }
        .task { load() }
        .onChange(of: store.dataVersion) { _, _ in
            // 其它设备（含 E2EE profile 同步）更新头像后即时刷新。
            load()
        }
        .onChange(of: auth.avatarVersion) { _, _ in
            // 登录 / 换设备后云端头像落到本地，这里重新读一次。
            load()
        }
        .onChange(of: store.spaceID) { _, _ in
            // 换账号即换本机头像文件，不能继续显示上一个账号的。
            load()
        }
    }

    private var face: some View {
        ZStack {
            DS.Palette.card3
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
            } else {
                Text(initials)
                    .font(.system(size: size * 0.34, weight: .bold, design: .monospaced))
                    .foregroundStyle(DS.Palette.text2)
            }
        }
        .frame(width: size, height: size)
        .clipShape(CutCornerShape(cut: size * 0.18))
        .overlay {
            CutCornerShape(cut: size * 0.18).stroke(DS.Palette.hairline, lineWidth: 1)
        }
        .overlay(alignment: .bottomTrailing) {
            Image(systemName: "pencil")
                .font(.system(size: size * 0.2, weight: .semibold))
                .foregroundStyle(DS.Palette.text2)
                .frame(width: size * 0.32, height: size * 0.32)
                .background(DS.Palette.card3)
                .overlay {
                    Rectangle().stroke(DS.Palette.hairline, lineWidth: 1)
                }
                .offset(x: 3, y: 3)
        }
    }

    private var initials: String {
        let trimmed = auth.accountName.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? "SH" : String(trimmed.prefix(2)).uppercased()
    }

    private func load() {
        image = AvatarStore.loadLocalImage(store: store)
            ?? AvatarStore.loadSnapshotImage(store.rawValue(forKey: AvatarStore.snapshotKey))
    }
}

/// 拖拽 + 双指缩放的方形裁剪。
struct AvatarCropView: View {
    let source: UIImage
    var onSave: (Data) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var scale: CGFloat = 1
    @State private var scaleStart: CGFloat = 1
    @State private var offset: CGSize = .zero
    @State private var offsetStart: CGSize = .zero
    @State private var failure: String?

    var body: some View {
        GeometryReader { geo in
            let side = max(180, min(geo.size.width, geo.size.height - 190))

            ZStack {
                Color(hex: 0x070708).ignoresSafeArea()

                VStack(spacing: DS.Layout.gutter) {
                    VStack(spacing: DS.Spacing.xs) {
                        Text("调整头像")
                            .font(DS.Typography.reading.weight(.bold))
                            .foregroundStyle(DS.Palette.text1)
                        Text("拖动与双指缩放，框内区域会存成 512×512")
                            .font(DS.Typography.small)
                            .foregroundStyle(DS.Palette.text4)
                    }
                    .padding(.top, DS.Spacing.control)

                    ZStack {
                        Image(uiImage: source)
                            .resizable()
                            .scaledToFill()
                            .frame(width: side, height: side)
                            .scaleEffect(scale)
                            .offset(offset)
                        Rectangle()
                            .stroke(Color.white.opacity(0.14), lineWidth: 1)
                        Rectangle()
                            .fill(DS.Palette.accent.opacity(0.14))
                            .frame(height: 1)
                        Rectangle()
                            .fill(DS.Palette.accent.opacity(0.14))
                            .frame(width: 1)
                    }
                    .frame(width: side, height: side)
                    .clipped()
                    .contentShape(Rectangle())
                    .gesture(
                        DragGesture()
                            .onChanged { value in
                                offset = CGSize(width: offsetStart.width + value.translation.width,
                                                height: offsetStart.height + value.translation.height)
                            }
                            .onEnded { _ in offsetStart = offset }
                    )
                    .simultaneousGesture(
                        MagnificationGesture()
                            .onChanged { value in
                                scale = min(4, max(1, scaleStart * value))
                            }
                            .onEnded { _ in scaleStart = scale }
                    )

                    if let failure {
                        Text(failure)
                            .font(DS.Typography.small)
                            .foregroundStyle(DS.Palette.danger)
                    }

                    HStack(spacing: DS.Spacing.sm) {
                        Button {
                            dismiss()
                        } label: {
                            Text("取消").frame(maxWidth: .infinity)
                        }
                        .buttonStyle(LSButtonStyle(kind: .ghost))

                        Button {
                            save(side: side)
                        } label: {
                            Text("保存头像").frame(maxWidth: .infinity)
                        }
                        .buttonStyle(LSButtonStyle())
                    }
                    .padding(.top, DS.Spacing.xxs)

                    Spacer(minLength: 0)
                }
                .padding(.horizontal, DS.Spacing.airy)
            }
        }
        .studyToneColorScheme()
    }

    private func save(side: CGFloat) {
        guard let cropped = AvatarStore.cropSquare(source,
                                                   viewSide: side,
                                                   userScale: scale,
                                                   offset: offset),
              let jpeg = AvatarStore.jpegUnderLimit(cropped) else {
            failure = "裁剪失败，换一张图片试试。"
            return
        }
        onSave(jpeg)
        dismiss()
    }
}
