import AVFoundation
import SwiftUI
import UIKit

/// 扫码一键连电脑「服务器与解析中心」二维码 + 3 秒局域网自动寻机。
struct ServerQRScannerSheet: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var sync: SyncEngine
    @ObservedObject private var core = TodayOSCoreMonitor.shared

    @State private var manualURL: String = ""
    @State private var cameraAuthorized: Bool = false
    @State private var cameraDenied: Bool = false
    @State private var scannedNotice: String = ""
    @State private var busy = false

    var body: some View {
        NavigationStack {
            LSPage(no: "LINK", en: "PAIR PC", title: "连接家里电脑",
                   subtitle: "扫描电脑端 FocusLock「服务器与解析中心」二维码，或 3 秒局域网自动寻机。",
                   sideTop: core.status.isNodeV3 ? "V3" : "PAIR", sideBottom: "LAN", back: false) {

                FlowStepHeader(
                    steps: ["打开电脑服务器", "扫码或自动寻机", "自动切 Node 3.0"],
                    currentIndex: core.status.isNodeV3 ? 2 : 1,
                    accent: DS.Palette.brass
                )

                // 1. 局域网 3 秒自动寻机（免抄 IP）
                DSCard(padding: DS.Layout.gutter) {
                    VStack(alignment: .leading, spacing: DS.Spacing.control) {
                        LSCardHeader(kicker: "AUTO LAN · 告别路由器换 IP", tag: core.status.badgeText)
                        Text("手机与电脑连在同一个 Wi-Fi 时，直接点下方按钮 3 秒扫出电脑新地址并自动置顶。")
                            .font(DS.Typography.caption)
                            .foregroundStyle(DS.Palette.text3)
                        Button {
                            Task {
                                _ = await core.discoverLanCore(sync: sync)
                            }
                        } label: {
                            HStack(spacing: DS.Spacing.sm) {
                                if core.isDiscoveringLan {
                                    ProgressView().tint(.white).controlSize(.small)
                                } else {
                                    Image(systemName: "wifi.router")
                                }
                                Text(core.isDiscoveringLan ? "正在扫描局域网…" : "3 秒自动寻找家里电脑")
                            }
                            .frame(maxWidth: .infinity, minHeight: 46)
                        }
                        .buttonStyle(LSButtonStyle(kind: .primary))
                        .disabled(core.isDiscoveringLan)

                        if !core.discoverStatusText.isEmpty {
                            Text(core.discoverStatusText)
                                .font(DS.Typography.small)
                                .foregroundStyle(DS.Palette.text2)
                        }
                    }
                }

                // 2. 相机扫码区
                DSCard(padding: DS.Spacing.md) {
                    VStack(alignment: .leading, spacing: DS.Spacing.control) {
                        LSCardHeader(kicker: "QR SCAN · 扫电脑端地址二维码", tag: "CAMERA")
                        if cameraAuthorized {
                            ZStack {
                                QRCodeCameraView { code in
                                    handleScannedPayload(code)
                                }
                                .frame(height: 220)
                                .clipShape(RoundedRectangle(cornerRadius: DS.Layout.control))

                                RoundedRectangle(cornerRadius: DS.Layout.control)
                                    .stroke(DS.Palette.brass.opacity(0.8), lineWidth: 2)
                                    .frame(width: 156, height: 156)
                            }
                        } else if cameraDenied {
                            Text("相机权限未开启：请到「系统设置 → 学习助手 → 相机」打开，或直接使用上方自动寻机 / 下方粘贴地址。")
                                .font(DS.Typography.caption)
                                .foregroundStyle(DS.Palette.warning)
                        } else {
                            Button {
                                requestCamera()
                            } label: {
                                Label("开启相机扫描二维码", systemImage: "qrcode.viewfinder")
                                    .frame(maxWidth: .infinity, minHeight: 46)
                            }
                            .buttonStyle(LSButtonStyle(kind: .ghost))
                        }

                        if !scannedNotice.isEmpty {
                            Text(scannedNotice)
                                .font(DS.Typography.caption)
                                .foregroundStyle(DS.Palette.success)
                        }
                    }
                }

                // 3. 粘贴或手填兜底（带官方免弹窗 PasteButton）
                DSCard(padding: DS.Spacing.md) {
                    VStack(alignment: .leading, spacing: DS.Spacing.sm) {
                        LSCardHeader(kicker: "MANUAL · 粘贴地址直连", tag: "BACKUP")
                        HStack(spacing: DS.Spacing.sm) {
                            TextField("http://192.168.x.x:8000 或 https://fxerly.asia:8443", text: $manualURL)
                                .font(DS.Typography.body)
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                                .padding(DS.Spacing.control)
                                .background(DS.Palette.canvas)
                                .overlay(Rectangle().stroke(DS.Palette.separator, lineWidth: 1))
                            PasteButton(payloadType: String.self) { items in
                                if let first = items.first {
                                    manualURL = first.trimmingCharacters(in: .whitespacesAndNewlines)
                                }
                            }
                            .labelStyle(.iconOnly)
                            .tint(DS.Palette.brass)
                        }
                        Button {
                            handleScannedPayload(manualURL)
                        } label: {
                            Text(busy ? "连接测试中…" : "加入候选并立即测试")
                                .frame(maxWidth: .infinity, minHeight: 44)
                        }
                        .buttonStyle(LSButtonStyle(kind: .ghost))
                        .disabled(busy || manualURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                }
            }
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("完成") { dismiss() }
                        .foregroundStyle(DS.Palette.brass)
                }
            }
        }
        .onAppear {
            checkCameraPermission()
        }
    }

    private func checkCameraPermission() {
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized:
            cameraAuthorized = true
        case .denied, .restricted:
            cameraDenied = true
        case .notDetermined:
            break
        @unknown default:
            break
        }
    }

    private func requestCamera() {
        AVCaptureDevice.requestAccess(for: .video) { granted in
            Task { @MainActor in
                cameraAuthorized = granted
                cameraDenied = !granted
            }
        }
    }

    private func handleScannedPayload(_ raw: String) {
        guard !busy else { return }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }

        var targetURL = trimmed
        // 支持 JSON {"url":"http://..."} 或 studyhelper://connect?url=...
        if trimmed.hasPrefix("{"),
           let data = trimmed.data(using: .utf8),
           let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let u = obj["url"] as? String {
            targetURL = u
        } else if let comp = URLComponents(string: trimmed),
                  comp.scheme?.lowercased() == "studyhelper",
                  let q = comp.queryItems?.first(where: { $0.name == "url" })?.value {
            targetURL = q
        }

        busy = true
        if let err = sync.addCandidate(targetURL) {
            scannedNotice = "地址格式有误：\(err)"
            busy = false
            return
        }
        sync.promoteCandidate(targetURL)
        scannedNotice = "已识别并置顶地址：\(targetURL)，正在校验…"
        Task {
            await sync.applySettingsAndSync()
            await core.refreshCoreStatus(sync: sync)
            busy = false
            GlobalToastCenter.shared.show("已添加电脑地址：\(targetURL)")
            dismiss()
        }
    }
}

private struct QRCodeCameraView: UIViewControllerRepresentable {
    let onCode: (String) -> Void

    func makeUIViewController(context: Context) -> QRScannerViewController {
        let vc = QRScannerViewController()
        vc.onCode = onCode
        return vc
    }

    func updateUIViewController(_ uiViewController: QRScannerViewController, context: Context) {}
}

private final class QRScannerViewController: UIViewController, AVCaptureMetadataOutputObjectsDelegate {
    var onCode: ((String) -> Void)?
    private let session = AVCaptureSession()
    private var previewLayer: AVCaptureVideoPreviewLayer?
    private var didEmit = false

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black
        guard let device = AVCaptureDevice.default(for: .video),
              let input = try? AVCaptureDeviceInput(device: device),
              session.canAddInput(input) else {
            return
        }
        session.addInput(input)

        let output = AVCaptureMetadataOutput()
        guard session.canAddOutput(output) else { return }
        session.addOutput(output)
        output.setMetadataObjectsDelegate(self, queue: .main)
        output.metadataObjectTypes = [.qr]

        let preview = AVCaptureVideoPreviewLayer(session: session)
        preview.videoGravity = .resizeAspectFill
        preview.frame = view.bounds
        view.layer.addSublayer(preview)
        previewLayer = preview

        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            self?.session.startRunning()
        }
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        previewLayer?.frame = view.bounds
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        if session.isRunning {
            DispatchQueue.global(qos: .userInitiated).async { [weak self] in
                self?.session.stopRunning()
            }
        }
    }

    func metadataOutput(_ output: AVCaptureMetadataOutput,
                        didOutput metadataObjects: [AVMetadataObject],
                        from connection: AVCaptureConnection) {
        guard !didEmit,
              let first = metadataObjects.first as? AVMetadataMachineReadableCodeObject,
              let str = first.stringValue,
              !str.isEmpty else {
            return
        }
        didEmit = true
        DSHaptics.tap()
        onCode?(str)
    }
}
