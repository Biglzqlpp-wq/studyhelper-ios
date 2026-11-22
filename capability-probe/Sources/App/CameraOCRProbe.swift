import AVFoundation
import SwiftUI
import UIKit
import Vision

final class CameraPreviewUIView: UIView {
    override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }
    var previewLayer: AVCaptureVideoPreviewLayer { layer as! AVCaptureVideoPreviewLayer }
}

struct CameraPreviewView: UIViewRepresentable {
    let session: AVCaptureSession

    func makeUIView(context: Context) -> CameraPreviewUIView {
        let view = CameraPreviewUIView()
        view.previewLayer.session = session
        view.previewLayer.videoGravity = .resizeAspectFill
        return view
    }

    func updateUIView(_ uiView: CameraPreviewUIView, context: Context) {
        uiView.previewLayer.session = session
    }
}

@MainActor
final class CameraOCRProbe: NSObject, ObservableObject {
    @Published var authorized: Bool = false
    @Published var running: Bool = false
    @Published var status: String = "未开始"
    @Published var ocrText: String = ""
    @Published var lastImage: UIImage?
    @Published var errorText: String?

    let session = AVCaptureSession()
    private let photoOutput = AVCapturePhotoOutput()
    private var configured = false

    func refreshPermissionOnly() async {
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized:
            authorized = true
        case .notDetermined:
            authorized = false
        case .denied, .restricted:
            authorized = false
        @unknown default:
            authorized = false
        }
    }

    func start() async {
        errorText = nil
        let granted = await AVCaptureDevice.requestAccess(for: .video)
        authorized = granted
        guard granted else {
            status = "相机权限被拒绝，请到系统设置中开启"
            return
        }
        if !configured {
            configure()
        }
        guard configured else { return }
        if !session.isRunning {
            let captureSession = session
            await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
                DispatchQueue.global(qos: .userInitiated).async {
                    captureSession.startRunning()
                    continuation.resume()
                }
            }
        }
        running = session.isRunning
        status = running ? "取景中，点“拍照并 OCR”" : "相机启动失败"
    }

    func stop() {
        if session.isRunning {
            session.stopRunning()
        }
        running = false
        status = "已停止取景"
    }

    func capture() {
        guard configured else {
            status = "相机未就绪"
            return
        }
        guard session.isRunning else {
            status = "请先开启相机"
            return
        }
        errorText = nil
        let settings = AVCapturePhotoSettings()
        settings.flashMode = .off
        photoOutput.capturePhoto(with: settings, delegate: self)
    }

    private func configure() {
        session.beginConfiguration()
        defer { session.commitConfiguration() }
        session.sessionPreset = .photo

        guard let device = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back) else {
            status = "找不到后置摄像头"
            return
        }
        guard let input = try? AVCaptureDeviceInput(device: device), session.canAddInput(input) else {
            status = "无法打开摄像头输入"
            return
        }
        session.addInput(input)

        guard session.canAddOutput(photoOutput) else {
            status = "无法添加拍照输出"
            return
        }
        session.addOutput(photoOutput)
        configured = true
    }

    func runOCR(_ image: UIImage) {
        guard let cgImage = image.cgImage else {
            status = "图片无法解析"
            return
        }
        let request = VNRecognizeTextRequest { [weak self] request, error in
            let lines = (request.results as? [VNRecognizedTextObservation])?
                .compactMap { $0.topCandidates(1).first?.string } ?? []
            Task { @MainActor in
                guard let self else { return }
                if let error {
                    self.errorText = error.localizedDescription
                    self.status = "OCR 失败"
                    return
                }
                self.ocrText = lines.isEmpty ? "（未识别到文字）" : lines.joined(separator: "\n")
                self.status = "OCR 完成，共 \(lines.count) 行"
            }
        }
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = true
        request.recognitionLanguages = ["zh-Hans", "en-US"]

        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            do {
                let handler = VNImageRequestHandler(cgImage: cgImage, orientation: .up, options: [:])
                try handler.perform([request])
            } catch {
                Task { @MainActor in
                    self?.errorText = error.localizedDescription
                    self?.status = "OCR 请求失败"
                }
            }
        }
    }
}

extension CameraOCRProbe: AVCapturePhotoCaptureDelegate {
    nonisolated func photoOutput(
        _ output: AVCapturePhotoOutput,
        didFinishProcessingPhoto photo: AVCapturePhoto,
        error: Error?
    ) {
        guard error == nil,
              let data = photo.fileDataRepresentation(),
              let image = UIImage(data: data) else {
            Task { @MainActor [weak self] in
                self?.status = "拍照失败：\(error?.localizedDescription ?? "无图像数据")"
            }
            return
        }
        Task { @MainActor [weak self] in
            guard let self else { return }
            self.lastImage = image
            self.status = "已拍照，正在识别…"
            self.runOCR(image)
        }
    }
}
