import SwiftUI
import PhotosUI
import UIKit

extension MomentPost: E2EESyncable {}

/// 我的 · 朋友圈动态信息流（支持图文、同步身体状态卡片与 E2EE 端到端加密跨端同步）
struct MomentsFeedPage: View {
    @Environment(\.studyUIStyle) private var uiStyle
    var embeddedInMeTab: Bool = false

    @EnvironmentObject private var store: LocalStore
    @EnvironmentObject private var sync: SyncEngine
    @EnvironmentObject private var auth: AuthStore
    @ObservedObject private var wp = TodayOSWallpaperStore.shared
    @ObservedObject private var moments = MomentsStore.shared
    @ObservedObject private var bodyStore = BodyConditionStore.shared

    @State private var showComposer = false
    @Environment(\.colorScheme) private var scheme
    @State private var commentDrafts: [String: String] = [:]
    @State private var openReplies: Set<String> = []
    @State private var syncQueued = false
    @State private var generation = UUID()
    @State private var deleting: String?
    @State private var showKeySheet = false
    @State private var coverPickerItem: PhotosPickerItem?
    @State private var syncing = false
    @State private var statusBanner: String?

    private var posts: [MomentPost] { moments.activeSpace == store.spaceID ? moments.posts : [] }

    var body: some View {
        LSPage(no: "05", en: "ME · MOMENTS", title: "我的",
               subtitle: "学习日常、身体状态与成长朋友圈 · 端到端加密同步。",
               sideTop: embeddedInMeTab ? "v\(appVersion)" : "E2EE",
               sideBottom: "\(posts.count) 条",
               back: !embeddedInMeTab) {
            coverHeader

            if embeddedInMeTab {
                meQuickToolsStrip
            }

            actionStrip

            if let statusBanner = moments.loadError ?? statusBanner {
                DSCard(padding: 10) {
                    Text(statusBanner)
                        .font(DS.Typography.small)
                        .foregroundStyle(DS.Palette.brass)
                }
            }

            if posts.isEmpty {
                DSCard(padding: 18) {
                    VStack(spacing: 8) {
                        Image(systemName: "sparkles.rectangle.stack")
                            .font(.system(size: 26))
                            .foregroundStyle(DS.Palette.brass)
                        Text("还没有动态，发一条今天的学习打卡或记录身体状态吧")
                            .font(DS.Typography.bodyStrong)
                            .foregroundStyle(DS.Palette.text2)
                        Text("打开健康记录中的同步开关，可在这里回顾身体状态。")
                            .font(DS.Typography.small)
                            .foregroundStyle(DS.Palette.text4)
                            .multilineTextAlignment(.center)
                    }
                    .frame(maxWidth: .infinity)
                }
            } else {
                VStack(spacing: DS.Spacing.sm) {
                    ForEach(posts) { post in
                        momentCard(post)
                    }
                }
            }
        }
        .onChange(of: store.spaceID, initial: true) { _, space in
            generation = UUID()
            syncing = false
            syncQueued = false
            showComposer = false
            showKeySheet = false
            deleting = nil
            coverPickerItem = nil
            statusBanner = nil
            commentDrafts.removeAll()
            openReplies.removeAll()
            moments.loadLocal(from: store)
            bodyStore.activate(spaceID: space)
        }
        .sheet(isPresented: $showComposer) {
            let space = store.spaceID
            let draft = Binding<String>(
                get: { moments.activeSpace == space ? moments.draft : "" },
                set: { value in
                    guard space == store.spaceID else { return }
                    moments.setDraft(value, spaceID: space)
                }
            )
            MomentComposerSheet(authorName: displayName, text: draft) { newPost in
                guard space == store.spaceID, moments.appendPost(newPost, spaceID: space) else { return }
                moments.setDraft("", spaceID: space)
                showComposer = false
                Task { await syncNow(silent: true) }
            }
            .id(space)
        }
        .confirmationDialog("从本机移除这条动态？", isPresented: Binding(
            get: { deleting != nil }, set: { if !$0 { deleting = nil } }
        ), titleVisibility: .visible, presenting: deleting) { id in
            Button("从本机移除", role: .destructive) {
                moments.deletePost(id: id)
                commentDrafts[id] = nil
                openReplies.remove(id)
            }
        } message: { _ in
            Text("云端已有的动态会在下次同步时重新出现。")
        }
        .sheet(isPresented: $showKeySheet) {
            NavigationStack { E2EEKeySettingsPage() }
        }
    }

    private var appVersion: String {
        let v = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.2.0"
        let b = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "116"
        return "\(v) (\(b))"
    }

    private var meQuickToolsStrip: some View {
        HStack(spacing: 8) {
            NavigationLink {
                HealthView()
            } label: {
                quickTile(icon: "heart.text.square.fill", title: "身体状况",
                          sub: bodyStore.latestEntry?.status.rawValue ?? "点击记录",
                          tint: DS.Palette.success)
            }
            .buttonStyle(.plain)

            NavigationLink {
                PersonalLedgerPage()
            } label: {
                quickTile(icon: "wallet.pass.fill", title: "独立记账本",
                          sub: "资产与流水",
                          tint: DS.Palette.brass)
            }
            .buttonStyle(.plain)

            NavigationLink {
                MeSettingsAndDevicePage()
            } label: {
                quickTile(icon: "gearshape.fill", title: "设置与设备",
                          sub: "同步/外观/桌宠",
                          tint: DS.Palette.cold)
            }
            .buttonStyle(.plain)
        }
    }

    private func quickTile(icon: String, title: String, sub: String, tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Image(systemName: icon)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(tint)
                .frame(width: 30, height: 30)
                .background(tint.opacity(0.14))
                .clipShape(RoundedRectangle(cornerRadius: 7))
            Text(title)
                .font(DS.Typography.small.weight(.bold))
                .foregroundStyle(DS.Palette.text1)
                .lineLimit(1)
            Text(sub)
                .font(.system(size: 10))
                .foregroundStyle(DS.Palette.text3)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(11)
        .background(DS.Palette.card)
        .clipShape(RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(tint.opacity(0.28), lineWidth: 1))
    }

    private var displayName: String {
        let name = auth.accountName.trimmingCharacters(in: .whitespacesAndNewlines)
        return name.isEmpty ? "Today OS 用户" : name
    }

    private var coverHeader: some View {
        ZStack(alignment: .bottomTrailing) {
            Color.clear
                .overlay {
                    if let img = wp.coverImage {
                        Image(uiImage: img)
                            .resizable()
                            .scaledToFill()
                    } else {
                        Image(scheme == .light ? "StarWolfMomentsCoverDay" : "StarWolfMomentsCover")
                            .resizable()
                            .scaledToFill()
                    }
                }
                .clipped()
                .overlay {
                    LinearGradient(
                        colors: [Color.black.opacity(0.16), Color.black.opacity(0.66)],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                }
                .frame(height: 158)
                .overlay(alignment: .topLeading) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("TODAY OS · 学习圈")
                            .font(DS.Typography.tag)
                            .foregroundStyle(DS.Palette.brass)
                        Text("学习与生活")
                            .font(DS.Typography.bodyStrong)
                            .foregroundStyle(.white)
                    }
                    .padding(.trailing, 100)
                    .padding(14)
                    .allowsHitTesting(false)
                }
                .overlay(alignment: .topTrailing) {
                    PhotosPicker(selection: $coverPickerItem, matching: .images) {
                        Label("换封面", systemImage: "photo")
                            .font(DS.Typography.tag)
                            .foregroundStyle(.white)
                            .padding(.horizontal, 9)
                            .padding(.vertical, 8)
                            .background(Color.black.opacity(0.58), in: Capsule())
                            .frame(minHeight: 44)
                            .contentShape(Rectangle())
                    }
                    .padding(10)
                }
                .overlay(Rectangle().stroke(DS.Palette.separator, lineWidth: 1))

            HStack(spacing: 10) {
                VStack(alignment: .trailing, spacing: 2) {
                    Text(displayName)
                        .font(DS.Typography.bodyStrong)
                        .foregroundStyle(.white)
                    Text(E2EEKeychain.load(user: auth.effectiveUser).isEmpty ? "本机私密朋友圈" : "AES-256-GCM 已保护")
                        .font(DS.Typography.tag)
                        .foregroundStyle(DS.Palette.brass)
                }
                AvatarButton(size: 52)
            }
            .padding(12)
        }
        .clipShape(RoundedRectangle(cornerRadius: uiStyle == .bento ? 22 : 0, style: .continuous))
        .onChange(of: coverPickerItem) { _, item in
            guard let item else { return }
            let owner = generation
            Task {
                if let data = try? await item.loadTransferable(type: Data.self),
                   let ui = UIImage(data: data) {
                    guard owner == generation, coverPickerItem == item else { return }
                    wp.setCover(ui)
                    statusBanner = "封面背景图已更新"
                    await syncNow(silent: true)
                }
                if owner == generation && coverPickerItem == item { coverPickerItem = nil }
            }
        }
    }

    private var actionStrip: some View {
        HStack(spacing: 8) {
            Button {
                showComposer = true
            } label: {
                Label(moments.draft.isEmpty ? "发动态" : "继续草稿", systemImage: "square.and.pencil")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(LSButtonStyle())
            .disabled(moments.loadError != nil)

            Button {
                Task { await syncNow(silent: false) }
            } label: {
                Label(syncing ? "同步中…" : "加密同步", systemImage: "lock.rotation")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(LSButtonStyle(kind: .ghost))
            .disabled(syncing || moments.loadError != nil)

            Button {
                showKeySheet = true
            } label: {
                Image(systemName: "key.fill")
                    .foregroundStyle(DS.Palette.accent)
                    .frame(width: 40, height: 40)
                    .background(DS.Palette.raised, in: Circle())
            }
            .accessibilityLabel("同步密钥设置")
            .buttonStyle(.plain)
        }
    }

    private func momentCard(_ post: MomentPost) -> some View {
        let isHealth = post.tag == "身体状态"
        return DSCard(padding: 12) {
            HStack(alignment: .top, spacing: 10) {
                if isHealth {
                    ZStack {
                        DS.Palette.success.opacity(0.16)
                        Image(systemName: "waveform.path.ecg")
                            .font(.system(size: 16, weight: .bold))
                            .foregroundStyle(DS.Palette.success)
                    }
                    .frame(width: 38, height: 38)
                    .overlay(Rectangle().stroke(DS.Palette.success.opacity(0.5), lineWidth: 1))
                } else {
                    AvatarButton(size: 38)
                }
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text(post.author)
                            .font(DS.Typography.bodyStrong)
                            .foregroundStyle(isHealth ? DS.Palette.success : DS.Palette.brass)
                        Text("#\(post.tag)")
                            .font(DS.Typography.tag)
                            .foregroundStyle(isHealth ? DS.Palette.success : DS.Palette.text3)
                            .padding(.horizontal, isHealth ? 5 : 0)
                            .padding(.vertical, isHealth ? 1.5 : 0)
                            .background(isHealth ? DS.Palette.success.opacity(0.14) : Color.clear)
                        Spacer()
                        Text(String(post.createdAt.prefix(16)).replacingOccurrences(of: "T", with: " "))
                            .font(DS.Typography.tag)
                            .foregroundStyle(DS.Palette.text4)
                    }

                    if !post.text.isEmpty {
                        Text(post.text)
                            .font(DS.Typography.body)
                            .foregroundStyle(DS.Palette.text1)
                            .lineSpacing(4)
                    }

                    if !post.images.isEmpty {
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 84), spacing: 6)], spacing: 6) {
                            ForEach(Array(post.images.enumerated()), id: \.offset) { _, dataUrl in
                                if let img = decodeDataUrl(dataUrl) {
                                    Image(uiImage: img)
                                        .resizable()
                                        .scaledToFill()
                                        .frame(height: 86)
                                        .clipped()
                                        .overlay(Rectangle().stroke(DS.Palette.separator, lineWidth: 1))
                                }
                            }
                        }
                    }

                    replies(for: post)
                }
            }
        }
    }

    private func decodeDataUrl(_ s: String) -> UIImage? {
        let b64 = s.components(separatedBy: ",").last ?? s
        guard let data = Data(base64Encoded: b64) else { return nil }
        return UIImage(data: data)
    }

    private func replies(for post: MomentPost) -> some View {
        let comments = post.comments ?? []
        let expanded = openReplies.contains(post.id)
        let text = Binding<String>(
            get: { commentDrafts[post.id] ?? "" },
            set: { commentDrafts[post.id] = $0 }
        )
        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Button {
                    moments.toggleStar(id: post.id)
                    Task { await syncNow(silent: true) }
                } label: {
                    Label(post.starred ? "已标星" : "星标", systemImage: post.starred ? "star.fill" : "star")
                }
                .buttonStyle(LSButtonStyle(kind: post.starred ? .primary : .ghost, compact: true))
                Button {
                    if expanded { openReplies.remove(post.id) }
                    else { openReplies.insert(post.id) }
                } label: {
                    Label(expanded ? "收起" : (comments.isEmpty ? "评论" : "评论 \(comments.count)"),
                          systemImage: "bubble.left")
                }
                .buttonStyle(LSButtonStyle(kind: .ghost, compact: true))
                Spacer(minLength: 0)
                Button(role: .destructive) { deleting = post.id } label: {
                    Image(systemName: "trash").frame(width: 32, height: 38)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("从本机移除")
            }
            .lineLimit(1)
            .minimumScaleFactor(0.85)
            if !comments.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(comments.indices.suffix(expanded ? comments.count : 2), id: \.self) { i in
                        Text(comments[i])
                            .font(.subheadline)
                            .foregroundStyle(DS.Palette.text2)
                            .lineLimit(expanded ? nil : 2)
                            .textSelection(.enabled)
                    }
                }
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(DS.Palette.raised, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
            if expanded {
                HStack(alignment: .bottom, spacing: 8) {
                    TextField("写评论", text: text, axis: .vertical)
                        .lineLimit(1...5)
                        .padding(10)
                        .background(DS.Palette.raised, in: RoundedRectangle(cornerRadius: 12))
                    Button("发送") {
                        guard moments.appendComment(text.wrappedValue, id: post.id) else { return }
                        commentDrafts[post.id] = nil
                        Task { await syncNow(silent: true) }
                    }
                    .buttonStyle(LSButtonStyle(compact: true))
                    .disabled(text.wrappedValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
        .padding(.top, 2)
    }

    @MainActor
    private func syncNow(silent: Bool) async {
        if syncing { syncQueued = true; return }
        let owner = store.spaceID
        let request = generation
        let user = auth.effectiveUser
        let pass = E2EEKeychain.load(user: user)
        guard !pass.isEmpty else {
            if !silent { statusBanner = "点钥匙设置当前账号的同步密钥。" }
            return
        }
        let current: @MainActor () -> Bool = {
            request == generation && owner == store.spaceID && owner == moments.activeSpace &&
            store.matchesAccount(user) && user.caseInsensitiveCompare(auth.effectiveUser) == .orderedSame &&
            moments.loadError == nil && E2EEKeychain.load(user: user) == pass
        }
        guard current() else { return }
        syncing = true
        defer {
            if generation == request {
                syncing = false
                if syncQueued {
                    syncQueued = false
                    Task { await syncNow(silent: true) }
                }
            }
        }
        guard let client = await sync.activeClient(), client.user.caseInsensitiveCompare(user) == .orderedSame else {
            if current() { statusBanner = "动态已保存在本机，连上同账号服务后点“加密同步”。" }
            return
        }
        guard current() else { return }
        do {
            let sent = moments.posts
            let merged = try await E2EEVaultClient.syncNamespace(
                "moments", localItems: sent, client: client, passphrase: pass, stillCurrent: current
            )
            guard current() else { return }
            moments.applySync(merged, sent: sent, spaceID: owner)
            guard current() else { return }
            let localAvatarImg = AvatarStore.loadLocalImage(store: store)
                ?? AvatarStore.loadSnapshotImage(store.rawValue(forKey: AvatarStore.snapshotKey))
            let localAvatarDU = localAvatarImg.flatMap { TodayOSWallpaperStore.compressToDataURL($0, maxSide: 240, quality: 0.80) } ?? ""
            let localProf = TodayOSProfileItem(
                id: "main",
                name: displayName,
                avatar: localAvatarDU,
                cover: wp.coverDataURL,
                wallpaper: wp.wallpaperDataURL,
                updatedAt: wp.profileUpdatedAt
            )
            if let mergedProf = try? await E2EEVaultClient.syncNamespace(
                "profile", localItems: [localProf], client: client, passphrase: pass, stillCurrent: current
            ).first, current() {
                if !mergedProf.avatar.isEmpty,
                   mergedProf.avatar != localAvatarDU,
                   let remoteAvatarImg = TodayOSWallpaperStore.decodeDataURL(mergedProf.avatar),
                   let jpeg = remoteAvatarImg.jpegData(compressionQuality: 0.85) {
                    AvatarStore.save(jpeg, store: store)
                }
                if !mergedProf.cover.isEmpty && mergedProf.cover != wp.coverDataURL {
                    wp.setCoverDataURL(mergedProf.cover)
                }
                if !mergedProf.wallpaper.isEmpty && mergedProf.wallpaper != wp.wallpaperDataURL {
                    wp.setWallpaperDataURL(mergedProf.wallpaper)
                }
                wp.touchProfileUpdatedAt(mergedProf.updatedAt)
            }
            if current() { statusBanner = silent ? nil : "已同步 \(posts.count) 条动态" }
        } catch {
            if current() { statusBanner = "动态已保存在本机。\(error.localizedDescription)" }
        }
    }
}

private struct MomentComposerSheet: View {
    let authorName: String
    @Binding var text: String
    var onSave: (MomentPost) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var tag = "学习打卡"
    @State private var pickerItems: [PhotosPickerItem] = []
    @State private var images: [UIImage] = []

    private let tags = ["学习打卡", "日常生活", "心情随笔", "考后复盘", "睡眠状态"]

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    tagSelector
                    editorBox
                    photoPickerButton
                    if !images.isEmpty {
                        selectedImagesGrid
                    }
                }
                .padding(16)
            }
            .background(DS.Palette.canvas.ignoresSafeArea())
            .navigationTitle("发布动态")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(text.isEmpty ? "取消" : "保留文字草稿") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("发布") {
                        let now = MomentPost.timestamp()
                        let encodedImgs = images.compactMap { compressToDataUrl($0) }
                        let post = MomentPost(
                            id: "mom-" + UUID().uuidString.prefix(12).lowercased(),
                            author: authorName,
                            tag: tag,
                            text: text.trimmingCharacters(in: .whitespacesAndNewlines),
                            images: encodedImgs,
                            starred: false,
                            createdAt: now,
                            updatedAt: now
                        )
                        onSave(post)
                    }
                    .disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && images.isEmpty)
                }
            }
            .onChange(of: pickerItems) { _, items in
                Task {
                    for item in items {
                        if let data = try? await item.loadTransferable(type: Data.self),
                           let ui = UIImage(data: data),
                           images.count < 6 {
                            images.append(ui)
                        }
                    }
                    pickerItems = []
                }
            }
        }
    }

    private var tagSelector: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(tags, id: \.self) { t in
                    let isSelected = (tag == t)
                    Button {
                        tag = t
                    } label: {
                        Text("#\(t)")
                            .font(DS.Typography.small)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .foregroundStyle(isSelected ? DS.Palette.text1 : DS.Palette.text3)
                            .background(isSelected ? DS.Palette.accentSoft : DS.Palette.card3)
                            .overlay(Rectangle().stroke(isSelected ? DS.Palette.accent : DS.Palette.separator, lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private var editorBox: some View {
        TextEditor(text: $text)
            .font(DS.Typography.body)
            .foregroundStyle(DS.Palette.text1)
            .scrollContentBackground(.hidden)
            .frame(minHeight: 130)
            .padding(10)
            .background(DS.Palette.card3)
            .overlay(Rectangle().stroke(DS.Palette.separator, lineWidth: 1))
    }

    private var photoPickerButton: some View {
        PhotosPicker(selection: $pickerItems, maxSelectionCount: 6, matching: .images) {
            Label("添加配图（最多 6 张，自动压缩加密）", systemImage: "photo.on.rectangle.angled")
                .frame(maxWidth: .infinity)
                .padding(.vertical, 10)
                .foregroundStyle(DS.Palette.text2)
                .background(DS.Palette.card3)
                .overlay(Rectangle().stroke(DS.Palette.separator, lineWidth: 1))
        }
    }

    private var selectedImagesGrid: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 76), spacing: 6)], spacing: 6) {
            ForEach(Array(images.enumerated()), id: \.offset) { idx, ui in
                Image(uiImage: ui)
                    .resizable().scaledToFill()
                    .frame(height: 76).clipped()
                    .overlay(alignment: .topTrailing) {
                        Button {
                            images.remove(at: idx)
                        } label: {
                            Image(systemName: "xmark")
                                .font(.system(size: 9, weight: .bold))
                                .foregroundStyle(.white)
                                .padding(4).background(Color.black.opacity(0.7))
                        }
                        .buttonStyle(.plain)
                    }
            }
        }
    }

    private func compressToDataUrl(_ image: UIImage) -> String? {
        let maxSide: CGFloat = 720
        let sc = min(1, maxSide / max(image.size.width, image.size.height))
        let newSize = CGSize(width: max(1, image.size.width * sc), height: max(1, image.size.height * sc))
        let renderer = UIGraphicsImageRenderer(size: newSize)
        let resized = renderer.image { _ in image.draw(in: CGRect(origin: .zero, size: newSize)) }
        guard let jpeg = resized.jpegData(compressionQuality: 0.72) else { return nil }
        return "data:image/jpeg;base64," + jpeg.base64EncodedString()
    }
}
