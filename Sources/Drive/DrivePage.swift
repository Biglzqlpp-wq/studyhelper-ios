import SwiftUI
import UIKit
import UniformTypeIdentifiers

// MARK: - 云盘状态

@MainActor
final class DriveStore: ObservableObject {
    enum LoadState: Equatable {
        case idle
        case loading
        case ready
        case failed(String)
    }

    weak var sync: SyncEngine?
    weak var archive: LocalStore?
    private var listRequest = UUID()

    private(set) var service: DriveService?

    @Published private(set) var state: LoadState = .idle
    @Published private(set) var files: [DriveFile] = []
    @Published private(set) var folders: [DriveFolder] = []
    @Published private(set) var breadcrumb: [DriveBreadcrumb] = []
    @Published private(set) var folderId = ""
    @Published private(set) var parentId = ""
    @Published private(set) var totalFiles = 0
    @Published private(set) var shares: [DriveShare] = []
    @Published private(set) var usedBytes: Int64 = 0
    @Published private(set) var quotaBytes: Int64 = 0
    @Published private(set) var maxUploadBytes: Int64 = 0
    @Published private(set) var chunkBytes = 4 * 1024 * 1024
    @Published private(set) var errorText: String?

    @Published var searchText = ""
    @Published var filter: DriveFilter = .all

    var visibleFiles: [DriveFile] {
        let keyword = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return files.filter { file in
            filter.matches(file) && (keyword.isEmpty || file.name.lowercased().contains(keyword))
        }
    }

    /// 文件夹只在「全部 + 无搜索」时展示，搜索结果只列文件。
    var visibleFolders: [DriveFolder] {
        guard filter == .all else { return [] }
        let keyword = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return folders.filter { keyword.isEmpty || $0.name.lowercased().contains(keyword) }
    }

    var pathText: String {
        breadcrumb.map { $0.name }.joined(separator: " / ")
    }

    var quotaRatio: Double {
        guard quotaBytes > 0 else { return 0 }
        return min(max(Double(usedBytes) / Double(quotaBytes), 0), 1)
    }

    var limits: DriveLimits {
        DriveLimits(usedBytes: usedBytes,
                    quotaBytes: quotaBytes,
                    maxUploadBytes: maxUploadBytes)
    }

    func setError(_ message: String) {
        errorText = message
    }

    func load(silent: Bool = false) async {
        guard let sync else {
            state = .failed("同步引擎未就绪，请重新进入云盘。")
            return
        }
        let ticket = UUID()
        listRequest = ticket
        let owner = archive?.spaceID
        let endpoint = await sync.examEndpoint()
        guard ticket == listRequest, !Task.isCancelled, owner == archive?.spaceID else { return }
        guard let owner, let endpoint, !endpoint.token.isEmpty,
              LocalStore.space(owner, matchesAccount: endpoint.user) else {
            service = nil
            state = .failed("请在设置中连接当前学习账号，然后刷新云盘。")
            return
        }

        if !silent, files.isEmpty { state = .loading }
        errorText = nil
        let service = DriveService(baseURL: endpoint.baseURL,
                                   user: endpoint.user,
                                   token: endpoint.token)
        self.service = service

        do {
            let requested = folderId.isEmpty ? "root" : folderId
            let response = try await service.list(folder: requested)
            guard ticket == listRequest, !Task.isCancelled, owner == archive?.spaceID else { return }
            usedBytes = response.usedBytes
            quotaBytes = response.quotaBytes
            maxUploadBytes = response.maxUploadBytes
            if response.chunkBytes > 0 { chunkBytes = response.chunkBytes }
            files = response.files.sorted { $0.sortDate > $1.sortDate }
            folders = response.folders
            breadcrumb = response.breadcrumb
            folderId = response.folderId
            parentId = response.parentId
            totalFiles = response.totalFiles
            shares = response.shares
            state = .ready
        } catch {
            guard ticket == listRequest, !Task.isCancelled, owner == archive?.spaceID else { return }
            let message = DriveErrorText.describe(error)
            if !folderId.isEmpty, message.contains("文件夹不存在") {
                // 当前目录已被别的端删除：退回根目录重试一次。
                folderId = ""
                await load(silent: silent)
                return
            }
            if let api = error as? APIError, case .unauthorized = api {
                self.service = nil
                state = .failed("登录已过期，请在设置中重新登录后刷新云盘。")
            } else {
                state = .failed("云盘加载失败：\(message)")
            }
        }
    }

    // MARK: - 目录导航与整理

    func open(_ id: String) {
        guard id != folderId else { return }
        folderId = id
        searchText = ""
        filter = .all
        Task { await load() }
    }

    @discardableResult
    func createFolder(name: String) async -> Bool {
        guard let service else {
            setError("尚未连接服务端，暂时不能新建文件夹。")
            return false
        }
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            setError("文件夹名不能为空。")
            return false
        }
        do {
            _ = try await service.createFolder(name: trimmed, parent: folderId)
            await load(silent: true)
            return true
        } catch {
            setError("新建文件夹失败：\(DriveErrorText.describe(error))")
            return false
        }
    }

    func renameFolder(_ folder: DriveFolder, to name: String) async {
        guard let service else {
            setError("尚未连接服务端，暂时不能重命名。")
            return
        }
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            setError("文件夹名不能为空。")
            return
        }
        do {
            try await service.renameFolder(id: folder.id, name: trimmed)
            await load(silent: true)
        } catch {
            setError("重命名文件夹失败：\(DriveErrorText.describe(error))")
        }
    }

    func deleteFolder(_ folder: DriveFolder) async {
        guard let service else {
            setError("尚未连接服务端，暂时不能删除。")
            return
        }
        do {
            try await service.deleteFolder(id: folder.id, force: folder.hasContent)
            await load(silent: true)
        } catch {
            setError("删除文件夹失败：\(DriveErrorText.describe(error))")
        }
    }

    func rename(_ file: DriveFile, to name: String) async {
        guard let service else {
            setError("尚未连接服务端，暂时不能重命名。")
            return
        }
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            setError("文件名不能为空。")
            return
        }
        do {
            _ = try await service.rename(id: file.id, name: trimmed)
            await load(silent: true)
        } catch {
            setError("重命名失败：\(DriveErrorText.describe(error))")
        }
    }

    func delete(_ file: DriveFile) async {
        guard let service else {
            setError("尚未连接服务端，暂时不能删除。")
            return
        }
        do {
            try await service.delete(id: file.id)
            await load(silent: true)
        } catch {
            setError("删除失败：\(DriveErrorText.describe(error))")
        }
    }

    func revoke(_ share: DriveShare) async {
        guard let service else {
            setError("尚未连接服务端，暂时不能撤销分享。")
            return
        }
        do {
            try await service.revokeShare(id: share.id)
            await load(silent: true)
        } catch {
            setError("撤销分享失败：\(DriveErrorText.describe(error))")
        }
    }
}

// MARK: - 云盘页面

struct DrivePage: View {
    @EnvironmentObject private var archive: LocalStore

    var body: some View {
        AccountDrivePage(owner: archive.spaceID).id(archive.spaceFileToken)
    }
}

private struct AccountDrivePage: View {
    let owner: String
    @EnvironmentObject private var sync: SyncEngine
    @EnvironmentObject private var archive: LocalStore
    @State private var readerInputs: [StudyReaderInput] = []
    @State private var showReader = false
    @State private var baseline: DriveFile?
    @StateObject private var store = DriveStore()
    @StateObject private var uploader = DriveUploader()

    @State private var showImporter = false
    @State private var previewTarget: DrivePreviewTarget?
    @State private var readingTarget: DriveReaderTarget?
    @State private var shareTarget: DriveFile?
    @State private var renameTarget: DriveFile?
    @State private var renameText = ""
    @State private var deleteTarget: DriveFile?
    @State private var revokeTarget: DriveShare?
    @State private var sharedFile: DriveShareFile?
    @State private var loadingFileID: String?

    @State private var showFolderCreate = false
    @State private var folderNameText = ""
    @State private var folderRenameTarget: DriveFolder?
    @State private var folderRenameText = ""
    @State private var folderDeleteTarget: DriveFolder?
    @State private var moveTarget: DriveFile?

    var body: some View {
        LSPage(no: "17",
               en: "DRIVE",
               title: "云盘",
               subtitle: "学习资料上传、在线阅读与链接分享。",
               sideTop: "\(store.files.count) FILES",
               sideBottom: DriveFormat.bytes(store.usedBytes)) {
            readerActions
            storageCard
            folderNavCard
            uploadCard
            if let errorText = store.errorText {
                ErrorBanner(message: errorText)
            }
            searchCard
            foldersSection
            filesSection
            shareSection
        }
        .fullScreenCover(isPresented:$showReader,onDismiss:{ readerInputs = [] }) {
            OfflineStudyView(reader:true,inputs:readerInputs)
        }
        .onDisappear {
            if archive.spaceID != owner { uploader.retire() }
        }
        .task {
            await setup()
        }
        .refreshable {
            await store.load(silent: true)
        }
        .onChange(of: uploader.completedCount) { _, _ in
            Task { await store.load(silent: true) }
        }
        .fileImporter(isPresented: $showImporter,
                      allowedContentTypes: [.item],
                      allowsMultipleSelection: true) { result in
            handleImport(result)
        }
        .fullScreenCover(item: $readingTarget) { target in
            DriveReaderView(target: target)
        }
        .fullScreenCover(item: $previewTarget) { target in
            if let service = store.service {
                DrivePreviewView(target: target, service: service)
            } else {
                DriveOfflineView()
            }
        }
        .sheet(item: $shareTarget) { file in
            if let service = store.service {
                DriveShareCreateSheet(file: file, service: service) {
                    Task { await store.load(silent: true) }
                }
            }
        }
        .sheet(item: $sharedFile) { item in
            DriveActivityView(url: item.url)
        }
        .sheet(item: $moveTarget) { file in
            if let service = store.service {
                DriveMoveSheet(file: file,
                               service: service,
                               currentFolderId: store.folderId) {
                    Task { await store.load(silent: true) }
                }
            }
        }
        .alert("重命名文件", isPresented: renameBinding) {
            TextField("文件名", text: $renameText)
            Button("取消", role: .cancel) { renameTarget = nil }
            Button("保存") {
                if let file = renameTarget {
                    let name = renameText
                    Task {
                        await store.rename(file, to: name)
                        renameTarget = nil
                    }
                }
            }
        } message: {
            Text("只修改云盘里的显示名，文件内容不变。")
        }
        .confirmationDialog("删除文件", isPresented: deleteBinding, titleVisibility: .visible) {
            Button("删除 \(deleteTarget?.name ?? "")", role: .destructive) {
                if let file = deleteTarget {
                    Task {
                        await store.delete(file)
                        deleteTarget = nil
                    }
                }
            }
            Button("取消", role: .cancel) { deleteTarget = nil }
        } message: {
            Text("删除后无法恢复，已经生成的分享链接也会失效。")
        }
        .confirmationDialog("撤销分享", isPresented: revokeBinding, titleVisibility: .visible) {
            Button("撤销链接", role: .destructive) {
                if let share = revokeTarget {
                    Task {
                        await store.revoke(share)
                        revokeTarget = nil
                    }
                }
            }
            Button("取消", role: .cancel) { revokeTarget = nil }
        } message: {
            Text("撤销后，已经发出去的链接会立即失效。")
        }
    }

    // MARK: - 空间与上传

    private var readerActions: some View {
        VStack(alignment:.leading,spacing:DS.Spacing.control) {
            Button { readerInputs = []; showReader = true } label: {
                Label("本地与对照阅读", systemImage:"book.pages")
            }.disabled(loadingFileID != nil)
            if let baseline {
                Button { self.baseline = nil } label: {
                    Label("取消对照 · " + baseline.name,systemImage:"xmark.circle").lineLimit(1)
                }
            }
        }
    }

    private var storageCard: some View {
        DSCard {
            VStack(alignment: .leading, spacing: DS.Spacing.sm) {
                LSCardHeader(kicker: "STORAGE / 空间",
                             tag: store.service == nil ? "OFFLINE" : "CLOUD")
                LSProgressBar(value: store.quotaRatio,
                              tint: store.quotaRatio > 0.9 ? DS.Palette.danger : DS.Palette.accent)
                LSProgressMeta(left: "已用 \(DriveFormat.bytes(store.usedBytes))",
                               right: "配额 \(DriveFormat.bytes(store.quotaBytes))")
                HStack(spacing: DS.Spacing.tight) {
                    Chip(text: "单文件 \(DriveFormat.bytes(store.maxUploadBytes))")
                    Chip(text: "分片 \(DriveFormat.bytes(Int64(store.chunkBytes)))")
                    Spacer(minLength: 4)
                    Button {
                        Task { await store.load(silent: true) }
                    } label: {
                        Image(systemName: "arrow.clockwise")
                            .font(DS.Typography.micro.weight(.medium))
                            .foregroundStyle(DS.Palette.text3)
                            .frame(width: 26, height: 24)
                            .overlay(Rectangle().stroke(DS.Palette.separator, lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("刷新云盘")
                }
            }
        }
    }

    private var folderNavCard: some View {
        DSCard {
            VStack(alignment: .leading, spacing: DS.Spacing.sm) {
                LSCardHeader(kicker: "FOLDERS / 目录",
                             tag: store.folderId.isEmpty ? "ROOT" : "LEVEL \(max(store.breadcrumb.count - 1, 1))")
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: DS.Spacing.xs) {
                        ForEach(Array(store.breadcrumb.enumerated()), id: \.element.id) { index, crumb in
                            if index > 0 {
                                Text("/")
                                    .font(DS.Typography.label)
                                    .foregroundStyle(DS.Palette.text5)
                            }
                            Button {
                                store.open(crumb.id)
                            } label: {
                                Text(crumb.name)
                                    .font(DS.Typography.small)
                                    .foregroundStyle(crumb.id == store.folderId ? DS.Palette.accent : DS.Palette.text3)
                                    .lineLimit(1)
                            }
                            .buttonStyle(.plain)
                        }
                        Button {
                            folderNameText = ""
                            showFolderCreate = true
                        } label: {
                            HStack(spacing: DS.Spacing.xs) {
                                Image(systemName: "folder.badge.plus")
                                    .font(DS.Typography.micro)
                                Text("新建文件夹")
                                    .font(DS.Typography.label)
                            }
                            .foregroundStyle(DS.Palette.text2)
                            .padding(.horizontal, DS.Spacing.sm)
                            .padding(.vertical, DS.Spacing.xs)
                            .overlay(Rectangle().stroke(DS.Palette.separator, lineWidth: 1))
                        }
                        .buttonStyle(.plain)
                        .padding(.leading, DS.Spacing.tight)
                    }
                }
                Text("共 \(store.totalFiles) 个文件；上传会保存到「\(store.pathText)」。")
                    .font(DS.Typography.label)
                    .foregroundStyle(DS.Palette.text5)
                    .lineSpacing(2)
            }
        }
        .alert("新建文件夹", isPresented: $showFolderCreate) {
            TextField("文件夹名", text: $folderNameText)
            Button("取消", role: .cancel) { folderNameText = "" }
            Button("创建") {
                let name = folderNameText
                Task { _ = await store.createFolder(name: name) }
            }
        } message: {
            Text("建在当前目录：\(store.pathText)")
        }
    }

    private var uploadCard: some View {
        DSCard {
            VStack(alignment: .leading, spacing: DS.Spacing.control) {
                LSCardHeader(kicker: "UPLOAD / 上传",
                             tag: uploader.running ? "UPLOADING" : "QUEUE")

                HStack(spacing: DS.Spacing.sm) {
                    Button {
                        showImporter = true
                    } label: {
                        HStack(spacing: DS.Spacing.tight) {
                            Image(systemName: "doc.badge.plus")
                                .font(DS.Typography.micro)
                            Text("选择文件")
                        }
                    }
                    .buttonStyle(LSButtonStyle(kind: .primary, compact: true))
                    .disabled(store.service == nil || store.state != .ready)

                    if !uploader.items.isEmpty {
                        Button {
                            uploader.clearFinished()
                        } label: {
                            Text("清理已完成")
                        }
                        .buttonStyle(LSButtonStyle(kind: .ghost, compact: true))
                    }

                    Spacer(minLength: 4)

                    if uploader.running {
                        Button {
                            uploader.cancelCurrent()
                        } label: {
                            Text("取消当前")
                        }
                        .buttonStyle(LSButtonStyle(kind: .danger, compact: true))
                    }
                }

                if uploader.items.isEmpty {
                    Text("文件会保存到「\(store.pathText)」；支持多选，按 4MB 分片顺序串行上传，失败会中止并显示原因。")
                        .font(DS.Typography.small)
                        .foregroundStyle(DS.Palette.text5)
                        .lineSpacing(3)
                } else {
                    VStack(spacing: 0) {
                        ForEach(uploader.items) { item in
                            uploadRow(item)
                        }
                    }
                }

                if let message = uploader.errorText {
                    ErrorBanner(message: message)
                }
            }
        }
    }

    private func uploadRow(_ item: DriveUploader.Item) -> some View {
        VStack(alignment: .leading, spacing: DS.Spacing.xs) {
            HStack(spacing: DS.Spacing.tight) {
                Text(item.name)
                    .font(DS.Typography.small)
                    .foregroundStyle(DS.Palette.text2)
                    .lineLimit(1)
                Spacer(minLength: 4)
                Text(item.statusText)
                    .font(DS.Typography.label)
                    .foregroundStyle(statusColor(item.status))
                    .lineLimit(1)
            }
            if item.status == .uploading {
                LSProgressBar(value: item.progress, height: 2)
            }
        }
        .padding(.vertical, DS.Spacing.xs)
    }

    private func statusColor(_ status: DriveUploader.Item.Status) -> Color {
        switch status {
        case .waiting: return DS.Palette.text4
        case .uploading: return DS.Palette.accent
        case .done: return DS.Palette.success
        case .cancelled: return DS.Palette.text5
        case .failed: return DS.Palette.danger
        }
    }

    // MARK: - 搜索与筛选

    private var searchCard: some View {
        DSCard {
            VStack(alignment: .leading, spacing: DS.Spacing.control) {
                HStack(spacing: DS.Spacing.tight) {
                    Image(systemName: "magnifyingglass")
                        .font(DS.Typography.micro)
                        .foregroundStyle(DS.Palette.text4)
                    TextField("搜索文件名", text: $store.searchText)
                        .font(DS.Typography.body)
                        .foregroundStyle(DS.Palette.text1)
                        .tint(DS.Palette.accent)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    if !store.searchText.isEmpty {
                        Button {
                            store.searchText = ""
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .font(DS.Typography.micro)
                                .foregroundStyle(DS.Palette.text5)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, DS.Spacing.control)
                .padding(.vertical, DS.Spacing.sm)
                .background(Color.white.opacity(0.025))
                .overlay(Rectangle().stroke(DS.Palette.separator, lineWidth: 1))

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: DS.Spacing.tight) {
                        ForEach(DriveFilter.allCases) { item in
                            filterChip(item)
                        }
                    }
                }
            }
        }
    }

    private func filterChip(_ item: DriveFilter) -> some View {
        let active = store.filter == item
        return Button {
            store.filter = item
        } label: {
            Text(item.title)
                .font(DS.Typography.small)
                .foregroundStyle(active ? DS.Palette.text1 : DS.Palette.text3)
                .padding(.horizontal, DS.Spacing.control)
                .padding(.vertical, DS.Spacing.tight)
                .background(active ? DS.Palette.accentSoft : Color.white.opacity(0.02))
                .overlay {
                    Rectangle().stroke(active ? DS.Palette.accent.opacity(0.52) : DS.Palette.separator,
                                       lineWidth: 1)
                }
        }
        .buttonStyle(.plain)
    }

    // MARK: - 文件列表

    @ViewBuilder
    private var foldersSection: some View {
        if !store.visibleFolders.isEmpty {
            LSSection(index: "01", title: "文件夹", trailing: "\(store.visibleFolders.count)")
            DSCard(padding: DS.Spacing.md) {
                VStack(spacing: 0) {
                    ForEach(store.visibleFolders) { folder in
                        folderRow(folder)
                    }
                }
            }
        }
    }

    private func folderRow(_ folder: DriveFolder) -> some View {
        HStack(spacing: DS.Spacing.sm) {
            Button {
                store.open(folder.id)
            } label: {
                HStack(spacing: DS.Spacing.control) {
                    Image(systemName: "folder.fill")
                        .font(DS.Typography.body)
                        .foregroundStyle(DS.Palette.warning)
                        .frame(width: 28, height: 28)
                    VStack(alignment: .leading, spacing: DS.Spacing.xs) {
                        Text(folder.name)
                            .font(DS.Typography.bodyStrong)
                            .foregroundStyle(DS.Palette.text1)
                            .lineLimit(2)
                            .multilineTextAlignment(.leading)
                        Text(folder.summaryText)
                            .font(DS.Typography.label)
                            .foregroundStyle(DS.Palette.text5)
                    }
                    Spacer(minLength: 4)
                    Image(systemName: "chevron.right")
                        .font(DS.Typography.micro.weight(.semibold))
                        .foregroundStyle(DS.Palette.text5)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            Menu {
                Button {
                    folderRenameTarget = folder
                    folderRenameText = folder.name
                } label: {
                    Label("重命名", systemImage: "pencil")
                }
                Button(role: .destructive) {
                    folderDeleteTarget = folder
                } label: {
                    Label("删除", systemImage: "trash")
                }
            } label: {
                Image(systemName: "ellipsis")
                    .font(DS.Typography.small.weight(.medium))
                    .foregroundStyle(DS.Palette.text4)
                    .frame(width: 30, height: 30)
                    .contentShape(Rectangle())
            }
        }
        .padding(.vertical, DS.Spacing.sm)
        .overlay(alignment: .bottom) {
            Rectangle().fill(DS.Palette.separator).frame(height: 1)
        }
        .alert("重命名文件夹", isPresented: folderRenameBinding(folder)) {
            TextField("文件夹名", text: $folderRenameText)
            Button("取消", role: .cancel) {
                if folderRenameTarget?.id == folder.id { folderRenameTarget = nil }
            }
            Button("保存") {
                let name = folderRenameText
                Task {
                    await store.renameFolder(folder, to: name)
                    folderRenameTarget = nil
                }
            }
        } message: {
            Text("只改显示名，里面文件和已生成的分享链接都不受影响。")
        }
        .confirmationDialog("删除文件夹", isPresented: folderDeleteBinding(folder), titleVisibility: .visible) {
            Button(folder.hasContent ? "仍然删除" : "删除", role: .destructive) {
                Task {
                    await store.deleteFolder(folder)
                    folderDeleteTarget = nil
                }
            }
            Button("取消", role: .cancel) { folderDeleteTarget = nil }
        } message: {
            if folder.hasContent {
                Text("「\(folder.name)」里还有 \(folder.totalFiles) 个文件、\(folder.totalFolders) 个子文件夹。删除会一起清空，相关分享链接立即失效，且不可恢复。")
            } else {
                Text("「\(folder.name)」是空文件夹，删除后不可恢复。")
            }
        }
    }

    private func folderRenameBinding(_ folder: DriveFolder) -> Binding<Bool> {
        Binding(get: { folderRenameTarget?.id == folder.id },
                set: { if !$0, folderRenameTarget?.id == folder.id { folderRenameTarget = nil } })
    }

    private func folderDeleteBinding(_ folder: DriveFolder) -> Binding<Bool> {
        Binding(get: { folderDeleteTarget?.id == folder.id },
                set: { if !$0, folderDeleteTarget?.id == folder.id { folderDeleteTarget = nil } })
    }

    @ViewBuilder
    private var filesSection: some View {
        LSSection(index: "02",
                  title: store.filter == .all && store.searchText.isEmpty ? "全部文件" : "筛选结果",
                  trailing: "\(store.visibleFiles.count)")

        // .idle 是首帧（.task 还没开始跑）：按加载中处理，避免先闪「云盘还是空的」。
        if store.state == .loading || store.state == .idle, store.files.isEmpty {
            DSCard {
                HStack(spacing: DS.Spacing.control) {
                    ProgressView().tint(DS.Palette.accent)
                    Text("正在读取云盘…")
                        .font(DS.Typography.small)
                        .foregroundStyle(DS.Palette.text3)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        } else if case .failed(let message) = store.state, store.files.isEmpty {
            DSCard {
                ErrorBanner(message: message) {
                    Task { await store.load() }
                }
            }
        } else if store.visibleFolders.isEmpty && store.visibleFiles.isEmpty {
            DSCard {
                EmptyStateView(icon: "externaldrive",
                               title: emptyTitle,
                               message: emptyMessage)
            }
        } else {
            DSCard(padding: DS.Spacing.md) {
                VStack(spacing: 0) {
                    ForEach(store.visibleFiles) { file in
                        fileRow(file)
                    }
                }
            }
        }
    }

    private var emptyTitle: String {
        if !store.searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return "没有匹配的文件"
        }
        if store.filter != .all {
            return "这个分类下还没有文件"
        }
        if !store.folderId.isEmpty {
            return "这个文件夹是空的"
        }
        return "云盘还是空的"
    }

    private var emptyMessage: String {
        if !store.searchText.isEmpty || store.filter != .all {
            return "换一个关键词或类型再试。"
        }
        if !store.folderId.isEmpty {
            return "点上面的「选择文件」，上传会保存到「\(store.pathText)」。"
        }
        return "点上面的「选择文件」上传第一份资料；文本文件支持像小说一样分页阅读。"
    }

    private func fileRow(_ file: DriveFile) -> some View {
        HStack(spacing: DS.Spacing.sm) {
            Button {
                openPrimary(file)
            } label: {
                HStack(spacing: DS.Spacing.control) {
                    LSIconBadge(systemName: file.kind.icon, size: 28)
                    VStack(alignment: .leading, spacing: DS.Spacing.xs) {
                        Text(file.name)
                            .font(DS.Typography.bodyStrong)
                            .foregroundStyle(DS.Palette.text1)
                            .lineLimit(2)
                            .multilineTextAlignment(.leading)
                        HStack(spacing: DS.Spacing.xs) {
                            Chip(text: file.kind.label, tint: kindTint(file.kind))
                            Text("\(file.sizeText) · \(file.timeText)")
                                .font(DS.Typography.label)
                                .foregroundStyle(DS.Palette.text5)
                                .lineLimit(1)
                        }
                    }
                    Spacer(minLength: 4)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if loadingFileID == file.id {
                ProgressView()
                    .tint(DS.Palette.accent)
                    .frame(width: 30, height: 30)
            } else {
                Menu {
                    Button {
                        openPrimary(file)
                    } label: {
                        Label(file.kind == .text ? "阅读" : "预览",
                              systemImage: file.kind == .text ? "book" : "eye")
                    }
                    if ["txt","md","log","epub","cbz","zip","png","jpeg","jpg","gif","webp","pdf"].contains((file.name as NSString).pathExtension.lowercased()) {
                        if baseline == nil {
                            Button("选为对照资料",systemImage:"rectangle.split.2x1") { baseline = file }
                        }
                        Button(baseline == nil || baseline?.id == file.id ? "在阅读窗打开" : "与已选资料对照",
                               systemImage:"book.pages") {
                            Task { await readTogether(file) }
                        }.disabled(loadingFileID != nil)
                    }
                    Button {
                        Task { await download(file) }
                    } label: {
                        Label("下载并分享", systemImage: "square.and.arrow.down")
                    }
                    Button {
                        shareTarget = file
                    } label: {
                        Label("生成分享链接", systemImage: "link")
                    }
                    Button {
                        moveTarget = file
                    } label: {
                        Label("移动到…", systemImage: "folder")
                    }
                    Button {
                        renameTarget = file
                        renameText = file.name
                    } label: {
                        Label("重命名", systemImage: "pencil")
                    }
                    Divider()
                    Button(role: .destructive) {
                        deleteTarget = file
                    } label: {
                        Label("删除", systemImage: "trash")
                    }
                } label: {
                    Image(systemName: "ellipsis")
                        .font(DS.Typography.small.weight(.medium))
                        .foregroundStyle(DS.Palette.text4)
                        .frame(width: 30, height: 30)
                        .contentShape(Rectangle())
                }
            }
        }
        .padding(.vertical, DS.Spacing.sm)
        .overlay(alignment: .bottom) {
            Rectangle().fill(DS.Palette.separator).frame(height: 1)
        }
    }

    private func kindTint(_ kind: DriveKind) -> Color {
        switch kind {
        case .text: return DS.Palette.brass
        case .image: return DS.Palette.success
        case .video: return DS.Palette.cold
        case .pdf: return DS.Palette.rust
        case .audio: return DS.Palette.warning
        case .file: return DS.Palette.text4
        }
    }

    // MARK: - 分享管理

    @ViewBuilder
    private var shareSection: some View {
        LSSection(index: "03", title: "分享链接", trailing: "\(store.shares.count)")

        DSCard(padding: DS.Spacing.md) {
            if store.shares.isEmpty {
                EmptyStateView(icon: "link",
                               title: "还没有分享链接",
                               message: "在文件的「⋯」菜单里选「生成分享链接」，可选择 1 / 7 / 30 天或永久。")
            } else {
                VStack(spacing: 0) {
                    ForEach(store.shares) { share in
                        DriveShareRow(share: share,
                                      urlText: shareURLText(share),
                                      canRead: canReadShare(share),
                                      onCopy: {
                                          UIPasteboard.general.string = shareURLText(share)
                                      },
                                      onOpen: {
                                          if let url = URL(string: shareURLText(share)) {
                                              UIApplication.shared.open(url)
                                          }
                                      },
                                      onRead: {
                                          openShareReader(share)
                                      },
                                      onRevoke: {
                                          revokeTarget = share
                                      })
                    }
                }
            }
        }
    }

    private func canReadShare(_ share: DriveShare) -> Bool {
        let ext = (share.name as NSString).pathExtension.lowercased()
        return ["txt", "md", "markdown", "log", "csv"].contains(ext)
    }

    private func shareURLText(_ share: DriveShare) -> String {
        store.service?.absoluteURL(share.url)?.absoluteString ?? share.url
    }

    // MARK: - 打开与操作

    private func openPrimary(_ file: DriveFile) {
        guard let service = store.service else {
            store.setError("尚未连接服务端，请稍后再试。")
            return
        }
        if file.kind == .text {
            readingTarget = DriveReaderTarget(title: file.name,
                                              storageKey: file.id,
                                              fileID: file.id,
                                              service: service)
        } else {
            previewTarget = DrivePreviewTarget(file: file)
        }
    }

    private func openShareReader(_ share: DriveShare) {
        guard let service = store.service else {
            store.setError("尚未连接服务端，请稍后再试。")
            return
        }
        readingTarget = DriveReaderTarget(title: share.name,
                                          storageKey: "share:\(share.id)",
                                          fileID: share.fileId,
                                          service: service)
    }

    @MainActor
    private func readTogether(_ file: DriveFile) async {
        guard let service = store.service, loadingFileID == nil else { return }
        let space = archive.spaceID
        var documents = [file]
        if let baseline, baseline.id != file.id { documents.insert(baseline,at:0) }
        guard documents.allSatisfy({ $0.size <= 12 * 1024 * 1024 }) else {
            store.setError("单份超过 12 MB，请先下载，再从本地打开。")
            return
        }
        loadingFileID = file.id
        defer { loadingFileID = nil }
        do {
            var inputs: [StudyReaderInput] = []
            for document in documents {
                let input = try await service.readingInput(document)
                guard !Task.isCancelled, archive.spaceID == space,
                      store.service?.user == service.user, store.service?.token == service.token,
                      store.service?.baseURL == service.baseURL else { return }
                inputs.append(input)
            }
            readerInputs = inputs
            baseline = nil
            showReader = true
        } catch {
            if archive.spaceID == space { store.setError("读取失败，请刷新云盘或下载后从本地打开。") }
        }
    }

    @MainActor
    private func download(_ file: DriveFile) async {
        guard let service = store.service, loadingFileID == nil else { return }
        loadingFileID = file.id
        defer { loadingFileID = nil }
        do {
            let url = try await service.download(file)
            guard archive.spaceID == owner, store.service?.user == service.user,
                  store.service?.token == service.token, store.service?.baseURL == service.baseURL else { return }
            sharedFile = DriveShareFile(url: url)
        } catch {
            store.setError("下载失败：\(DriveErrorText.describe(error))")
        }
    }

    private func handleImport(_ result: Result<[URL], Error>) {
        switch result {
        case .success(let urls):
            guard let service = store.service else {
                store.setError("尚未连接服务端，暂时不能上传。")
                return
            }
            guard !urls.isEmpty else { return }
            var limits = store.limits
            limits.pendingBytes = uploader.pendingBytes
            let folder = store.folderId
            Task {
                guard owner == archive.spaceID, LocalStore.space(owner, matchesAccount: service.user) else { return }
                await uploader.enqueue(urls: urls,
                                       service: service,
                                       limits: limits,
                                       folder: folder)
            }
        case .failure(let error):
            store.setError("选择文件失败：\(error.localizedDescription)")
        }
    }

    @MainActor
    private func setup() async {
        store.sync = sync
        store.archive = archive
        await store.load()
    }

    // MARK: - 弹窗绑定

    private var renameBinding: Binding<Bool> {
        Binding(get: { renameTarget != nil },
                set: { if !$0 { renameTarget = nil } })
    }

    private var deleteBinding: Binding<Bool> {
        Binding(get: { deleteTarget != nil },
                set: { if !$0 { deleteTarget = nil } })
    }

    private var revokeBinding: Binding<Bool> {
        Binding(get: { revokeTarget != nil },
                set: { if !$0 { revokeTarget = nil } })
    }
}

// MARK: - 移动文件

private struct DriveMoveRow: Identifiable {
    let id: String
    let name: String
    let depth: Int
}

struct DriveMoveSheet: View {
    let file: DriveFile
    let service: DriveService
    let currentFolderId: String
    let onMoved: () -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var rows: [DriveMoveRow] = []
    @State private var target = ""
    @State private var loading = true
    @State private var saving = false
    @State private var errorText: String?

    var body: some View {
        LSWrapped {
            VStack(alignment: .leading, spacing: DS.Spacing.md) {
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: DS.Spacing.xxs) {
                        Text("移动文件")
                            .font(DS.Typography.sectionTitle)
                            .foregroundStyle(DS.Palette.text1)
                        Text(file.name)
                            .font(DS.Typography.label)
                            .foregroundStyle(DS.Palette.text5)
                            .lineLimit(1)
                    }
                    Spacer(minLength: 8)
                    Button("关闭") { dismiss() }
                        .buttonStyle(LSButtonStyle(kind: .ghost, compact: true))
                }

                if let errorText {
                    ErrorBanner(message: errorText)
                }

                ScrollView {
                    VStack(spacing: 0) {
                        if loading {
                            HStack(spacing: DS.Spacing.sm) {
                                ProgressView().tint(DS.Palette.accent)
                                Text("正在读取文件夹…")
                                    .font(DS.Typography.small)
                                    .foregroundStyle(DS.Palette.text3)
                            }
                            .padding(.vertical, DS.Layout.section)
                        } else {
                            ForEach(rows) { row in
                                Button {
                                    target = row.id
                                } label: {
                                    HStack(spacing: DS.Spacing.sm) {
                                        Image(systemName: row.id.isEmpty ? "externaldrive" : "folder")
                                            .font(DS.Typography.small)
                                            .foregroundStyle(row.id == target ? DS.Palette.accent : DS.Palette.text4)
                                        Text(row.name)
                                            .font(DS.Typography.small)
                                            .foregroundStyle(row.id == target ? DS.Palette.accent : DS.Palette.text2)
                                            .lineLimit(1)
                                        Spacer(minLength: 4)
                                        if row.id == target {
                                            Image(systemName: "checkmark")
                                                .font(DS.Typography.micro.weight(.semibold))
                                                .foregroundStyle(DS.Palette.accent)
                                        }
                                    }
                                    .padding(.leading, CGFloat(row.depth) * 16 + 4)
                                    .padding(.horizontal, DS.Spacing.control)
                                    .padding(.vertical, DS.Spacing.control)
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                                .overlay(alignment: .bottom) {
                                    Rectangle().fill(DS.Palette.separator).frame(height: 1)
                                }
                            }
                        }
                    }
                    .overlay(Rectangle().stroke(DS.Palette.separator, lineWidth: 1))
                }
                .frame(maxHeight: 360)

                Text("分享链接只绑定文件本身，移动后仍然有效。")
                    .font(DS.Typography.label)
                    .foregroundStyle(DS.Palette.text5)

                HStack(spacing: DS.Spacing.sm) {
                    Button("取消") { dismiss() }
                        .buttonStyle(LSButtonStyle(kind: .ghost))
                    Button {
                        Task { await move() }
                    } label: {
                        Text(saving ? "移动中…" : "移动到这里")
                    }
                    .buttonStyle(LSButtonStyle(kind: .primary))
                    .disabled(saving || loading || target == currentFolderId)
                }
            }
            .padding(DS.Spacing.lg)
        }
        .task { await load() }
    }

    private func load() async {
        loading = true
        errorText = nil
        target = currentFolderId
        do {
            let all = try await service.allFolders()
            var byParent: [String: [DriveFolder]] = [:]
            for item in all {
                byParent[item.parentId, default: []].append(item)
            }
            var built: [DriveMoveRow] = [DriveMoveRow(id: "", name: "根目录", depth: 0)]
            func walk(_ parent: String, _ depth: Int) {
                for item in (byParent[parent] ?? []).sorted(by: { $0.name < $1.name }) {
                    built.append(DriveMoveRow(id: item.id, name: item.name, depth: depth))
                    walk(item.id, depth + 1)
                }
            }
            walk("", 1)
            rows = built
        } catch {
            errorText = "文件夹读取失败：\(DriveErrorText.describe(error))"
        }
        loading = false
    }

    private func move() async {
        saving = true
        errorText = nil
        do {
            try await service.move(id: file.id, folder: target)
            onMoved()
            dismiss()
        } catch {
            errorText = "移动失败：\(DriveErrorText.describe(error))"
        }
        saving = false
    }
}

// MARK: - 服务不可用时的兜底

private struct DriveOfflineView: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        LSWrapped {
            VStack(spacing: DS.Spacing.md) {
                EmptyStateView(icon: "externaldrive.badge.exclamationmark",
                               title: "服务连接不可用",
                               message: "返回后下拉刷新，或到「我的 → 设置」检查服务端地址。")
                Button {
                    dismiss()
                } label: {
                    Text("返回云盘")
                }
                .buttonStyle(LSButtonStyle(kind: .ghost))
            }
            .padding(DS.Spacing.lg)
        }
    }
}
