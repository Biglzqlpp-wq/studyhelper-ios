import SwiftUI

/// 审核入库：查看待审条目并逐条通过 / 驳回。
/// 接口 /api/exam/intake/* 已在服务端加了管理员校验。
struct AdminReviewView: View {
    @EnvironmentObject private var sync: SyncEngine

    @State private var phase: AdminPhase = .idle
    @State private var items: [AdminIntakeItem] = []
    @State private var filter = "pending"
    @State private var busyID: String?
    @State private var notice: String?
    @State private var rejectTarget: AdminIntakeItem?
    @State private var rejectReason = ""

    private let filters: [(String, String)] = [
        ("pending", "待审"),
        ("approved", "已通过"),
        ("rejected", "已驳回"),
        ("all", "全部")
    ]

    var body: some View {
        LSPage(no: "01", en: "REVIEW", title: "审核入库",
               subtitle: "AI 初稿与待审条目的人工复核。",
               sideTop: "INTAKE", sideBottom: "\(items.count)") {
            Picker("", selection: $filter) {
                ForEach(filters, id: \.0) { item in
                    Text(item.1).tag(item.0)
                }
            }
            .pickerStyle(.segmented)
            .onChange(of: filter) { _, _ in Task { await load() } }

            Button {
                Task { await load() }
            } label: {
                Text("刷新队列").frame(maxWidth: .infinity)
            }
            .buttonStyle(LSButtonStyle(kind: .ghost, compact: true))
            .padding(.top, DS.Spacing.sm)

            if let notice {
                AdminNotice(text: notice)
                    .padding(.top, DS.Spacing.control)
            }

            switch phase {
            case .idle, .loading:
                AdminLoadingCard(text: "读取审核队列…")
                    .padding(.top, DS.Spacing.md)
            case .failed(let message):
                AdminErrorCard(text: message, retry: { Task { await load() } })
                    .padding(.top, DS.Spacing.md)
            case .ready:
                if items.isEmpty {
                    DSCard {
                        Text("当前筛选下没有条目。")
                            .font(DS.Typography.small)
                            .foregroundStyle(DS.Palette.text4)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .padding(.top, DS.Spacing.md)
                } else {
                    VStack(spacing: DS.Spacing.control) {
                        ForEach(items) { item in
                            row(item)
                        }
                    }
                    .padding(.top, DS.Spacing.md)
                }
            }
        }
        .task { await load() }
        .alert("驳回这条目？", isPresented: Binding(
            get: { rejectTarget != nil },
            set: { if !$0 { rejectTarget = nil } }
        )) {
            TextField("驳回原因（会写进审核记录）", text: $rejectReason)
            Button("确认驳回", role: .destructive) {
                if let target = rejectTarget {
                    let reason = rejectReason.trimmingCharacters(in: .whitespacesAndNewlines)
                    rejectTarget = nil
                    Task { await act(target, action: "reject", reason: reason.isEmpty ? "管理员驳回" : reason) }
                }
            }
            Button("取消", role: .cancel) { rejectTarget = nil }
        }
    }

    private func row(_ item: AdminIntakeItem) -> some View {
        DSCard {
            VStack(alignment: .leading, spacing: DS.Spacing.sm) {
                HStack(alignment: .top, spacing: DS.Spacing.sm) {
                    Text(item.title ?? item.id)
                        .font(DS.Typography.bodyStrong)
                        .foregroundStyle(DS.Palette.text1)
                        .lineLimit(3)
                    Spacer(minLength: 6)
                    AdminTag(text: statusLabel(item.status), tint: statusColor(item.status))
                }

                HStack(spacing: DS.Spacing.tight) {
                    if let subject = item.subject, !subject.isEmpty { AdminTag(text: subject) }
                    if let kind = item.kind, !kind.isEmpty { AdminTag(text: kind) }
                    if let point = item.pointName, !point.isEmpty { AdminTag(text: point) }
                    Spacer(minLength: 0)
                }

                HStack(spacing: DS.Spacing.control) {
                    Text(item.id)
                        .font(DS.Typography.micro.monospaced())
                        .foregroundStyle(DS.Palette.text4)
                        .lineLimit(1)
                    Spacer(minLength: 0)
                    if busyID == item.id {
                        ProgressView().controlSize(.mini)
                    }
                }

                if (item.status ?? "pending") == "pending" {
                    HStack(spacing: DS.Spacing.sm) {
                        Button {
                            Task { await act(item, action: "approve", reason: "") }
                        } label: {
                            Text("通过").frame(maxWidth: .infinity)
                        }
                        .buttonStyle(LSButtonStyle(kind: .primary, compact: true))
                        .disabled(busyID != nil)

                        Button {
                            rejectReason = ""
                            rejectTarget = item
                        } label: {
                            Text("驳回").frame(maxWidth: .infinity)
                        }
                        .buttonStyle(LSButtonStyle(kind: .danger, compact: true))
                        .disabled(busyID != nil)
                    }
                }
            }
        }
    }

    private func statusLabel(_ value: String?) -> String {
        switch value ?? "pending" {
        case "pending": return "待审"
        case "approved": return "已通过"
        case "rejected": return "已驳回"
        default: return value ?? "未知"
        }
    }

    private func statusColor(_ value: String?) -> Color {
        switch value ?? "pending" {
        case "approved": return DS.Palette.success
        case "rejected": return DS.Palette.danger
        default: return DS.Palette.warning
        }
    }

    private func load() async {
        phase = .loading
        notice = nil
        guard let client = await sync.activeClient() else {
            phase = .failed("连不上电脑端服务，先确认同步地址与网络。")
            return
        }
        do {
            let result = try await client.adminIntakeList(status: filter)
            items = result.items ?? []
            phase = .ready
        } catch {
            phase = .failed(error.localizedDescription)
        }
    }

    private func act(_ item: AdminIntakeItem, action: String, reason: String) async {
        busyID = item.id
        notice = nil
        defer { busyID = nil }
        guard let client = await sync.activeClient() else {
            notice = "连不上电脑端服务。"
            return
        }
        do {
            let result = try await client.adminIntakeReview(ids: [item.id], action: action, reason: reason)
            notice = action == "approve" ? "已通过并入库。" : "已驳回。"
            if let applied = result.applied, let skipped = result.skipped, skipped.count > 0 || applied == 0 {
                notice = "已处理 \(applied) 条，跳过 \(skipped.count) 条。"
            }
            await load()
        } catch {
            notice = error.localizedDescription
        }
    }
}
