import SwiftUI
import UIKit

struct SettingsPage: View {
    @State private var showDeviceMessages = false
    @AppStorage("todayos.ui.style") private var uiStyle = StudyUIStyle.bento
    @Environment(\.studyAllowsMotion) private var allowsMotion
    @AppStorage(StudyMotionChoice.storageKey) private var motionChoice = StudyMotionChoice.system
    @Environment(\.colorScheme) private var colorScheme
    @AppStorage(AppSettingKey.studyTone) private var tone = StudyTone.night
    @ObservedObject private var industrialTheme = IndustrialThemeStore.shared
    @EnvironmentObject private var store: LocalStore
    @EnvironmentObject private var sync: SyncEngine
    @EnvironmentObject private var syncV2: SyncV2Engine
    @EnvironmentObject private var auth: AuthStore
    @EnvironmentObject private var content: ContentStore

    @State private var showLogin = false
    @State private var confirmRegenerate = false
    @State private var didCopy = false
    @State private var newAddress = ""
    @State private var addError: String?
    @AppStorage(AppSettingKey.tabBarAppearance) private var tabBarAppearanceRaw = TabBarAppearance.glass.rawValue

    var body: some View {
        LSPage(no: "15", en: "SETTINGS", title: "设置中心",
               subtitle: "外观主题、云端同步、账号与系统偏好。",
               sideTop: "LOCAL", sideBottom: "v\(appVersion)") {

            // 顶部神圣齿轮星象白狐设置头卡 + 日/夜一键切换
            let isDay = (colorScheme == .light)
            VStack(alignment: .leading, spacing: DS.Spacing.md) {
                HStack(spacing: DS.Spacing.control) {
                    Image("StarWolfFoxAvatar")
                        .resizable()
                        .scaledToFill()
                        .frame(width: 40, height: 40)
                        .clipShape(Circle())
                        .overlay(Circle().stroke(DS.Palette.brass.opacity(0.65), lineWidth: 1.2))
                    VStack(alignment: .leading, spacing: DS.Spacing.xxs) {
                        Text("TODAY OS · v\(appVersion)")
                            .font(DS.Typography.tag)
                            .foregroundStyle(isDay ? Color(hex: 0x8A5E0A) : DS.Palette.brass)
                        Text("神圣星轨白狐 · 外观与偏好")
                            .font(DS.Typography.bodyStrong)
                            .foregroundStyle(isDay ? Color(hex: 0x101926) : .white)
                    }
                    Spacer()
                }

                HStack(spacing: DS.Spacing.sm) {
                    toneQuickButton(.night, icon: "moon.stars.fill", title: "深空夜")
                    toneQuickButton(.day, icon: "sun.max.fill", title: "雪原昼")
                    toneQuickButton(.system, icon: "circle.lefthalf.filled", title: "随系统")
                }
            }
            .padding(DS.Spacing.md)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background {
                Color.clear
                    .overlay {
                        Image(isDay ? "StarWolfSettingsBannerDay" : "StarWolfSettingsBanner")
                            .resizable()
                            .scaledToFill()
                    }
                    .clipped()
                    .overlay {
                        LinearGradient(
                            colors: isDay
                                ? [Color.white.opacity(0.92), Color.white.opacity(0.70)]
                                : [Color(hex: 0x0B121E, opacity: 0.90), Color(hex: 0x0B121E, opacity: 0.48)],
                            startPoint: .leading, endPoint: .trailing
                        )
                    }
                    .allowsHitTesting(false)
            }
            .clipShape(CutCornerShape(cut: 11))
            .contentShape(CutCornerShape(cut: 11))
            .overlay { CutCornerShape(cut: 11).stroke(DS.Palette.brass.opacity(0.38), lineWidth: 1).allowsHitTesting(false) }

            LSSection(index: "00", title: "账号与同步身份", trailing: "ACCOUNT")

            DSCard {
                VStack(alignment: .leading, spacing: DS.Spacing.sm) {
                    if auth.isSignedIn {
                        HStack(spacing: DS.Spacing.control) {
                            AvatarButton(size: 40)
                            VStack(alignment: .leading, spacing: DS.Spacing.xs) {
                                Text(auth.accountName)
                                    .font(DS.Typography.caption.weight(.bold))
                                    .foregroundStyle(DS.Palette.text1)
                                Text("已登录")
                                    .font(DS.Typography.small)
                                    .foregroundStyle(DS.Palette.text4)
                            }
                            Spacer(minLength: 0)
                        }

                        if let message = auth.avatarMessage {
                            Text(message)
                                .font(DS.Typography.small)
                                .foregroundStyle(DS.Palette.success)
                        }

                        HStack(spacing: DS.Spacing.sm) {
                            Button {
                                showLogin = true
                            } label: {
                                Text("账号详情").frame(maxWidth: .infinity)
                            }
                            .buttonStyle(LSButtonStyle(kind: .ghost))

                            Button {
                                auth.logout()
                            } label: {
                                Text("退出登录").frame(maxWidth: .infinity)
                            }
                            .buttonStyle(LSButtonStyle(kind: .danger))
                        }

                        Text("只退出这台手机，本机数据和头像保留。")
                            .font(DS.Typography.small)
                            .foregroundStyle(DS.Palette.text5)
                            .lineSpacing(2)
                    } else {
                        Text("登录后头像会同步到电脑。未登录时仅本机保存，可手填 token。")
                            .font(DS.Typography.small)
                            .foregroundStyle(DS.Palette.text5)
                            .lineSpacing(2)

                        Button {
                            showLogin = true
                        } label: {
                            Text("登录 / 注册").frame(maxWidth: .infinity)
                        }
                        .buttonStyle(LSButtonStyle())
                    }

                    Text("本机存档：\(auth.isSignedIn ? auth.accountName : "匿名") · 切换账号会切换本机存档")
                        .font(DS.Typography.small)
                        .foregroundStyle(DS.Palette.text5)
                        .lineSpacing(2)
                        .padding(.top, DS.Spacing.xxs)
                }
            }

            LSSection(index: "01", title: "同步地址", trailing: "ENDPOINTS")

            DSCard(padding: 0) {
                VStack(spacing: 0) {
                    VStack(alignment: .leading, spacing: DS.Spacing.tight) {
                        Text("按顺序探测，第一个能通的自动使用；走通过的地址会自动置顶。")
                            .font(DS.Typography.small)
                            .foregroundStyle(DS.Palette.text5)
                            .lineSpacing(2)
                        Text("电脑的局域网 IP 变了，就把新地址加进来；域名 fxerly.asia 也作为一条候选一起探测。")
                            .font(DS.Typography.small)
                            .foregroundStyle(DS.Palette.text5)
                            .lineSpacing(2)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, DS.Spacing.md)
                    .padding(.vertical, DS.Spacing.control)

                    if sync.candidates.isEmpty {
                        rowDivider
                        Text("还没有同步地址，先在下面添加一条。")
                            .font(DS.Typography.small)
                            .foregroundStyle(DS.Palette.warning)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(DS.Spacing.md)
                    }

                    ForEach(sync.candidates, id: \.self) { address in
                        rowDivider
                        candidateRow(address)
                    }

                    rowDivider

                    VStack(alignment: .leading, spacing: DS.Spacing.tight) {
                        Text("添加地址")
                            .font(DS.Typography.label)
                            .tracking(1.1)
                            .foregroundStyle(DS.Palette.text4)
                        HStack(spacing: DS.Spacing.sm) {
                            TextField("192.168.31.44:8000 或 https://fxerly.asia", text: $newAddress)
                                .font(DS.Typography.micro.monospaced())
                                .foregroundStyle(DS.Palette.text1)
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                                .keyboardType(.URL)
                                .padding(DS.Spacing.sm)
                                .background(DS.Palette.card3.opacity(0.5))
                                .overlay(Rectangle().stroke(DS.Palette.separator, lineWidth: 1))
                            Button {
                                addError = sync.addCandidate(newAddress)
                                if addError == nil { newAddress = "" }
                            } label: {
                                Text("添加")
                            }
                            .buttonStyle(LSButtonStyle(kind: .ghost, compact: true))
                        }
                        if let addError {
                            Text(addError)
                                .font(DS.Typography.small)
                                .foregroundStyle(DS.Palette.danger)
                        }
                    }
                    .padding(.horizontal, DS.Spacing.md)
                    .padding(.vertical, DS.Spacing.control)

                    rowDivider
                    field("探测路径", text: $sync.probePath,
                          hint: "默认 api/ping，服务端免鉴权", keyboard: .URL)
                    rowDivider

                    HStack {
                        VStack(alignment: .leading, spacing: DS.Spacing.xs) {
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
                    .padding(.horizontal, DS.Spacing.md)
                    .padding(.vertical, DS.Spacing.control)
                }
            }

            LSSection(index: "02", title: uiStyle == .bento ? "界面与外观" : "外观与工业配色", trailing: uiStyle == .bento ? "APPEARANCE" : "INDUSTRIAL THEME")

            DSCard {
                VStack(alignment: .leading, spacing: DS.Spacing.control) {
                    Text("界面风格")
                        .font(DS.Typography.caption.weight(.semibold))
                        .foregroundStyle(DS.Palette.text2)
                    Picker("界面风格", selection: $uiStyle) {
                        ForEach(StudyUIStyle.allCases) { style in
                            Text(style.title).tag(style)
                        }
                    }
                    .pickerStyle(.segmented)

                    Text("本机页面动效")
                        .font(DS.Typography.caption.weight(.semibold))
                        .foregroundStyle(DS.Palette.text2)
                    Picker("本机页面动效", selection: $motionChoice) {
                        ForEach(StudyMotionChoice.allCases) { choice in
                            Text(choice.title).tag(choice)
                        }
                    }
                    .pickerStyle(.segmented)
                    AppearanceIconPicker()
                    Button("双端消息、通知与手表",systemImage:"laptopcomputer.and.iphone") {
                        showDeviceMessages = true
                    }
                    .sheet(isPresented:$showDeviceMessages) { ProtectedDeviceMessages() }
                    .onChange(of:store.spaceID) { _,_ in showDeviceMessages = false }
                    Picker("学习界面", selection: $tone) {
                        Text(uiStyle == .bento ? "夜间" : "夜间 · 工业").tag(StudyTone.night)
                        Text(uiStyle == .bento ? "日间" : "日间 · 白金").tag(StudyTone.day)
                        Text("跟随系统").tag(StudyTone.system)
                    }.pickerStyle(.segmented)

                    if uiStyle == .classic && tone != .day {
                        VStack(alignment: .leading, spacing: DS.Spacing.tight) {
                            Text("夜间工业艺术配色方案")
                                .font(DS.Typography.caption.weight(.semibold))
                                .foregroundStyle(DS.Palette.text2)
                            HStack(spacing: DS.Spacing.sm) {
                                ForEach(IndustrialNightTheme.allCases) { item in
                                    let active = (industrialTheme.nightTheme == item)
                                    Button {
                                        DSHaptics.light()
                                        withAnimation(allowsMotion ? .easeInOut(duration: 0.16) : nil) {
                                            industrialTheme.nightTheme = item
                                        }
                                    } label: {
                                        VStack(alignment: .leading, spacing: DS.Spacing.xs) {
                                            HStack(spacing: DS.Spacing.tight) {
                                                Circle()
                                                    .fill(Color(hex: item.swatchHex))
                                                    .frame(width: 10, height: 10)
                                                Text(item.title)
                                                    .font(DS.Typography.small.weight(.bold))
                                                    .foregroundStyle(active ? DS.Palette.text1 : DS.Palette.text3)
                                                    .lineLimit(1)
                                            }
                                            Text(item.subtitle)
                                                .font(DS.Typography.micro)
                                                .foregroundStyle(DS.Palette.text4)
                                                .lineLimit(1)
                                        }
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                        .padding(.horizontal, DS.Spacing.sm).padding(.vertical, DS.Spacing.sm)
                                        .background(active ? Color(hex: item.swatchHex, opacity: 0.16) : DS.Palette.card3)
                                        .overlay(
                                            RoundedRectangle(cornerRadius: DS.Layout.control)
                                                .stroke(active ? Color(hex: item.swatchHex, opacity: 0.78) : DS.Palette.separator, lineWidth: active ? 1.2 : 0.8)
                                        )
                                        .clipShape(RoundedRectangle(cornerRadius: DS.Layout.control))
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                    }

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
                    if syncV2.available || SyncEngine.v2Authoritative {
                        kv("学习数据", entityStatus, tint:entityColor)
                        kv("当前通道",syncV2.routeText)
                        kv("待发送","\(syncV2.pendingCount) 条",last:syncV2.lastSyncAt == nil)
                        if let date = syncV2.lastSyncAt {
                            kv("上次成功",Self.stamp.string(from:date),last:true)
                        }
                    } else {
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
                                .padding(.top, DS.Spacing.tight)
                        }
                    }

                    VStack(alignment: .leading, spacing: DS.Spacing.xs) {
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
                                .padding(.top, DS.Spacing.xxs)
                        }
                    }
                    .padding(.top, DS.Spacing.tight)

                    HStack(spacing: DS.Spacing.sm) {
                        Button {
                            Task { await sync.probeAll() }
                        } label: {
                            HStack(spacing: DS.Spacing.tight) {
                                Text("测试连接")
                                if sync.isWorking {
                                    ProgressView().controlSize(.mini)
                                }
                            }
                            .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(LSButtonStyle(kind: .ghost))

                        Button {
                            Task {
                                if syncV2.available {
                                    await syncV2.retryNow()
                                } else {
                                    await sync.applySettingsAndSync()
                                }
                            }
                        } label: {
                            Text("保存并同步").frame(maxWidth: .infinity)
                        }
                        .buttonStyle(LSButtonStyle())
                    }
                    .padding(.top, DS.Spacing.control)

                    rowDivider
                        .padding(.top, DS.Spacing.control)

                    kv("内容数据", content.summary,
                       tint: content.phase == .failed || content.phase == .partial
                            ? DS.Palette.warning : DS.Palette.text2,
                       last: content.lastSyncAt == nil)
                    if let contentSyncAt = content.lastSyncAt {
                        kv("内容上次同步", Self.stamp.string(from: contentSyncAt), last: true)
                    }

                    Button {
                        Task { await content.syncNow() }
                    } label: {
                        HStack(spacing: DS.Spacing.tight) {
                            Text("同步内容")
                            if content.phase == .syncing {
                                ProgressView().controlSize(.mini)
                            }
                        }
                        .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(LSButtonStyle(kind: .ghost))
                    .disabled(content.phase == .syncing)
                    .padding(.top, DS.Spacing.control)
                }
            }

            LSSection(index: "04", title: "双端路线", trailing: "DUAL-END")

            DSCard {
                VStack(alignment: .leading, spacing: DS.Spacing.sm) {
                    Picker("双端路线", selection: Binding(
                        get: { syncV2.mode },
                        set: { syncV2.setMode($0) }
                    )) {
                        ForEach(SyncRouteMode.allCases) { item in
                            Text(item.title).tag(item)
                        }
                    }
                    .pickerStyle(.segmented)

                    Text(syncV2.mode.caption)
                        .font(DS.Typography.small)
                        .foregroundStyle(DS.Palette.text5)
                        .lineSpacing(2)

                    Picker("账号优先级", selection: Binding(
                        get: { syncV2.priority },
                        set: { syncV2.setPriority($0) }
                    )) {
                        ForEach(SyncPriority.allCases) { item in
                            Text(item.title).tag(item)
                        }
                    }
                    .pickerStyle(.segmented)

                    VStack(alignment: .leading, spacing: 0) {
                        kv("协议", syncV2.available ? "实体级 v2" : "不可用（回退整份）",
                           tint: syncV2.available ? DS.Palette.success : DS.Palette.warning)
                        kv("当前路线", syncV2.routeText)
                        kv("状态", syncV2.statusText)
                        kv("待发", "\(syncV2.pendingCount) 条",
                           tint: syncV2.pendingCount > 0 ? DS.Palette.warning : DS.Palette.text2)
                        kv("冲突", "\(syncV2.conflicts.count) 条",
                           tint: syncV2.conflicts.isEmpty ? DS.Palette.success : DS.Palette.danger,
                           last: true)
                    }
                    .padding(.top, DS.Spacing.xxs)

                    if let error = syncV2.lastError {
                        Text(error)
                            .font(DS.Typography.small)
                            .foregroundStyle(DS.Palette.danger)
                            .lineSpacing(2)
                    }

                    HStack(spacing: DS.Spacing.sm) {
                        Button {
                            Task { await syncV2.retryNow() }
                        } label: {
                            HStack(spacing: DS.Spacing.tight) {
                                Text("立即同步")
                                if syncV2.state == .syncing {
                                    ProgressView().controlSize(.mini)
                                }
                            }
                            .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(LSButtonStyle(kind: .ghost))

                        Button {
                            Task { await syncV2.switchRoute(to: syncV2.mode) }
                        } label: {
                            HStack(spacing: DS.Spacing.tight) {
                                Text("切换并对账")
                                if syncV2.isSwitching {
                                    ProgressView().controlSize(.mini)
                                }
                            }
                            .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(LSButtonStyle())
                        .disabled(syncV2.isSwitching || syncV2.state == .syncing)
                    }

                    LSRouteRow(title: "冲突中心",
                               subtitle: "逐条选择保留哪一端，查看审计",
                               value: syncV2.conflicts.isEmpty ? "无" : "\(syncV2.conflicts.count)",
                               icon: "arrow.triangle.branch") {
                        ConflictCenterPage()
                    }
                    .padding(.top, DS.Spacing.xxs)
                }
            }

            if let conflict = sync.pendingConflict {
                LSSection(index: "05", title: "待处理", trailing: "CONFLICT")
                DSCard {
                    VStack(alignment: .leading, spacing: DS.Spacing.sm) {
                        Text("电脑端 rev \(conflict.rev) 与本地改动冲突。")
                            .font(DS.Typography.body)
                            .foregroundStyle(DS.Palette.text2)
                        HStack(spacing: DS.Spacing.sm) {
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

            LSSection(index: "06", title: "凭据", trailing: "TOKEN")

            DSCard {
                VStack(alignment: .leading, spacing: DS.Spacing.sm) {
                    Text("X-Fxly-Token")
                        .font(DS.Typography.label)
                        .tracking(1.2)
                        .foregroundStyle(DS.Palette.text4)
                    TextField("X-Fxly-Token", text: $auth.manualToken, axis: .vertical)
                        .font(DS.Typography.micro.monospaced())
                        .foregroundStyle(DS.Palette.text2)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .padding(DS.Spacing.control)
                        .background(DS.Palette.card3.opacity(0.5))
                        .overlay(Rectangle().stroke(DS.Palette.separator, lineWidth: 1))
                    HStack(spacing: DS.Spacing.sm) {
                        Button {
                            UIPasteboard.general.string = auth.manualToken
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
                    Text("这是登录前的老通道：把电脑端 users.json 里这个账号的 token 填进来即可同步，不登录也能用。已登录时优先使用账号会话，这里的内容会被忽略。token 存在 Keychain，不导出、不打印日志。")
                        .font(DS.Typography.small)
                        .foregroundStyle(DS.Palette.text5)
                        .lineSpacing(3)
                }
            }

            LSSection(index: "07", title: "数据", trailing: "LOCAL")

            DSCard {
                VStack(alignment: .leading, spacing: 0) {
                    kv("快照目录", "Documents/StudyHelper/snapshots")
                    kv("本地备份", "最近 10 份", last: true)
                    Text("导出 / 导入 JSON、恢复备份、冲突日志导出安排在 P5。")
                        .font(DS.Typography.small)
                        .foregroundStyle(DS.Palette.text5)
                        .lineSpacing(3)
                        .padding(.top, DS.Spacing.sm)
                }
            }

            LSSection(index: "08", title: "健康", trailing: "HEALTHKIT")

            DSCard(padding: DS.Spacing.md) {
                LSRouteRow(title: "健康数据",
                           subtitle: "先走 HealthKit 只读；签名不支持时改为导入 XML",
                           value: "查看", icon: "heart.text.square") {
                    HealthView()
                }
            }

            LSSection(index: "09", title: "关于", trailing: "ABOUT")

            DSCard {
                VStack(alignment: .leading, spacing: 0) {
                    kv("App 版本", appVersion)
                    kv("Bundle ID", Bundle.main.bundleIdentifier ?? "-")
                    kv("部署目标", "iOS 26.0+", last: true)
                    Text("同步会按候选列表依次探测，自动选第一条能通的；局域网 IP 变了只需在 01 里加新地址，旧地址可直接删掉。")
                        .font(DS.Typography.small)
                        .foregroundStyle(DS.Palette.text5)
                        .lineSpacing(3)
                        .padding(.top, DS.Spacing.sm)
                }
            }

            LSSection(index: "10", title: "成绩", trailing: "TARGETS")

            DSCard(padding: DS.Spacing.md) {
                LSRouteRow(title: "成绩目标",
                           subtitle: "设置各科目标线，例如英语 135",
                           value: "设置", icon: "target") {
                    PrivacyGate { ExamScoreGoalsPage() }
                }
            }

            LSSection(index: "11", title: "更新日志", trailing: "CHANGELOG")

            DSCard(padding: DS.Spacing.md) {
                LSRouteRow(title: "更新日志",
                           subtitle: "每次打包做了什么；离线显示上次缓存",
                           value: "查看", icon: "clock.arrow.circlepath") {
                    ChangelogPage()
                }
            }

            // 管理员入口：只在服务端确认身份后显示；非管理员即使进来，接口也会逐项拒绝。
            if auth.isAdmin {
                LSSection(index: "12", title: "管理员", trailing: "ADMIN")

                DSCard(padding: DS.Spacing.md) {
                    LSRouteRow(title: "管理员控制台",
                               subtitle: "审核入库、题库、成员、云盘、热更新、邀请码",
                               value: "进入", icon: "shield.lefthalf.filled") {
                        AdminPage()
                    }
                }
            }
        }
        .confirmationDialog("重新生成 token？", isPresented: $confirmRegenerate, titleVisibility: .visible) {
            Button("重新生成", role: .destructive) {
                auth.manualToken = TokenStore.randomHex(byteCount: 32)
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text("生成后旧 token 立即失效；记得同步更新 Windows 端配置，否则会返回 401。")
        }
        .sheet(isPresented: $showLogin) {
            LoginPage().environmentObject(auth)
        }
    }

    // MARK: - 行

    /// 一条候选地址：地址 + 最近一次探测结果 + 置顶/删除。
    private func candidateRow(_ address: String) -> some View {
        HStack(alignment: .top, spacing: DS.Spacing.control) {
            VStack(alignment: .leading, spacing: DS.Spacing.xs) {
                HStack(spacing: DS.Spacing.tight) {
                    if sync.activeAddress == address {
                        Circle()
                            .fill(DS.Palette.success)
                            .frame(width: 5, height: 5)
                    }
                    Text(address)
                        .font(DS.Typography.micro.monospaced())
                        .foregroundStyle(DS.Palette.text1)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                }
                HStack(alignment: .top, spacing: DS.Spacing.xs) {
                    Image(systemName: statusIcon(address))
                        .font(DS.Typography.micro.weight(.medium))
                        .padding(.top, 1)
                    VStack(alignment: .leading, spacing: DS.Spacing.xxs) {
                        Text(statusLine(address))
                        if let advice = failureAdvice(address) {
                            Text(advice)
                                .foregroundStyle(DS.Palette.text5)
                                .lineSpacing(2)
                        }
                    }
                }
                .font(DS.Typography.small)
                .foregroundStyle(statusColor(address))
            }
            Spacer(minLength: 8)
            // 每条地址的次要操作收进一个菜单，避免每行并排两颗按钮。
            Menu {
                if sync.candidates.first != address {
                    Button {
                        sync.promoteCandidate(address)
                    } label: {
                        Label("设为优先", systemImage: "arrow.up")
                    }
                }
                Button(role: .destructive) {
                    sync.removeCandidate(address)
                } label: {
                    Label("删除地址", systemImage: "trash")
                }
            } label: {
                Image(systemName: "ellipsis")
                    .font(DS.Typography.small.weight(.semibold))
                    .foregroundStyle(DS.Palette.text3)
                    .frame(width: 30, height: 30)
                    .overlay(Rectangle().stroke(DS.Palette.separator, lineWidth: 1))
                    .contentShape(Rectangle())
            }
        }
        .padding(.horizontal, DS.Spacing.md)
        .padding(.vertical, DS.Spacing.sm)
    }

    private func statusLine(_ address: String) -> String {
        guard let result = sync.probeResults[address] else { return "未探测" }
        if result.ok { return "可达 · \(result.latencyMs) ms" }
        return result.failure?.title ?? "不可达"
    }

    private func failureAdvice(_ address: String) -> String? {
        guard let result = sync.probeResults[address], !result.ok else { return nil }
        return result.failure?.advice
    }

    private func statusIcon(_ address: String) -> String {
        guard let result = sync.probeResults[address] else { return "circle.dotted" }
        return result.ok ? "checkmark.circle" : "xmark.circle"
    }

    private func statusColor(_ address: String) -> Color {
        guard let result = sync.probeResults[address] else { return DS.Palette.text5 }
        return result.ok ? DS.Palette.success : DS.Palette.danger
    }

    private var rowDivider: some View {
        Rectangle().fill(DS.Palette.separator).frame(height: 1).padding(.leading, DS.Spacing.md)
    }

    @ViewBuilder
    private func field(_ label: String, text: Binding<String>, hint: String,
                       keyboard: UIKeyboardType = .default) -> some View {
        VStack(alignment: .leading, spacing: DS.Spacing.xs) {
            Text(label)
                .font(DS.Typography.label)
                .tracking(1.1)
                .foregroundStyle(DS.Palette.text4)
            TextField(label, text: text)
                .font(DS.Typography.micro.monospaced())
                .foregroundStyle(DS.Palette.text1)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .keyboardType(keyboard)
                .padding(DS.Spacing.sm)
                .background(DS.Palette.card3.opacity(0.5))
                .overlay(Rectangle().stroke(DS.Palette.separator, lineWidth: 1))
            Text(hint)
                .font(DS.Typography.small)
                .foregroundStyle(DS.Palette.text5)
        }
        .padding(.horizontal, DS.Spacing.md)
        .padding(.vertical, DS.Spacing.control)
    }

    private var entityStatus: String {
        if !syncV2.conflicts.isEmpty { return "有冲突 · 请选择保留版本" }
        if syncV2.state == .idle && syncV2.pendingCount > 0 { return "本机已保存 · 等待上传" }
        return syncV2.statusText
    }

    private var entityColor: Color {
        if !syncV2.conflicts.isEmpty || syncV2.lastError != nil { return DS.Palette.danger }
        if syncV2.pendingCount > 0 || syncV2.state != .idle || !syncV2.writable { return DS.Palette.warning }
        return syncV2.lastSyncAt == nil ? DS.Palette.text2 : DS.Palette.success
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
        .padding(.vertical, DS.Spacing.tight)
        .overlay(alignment: .bottom) {
            if !last {
                Rectangle().fill(DS.Palette.separator).frame(height: 1).opacity(0.5)
            }
        }
    }

    private func toneQuickButton(_ target: StudyTone, icon: String, title: String) -> some View {
        let active = (tone == target)
        return Button {
            DSHaptics.tap()
            tone = target
        } label: {
            HStack(spacing: DS.Spacing.xs) {
                Image(systemName: icon)
                    .font(.caption.weight(.semibold))
                Text(title)
                    .font(.caption.weight(active ? .bold : .medium))
            }
            .foregroundStyle(active ? DS.Palette.brass : DS.Palette.text2)
            .frame(maxWidth: .infinity, minHeight: 36)
            .background(active ? DS.Palette.brass.opacity(0.16) : DS.Palette.card3)
            .clipShape(RoundedRectangle(cornerRadius: DS.Layout.control))
            .overlay(RoundedRectangle(cornerRadius: DS.Layout.control).stroke(active ? DS.Palette.brass : DS.Palette.separator, lineWidth: 1))
        }
        .buttonStyle(.plain)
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

/// Alternate icons are a device preference. Query UIKit again after the system prompt.
private struct AppearanceIconPicker: View {
    @State private var selected = UIApplication.shared.alternateIconName ?? ""
    @State private var applying = false
    @State private var error = ""
    @Environment(\.scenePhase) private var phase

    var body: some View {
        if UIApplication.shared.supportsAlternateIcons {
            VStack(alignment: .leading, spacing: DS.Spacing.sm) {
                Text("软件图标").font(DS.Typography.caption.weight(.semibold)).foregroundStyle(DS.Palette.text2)
                Picker("软件图标", selection: Binding(get: { selected }, set: change)) {
                    Text("白狼 · 日").tag("")
                    Text("PRTS").tag("PRTSIcon")
                    Text("经典原版").tag("ClassicIcon")
                }
                .pickerStyle(.segmented)
                .disabled(applying)
                if !error.isEmpty { Text(error).font(.caption).foregroundStyle(.secondary) }
            }
            .onChange(of: phase) { _, status in
                if status == .active { selected = UIApplication.shared.alternateIconName ?? "" }
            }
        }
    }

    private func change(_ key: String) {
        guard key != selected, !applying, phase == .active else { return }
        applying = true
        error = ""
        UIApplication.shared.setAlternateIconName(key.isEmpty ? nil : key) { issue in
            let failed = issue != nil
            DispatchQueue.main.async {
                selected = UIApplication.shared.alternateIconName ?? ""
                applying = false
                if failed { error = "未更换图标，请回到主屏幕后再试。" }
            }
        }
    }
}
