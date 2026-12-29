import SwiftUI
import UIKit

/// 邀请码管理：生成、查看已用次数与有效期、吊销。
/// 存储与注册校验都在账号线提供的 /api/invite/* 接口里，这里只做界面。
struct AdminInvitesView: View {
    @EnvironmentObject private var sync: SyncEngine

    @State private var phase: AdminPhase = .idle
    @State private var rows: [InviteCodeRow] = []
    @State private var summary: InviteSummary?
    @State private var filter = "all"
    @State private var busy = false
    @State private var notice: String?

    @State private var count = 1
    @State private var maxUses = 1
    @State private var expiresDays = 30
    @State private var note = ""
    @State private var createdCodes: [String] = []

    @State private var revokeTarget: InviteCodeRow?
    @State private var revokeReason = ""

    private let filters: [(String, String)] = [
        ("all", "全部"),
        ("ok", "可用"),
        ("used_up", "用完"),
        ("revoked", "吊销"),
        ("expired", "过期")
    ]

    var body: some View {
        LSPage(no: "06", en: "INVITE", title: "邀请码管理",
               subtitle: "注册必须带邀请码；这里生成与吊销。",
               sideTop: "CODES", sideBottom: "\(rows.count)") {
            summaryRow

            Picker("", selection: $filter) {
                ForEach(filters, id: \.0) { item in
                    Text(item.1).tag(item.0)
                }
            }
            .pickerStyle(.segmented)
            .onChange(of: filter) { _, _ in Task { await load() } }
            .padding(.top, DS.Spacing.md)

            if let notice {
                AdminNotice(text: notice, tint: notice.hasPrefix("已") ? DS.Palette.success : DS.Palette.danger)
                    .padding(.top, DS.Spacing.control)
            }

            switch phase {
            case .idle, .loading:
                AdminLoadingCard(text: "读取邀请码…")
                    .padding(.top, DS.Spacing.md)
            case .failed(let message):
                AdminErrorCard(text: message) { Task { await load() } }
                    .padding(.top, DS.Spacing.md)
            case .ready:
                if rows.isEmpty {
                    DSCard {
                        Text("当前筛选下没有邀请码。")
                            .font(DS.Typography.small)
                            .foregroundStyle(DS.Palette.text4)
                    }
                    .padding(.top, DS.Spacing.md)
                } else {
                    VStack(spacing: DS.Spacing.control) {
                        ForEach(rows) { row in
                            rowCard(row)
                        }
                    }
                    .padding(.top, DS.Spacing.md)
                }
            }

            LSSection(index: "01", title: "生成邀请码", trailing: "CREATE")
                .padding(.top, DS.Spacing.lg)

            DSCard {
                VStack(alignment: .leading, spacing: DS.Spacing.control) {
                    Stepper("生成数量：\(count)", value: $count, in: 1...50)
                        .font(DS.Typography.body)
                        .foregroundStyle(DS.Palette.text2)
                    Stepper("每码可用次数：\(maxUses)", value: $maxUses, in: 1...1000)
                        .font(DS.Typography.body)
                        .foregroundStyle(DS.Palette.text2)
                    Stepper(expiryLabel, value: $expiresDays, in: 0...3650)
                        .font(DS.Typography.body)
                        .foregroundStyle(DS.Palette.text2)

                    TextField("备注（可选，例如 给同学）", text: $note)
                        .textFieldStyle(.plain)
                        .font(DS.Typography.body)
                        .foregroundStyle(DS.Palette.text1)
                        .padding(DS.Spacing.sm)
                        .background(DS.Palette.card3)
                }
            }

            Button {
                Task { await create() }
            } label: {
                Text(busy ? "生成中…" : "生成邀请码").frame(maxWidth: .infinity)
            }
            .buttonStyle(LSButtonStyle(kind: .primary))
            .disabled(busy)
            .padding(.top, DS.Spacing.control)

            if !createdCodes.isEmpty {
                createdCard
            }
        }
        .task { await load() }
        .alert("吊销邀请码", isPresented: Binding(
            get: { revokeTarget != nil },
            set: { if !$0 { revokeTarget = nil } }
        )) {
            TextField("吊销原因（可选）", text: $revokeReason)
            Button("吊销", role: .destructive) {
                if let target = revokeTarget {
                    let reason = revokeReason.trimmingCharacters(in: .whitespacesAndNewlines)
                    revokeTarget = nil
                    Task { await revoke(target, reason: reason) }
                }
            }
            Button("取消", role: .cancel) { revokeTarget = nil }
        } message: {
            Text("吊销后无法反吊销，已注册的账号不受影响。")
        }
    }

    private var expiryLabel: String {
        expiresDays == 0 ? "有效期：永久" : "有效期：\(expiresDays) 天"
    }

    private var summaryRow: some View {
        DSCard {
            HStack(spacing: DS.Spacing.tight) {
                summaryChip("全部", summary?.total ?? rows.count, DS.Palette.text2)
                summaryChip("可用", summary?.unused ?? 0, DS.Palette.success)
                summaryChip("用完", summary?.used ?? 0, DS.Palette.warning)
                summaryChip("吊销", summary?.revoked ?? 0, DS.Palette.danger)
                Spacer(minLength: 0)
            }
        }
    }

    private func summaryChip(_ label: String, _ value: Int, _ tint: Color) -> some View {
        VStack(spacing: DS.Spacing.xxs) {
            Text("\(value)")
                .font(DS.Typography.body.monospaced().weight(.bold))
                .foregroundStyle(tint)
            Text(label)
                .font(DS.Typography.caption)
                .foregroundStyle(DS.Palette.text4)
        }
        .frame(maxWidth: .infinity)
    }

    private func rowCard(_ row: InviteCodeRow) -> some View {
        DSCard {
            VStack(alignment: .leading, spacing: DS.Spacing.sm) {
                HStack(spacing: DS.Spacing.sm) {
                    Text(row.code)
                        .font(DS.Typography.caption.monospaced().weight(.bold))
                        .foregroundStyle(DS.Palette.text1)
                        .textSelection(.enabled)
                    Spacer(minLength: 0)
                    AdminTag(text: row.statusLabel, tint: statusColor(row.status))
                }

                HStack(spacing: DS.Spacing.control) {
                    Text("已用 \(row.usedCount ?? 0)/\(row.maxUses ?? 0)")
                        .font(DS.Typography.caption)
                        .foregroundStyle(DS.Palette.text3)
                    Text("剩余 " + "\(row.remaining ?? 0)")
                        .font(DS.Typography.caption)
                        .foregroundStyle(DS.Palette.text3)
                    Spacer(minLength: 0)
                    Text(row.expiryLabel)
                        .font(DS.Typography.caption)
                        .foregroundStyle(DS.Palette.text4)
                }

                if let users = row.usedBy, !users.isEmpty {
                    Text("使用者：" + users.joined(separator: "、"))
                        .font(DS.Typography.caption)
                        .foregroundStyle(DS.Palette.text4)
                        .lineLimit(2)
                }

                if let note = row.note, !note.isEmpty {
                    Text("备注：" + note)
                        .font(DS.Typography.caption)
                        .foregroundStyle(DS.Palette.text4)
                }

                HStack(spacing: DS.Spacing.sm) {
                    Button {
                        UIPasteboard.general.string = row.code
                        notice = "已复制邀请码 \(row.code)"
                    } label: {
                        Text("复制").frame(maxWidth: .infinity)
                    }
                    .buttonStyle(LSButtonStyle(kind: .ghost, compact: true))

                    if (row.status ?? "ok") != "revoked" {
                        Button {
                            revokeReason = ""
                            revokeTarget = row
                        } label: {
                            Text("吊销").frame(maxWidth: .infinity)
                        }
                        .buttonStyle(LSButtonStyle(kind: .danger, compact: true))
                        .disabled(busy)
                    }
                }
            }
        }
    }

    private var createdCard: some View {
        DSCard {
            VStack(alignment: .leading, spacing: DS.Spacing.sm) {
                HStack {
                    Text("刚生成的邀请码")
                        .font(DS.Typography.label)
                        .tracking(1.2)
                        .foregroundStyle(DS.Palette.success)
                    Spacer(minLength: 0)
                    Button {
                        UIPasteboard.general.string = createdCodes.joined(separator: "\n")
                        notice = "已复制全部新邀请码"
                    } label: {
                        Text("复制全部")
                    }
                    .buttonStyle(LSButtonStyle(kind: .ghost, compact: true))
                }
                ForEach(createdCodes, id: \.self) { code in
                    Text(code)
                        .font(DS.Typography.caption.monospaced().weight(.semibold))
                        .foregroundStyle(DS.Palette.text2)
                        .textSelection(.enabled)
                }
            }
        }
        .padding(.top, DS.Spacing.control)
    }

    private func statusColor(_ status: String?) -> Color {
        switch status ?? "ok" {
        case "ok": return DS.Palette.success
        case "used_up": return DS.Palette.warning
        case "revoked": return DS.Palette.danger
        case "expired": return DS.Palette.text3
        default: return DS.Palette.text3
        }
    }

    private func load() async {
        phase = .loading
        guard let client = await sync.activeClient() else {
            phase = .failed("连不上电脑端服务。")
            return
        }
        do {
            let r = try await client.inviteList(status: filter, limit: 100)
            rows = r.rows ?? []
            summary = r.summary
            phase = .ready
        } catch {
            phase = .failed(error.localizedDescription)
        }
    }

    private func create() async {
        busy = true
        notice = nil
        createdCodes = []
        defer { busy = false }
        guard let client = await sync.activeClient() else {
            notice = "连不上电脑端服务。"
            return
        }
        do {
            let r = try await client.inviteCreate(count: count, maxUses: maxUses,
                                                  expiresInDays: expiresDays, note: note)
            createdCodes = (r.codes ?? []).map(\.code)
            if createdCodes.isEmpty, let code = r.code { createdCodes = [code] }
            notice = "已生成 \(createdCodes.count) 个邀请码"
            note = ""
            await load()
        } catch {
            notice = "生成失败：\(error.localizedDescription)"
        }
    }

    private func revoke(_ row: InviteCodeRow, reason: String) async {
        busy = true
        notice = nil
        defer { busy = false }
        guard let client = await sync.activeClient() else {
            notice = "连不上电脑端服务。"
            return
        }
        do {
            _ = try await client.inviteRevoke(code: row.code, reason: reason)
            notice = "已吊销 \(row.code)"
            await load()
        } catch {
            notice = "吊销失败：\(error.localizedDescription)"
        }
    }
}
