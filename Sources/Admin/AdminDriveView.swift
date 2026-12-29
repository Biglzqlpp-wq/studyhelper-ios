import SwiftUI

/// 云盘清理：用量统计 + 安全清理临时残留、孤儿文件与过期分享。
/// 不会删除任何仍在索引里的用户文件。
struct AdminDriveView: View {
    @EnvironmentObject private var sync: SyncEngine

    @State private var phase: AdminPhase = .idle
    @State private var usage: AdminDriveUsage?
    @State private var busy = false
    @State private var notice: String?
    @State private var confirmMode: String?

    private let modes: [(String, String, String)] = [
        ("all", "清理全部安全项", "临时残留 + 孤儿文件 + 过期分享"),
        ("tmp", "只清临时残留", "上传中断留下的临时文件（1 小时前）"),
        ("orphan", "只清孤儿文件", "索引里已不引用的文件块"),
        ("shares", "只清过期分享", "已过有效期的分享链接")
    ]

    var body: some View {
        LSPage(no: "04", en: "DRIVE", title: "云盘清理",
               subtitle: "只清安全项，不动仍在索引里的用户文件。",
               sideTop: "STORAGE", sideBottom: usage.map { AdminFormat.bytes($0.totalBytes) } ?? "—") {
            switch phase {
            case .idle, .loading:
                AdminLoadingCard(text: "统计云盘用量…")
            case .failed(let message):
                AdminErrorCard(text: message, retry: { Task { await load() } })
            case .ready:
                if let usage {
                    statCard(usage)
                    userList(usage)
                }
            }

            LSSection(index: "01", title: "清理动作", trailing: "CLEAN")
                .padding(.top, DS.Layout.gutter)

            VStack(spacing: DS.Spacing.sm) {
                ForEach(modes, id: \.0) { item in
                    Button {
                        confirmMode = item.0
                    } label: {
                        HStack(spacing: DS.Spacing.sm) {
                            VStack(alignment: .leading, spacing: DS.Spacing.xxs) {
                                Text(item.1)
                                    .font(DS.Typography.bodyStrong)
                                    .foregroundStyle(DS.Palette.text2)
                                Text(item.2)
                                    .font(DS.Typography.caption)
                                    .foregroundStyle(DS.Palette.text4)
                            }
                            Spacer(minLength: 0)
                            if busy { ProgressView().controlSize(.mini) }
                        }
                        .padding(.horizontal, DS.Spacing.control)
                        .padding(.vertical, DS.Spacing.sm)
                        .frame(maxWidth: .infinity)
                        .background(DS.Palette.card3.opacity(0.55))
                        .overlay(Rectangle().stroke(DS.Palette.separator, lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                    .disabled(busy)
                }
            }

            if let notice {
                AdminNotice(text: notice, tint: notice.hasPrefix("已") ? DS.Palette.success : DS.Palette.danger)
                    .padding(.top, DS.Spacing.control)
            }
        }
        .task { await load() }
        .alert("确认清理", isPresented: Binding(
            get: { confirmMode != nil },
            set: { if !$0 { confirmMode = nil } }
        )) {
            Button("开始清理", role: .destructive) {
                if let mode = confirmMode {
                    confirmMode = nil
                    Task { await clean(mode) }
                }
            }
            Button("取消", role: .cancel) { confirmMode = nil }
        } message: {
            Text("只会删除临时残留、孤儿文件或过期分享，正在使用的文件不受影响。")
        }
    }

    private func statCard(_ usage: AdminDriveUsage) -> some View {
        DSCard {
            VStack(alignment: .leading, spacing: 0) {
                AdminKVRow(label: "总占用", value: AdminFormat.bytes(usage.totalBytes),
                           tint: DS.Palette.text1)
                AdminKVRow(label: "文件总数", value: "\(usage.totalFiles ?? 0) 个")
                AdminKVRow(label: "临时残留", value: "\(usage.tmpFiles ?? 0) 个 · \(AdminFormat.bytes(usage.tmpBytes))")
                AdminKVRow(label: "孤儿文件", value: "\(usage.orphanFiles ?? 0) 个 · \(AdminFormat.bytes(usage.orphanBytes))")
                AdminKVRow(label: "过期分享", value: "\(usage.expiredShares ?? 0) 条", last: true)
            }
        }
    }

    private func userList(_ usage: AdminDriveUsage) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            LSSection(index: "00", title: "账号用量", trailing: "BY USER")
                .padding(.top, DS.Layout.gutter)

            DSCard {
                VStack(alignment: .leading, spacing: 0) {
                    let users = usage.users ?? []
                    if users.isEmpty {
                        Text("暂无云盘数据。")
                            .font(DS.Typography.small)
                            .foregroundStyle(DS.Palette.text4)
                            .padding(.vertical, DS.Spacing.tight)
                    } else {
                        ForEach(Array(users.enumerated()), id: \.element.id) { index, row in
                            AdminKVRow(label: row.user,
                                       value: "\(row.files) 个 · \(AdminFormat.bytes(row.bytes))",
                                       last: index == users.count - 1)
                        }
                    }
                }
            }
        }
    }

    private func load() async {
        phase = .loading
        guard let client = await sync.activeClient() else {
            phase = .failed("连不上电脑端服务。")
            return
        }
        do {
            usage = try await client.adminDriveUsage()
            phase = .ready
        } catch {
            phase = .failed(error.localizedDescription)
        }
    }

    private func clean(_ mode: String) async {
        busy = true
        notice = nil
        defer { busy = false }
        guard let client = await sync.activeClient() else {
            notice = "连不上电脑端服务。"
            return
        }
        do {
            let r = try await client.adminDriveClean(mode: mode)
            let freed = AdminFormat.bytes(r.freedBytes)
            var text = "已清理：删除 \(r.removedFiles ?? 0) 个文件，释放 \(freed)"
            if let shares = r.sharesRemoved, shares > 0 { text += "，移除 \(shares) 条过期分享" }
            notice = text
            await load()
        } catch {
            notice = "清理失败：\(error.localizedDescription)"
        }
    }
}
