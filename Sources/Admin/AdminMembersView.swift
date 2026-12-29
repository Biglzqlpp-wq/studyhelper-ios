import SwiftUI

/// 成员管理：查看账号、移除普通成员、清理过期访客。
/// 移除只删账号记录，不动云盘与题库数据，避免误删资料。
struct AdminMembersView: View {
    @EnvironmentObject private var sync: SyncEngine

    @State private var phase: AdminPhase = .idle
    @State private var members: [AdminMember] = []
    @State private var busy = false
    @State private var notice: String?
    @State private var removeTarget: AdminMember?

    var body: some View {
        LSPage(no: "03", en: "MEMBERS", title: "成员管理",
               subtitle: "移除只删账号记录，数据文件保留。",
               sideTop: "USERS", sideBottom: "\(members.count)") {
            HStack(spacing: DS.Spacing.sm) {
                Button {
                    Task { await cleanTemp() }
                } label: {
                    Text("清理过期访客").frame(maxWidth: .infinity)
                }
                .buttonStyle(LSButtonStyle(kind: .ghost, compact: true))
                .disabled(busy)

                Button {
                    Task { await load() }
                } label: {
                    Text("刷新").frame(maxWidth: .infinity)
                }
                .buttonStyle(LSButtonStyle(kind: .ghost, compact: true))
                .disabled(busy)
            }

            if let notice {
                AdminNotice(text: notice, tint: notice.hasPrefix("已") ? DS.Palette.success : DS.Palette.danger)
                    .padding(.top, DS.Spacing.control)
            }

            switch phase {
            case .idle, .loading:
                AdminLoadingCard(text: "读取账号列表…")
                    .padding(.top, DS.Spacing.md)
            case .failed(let message):
                AdminErrorCard(text: message, retry: { Task { await load() } })
                    .padding(.top, DS.Spacing.md)
            case .ready:
                VStack(spacing: DS.Spacing.control) {
                    ForEach(members) { member in
                        row(member)
                    }
                }
                .padding(.top, DS.Spacing.md)
            }
        }
        .task { await load() }
        .alert("移除账号", isPresented: Binding(
            get: { removeTarget != nil },
            set: { if !$0 { removeTarget = nil } }
        )) {
            Button("移除", role: .destructive) {
                if let target = removeTarget {
                    removeTarget = nil
                    Task { await remove(target) }
                }
            }
            Button("取消", role: .cancel) { removeTarget = nil }
        } message: {
            Text("确定移除 \(removeTarget?.user ?? "")？账号记录会删除，云盘与题库数据保留。")
        }
    }

    private func row(_ member: AdminMember) -> some View {
        DSCard {
            VStack(alignment: .leading, spacing: DS.Spacing.sm) {
                HStack(spacing: DS.Spacing.sm) {
                    Text(member.user)
                        .font(DS.Typography.caption.monospaced().weight(.bold))
                        .foregroundStyle(DS.Palette.text1)
                    if member.isAdmin == true {
                        AdminTag(text: "ADMIN", tint: DS.Palette.accent)
                    }
                    if member.temp == true {
                        AdminTag(text: "访客", tint: DS.Palette.warning)
                    }
                    Spacer(minLength: 0)
                }

                HStack(spacing: DS.Spacing.control) {
                    Text("创建 " + AdminFormat.time(member.createdAt))
                        .font(DS.Typography.caption)
                        .foregroundStyle(DS.Palette.text4)
                    if let expires = member.expiresAt, !expires.isEmpty {
                        Text("到期 " + expires)
                            .font(DS.Typography.caption)
                            .foregroundStyle(DS.Palette.text4)
                    }
                    Spacer(minLength: 0)
                }

                if member.isAdmin != true {
                    Button {
                        removeTarget = member
                    } label: {
                        Text("移除账号").frame(maxWidth: .infinity)
                    }
                    .buttonStyle(LSButtonStyle(kind: .danger, compact: true))
                    .disabled(busy)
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
            let r = try await client.adminMembers()
            members = r.members ?? []
            phase = .ready
        } catch {
            phase = .failed(error.localizedDescription)
        }
    }

    private func remove(_ member: AdminMember) async {
        busy = true
        notice = nil
        defer { busy = false }
        guard let client = await sync.activeClient() else {
            notice = "连不上电脑端服务。"
            return
        }
        do {
            _ = try await client.adminRemoveMember(user: member.user)
            notice = "已移除账号：\(member.user)"
            await load()
        } catch {
            notice = "移除失败：\(error.localizedDescription)"
        }
    }

    private func cleanTemp() async {
        busy = true
        notice = nil
        defer { busy = false }
        guard let client = await sync.activeClient() else {
            notice = "连不上电脑端服务。"
            return
        }
        do {
            let r = try await client.adminCleanTempMembers()
            notice = "已清理过期访客 \(r.count ?? 0) 个"
            await load()
        } catch {
            notice = "清理失败：\(error.localizedDescription)"
        }
    }
}
