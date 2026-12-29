import SwiftUI

/// 顶栏同步状态卡：概览页与设置页共用。
/// 冲突时只给三个选项：使用远端 / 保留本地（覆盖电脑端）/ 稍后处理。
struct SyncStatusCard: View {
    @EnvironmentObject private var store: LocalStore
    @EnvironmentObject private var sync: SyncEngine
    @ObservedObject private var core = TodayOSCoreMonitor.shared
    @State private var confirmOverwrite = false
    @State private var showQRPair = false

    var body: some View {
        DSCard {
            VStack(alignment: .leading, spacing: DS.Spacing.md) {
                HStack(spacing: DS.Spacing.sm) {
                    Circle()
                        .fill(indicatorColor)
                        .frame(width: 8, height: 8)
                    Text(sync.statusText)
                        .font(DS.Typography.sectionTitle)
                    Spacer()
                    if sync.isWorking {
                        ProgressView().controlSize(.small)
                    } else {
                        Button {
                            Task { await sync.syncNow(reason: "manual") }
                        } label: {
                            Image(systemName: "arrow.clockwise")
                        }
                        .buttonStyle(.borderless)
                    }
                }

                HStack(spacing: DS.Spacing.sm) {
                    Chip(text: "通道：\(sync.channelText)")
                    Chip(text: core.status.badgeText, tint: core.status.isNodeV3 ? DS.Palette.success : DS.Palette.brass)
                    Chip(text: "rev \(store.rev)", tint: .secondary)
                    if store.isDirty {
                        Chip(text: "本地有改动", tint: DS.Palette.warning)
                    }
                }

                HStack(spacing: DS.Spacing.sm) {
                    Button {
                        DSHaptics.tap()
                        showQRPair = true
                    } label: {
                        Label("扫码连电脑", systemImage: "qrcode.viewfinder")
                            .font(DS.Typography.caption.weight(.semibold))
                            .frame(maxWidth: .infinity, minHeight: 38)
                    }
                    .buttonStyle(LSButtonStyle(kind: .ghost))

                    Button {
                        DSHaptics.tap()
                        Task { _ = await core.discoverLanCore(sync: sync) }
                    } label: {
                        Label(core.isDiscoveringLan ? "寻机中…" : "3 秒自动寻机", systemImage: "wifi.router")
                            .font(DS.Typography.caption.weight(.semibold))
                            .frame(maxWidth: .infinity, minHeight: 38)
                    }
                    .buttonStyle(LSButtonStyle(kind: .ghost))
                    .disabled(core.isDiscoveringLan)
                }

                if let advice = sync.diagnosticAdvice {
                    Text(advice)
                        .font(DS.Typography.small)
                        .foregroundStyle(DS.Palette.text5)
                        .lineSpacing(3)
                }

                if let conflict = sync.pendingConflict {
                    VStack(alignment: .leading, spacing: DS.Spacing.sm) {
                        Text("电脑端有更新（rev \(conflict.rev)），同时本地也有未推送的改动。请选择保留哪一份。")
                            .font(DS.Typography.caption)
                            .foregroundStyle(.secondary)

                        HStack(spacing: DS.Spacing.sm) {
                            Button("使用远端") { sync.acceptRemote() }
                                .buttonStyle(.bordered)
                            Button("保留本地") { confirmOverwrite = true }
                                .buttonStyle(.borderedProminent)
                            Button("稍后") { sync.keepForLater() }
                                .buttonStyle(.borderless)
                        }
                        .font(DS.Typography.caption)
                    }
                }
            }
        }
        .sheet(isPresented: $showQRPair) {
            ServerQRScannerSheet()
                .environmentObject(sync)
        }
        .confirmationDialog("用本地覆盖电脑端？",
                            isPresented: $confirmOverwrite,
                            titleVisibility: .visible) {
            Button("覆盖", role: .destructive) {
                Task { await sync.keepLocal() }
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text("电脑端那一版会被本地覆盖。本地覆盖前已保留一份快照，可在设置里恢复。")
        }
    }

    private var indicatorColor: Color {
        switch sync.state {
        case .idle: return DS.Palette.success
        case .syncing: return DS.Palette.accent
        case .offline: return .secondary
        case .conflict: return DS.Palette.warning
        case .failed: return DS.Palette.danger
        }
    }
}
