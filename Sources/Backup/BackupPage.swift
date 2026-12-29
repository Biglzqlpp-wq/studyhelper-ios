import SwiftUI
import UIKit

struct BackupPage: View {
    @EnvironmentObject private var store: LocalStore
    @StateObject private var backup = LocalBackupManager.shared

    @State private var note = ""
    @State private var pendingRestore: LocalBackupMeta?
    @State private var shareFile: BackupShareFile?
    @State private var legacy: [LegacyBackupFile] = []
    @State private var pendingLegacy: LegacyBackupFile?
    @State private var message: String?

    var body: some View {
        LSPage(no: "BK", en: "VERSION HISTORY", title: "本地版本",
               subtitle: "每天自动留一份，误删或大考前都能退回来。",
               sideTop: "\(backup.entries.count) 份", sideBottom: "LOCAL") {

            createCard
            latestCard

            if backup.entries.isEmpty {
                EmptyStateView(icon: "clock.arrow.circlepath",
                               title: "还没有本地快照",
                               message: "点上面的「立即留一份」创建第一份；之后每天第一次打开 App 会自动留档。")
            } else {
                ForEach(backup.entries) { entry in
                    entryCard(entry)
                }
            }

            if !legacy.isEmpty {
                LSSection(index: "02", title: "同步前旧档", trailing: "\(legacy.count)")
                ForEach(legacy) { file in
                    legacyCard(file)
                }
            }

            DSCard {
                VStack(alignment: .leading, spacing: DS.Spacing.tight) {
                    Text("关于「重装恢复」")
                        .font(DS.Typography.label)
                        .foregroundStyle(DS.Palette.text4)
                    Text("快照存在 App 自己的 Documents 里。删除 App 会连带删掉这些文件；如果系统 iCloud 备份开着，重装后可从备份恢复整包数据。想更稳妥，用每一行的「导出」把快照 JSON 存到「文件」App 或 iCloud Drive。")
                        .font(DS.Typography.small)
                        .foregroundStyle(DS.Palette.text3)
                        .lineSpacing(3)
                }
            }
        }
        .onAppear {
            backup.prepare(spaceID: store.spaceID)
            reloadLegacy()
        }
        .onChange(of:store.spaceID) { _, _ in
            pendingRestore = nil; pendingLegacy = nil; shareFile = nil; note = ""; message = nil
            backup.prepare(spaceID:store.spaceID)
            reloadLegacy()
        }
        .confirmationDialog("恢复当前账号的同步前快照？", isPresented: Binding(
            get: { pendingLegacy != nil }, set: { if !$0 { pendingLegacy = nil } }
        ), titleVisibility:.visible) {
            Button("备份当前版本后恢复", role:.destructive) {
                guard let file = pendingLegacy, owned(file.name), let data = try? Data(contentsOf:file.url) else {
                    message = "账号或快照已变化，请重新核对。"; return
                }
                do {
                    try store.restoreSnapshotData(data)
                    message = "已恢复，当前版本已备份。"
                } catch { message = error.localizedDescription }
                pendingLegacy = nil
                reloadLegacy()
            }
            Button("取消",role:.cancel) { pendingLegacy = nil }
        }
        .sheet(item: $shareFile) { file in
            BackupActivityView(url: file.url)
        }
        .confirmationDialog("恢复这份快照？",
                            isPresented: Binding(get: { pendingRestore != nil },
                                                 set: { if !$0 { pendingRestore = nil } }),
                            titleVisibility: .visible) {
            Button("恢复并覆盖当前存档", role: .destructive) {
                guard let meta = pendingRestore else { return }
                let ok = backup.restore(meta, store: store)
                message = ok ? "已恢复到 \(meta.dateText) 的存档，下一次同步会以这份为准上传。" : "恢复失败：\(backup.lastError ?? "未知错误")"
                pendingRestore = nil
                reloadLegacy()
            }
            Button("取消", role: .cancel) { pendingRestore = nil }
        } message: {
            if let meta = pendingRestore {
                Text("当前存档会先自动留一份「恢复前留档」；计划、错题、词汇、成绩都会回到 \(meta.dateText)。")
            }
        }
        .alert("本地版本", isPresented: Binding(get: { message != nil },
                                              set: { if !$0 { message = nil } })) {
            Button("好", role: .cancel) { message = nil }
        } message: {
            Text(message ?? "")
        }
    }

    private var createCard: some View {
        DSCard {
            VStack(alignment: .leading, spacing: DS.Spacing.sm) {
                LSCardHeader(kicker: "SNAPSHOT / 立即留档", tag: "\(backup.entries.count)/40")
                TextField("备注（可留空，例如：期中考试前 / 改计划前）", text: $note)
                    .font(DS.Typography.body)
                    .foregroundStyle(DS.Palette.text1)
                    .padding(DS.Spacing.control)
                    .background(DS.Palette.card3)
                Button {
                    if backup.capture(store: store, note: note, kind: .manual) != nil {
                        note = ""
                        message = "已留档。"
                    } else {
                        message = "留档失败：\(backup.lastError ?? "当前没有可备份的存档")"
                    }
                } label: {
                    Text("立即留一份").frame(maxWidth: .infinity)
                }
                .buttonStyle(LSButtonStyle())
                .disabled(!store.hasData)
                if let error = backup.lastError {
                    Text(error)
                        .font(DS.Typography.small)
                        .foregroundStyle(DS.Palette.warning)
                }
            }
        }
    }

    @ViewBuilder
    private var latestCard: some View {
        if let latest = backup.entries.first {
            DSCard {
                HStack(spacing: DS.Spacing.md) {
                    LSIconBadge(systemName: latest.kind.icon, size: 34)
                    VStack(alignment: .leading, spacing: DS.Spacing.xxs) {
                        Text("最近一份 · \(latest.dateText)")
                            .font(DS.Typography.bodyStrong)
                            .foregroundStyle(DS.Palette.text1)
                        Text("\(latest.taskCount) 个任务 · \(latest.mistakeCount) 道错题 · \(latest.sizeText)")
                            .font(DS.Typography.small)
                            .foregroundStyle(DS.Palette.text4)
                    }
                    Spacer(minLength: 4)
                    LSTag(text: latest.kind.title, tone: .cold)
                }
            }
        }
    }

    private func entryCard(_ entry: LocalBackupMeta) -> some View {
        DSCard(padding: DS.Spacing.md) {
            VStack(alignment: .leading, spacing: DS.Spacing.sm) {
                HStack(spacing: DS.Spacing.sm) {
                    Image(systemName: entry.kind.icon)
                        .font(DS.Typography.caption.weight(.semibold))
                        .foregroundStyle(DS.Palette.text3)
                    VStack(alignment: .leading, spacing: DS.Spacing.xxs) {
                        Text(entry.dateText)
                            .font(DS.Typography.bodyStrong)
                            .foregroundStyle(DS.Palette.text1)
                        Text("\(entry.kind.title) · rev \(entry.rev) · \(entry.taskCount) 任务 · \(entry.mistakeCount) 错题")
                            .font(DS.Typography.small)
                            .foregroundStyle(DS.Palette.text4)
                    }
                    Spacer(minLength: 4)
                    Text(entry.sizeText)
                        .font(DS.Typography.label)
                        .foregroundStyle(DS.Palette.text5)
                }
                if !entry.note.isEmpty {
                    Text(entry.note)
                        .font(DS.Typography.small)
                        .foregroundStyle(DS.Palette.text3)
                        .lineSpacing(2)
                }
                HStack(spacing: DS.Spacing.sm) {
                    Button("恢复") { pendingRestore = entry }
                        .buttonStyle(LSButtonStyle(kind: .ghost, compact: true))
                    Button("导出") {
                        if let url = backup.shareURL(entry) {
                            shareFile = BackupShareFile(url: url)
                        } else {
                            message = "导出失败：快照文件不存在。"
                        }
                    }
                    .buttonStyle(LSButtonStyle(kind: .ghost, compact: true))
                    Spacer()
                    Button("删除", role: .destructive) {
                        backup.delete(entry)
                    }
                    .font(DS.Typography.small)
                    .foregroundStyle(DS.Palette.danger)
                }
            }
        }
    }

    private func legacyCard(_ file: LegacyBackupFile) -> some View {
        DSCard(padding: DS.Spacing.md) {
            HStack(spacing: DS.Spacing.sm) {
                VStack(alignment: .leading, spacing: DS.Spacing.xxs) {
                    Text(file.name)
                        .font(DS.Typography.bodyStrong)
                        .foregroundStyle(DS.Palette.text1)
                        .lineLimit(1)
                    Text("旧版同步前自动留档 · \(file.sizeText)")
                        .font(DS.Typography.small)
                        .foregroundStyle(DS.Palette.text4)
                }
                Spacer(minLength: 4)
                Button("恢复") { if owned(file.name) { pendingLegacy = file } }
                .buttonStyle(LSButtonStyle(kind: .ghost, compact: true))
                Button("导出") {
                    if owned(file.name) { shareFile = BackupShareFile(url: file.url) }
                }
                .buttonStyle(LSButtonStyle(kind: .ghost, compact: true))
            }
        }
    }

    private func owned(_ name: String) -> Bool {
        let prefix = store.spaceFileToken + "-"
        guard name.hasPrefix(prefix) else { return false }
        let suffix = String(name.dropFirst(prefix.count))
        return suffix.range(of: #"^\d{4}-\d{2}-\d{2}T\d{2}-\d{2}-\d{2}Z(-[a-fA-F0-9-]{36})?\.json$"#, options:.regularExpression) != nil
    }

    private func reloadLegacy() {
        let dir = store.legacyBackupsDirectory
        let names = (try? FileManager.default.contentsOfDirectory(atPath: dir.path)) ?? []
        legacy = names
            .filter { owned($0) }
            .sorted(by: >)
            .prefix(20)
            .map { name in
                let url = dir.appendingPathComponent(name)
                let size = (try? Data(contentsOf: url).count) ?? 0
                return LegacyBackupFile(url: url, name: name, sizeText: ByteCountFormatter.string(fromByteCount: Int64(size), countStyle: .file))
            }
    }
}

private struct LegacyBackupFile: Identifiable {
    let url: URL
    let name: String
    let sizeText: String
    var id: String { url.path }
}

private struct BackupShareFile: Identifiable {
    let url: URL
    var id: String { url.path }
}

private struct BackupActivityView: UIViewControllerRepresentable {
    let url: URL

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: [url], applicationActivities: nil)
    }

    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}
