import SwiftUI
import UniformTypeIdentifiers

/// 健康页：授权入口 + 最近 7 天睡眠 + 健康 App 导出 XML 的兜底导入。
/// 这里不写 Fxerly.json，睡眠只落独立文件 `sleep-Fxerly.json`。
struct HealthView: View {
    @Environment(\.colorScheme) private var colorScheme
    @EnvironmentObject private var health: HealthStore
    @EnvironmentObject private var store: LocalStore
    @EnvironmentObject private var sync: SyncEngine
    @EnvironmentObject private var auth: AuthStore
    @ObservedObject private var bodyStore = BodyConditionStore.shared
    @StateObject private var importer = HealthXMLImporter()
    @State private var showFilePicker = false

    // 当前身体状况记录表单
    @State private var selectedStatus: BodyStatusKind = .steady
    @State private var energyScore: Double = 7
    @State private var sleepHoursText: String = ""
    @State private var selectedSymptoms: Set<String> = []
    @State private var bodyNote: String = ""
    @State private var syncToMoments: Bool = true
    @State private var savedToast: String?

    var body: some View {
        LSPage(no: "14", en: "HEALTH", title: "健康与身体状况",
               subtitle: "记录今日体感与精力，自动同步至「我的」朋友圈与「数据」分析页。",
               sideTop: bodyStore.latestEntry?.status.rawValue ?? (health.isAvailable ? "HK READY" : "LOCAL"),
               sideBottom: "\(bodyStore.entries.count) 条") {

            // 翡翠星轨健康视觉头图（昼夜自适应）
            let isDay = (colorScheme == .light)
            Color.clear
                .overlay {
                    Image("StarWolfHealthBanner")
                        .resizable()
                        .scaledToFill()
                        .allowsHitTesting(false)
                }
                .clipped()
                .overlay {
                    LinearGradient(
                        colors: isDay
                            ? [Color.white.opacity(0.92), Color.white.opacity(0.62)]
                            : [Color(hex: 0x0B131E, opacity: 0.86), Color(hex: 0x0B131E, opacity: 0.32)],
                        startPoint: .leading,
                        endPoint: .trailing
                    )
                    .allowsHitTesting(false)
                }
                .frame(height: 80)
                .overlay(alignment: .leading) {
                    VStack(alignment: .leading, spacing: DS.Spacing.xs) {
                        Text("BODY TELEMETRY · 三端联动")
                            .font(DS.Typography.tag)
                            .foregroundStyle(DS.Palette.success)
                        Text(bodyStore.latestEntry.map { "最新：\($0.status.rawValue) · 精力 \($0.energyLevel)/10" } ?? "记录此刻身体状态，动态调节今日学习负荷")
                            .font(DS.Typography.bodyStrong)
                            .foregroundStyle(isDay ? Color(hex: 0x101926) : .white)
                            .lineLimit(2)
                    }
                    .padding(.horizontal, DS.Layout.gutter)
                }
                .clipShape(RoundedRectangle(cornerRadius: DS.Layout.control, style: .continuous))
                .overlay { RoundedRectangle(cornerRadius: DS.Layout.control, style: .continuous).stroke(DS.Palette.success.opacity(0.35), lineWidth: 1).allowsHitTesting(false) }

            LSSection(index: "00", title: "记录当前身体状况", trailing: "同步朋友圈")

            DSCard(padding: DS.Layout.gutter) {
                VStack(alignment: .leading, spacing: DS.Spacing.md) {
                    LazyVGrid(columns: [GridItem(.flexible(), spacing: DS.Spacing.sm), GridItem(.flexible(), spacing: DS.Spacing.sm), GridItem(.flexible(), spacing: DS.Spacing.sm)], spacing: DS.Spacing.sm) {
                        ForEach(BodyStatusKind.allCases) { kind in
                            let active = selectedStatus == kind
                            Button {
                                DSHaptics.tap()
                                selectedStatus = kind
                                energyScore = Double(kind.defaultEnergy)
                            } label: {
                                VStack(spacing: DS.Spacing.xs) {
                                    Image(systemName: kind.icon)
                                        .font(DS.Typography.reading.weight(.semibold))
                                        .foregroundStyle(active ? kind.accentColor : DS.Palette.text3)
                                    Text(kind.rawValue)
                                        .font(.system(size: 11, weight: active ? .bold : .medium))
                                        .foregroundStyle(active ? DS.Palette.text1 : DS.Palette.text2)
                                        .lineLimit(1)
                                }
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, DS.Spacing.sm)
                                .background(active ? kind.accentColor.opacity(0.16) : DS.Palette.card3)
                                .overlay(Rectangle().stroke(active ? kind.accentColor : DS.Palette.separator, lineWidth: 1))
                            }
                            .buttonStyle(.plain)
                        }
                    }

                    VStack(alignment: .leading, spacing: DS.Spacing.xs) {
                        HStack {
                            Text("当前精力评分")
                                .font(DS.Typography.caption.weight(.semibold))
                                .foregroundStyle(DS.Palette.text2)
                            Spacer()
                            Text("\(Int(energyScore)) / 10")
                                .font(DS.Typography.caption.monospaced().weight(.bold))
                                .foregroundStyle(selectedStatus.accentColor)
                        }
                        Slider(value: $energyScore, in: 1...10, step: 1)
                            .tint(selectedStatus.accentColor)
                    }

                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: DS.Spacing.tight) {
                            ForEach(BodyConditionStore.symptomPresets, id: \.self) { tag in
                                let picked = selectedSymptoms.contains(tag)
                                Button {
                                    DSHaptics.tap()
                                    if picked { selectedSymptoms.remove(tag) } else { selectedSymptoms.insert(tag) }
                                } label: {
                                    Text(tag)
                                        .font(.system(size: 11, weight: picked ? .bold : .regular))
                                        .foregroundStyle(picked ? DS.Palette.brass : DS.Palette.text2)
                                        .padding(.horizontal, DS.Spacing.sm).padding(.vertical, DS.Spacing.xs)
                                        .background(picked ? DS.Palette.brass.opacity(0.16) : DS.Palette.card3)
                                        .overlay(Rectangle().stroke(picked ? DS.Palette.brass : DS.Palette.separator, lineWidth: 1))
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }

                    HStack(spacing: DS.Spacing.sm) {
                        TextField("昨晚睡眠(小时,可选)", text: $sleepHoursText)
                            .keyboardType(.decimalPad)
                            .font(DS.Typography.caption)
                            .padding(.horizontal, DS.Spacing.control).frame(height: 36)
                            .studyPanel(DS.Palette.card3)
                            .frame(width: 148)
                        TextField("补充感受（如午休后精神不错）", text: $bodyNote)
                            .font(DS.Typography.caption)
                            .padding(.horizontal, DS.Spacing.control).frame(height: 36)
                            .studyPanel(DS.Palette.card3)
                    }

                    Toggle("同步展示到「我的」朋友圈", isOn: $syncToMoments)
                        .font(DS.Typography.caption)
                        .tint(DS.Palette.success)

                    Button {
                        DSHaptics.success()
                        let sh = Double(sleepHoursText.trimmingCharacters(in: .whitespaces))
                        let author = auth.accountName.isEmpty ? "Today OS 用户" : auth.accountName
                        bodyStore.record(
                            spaceID: store.spaceID,
                            authorName: author,
                            status: selectedStatus,
                            energyLevel: Int(energyScore),
                            sleepHours: sh,
                            symptoms: Array(selectedSymptoms).sorted(),
                            note: bodyNote,
                            syncToMoments: syncToMoments
                        )
                        bodyNote = ""
                        sleepHoursText = ""
                        selectedSymptoms.removeAll()
                        savedToast = syncToMoments ? "已保存身体状况，并同步至「我的」朋友圈与「数据」分析页" : "已保存身体状况并更新数据页分析"
                    } label: {
                        Label("记录身体状况", systemImage: "checkmark.circle.fill")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(LSButtonStyle())

                    if let savedToast {
                        Text(savedToast)
                            .font(DS.Typography.small)
                            .foregroundStyle(DS.Palette.success)
                    }

                    if !bodyStore.entries.isEmpty {
                        Divider()
                        ForEach(bodyStore.entries.prefix(5)) { item in
                            HStack(spacing: DS.Spacing.sm) {
                                Image(systemName: item.status.icon)
                                    .foregroundStyle(item.status.accentColor)
                                VStack(alignment: .leading, spacing: DS.Spacing.xxs) {
                                    HStack(spacing: DS.Spacing.tight) {
                                        Text(item.status.rawValue)
                                            .font(DS.Typography.small.weight(.bold))
                                            .foregroundStyle(DS.Palette.text1)
                                        Text("精力 \(item.energyLevel)/10")
                                            .font(DS.Typography.micro.monospaced())
                                            .foregroundStyle(item.status.accentColor)
                                        if let sh = item.sleepHours {
                                            Text(String(format: "· 睡眠 %.1fh", sh))
                                                .font(DS.Typography.micro.monospaced())
                                                .foregroundStyle(DS.Palette.text3)
                                        }
                                    }
                                    if !item.note.isEmpty || !item.symptoms.isEmpty {
                                        Text(([item.symptoms.joined(separator: "、"), item.note].filter { !$0.isEmpty }).joined(separator: " · "))
                                            .font(DS.Typography.micro)
                                            .foregroundStyle(DS.Palette.text3)
                                            .lineLimit(1)
                                    }
                                }
                                Spacer()
                                Text(item.dayKey.suffix(5))
                                    .font(DS.Typography.micro.monospaced())
                                    .foregroundStyle(DS.Palette.text4)
                            }
                            .padding(.vertical, DS.Spacing.xxs)
                        }
                    }
                }
            }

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
                            .padding(.top, DS.Spacing.sm)
                    }
                    if let syncError = sync.lastError {
                        Text("同步失败：\(syncError)")
                            .font(DS.Typography.small)
                            .foregroundStyle(DS.Palette.danger)
                            .lineSpacing(3)
                            .padding(.top, DS.Spacing.sm)
                    }

                    HStack(spacing: DS.Spacing.sm) {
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
                            HStack(spacing: DS.Spacing.tight) {
                                Text("重新读取")
                                if health.isRefreshing {
                                    ProgressView().controlSize(.small)
                                }
                            }
                        }
                        .buttonStyle(LSButtonStyle(kind: .ghost))
                    }
                    .padding(.top, DS.Spacing.md)

                    Text("只读，不写回健康 App。iOS 只会在首次询问读权限，之后可在 设置 → 健康 → 数据访问 中修改。")
                        .font(DS.Typography.small)
                        .foregroundStyle(DS.Palette.text5)
                        .lineSpacing(3)
                        .padding(.top, DS.Spacing.control)
                }
            }

            LSSection(index: "02", title: "最近 7 天睡眠", trailing: "SLEEP")

            DSCard(padding: DS.Spacing.md) {
                if health.sleepByDay.isEmpty {
                    EmptyStateView(icon: "bed.double",
                                   title: "没有数据，或未授权",
                                   message: "若已授权，请确认健康 App 里最近有睡眠记录。")
                } else {
                    VStack(spacing: 0) {
                        ForEach(health.sleepByDay.prefix(7), id: \.date) { item in
                            HStack(spacing: DS.Spacing.sm) {
                                Text(item.date)
                                    .font(DS.Typography.micro.monospaced().weight(.medium))
                                    .foregroundStyle(DS.Palette.text3)
                                Spacer()
                                Text(String(format: "%.1f h", item.hours))
                                    .font(DS.Typography.small.monospaced().weight(.semibold))
                                    .foregroundStyle(item.hours < 6.5 ? DS.Palette.danger : DS.Palette.text1)
                            }
                            .padding(.vertical, DS.Spacing.sm)
                            .overlay(alignment: .bottom) {
                                Rectangle().fill(DS.Palette.separator).frame(height: 1)
                            }
                        }
                    }
                    Text("睡眠记录会写入本机睡眠文件（按账号分区），并随主存档同步。低于 6.5 小时的记录标红。")
                        .font(DS.Typography.small)
                        .foregroundStyle(DS.Palette.text5)
                        .lineSpacing(3)
                        .padding(.top, DS.Spacing.sm)
                }
            }

            LSSection(index: "03", title: "导入健康 XML", trailing: "FALLBACK")

            DSCard {
                VStack(alignment: .leading, spacing: DS.Spacing.control) {
                    Text("健康 App → 右上角头像 → 导出所有健康数据，会得到一个 zip。在「文件」里解压后，选里面的 export.xml。睡眠时长沿用现有同步设置。原始评分只在这里显示，不写入存档。")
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
                        VStack(alignment: .leading, spacing: DS.Spacing.sm) {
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
                                scoreResults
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
                        .padding(.top, DS.Spacing.xxs)
                    }
                }
            }
        }
        .task {
            bodyStore.activate(spaceID: store.spaceID)
            if health.sleepByDay.isEmpty {
                await health.refreshSleep()
            }
        }
        .onChange(of: store.dataVersion) { _, _ in
            health.reloadLocal()
        }
        .onChange(of: store.spaceID) { _, _ in importer.clearSelection() }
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

    @ViewBuilder
    private var scoreResults: some View {
        if let first = importer.scores.first {
            scoreRow(first)
            if importer.scores.count > 1 {
                DisclosureGroup("其他评分 · \(importer.scores.count - 1) 条") {
                    LazyVStack(spacing: DS.Spacing.control) {
                        ForEach(importer.scores.dropFirst()) { item in
                            scoreRow(item)
                        }
                    }
                }
                .tint(DS.Palette.brass)
            }
        } else {
            Text("文件中未识别到可用的原始睡眠评分。")
                .font(DS.Typography.small)
                .foregroundStyle(DS.Palette.text4)
        }
    }

    private func scoreRow(_ item: ImportedSleepScore) -> some View {
        HStack {
            VStack(alignment: .leading) {
                Text("睡眠评分 · \(item.id.day)").font(DS.Typography.label)
                Text(item.id.source).font(DS.Typography.small).foregroundStyle(DS.Palette.text4)
            }
            Spacer()
            Text(item.value.formatted()).font(.title2.bold().monospacedDigit())
                .foregroundStyle(DS.Palette.brass)
        }
    }

    private func importXML() {
        Task {
            guard await importer.startImport(into: store) else { return }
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
        .padding(.vertical, DS.Spacing.tight)
        .overlay(alignment: .bottom) {
            if !last {
                Rectangle().fill(DS.Palette.separator).frame(height: 1).opacity(0.5)
            }
        }
    }
}
