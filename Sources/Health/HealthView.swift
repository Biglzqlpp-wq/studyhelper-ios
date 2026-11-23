import SwiftUI
import UniformTypeIdentifiers

/// 健康页：授权入口 + 最近 7 天睡眠 + 健康 App 导出 XML 的兜底导入。
/// 这里不写 Fxerly.json，睡眠只落独立文件 `sleep-Fxerly.json`。
struct HealthView: View {
    @EnvironmentObject private var health: HealthStore
    @EnvironmentObject private var store: LocalStore
    @EnvironmentObject private var sync: SyncEngine
    @StateObject private var importer = HealthXMLImporter()
    @State private var showFilePicker = false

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
                       tint: health.authorizationNote == "未请求" ? DS.Palette.warning : DS.Palette.text2)
                    kv("云端同步", sync.statusText,
                       tint: sync.lastError == nil ? DS.Palette.text2 : DS.Palette.danger,
                       last: health.lastError == nil && sync.lastError == nil)

                    if let error = health.lastError {
                        Text(error)
                            .font(DS.Typography.small)
                            .foregroundStyle(DS.Palette.danger)
                            .padding(.top, 8)
                    }
                    if let syncError = sync.lastError {
                        Text("同步失败：\(syncError)")
                            .font(DS.Typography.small)
                            .foregroundStyle(DS.Palette.danger)
                            .lineSpacing(3)
                            .padding(.top, 8)
                    }

                    HStack(spacing: 8) {
                        Button {
                            Task {
                                await health.requestAuthorization()
                                await sync.syncNow(reason: "health-auth")
                            }
                        } label: {
                            Text("连接 Apple 健康").frame(maxWidth: .infinity)
                        }
                        .buttonStyle(LSButtonStyle())
                        .disabled(!health.isAvailable)
                        .opacity(health.isAvailable ? 1 : 0.4)

                        Button {
                            Task {
                                await health.refreshSleep()
                                await sync.syncNow(reason: "health-refresh")
                            }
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

            LSSection(index: "03", title: "导入健康 XML", trailing: "FALLBACK")

            DSCard {
                VStack(alignment: .leading, spacing: 10) {
                    Text("健康 App → 右上角头像 → 导出所有健康数据，会得到一个 zip。在「文件」里解压后，选里面的 export.xml。解析只取睡眠记录，写入本机 sleep-Fxerly.json。")
                        .font(DS.Typography.small)
                        .foregroundStyle(DS.Palette.text5)
                        .lineSpacing(3)

                    Button {
                        showFilePicker = true
                    } label: {
                        Text(importer.hasPickedFile ? "重新选择 export.xml" : "选择 export.xml")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(LSButtonStyle())
                    .disabled(importer.isBusy)

                    if importer.hasPickedFile {
                        VStack(alignment: .leading, spacing: 8) {
                            kv("文件", importer.fileName)
                            kv("大小", importer.fileSizeText, last: true)

                            if importer.isBusy {
                                ProgressView(value: min(max(importer.progress, 0), 1))
                                    .tint(DS.Palette.accent)
                                Text("\(Int(importer.progress * 100))% · 记录 \(importer.parsedTotalRecords) 条，睡眠 \(importer.parsedSleepRecords) 条")
                                    .font(DS.Typography.small)
                                    .foregroundStyle(DS.Palette.text4)
                                Button("取消导入") { importer.cancel() }
                                    .buttonStyle(LSButtonStyle(kind: .ghost, compact: true))
                            } else if let summary = importer.summaryText {
                                Text(summary)
                                    .font(DS.Typography.small)
                                    .foregroundStyle(DS.Palette.success)
                                    .lineSpacing(3)
                                Button("再导入一次") {
                                    importXML()
                                }
                                .buttonStyle(LSButtonStyle(kind: .ghost, compact: true))
                            } else {
                                if let error = importer.errorText {
                                    Text(error)
                                        .font(DS.Typography.small)
                                        .foregroundStyle(DS.Palette.danger)
                                        .lineSpacing(3)
                                }
                                Button {
                                    importXML()
                                } label: {
                                    Text("开始解析导入").frame(maxWidth: .infinity)
                                }
                                .buttonStyle(LSButtonStyle())
                            }
                        }
                        .padding(.top, 2)
                    }
                }
            }
        }
        .task {
            if health.sleepByDay.isEmpty {
                await health.refreshSleep()
            }
        }
        .onChange(of: store.dataVersion) { _, _ in
            health.reloadLocal()
        }
        .fileImporter(isPresented: $showFilePicker,
                      allowedContentTypes: [.xml, .data],
                      allowsMultipleSelection: false) { result in
            switch result {
            case .success(let urls):
                if let url = urls.first { importer.prepare(url: url) }
            case .failure(let error):
                importer.setPickerError(error.localizedDescription)
            }
        }
    }

    private func importXML() {
        Task {
            await importer.startImport(into: store)
            health.reloadLocal()
            await sync.syncNow(reason: "health-import")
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
