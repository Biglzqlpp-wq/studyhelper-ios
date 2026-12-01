import SwiftUI

/// 冲突中心：逐条展示两端差异，由用户决定保留哪一端；下方是账号优先级与最近审计。
struct ConflictCenterPage: View {
    @EnvironmentObject private var syncV2: SyncV2Engine

    @State private var manualConflict: SyncConflict?

    var body: some View {
        LSPage(no: "16", en: "CONFLICT", title: "冲突中心",
               subtitle: "逐条决定保留哪一端；没有选择就不会覆盖任何一边。",
               sideTop: "SYNC", sideBottom: "V2") {

            LSSection(index: "00", title: "账号优先级", trailing: "PRIORITY")

            DSCard {
                VStack(alignment: .leading, spacing: 9) {
                    Picker("账号优先级", selection: Binding(
                        get: { syncV2.priority },
                        set: { syncV2.setPriority($0) }
                    )) {
                        ForEach(SyncPriority.allCases) { item in
                            Text(item.title).tag(item)
                        }
                    }
                    .pickerStyle(.segmented)

                    Text(syncV2.priority.caption)
                        .font(DS.Typography.small)
                        .foregroundStyle(DS.Palette.text5)
                        .lineSpacing(2)

                    Text("优先级按账号记忆，并上报服务端 prefs；单条冲突仍可在这里单独裁决。")
                        .font(DS.Typography.small)
                        .foregroundStyle(DS.Palette.text5)
                        .lineSpacing(2)
                }
            }

            LSSection(index: "01", title: "待处理冲突", trailing: countText)

            if syncV2.conflicts.isEmpty {
                EmptyStateView(icon: "checkmark.shield",
                               title: "没有待处理冲突",
                               message: "自动规则能判定的都已写入审计；判不了的才会出现在这里。")
            } else {
                ForEach(syncV2.conflicts) { conflict in
                    conflictCard(conflict)
                }
            }

            LSSection(index: "02", title: "最近审计", trailing: "AUDIT")

            DSCard(padding: 12) {
                if syncV2.auditEntries.isEmpty {
                    Text("还没有审计记录。")
                        .font(DS.Typography.small)
                        .foregroundStyle(DS.Palette.text5)
                        .frame(maxWidth: .infinity, alignment: .leading)
                } else {
                    VStack(alignment: .leading, spacing: 0) {
                        ForEach(Array(syncV2.auditEntries.prefix(20))) { entry in
                            auditRow(entry)
                        }
                    }
                }
            }
        }
        .confirmationDialog("手动选择胜者", isPresented: manualBinding, titleVisibility: .visible) {
            Button("以本机为准") {
                applyManual(.local)
            }
            Button("以云端为准") {
                applyManual(.cloud)
            }
            Button("取消", role: .cancel) {
                manualConflict = nil
            }
        } message: {
            Text("只对这一条生效，选择结果会写入审计日志。")
        }
    }

    // MARK: - 冲突卡片

    private func conflictCard(_ conflict: SyncConflict) -> some View {
        DSCard {
            VStack(alignment: .leading, spacing: 9) {
                Text(conflict.key)
                    .font(.system(size: 10.5, design: .monospaced))
                    .foregroundStyle(DS.Palette.text1)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)

                HStack(spacing: 6) {
                    Text("检测于 \(conflict.detectedAt ?? "-")")
                    if let source = conflict.source, !source.isEmpty {
                        Text("· 来源 \(source)")
                    }
                    Spacer(minLength: 0)
                    Text("v\(conflict.localVer ?? 0) ↔ v\(conflict.remoteVer ?? 0)")
                }
                .font(DS.Typography.label)
                .foregroundStyle(DS.Palette.text4)

                sideBlock(label: "本机", stamp: conflict.localUpdatedAt,
                          tint: DS.Palette.brass, value: conflict.localData)
                sideBlock(label: "云端", stamp: conflict.remoteUpdatedAt,
                          tint: DS.Palette.cold, value: conflict.remoteData)

                if let note = conflict.note, !note.isEmpty {
                    Text(note)
                        .font(DS.Typography.small)
                        .foregroundStyle(DS.Palette.warning)
                        .lineSpacing(2)
                }

                HStack(spacing: 8) {
                    Button {
                        Task { await syncV2.resolveConflict(id: conflict.key, winner: .local, note: "冲突中心：以本机为准") }
                    } label: {
                        Text("以本机为准").frame(maxWidth: .infinity)
                    }
                    .buttonStyle(LSButtonStyle(kind: .ghost, compact: true))

                    Button {
                        Task { await syncV2.resolveConflict(id: conflict.key, winner: .cloud, note: "冲突中心：以云端为准") }
                    } label: {
                        Text("以云端为准").frame(maxWidth: .infinity)
                    }
                    .buttonStyle(LSButtonStyle(kind: .ghost, compact: true))

                    Button {
                        manualConflict = conflict
                    } label: {
                        Text("手动选择").frame(maxWidth: .infinity)
                    }
                    .buttonStyle(LSButtonStyle(kind: .dark, compact: true))
                }
                .disabled(syncV2.isSwitching)
                .opacity(syncV2.isSwitching ? 0.5 : 1)
            }
        }
    }

    private func sideBlock(label: String, stamp: String?, tint: Color, value: SyncJSONValue?) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 5) {
                Rectangle()
                    .fill(tint)
                    .frame(width: 3, height: 3)
                    .rotationEffect(.degrees(45))
                Text(label)
                    .font(DS.Typography.label)
                    .tracking(1)
                    .foregroundStyle(tint)
                Spacer(minLength: 4)
                Text(stamp ?? "-")
                    .font(DS.Typography.label)
                    .foregroundStyle(DS.Palette.text4)
            }
            Text(digest(value))
                .font(.system(size: 9.5, design: .monospaced))
                .foregroundStyle(DS.Palette.text3)
                .lineLimit(3)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(8)
        .background(DS.Palette.card3.opacity(0.5))
        .overlay(Rectangle().stroke(DS.Palette.separator, lineWidth: 1))
    }

    private func digest(_ value: SyncJSONValue?) -> String {
        guard let value else { return "（空）" }
        return value.shortDescription
    }

    // MARK: - 审计

    private func auditRow(_ entry: SyncAuditEntry) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 6) {
                Text(entry.ts)
                    .font(DS.Typography.label)
                    .foregroundStyle(DS.Palette.text4)
                Text(entry.rule)
                    .font(DS.Typography.label)
                    .foregroundStyle(DS.Palette.brass)
                Spacer(minLength: 0)
                Text(entry.winner)
                    .font(DS.Typography.label)
                    .foregroundStyle(entry.winner == "local" ? DS.Palette.warning : DS.Palette.cold)
            }
            Text(entry.key)
                .font(.system(size: 9, design: .monospaced))
                .foregroundStyle(DS.Palette.text3)
                .lineLimit(1)
            if let note = entry.note, !note.isEmpty {
                Text(note)
                    .font(DS.Typography.small)
                    .foregroundStyle(DS.Palette.text5)
                    .lineSpacing(2)
            }
        }
        .padding(.vertical, 7)
        .overlay(alignment: .bottom) {
            Rectangle().fill(DS.Palette.separator).frame(height: 1).opacity(0.5)
        }
    }

    // MARK: - 辅助

    private var countText: String {
        syncV2.conflicts.isEmpty ? "NONE" : "\(syncV2.conflicts.count)"
    }

    private var manualBinding: Binding<Bool> {
        Binding(get: { manualConflict != nil },
                set: { shown in if !shown { manualConflict = nil } })
    }

    private func applyManual(_ winner: SyncV2Engine.ConflictWinner) {
        guard let conflict = manualConflict else { return }
        manualConflict = nil
        Task {
            await syncV2.resolveConflict(id: conflict.key,
                                         winner: winner,
                                         note: "冲突中心：手动选择\(winner == .local ? "本机" : "云端")")
        }
    }
}

