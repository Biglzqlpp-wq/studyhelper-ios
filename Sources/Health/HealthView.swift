import SwiftUI

/// 健康页：授权入口 + 最近 7 天睡眠。
/// 步数 / 活动能量 / 心率与 XML 导入在 P4 补；这里不写 Fxerly.json。
struct HealthView: View {
    @EnvironmentObject private var health: HealthStore

    var body: some View {
        LSPage(no: "14", en: "HEALTH", title: "健康",
               subtitle: "只读 Apple 健康，数据留在本机。",
               sideTop: health.isAvailable ? "HK READY" : "HK OFF",
               sideBottom: "\(health.sleepByDay.count) 天") {

            LSSection(index: "01", title: "Apple 健康", trailing: "READ ONLY")

            DSCard {
                VStack(alignment: .leading, spacing: 0) {
                    kv("设备支持", health.isAvailable ? "是" : "否",
                       tint: health.isAvailable ? DS.Palette.success : DS.Palette.text4)
                    kv("授权", health.authorizationNote,
                       tint: health.authorizationNote == "未请求" ? DS.Palette.warning : DS.Palette.text2,
                       last: health.lastError == nil)

                    if let error = health.lastError {
                        Text(error)
                            .font(DS.Typography.small)
                            .foregroundStyle(DS.Palette.danger)
                            .padding(.top, 8)
                    }

                    HStack(spacing: 8) {
                        Button {
                            Task { await health.requestAuthorization() }
                        } label: {
                            Text("连接 Apple 健康").frame(maxWidth: .infinity)
                        }
                        .buttonStyle(LSButtonStyle())
                        .disabled(!health.isAvailable)
                        .opacity(health.isAvailable ? 1 : 0.4)

                        Button {
                            Task { await health.refreshSleep() }
                        } label: {
                            HStack(spacing: 6) {
                                Text("重新读取")
                                if health.isRefreshing {
                                    ProgressView().controlSize(.small)
                                }
                            }
                        }
                        .buttonStyle(LSButtonStyle(kind: .ghost))
                    }
                    .padding(.top, 12)

                    Text("只读，不写回健康 App。iOS 只会在首次询问读权限，之后可在 设置 → 健康 → 数据访问 中修改。")
                        .font(DS.Typography.small)
                        .foregroundStyle(DS.Palette.text5)
                        .lineSpacing(3)
                        .padding(.top, 10)
                }
            }

            LSSection(index: "02", title: "最近 7 天睡眠", trailing: "SLEEP")

            DSCard(padding: 12) {
                if health.sleepByDay.isEmpty {
                    EmptyStateView(icon: "bed.double",
                                   title: "没有数据，或未授权",
                                   message: "若已授权，请确认健康 App 里最近有睡眠记录。")
                } else {
                    VStack(spacing: 0) {
                        ForEach(health.sleepByDay.prefix(7), id: \.date) { item in
                            HStack(spacing: 8) {
                                Text(item.date)
                                    .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                                    .foregroundStyle(DS.Palette.text3)
                                Spacer()
                                Text(String(format: "%.1f h", item.hours))
                                    .font(.system(size: 12, weight: .semibold, design: .monospaced))
                                    .foregroundStyle(item.hours < 6.5 ? DS.Palette.danger : DS.Palette.text1)
                            }
                            .padding(.vertical, 9)
                            .overlay(alignment: .bottom) {
                                Rectangle().fill(DS.Palette.separator).frame(height: 1)
                            }
                        }
                    }
                    Text("睡眠记录会写入本机 sleep-Fxerly.json，与电脑端同构。低于 6.5 小时的记录标红。")
                        .font(DS.Typography.small)
                        .foregroundStyle(DS.Palette.text5)
                        .lineSpacing(3)
                        .padding(.top, 8)
                }
            }

            LSSection(index: "03", title: "兜底路线", trailing: "P4")

            DSCard {
                VStack(alignment: .leading, spacing: 7) {
                    LSTag(text: "XML", tone: .ghost)
                    Text("若免费签名无法带 HealthKit entitlement，改用：健康 App → 头像 → 导出所有健康数据 → 在 App 内导入 export.xml。解析用流式 XMLParser，只取 Asleep 记录。")
                        .font(DS.Typography.small)
                        .foregroundStyle(DS.Palette.text3)
                        .lineSpacing(3)
                }
            }
        }
        .task {
            if health.sleepByDay.isEmpty {
                await health.refreshSleep()
            }
        }
    }

    private func kv(_ key: String, _ value: String,
                    tint: Color = DS.Palette.text2, last: Bool = false) -> some View {
        HStack {
            Text(key)
                .font(DS.Typography.label)
                .tracking(1)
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
}
