import SwiftUI
import UIKit

struct ProbeHomeView: View {
    @StateObject private var live = LiveActivityProbe()
    @StateObject private var alarm = AlarmKitProbe()
    @StateObject private var notify = NotificationProbe()
    @StateObject private var camera = CameraOCRProbe()
    @StateObject private var avatar = AvatarCropProbe()

    @State private var showPicker = false
    @State private var pickedImage: UIImage?

    private let cropSide: CGFloat = 260

    var body: some View {
        ScrollView {
            VStack(spacing: 14) {
                header
                environmentCard
                liveActivityCard
                alarmKitCard
                notificationCard
                cameraCard
                avatarCard
                footer
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 20)
        }
        .background(ProbeTheme.background.ignoresSafeArea())
        .task {
            await notify.refresh()
            alarm.check()
            live.refresh()
            await camera.refreshPermissionOnly()
        }
        .sheet(isPresented: $showPicker) {
            PhotoPickerView(image: $pickedImage)
        }
        .onChange(of: pickedImage) { _, newValue in
            if let newValue {
                avatar.setImage(newValue)
            }
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("CAPABILITY / PROBE")
                .font(.system(size: 11, weight: .semibold, design: .monospaced))
                .kerning(2)
                .foregroundStyle(ProbeTheme.accent)
            Text("能力探针")
                .font(.system(size: 30, weight: .bold))
                .foregroundStyle(.white)
            Text("免费证书自签条件下，真机验证 StudyHelper 依赖的五项能力。")
                .font(.system(size: 12))
                .foregroundStyle(ProbeTheme.dim)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.bottom, 2)
    }

    private var environmentCard: some View {
        ProbeCard(index: "00", title: "运行环境", hint: "") {
            ProbeRow(key: "系统版本", value: "\(UIDevice.current.systemName) \(UIDevice.current.systemVersion)")
            ProbeRow(key: "机型标识", value: machineIdentifier)
            ProbeRow(key: "App 版本", value: appVersion)
            ProbeRow(key: "Bundle ID", value: Bundle.main.bundleIdentifier ?? "—")
            ProbeRow(key: "签名方式", value: "免费证书 / 自签", tone: .warn)
        }
    }

    private var liveActivityCard: some View {
        ProbeCard(
            index: "01",
            title: "Live Activity（灵动岛）",
            hint: "启动活动后按 Home 回桌面：灵动岛应出现计时/状态；锁屏与通知中心应出现实时活动卡片。"
        ) {
            ProbeRow(
                key: "系统实时活动开关",
                value: live.enabled ? "已开启" : "未开启",
                tone: live.enabled ? .ok : .error
            )
            ProbeRow(key: "活动 ID", value: String(live.activityID.prefix(8)))
            ProbeRow(key: "状态", value: live.status)
            if let errorText = live.errorText {
                ProbeTextBlock(text: errorText)
            }
            HStack(spacing: 8) {
                ProbeButton(title: "启动", primary: true) { live.start() }
                ProbeButton(title: "更新") { live.update() }
                ProbeButton(title: "结束") { live.end() }
            }
            ProbeNote(text: "免费证书能否安装并拉起 Widget 扩展，是这一项的关键判定点。")
        }
    }

    private var alarmKitCard: some View {
        ProbeCard(
            index: "02",
            title: "预约启动（AlarmKit，iOS 26）",
            hint: "AlarmKit 的闹钟会在指定时间穿透静音与专注模式，并自动生成系统托管实时活动。"
        ) {
            ProbeRow(
                key: "框架可编译",
                value: alarm.frameworkLinked ? "是" : "否",
                tone: alarm.frameworkLinked ? .ok : .error
            )
            ProbeRow(
                key: "系统版本",
                value: alarm.osSupported ? "≥ iOS 26" : "低于 iOS 26",
                tone: alarm.osSupported ? .ok : .error
            )
            ProbeRow(key: "授权状态", value: alarm.status)
            if let errorText = alarm.errorText {
                ProbeTextBlock(text: errorText)
            }
            HStack(spacing: 8) {
                ProbeButton(title: "检查状态") { alarm.check() }
                ProbeButton(title: "请求授权", primary: true) { alarm.requestAuthorization() }
            }
            ProbeNote(text: "AlarmKit 需要 Apple 审核发放的 entitlement，免费自签账号基本拿不到。探针用它来确认该能力是否被迫放弃。")
        }
    }

    private var notificationCard: some View {
        ProbeCard(
            index: "03",
            title: "多条本地通知",
            hint: "一次性排入 5 条通知，10~50 秒内陆续触发；前台也会显示横幅。"
        ) {
            ProbeRow(
                key: "授权状态",
                value: notify.authText,
                tone: notify.authorized ? .ok : .warn
            )
            ProbeRow(key: "待触发", value: notify.pendingText)
            ProbeRow(key: "最近操作", value: notify.lastText)
            if let errorText = notify.errorText {
                ProbeTextBlock(text: errorText)
            }
            HStack(spacing: 8) {
                ProbeButton(title: "请求权限", primary: true) {
                    Task { await notify.requestAuthorization() }
                }
                ProbeButton(title: "排入 5 条") {
                    Task { await notify.scheduleBatch() }
                }
                ProbeButton(title: "清空") { notify.clearAll() }
            }
        }
    }

    private var cameraCard: some View {
        ProbeCard(
            index: "04",
            title: "相机 + OCR",
            hint: "后置相机取景 → 拍一张带文字的照片 → Vision 端侧识别。全程不联网。"
        ) {
            if camera.running {
                CameraPreviewView(session: camera.session)
                    .frame(height: 220)
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .strokeBorder(ProbeTheme.stroke, lineWidth: 1)
                    )
            } else {
                ZStack {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(Color.black.opacity(0.35))
                    Text("相机未开启")
                        .font(.system(size: 12))
                        .foregroundStyle(ProbeTheme.dim)
                }
                .frame(height: 120)
            }

            ProbeRow(key: "相机权限", value: camera.authorized ? "已授权" : "未授权", tone: camera.authorized ? .ok : .warn)
            ProbeRow(key: "状态", value: camera.status)
            if let errorText = camera.errorText {
                ProbeTextBlock(text: errorText)
            }
            if !camera.ocrText.isEmpty {
                ProbeTextBlock(text: camera.ocrText)
            }
            HStack(spacing: 8) {
                ProbeButton(title: "开启相机", primary: true) {
                    Task { await camera.start() }
                }
                ProbeButton(title: "拍照并 OCR") { camera.capture() }
                ProbeButton(title: "停止") { camera.stop() }
            }
        }
    }

    private var avatarCard: some View {
        ProbeCard(
            index: "05",
            title: "头像裁剪",
            hint: "从相册选一张图（PHPicker 免权限），拖动与双指缩放后裁成方形。"
        ) {
            HStack(alignment: .top, spacing: 12) {
                ZStack {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(Color.black.opacity(0.35))
                    if let image = avatar.picked {
                        Image(uiImage: image)
                            .resizable()
                            .scaledToFill()
                            .frame(width: cropSide, height: cropSide)
                            .scaleEffect(avatar.scale)
                            .offset(avatar.offset)
                    } else {
                        VStack(spacing: 6) {
                            Image(systemName: "person.crop.square")
                                .font(.system(size: 26))
                            Text("未选择图片")
                                .font(.system(size: 11))
                        }
                        .foregroundStyle(ProbeTheme.dim)
                    }
                }
                .frame(width: cropSide, height: cropSide)
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .strokeBorder(ProbeTheme.stroke, lineWidth: 1)
                )
                .contentShape(Rectangle())
                .gesture(
                    DragGesture()
                        .onChanged { value in
                            avatar.offset = value.translation
                        }
                )
                .simultaneousGesture(
                    MagnificationGesture()
                        .onChanged { value in
                            avatar.scale = min(max(value, 1), 4)
                        }
                )

                VStack(alignment: .leading, spacing: 8) {
                    Text("预览")
                        .font(.system(size: 12))
                        .foregroundStyle(ProbeTheme.dim)
                    if let cropped = avatar.cropped {
                        Image(uiImage: cropped)
                            .resizable()
                            .scaledToFill()
                            .frame(width: 84, height: 84)
                            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 10, style: .continuous)
                                    .strokeBorder(ProbeTheme.stroke, lineWidth: 1)
                            )
                    } else {
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .fill(Color.white.opacity(0.05))
                            .frame(width: 84, height: 84)
                            .overlay(
                                Text("待裁剪")
                                    .font(.system(size: 10))
                                    .foregroundStyle(ProbeTheme.dim)
                            )
                    }
                    Spacer(minLength: 0)
                }
            }

            ProbeRow(key: "状态", value: avatar.status)
            if let errorText = avatar.errorText {
                ProbeTextBlock(text: errorText)
            }
            HStack(spacing: 8) {
                ProbeButton(title: "选择图片", primary: true) { showPicker = true }
                ProbeButton(title: "裁剪") { avatar.crop(displaySide: cropSide) }
                ProbeButton(title: "清空") {
                    pickedImage = nil
                    avatar.reset()
                }
            }
        }
    }

    private var footer: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("验证顺序建议：01 实时活动 → 03 通知 → 04 相机/OCR → 05 头像裁剪 → 02 AlarmKit。")
            Text("任一项失败，把状态行原文与系统版本记下来即可。")
        }
        .font(.system(size: 11))
        .foregroundStyle(ProbeTheme.dim)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.top, 4)
    }

    private var appVersion: String {
        let info = Bundle.main.infoDictionary
        let short = info?["CFBundleShortVersionString"] as? String ?? "?"
        let build = info?["CFBundleVersion"] as? String ?? "?"
        return "\(short) (\(build))"
    }

    private var machineIdentifier: String {
        var info = utsname()
        uname(&info)
        return withUnsafeBytes(of: &info.machine) { raw in
            guard let base = raw.bindMemory(to: CChar.self).baseAddress else { return "unknown" }
            return String(cString: base)
        }
    }
}
