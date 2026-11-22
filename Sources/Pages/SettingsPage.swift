import SwiftUI
import UIKit

struct SettingsPage: View {
    @EnvironmentObject private var store: LocalStore
    @EnvironmentObject private var sync: SyncEngine

    @State private var confirmRegenerate = false
    @State private var didCopy = false
    @AppStorage(AppSettingKey.tabBarAppearance) private var tabBarAppearanceRaw = TabBarAppearance.glass.rawValue

    var body: some View {
        LSPage(no: "15", en: "SETTINGS", title: "设置",
               subtitle: "连接、同步与这台设备。",
               sideTop: "LOCAL", sideBottom: "v\(appVersion)") {

            LSSection(index: "01", title: "连接", trailing: "CONNECTION")

            DSCard(padding: 0) {
                VStack(spacing: 0) {
                    HStack {
                        Text("通道策略")
                            .font(DS.Typography.body)
                            .foregroundStyle(DS.Palette.text2)
                        Spacer()
                        Picker("", selection: $sync.mode) {
                            ForEach(SyncEngine.Mode.allCases) { mode in
                                Text(mode.title).tag(mode)
                            }
                        }
                        .labelsHidden()
                        .tint(DS.Palette.accent)
                    }
                    .padding(.horizontal, 13)
                    .padding(.vertical, 8)

                    rowDivider

                    field("局域网基址", text: $sync.lanBase,
                          hint: "同一 Wi-Fi 下直连电脑 8000 端口", keyboard: .URL)
                    rowDivider
                    field("公网基址", text: $sync.wanBase,
                          hint: "IPv6 直连 · 默认关闭", keyboard: .URL)
                    rowDivider
                    field("探测路径", text: $sync.probePath,
                          hint: "默认 api/ping，服务端免鉴权", keyboard: .URL)
                    rowDivider

                    HStack {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("启用公网通道")
                                .font(DS.Typography.body)
                                .foregroundStyle(DS.Palette.text2)
                            Text("未启用时不会主动探测公网地址")
                                .font(DS.Typography.small)
                                .foregroundStyle(DS.Palette.text5)
                        }
                        Spacer()
                        Toggle("", isOn: $sync.wanEnabled)
                            .labelsHidden()
                            .tint(DS.Palette.accent)
                    }
                    .padding(.horizontal, 13)
                    .padding(.vertical, 10)

                    if sync.mode == .wanOnly && !sync.wanEnabled {
                        Text("当前策略是「仅公网」，但公网通道未启用，同步会保持离线。")
                            .font(DS.Typography.small)
                            .foregroundStyle(DS.Palette.warning)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(11)
                            .background(DS.Palette.warning.opacity(0.07))
                    }

                    rowDivider

                    HStack {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("本地网络权限")
                                .font(DS.Typography.body)
                                .foregroundStyle(DS.Palette.text2)
                            Text("首次连局域网会弹窗；误点拒绝后同步会一直离线，需要到系统设置里打开。")
                                .font(DS.Typography.small)
                                .foregroundStyle(DS.Palette.text5)
                                .lineSpacing(2)
                        }
                        Spacer(minLength: 8)
                        Button {
                            if let url = URL(string: UIApplication.openSettingsURLString) {
                                UIApplication.shared.open(url)
                            }
                        } label: {
                            Text("去设置")
                        }
                        .buttonStyle(LSButtonStyle(kind: .ghost, compact: true))
                    }
                    .padding(.horizontal, 13)
                    .padding(.vertical, 10)
                }
            }

            LSSection(index: "02", title: "外观", trailing: "APPEARANCE")

            DSCard {
                VStack(alignment: .leading, spacing: 9) {
                    Picker("底部导航栏", selection: $tabBarAppearanceRaw) {
                        ForEach(TabBarAppearance.allCases) { style in
                            Text(style.title).tag(style.rawValue)
                        }
                    }
                    .pickerStyle(.segmented)

                    Text(tabBarAppearance.caption)
                        .font(DS.Typography.small)
                        .foregroundStyle(DS.Palette.text5)
                        .lineSpacing(3)
                }
            }

            LSSection(index: "03", title: "同步状态", trailing: "SYNC")

            DSCard {
                VStack(alignment: .leading, spacing: 0) {
                    kv("状态", sync.statusText)
                    kv("当前通道", sync.channelText)
                    kv("本地 rev", "\(store.rev)")
                    kv("待同步", store.isDirty ? "有改动" : "无",
                       tint: store.isDirty ? DS.Palette.warning : DS.Palette.success,
                       last: sync.lastSyncAt == nil && sync.lastError == nil)
                    if let lastSyncAt = sync.lastSyncAt {
                        kv("上次成功", Self.stamp.string(from: lastSyncAt),
                           last: sync.lastError == nil)
                    }
                    if let error = sync.lastError {
                        Text(error)
                            .font(DS.Typography.small)
                            .foregroundStyle(DS.Palette.danger)
                            .padding(.top, 7)
                    }

                    VStack(alignment: .leading, spacing: 4) {
                        ForEach(sync.diagnosticLines, id: \.self) { line in
                            Text(line)
                                .font(DS.Typography.small)
                                .foregroundStyle(DS.Palette.text5)
                        }
                        if let advice = sync.diagnosticAdvice {
                            Text(advice)
                                .font(DS.Typography.small)
                                .foregroundStyle(DS.Palette.warning)
                                .lineSpacing(2)
                                .padding(.top, 2)
                        }
                    }
                    .padding(.top, 7)

                    HStack(spacing: 8) {
                        Button {
                            Task { await sync.probeAll() }
                        } label: {
                            HStack(spacing: 6) {
                                Text("测试连接")
                                if sync.isWorking {
                                    ProgressView().controlSize(.mini)
                                }
                            }
                            .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(LSButtonStyle(kind: .ghost))

                        Button {
                            Task { await sync.applySettingsAndSync() }
                        } label: {
                            Text("保存并同步").frame(maxWidth: .infinity)
                        }
                        .buttonStyle(LSButtonStyle())
                    }
                    .padding(.top, 10)
                }
            }

            if let conflict = sync.pendingConflict {
                LSSection(index: "04", title: "待处理", trailing: "CONFLICT")
                DSCard {
                    VStack(alignment: .leading, spacing: 9) {
                        Text("电脑端 rev \(conflict.rev) 与本地改动冲突。")
                            .font(DS.Typography.body)
                            .foregroundStyle(DS.Palette.text2)
                        HStack(spacing: 8) {
                            Button {
                                sync.acceptRemote()
                            } label: {
                                Text("使用远端").frame(maxWidth: .infinity)
                            }
                            .buttonStyle(LSButtonStyle(kind: .ghost))
                            Button {
                                Task { await sync.keepLocal() }
                            } label: {
                                Text("保留本地").frame(maxWidth: .infinity)
                            }
                            .buttonStyle(LSButtonStyle(kind: .danger))
                        }
                    }
                }
            }

            LSSection(index: "05", title: "凭据", trailing: "TOKEN")

            DSCard {
                VStack(alignment: .leading, spacing: 9) {
                    Text("X-Fxly-Token")
                        .font(DS.Typography.label)
                        .tracking(1.2)
                        .foregroundStyle(DS.Palette.text4)
                    TextField("X-Fxly-Token", text: $sync.token, axis: .vertical)
                        .font(.system(size: 10.5, design: .monospaced))
                        .foregroundStyle(DS.Palette.text2)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .padding(10)
                        .background(DS.Palette.card3.opacity(0.5))
                        .overlay(Rectangle().stroke(DS.Palette.separator, lineWidth: 1))
                    HStack(spacing: 8) {
                        Button {
                            UIPasteboard.general.string = sync.token
                            didCopy = true
                            Task { @MainActor in
                                try? await Task.sleep(nanoseconds: 1_500_000_000)
                                didCopy = false
                            }
                        } label: {
                            Text(didCopy ? "已复制" : "复制 token")
                        }
                        .buttonStyle(LSButtonStyle(kind: .ghost, compact: true))

                        Button {
                            confirmRegenerate = true
                        } label: {
                            Text("重新生成")
                        }
                        .buttonStyle(LSButtonStyle(kind: .danger, compact: true))
                    }
                    Text("首次启动自动生成。需要把同一个 token 写进 Windows 端配置；重新生成后两端都要更新。token 存在 Keychain，不导出、不打印日志。")
                        .font(DS.Typography.small)
                        .foregroundStyle(DS.Palette.text5)
                        .lineSpacing(3)
                }
            }

            LSSection(index: "06", title: "数据", trailing: "LOCAL")

            DSCard {
                VStack(alignment: .leading, spacing: 0) {
                    kv("快照目录", "Documents/StudyHelper/snapshots")
                    kv("本地备份", "最近 10 份", last: true)
                    Text("导出 / 导入 JSON、恢复备份、冲突日志导出安排在 P5。")
                        .font(DS.Typography.small)
                        .foregroundStyle(DS.Palette.text5)
                        .lineSpacing(3)
                        .padding(.top, 8)
                }
            }

            LSSection(index: "07", title: "健康", trailing: "HEALTHKIT")

            DSCard(padding: 12) {
                LSRouteRow(title: "健康数据",
                           subtitle: "先走 HealthKit 只读；签名不支持时改为导入 XML",
                           value: "查看", icon: "heart.text.square") {
                    HealthView()
                }
            }

            LSSection(index: "08", title: "关于", trailing: "ABOUT")

            DSCard {
                VStack(alignment: .leading, spacing: 0) {
                    kv("App 版本", appVersion)
                    kv("Bundle ID", Bundle.main.bundleIdentifier ?? "-")
                    kv("部署目标", "iOS 26.0+", last: true)
                    Text("在家同一 Wi-Fi 走局域网，出门走公网。服务端 `/api/*` 加 token 校验前，公网通道默认关闭。")
                        .font(DS.Typography.small)
                        .foregroundStyle(DS.Palette.text5)
                        .lineSpacing(3)
                        .padding(.top, 8)
                }
            }
        }
        .confirmationDialog("重新生成 token？", isPresented: $confirmRegenerate, titleVisibility: .visible) {
            Button("重新生成", role: .destructive) {
                sync.token = TokenStore.randomHex(byteCount: 32)
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text("生成后旧 token 立即失效；记得同步更新 Windows 端配置，否则会返回 401。")
        }
    }

    // MARK: - 行

    private var rowDivider: some View {
        Rectangle().fill(DS.Palette.separator).frame(height: 1).padding(.leading, 13)
    }

    @ViewBuilder
    private func field(_ label: String, text: Binding<String>, hint: String,
                       keyboard: UIKeyboardType = .default) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(label)
                .font(DS.Typography.label)
                .tracking(1.1)
                .foregroundStyle(DS.Palette.text4)
            TextField(label, text: text)
                .font(.system(size: 10.5, design: .monospaced))
                .foregroundStyle(DS.Palette.text1)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .keyboardType(keyboard)
                .padding(9)
                .background(DS.Palette.card3.opacity(0.5))
                .overlay(Rectangle().stroke(DS.Palette.separator, lineWidth: 1))
            Text(hint)
                .font(DS.Typography.small)
                .foregroundStyle(DS.Palette.text5)
        }
        .padding(.horizontal, 13)
        .padding(.vertical, 10)
    }

    private func kv(_ key: String, _ value: String,
                    tint: Color = DS.Palette.text2, last: Bool = false) -> some View {
        HStack {
            Text(key)
                .font(DS.Typography.label)
                .foregroundStyle(DS.Palette.text4)
            Spacer()
            Text(value)
                .font(DS.Typography.label)
                .foregroundStyle(tint)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .padding(.vertical, 6)
        .overlay(alignment: .bottom) {
            if !last {
                Rectangle().fill(DS.Palette.separator).frame(height: 1).opacity(0.5)
            }
        }
    }

    private var appVersion: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0.1.0"
    }

    private var tabBarAppearance: TabBarAppearance {
        TabBarAppearance(rawValue: tabBarAppearanceRaw) ?? .glass
    }

    private static let stamp: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "MM-dd HH:mm:ss"
        return f
    }()
}
