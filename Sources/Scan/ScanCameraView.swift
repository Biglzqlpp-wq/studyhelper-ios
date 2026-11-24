import AVFoundation
import SwiftUI
import UIKit
import Vision

/// 连续拍摄的取景页：AVCaptureSession 预览 + Vision 实时找纸边。
/// 拍下后交给 `ScanCropView` 做四角修正，确认后回到这里继续拍下一页。
struct ScanCameraView: UIViewControllerRepresentable {
    var pageCount: Int
    var onCapture: (UIImage) -> Void
    var onClose: () -> Void

    func makeUIViewController(context: Context) -> ScanCameraController {
        let controller = ScanCameraController()
        controller.pageCount = pageCount
        controller.onCapture = onCapture
        controller.onClose = onClose
        return controller
    }

    func updateUIViewController(_ controller: ScanCameraController, context: Context) {
        controller.pageCount = pageCount
        controller.onCapture = onCapture
        controller.onClose = onClose
    }
}

final class ScanCameraController: UIViewController,
                                  AVCapturePhotoCaptureDelegate,
                                  AVCaptureVideoDataOutputSampleBufferDelegate {

    var onCapture: ((UIImage) -> Void)?
    var onClose: (() -> Void)?
    var pageCount: Int = 0 {
        didSet { countLabel.text = "已拍 \(pageCount) 页" }
    }

    private let session = AVCaptureSession()
    private let sessionQueue = DispatchQueue(label: "scan.camera.session")
    private let visionQueue = DispatchQueue(label: "scan.camera.vision")
    private let photoOutput = AVCapturePhotoOutput()
    private let videoOutput = AVCaptureVideoDataOutput()

    private var previewLayer: AVCaptureVideoPreviewLayer?
    private let quadLayer = CAShapeLayer()
    private let countLabel = UILabel()
    private let hintLabel = UILabel()
    private let closeButton = UIButton(type: .system)
    private let shutterButton = UIButton(type: .custom)
    private let deniedLabel = UILabel()

    private var configured = false
    private var lastDetection = Date.distantPast

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black
        setupChrome()
        requestAccess()

        NotificationCenter.default.addObserver(self,
                                               selector: #selector(appWillResignActive),
                                               name: UIApplication.willResignActiveNotification,
                                               object: nil)
        NotificationCenter.default.addObserver(self,
                                               selector: #selector(appDidBecomeActive),
                                               name: UIApplication.didBecomeActiveNotification,
                                               object: nil)
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        startSession()
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        stopSession()
    }

    deinit {
        NotificationCenter.default.removeObserver(self)
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        previewLayer?.frame = view.bounds

        let safe = view.safeAreaInsets
        closeButton.frame = CGRect(x: 16, y: safe.top + 10, width: 42, height: 42)
        countLabel.frame = CGRect(x: view.bounds.width - 156, y: safe.top + 14, width: 140, height: 18)
        hintLabel.frame = CGRect(x: 24, y: safe.top + 36, width: view.bounds.width - 190, height: 16)

        let shutterSize: CGFloat = 72
        shutterButton.frame = CGRect(x: (view.bounds.width - shutterSize) / 2,
                                      y: view.bounds.height - safe.bottom - shutterSize - 26,
                                      width: shutterSize,
                                      height: shutterSize)
        shutterButton.layer.cornerRadius = shutterSize / 2
        deniedLabel.frame = view.bounds.insetBy(dx: 32, dy: 0)
        quadLayer.frame = view.bounds
    }

    // MARK: - 界面

    private func setupChrome() {
        countLabel.text = "已拍 \(pageCount) 页"
        countLabel.font = .monospacedSystemFont(ofSize: 11, weight: .semibold)
        countLabel.textColor = UIColor.white.withAlphaComponent(0.9)
        countLabel.textAlignment = .right

        hintLabel.text = "自动找纸边 · 拍下后可拖角修正"
        hintLabel.font = .systemFont(ofSize: 11)
        hintLabel.textColor = UIColor.white.withAlphaComponent(0.65)

        closeButton.setImage(UIImage(systemName: "xmark"), for: .normal)
        closeButton.tintColor = .white
        closeButton.backgroundColor = UIColor.black.withAlphaComponent(0.45)
        closeButton.layer.cornerRadius = 21
        closeButton.addTarget(self, action: #selector(closeTapped), for: .touchUpInside)

        shutterButton.backgroundColor = UIColor.white.withAlphaComponent(0.16)
        shutterButton.layer.borderWidth = 4
        shutterButton.layer.borderColor = UIColor.white.cgColor
        shutterButton.addTarget(self, action: #selector(shoot), for: .touchUpInside)

        deniedLabel.text = "没有相机权限。请到「设置 → 学习助手」打开相机后重试。"
        deniedLabel.font = .systemFont(ofSize: 13)
        deniedLabel.textColor = UIColor.white.withAlphaComponent(0.8)
        deniedLabel.textAlignment = .center
        deniedLabel.numberOfLines = 0
        deniedLabel.isHidden = true

        [countLabel, hintLabel, closeButton, shutterButton, deniedLabel].forEach(view.addSubview)
    }

    @objc private func closeTapped() {
        onClose?()
    }

    // MARK: - 权限与配置

    private func requestAccess() {
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized:
            configureIfNeeded()
        case .notDetermined:
            AVCaptureDevice.requestAccess(for: .video) { [weak self] granted in
                DispatchQueue.main.async {
                    guard let self else { return }
                    if granted {
                        self.configureIfNeeded()
                    } else {
                        self.showDenied()
                    }
                }
            }
        default:
            showDenied()
        }
    }

    private func configureIfNeeded() {
        guard !configured else { return }
        configured = true

        sessionQueue.async { [weak self] in
            guard let self else { return }
            self.session.beginConfiguration()
            self.session.sessionPreset = .photo

            guard let device = AVCaptureDevice.default(.builtInWideAngleCamera,
                                                       for: .video,
                                                       position: .back),
                  let input = try? AVCaptureDeviceInput(device: device),
                  self.session.canAddInput(input) else {
                self.session.commitConfiguration()
                DispatchQueue.main.async { self.showDenied() }
                return
            }
            self.session.addInput(input)

            if self.session.canAddOutput(self.photoOutput) {
                self.session.addOutput(self.photoOutput)
            }

            self.videoOutput.alwaysDiscardsLateVideoFrames = true
            self.videoOutput.videoSettings = [
                kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA
            ]
            self.videoOutput.setSampleBufferDelegate(self, queue: self.visionQueue)
            if self.session.canAddOutput(self.videoOutput) {
                self.session.addOutput(self.videoOutput)
            }

            if let connection = self.videoOutput.connection(with: .video),
               connection.isVideoOrientationSupported {
                connection.videoOrientation = .portrait
            }
            if let connection = self.photoOutput.connection(with: .video),
               connection.isVideoOrientationSupported {
                connection.videoOrientation = .portrait
            }

            self.session.commitConfiguration()
            self.session.startRunning()

            DispatchQueue.main.async {
                let layer = AVCaptureVideoPreviewLayer(session: self.session)
                layer.videoGravity = .resizeAspectFill
                layer.frame = self.view.bounds
                if let connection = layer.connection, connection.isVideoOrientationSupported {
                    connection.videoOrientation = .portrait
                }
                self.view.layer.insertSublayer(layer, at: 0)
                self.previewLayer = layer

                self.quadLayer.fillColor = UIColor(red: 0.78, green: 0.06, blue: 0.18, alpha: 0.10).cgColor
                self.quadLayer.strokeColor = UIColor(red: 1, green: 0.23, blue: 0.32, alpha: 0.95).cgColor
                self.quadLayer.lineWidth = 2
                self.quadLayer.lineJoin = .round
                self.view.layer.insertSublayer(self.quadLayer, above: layer)
            }
        }
    }

    private func startSession() {
        guard configured else { return }
        sessionQueue.async { [weak self] in
            guard let self, !self.session.isRunning else { return }
            self.session.startRunning()
        }
    }

    private func stopSession() {
        sessionQueue.async { [weak self] in
            self?.session.stopRunning()
        }
    }

    private func showDenied() {
        deniedLabel.isHidden = false
        shutterButton.isHidden = true
        quadLayer.path = nil
    }

    @objc private func appWillResignActive() {
        stopSession()
    }

    @objc private func appDidBecomeActive() {
        startSession()
    }

    // MARK: - 拍照

    @objc private func shoot() {
        guard session.isRunning else { return }
        shutterButton.isEnabled = false
        let settings = AVCapturePhotoSettings()
        settings.flashMode = .off
        photoOutput.capturePhoto(with: settings, delegate: self)
    }

    func photoOutput(_ output: AVCapturePhotoOutput,
                     didFinishProcessingPhoto photo: AVCapturePhoto,
                     error: Error?) {
        DispatchQueue.main.async { [weak self] in
            self?.shutterButton.isEnabled = true
        }
        guard error == nil,
              let data = photo.fileDataRepresentation(),
              let image = UIImage(data: data) else { return }

        let upright = ScanProcessor.normalized(image)
        DispatchQueue.main.async { [weak self] in
            self?.onCapture?(upright)
        }
    }

    // MARK: - 实时找边

    func captureOutput(_ output: AVCaptureOutput,
                       didOutput sampleBuffer: CMSampleBuffer,
                       from connection: AVCaptureConnection) {
        let now = Date()
        guard now.timeIntervalSince(lastDetection) > 0.35 else { return }
        lastDetection = now
        guard let buffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }

        let request = VNDetectRectanglesRequest()
        request.maximumObservations = 1
        request.minimumConfidence = 0.4
        request.minimumSize = 0.15
        request.quadratureTolerance = 30
        request.minimumAspectRatio = 0.1
        request.maximumAspectRatio = 1.0

        let handler = VNImageRequestHandler(cvPixelBuffer: buffer, orientation: .right, options: [:])
        guard (try? handler.perform([request])) != nil,
              let observation = request.results?.first else {
            DispatchQueue.main.async { [weak self] in
                self?.quadLayer.path = nil
            }
            return
        }

        let points = [observation.topLeft, observation.topRight,
                      observation.bottomRight, observation.bottomLeft]
        DispatchQueue.main.async { [weak self] in
            guard let self, let previewLayer = self.previewLayer else { return }
            let mapped = points.map { point -> CGPoint in
                previewLayer.layerPointConverted(fromCaptureDevicePoint: CGPoint(x: point.x,
                                                                                 y: 1 - point.y))
            }
            let path = UIBezierPath()
            path.move(to: mapped[0])
            for point in mapped.dropFirst() {
                path.addLine(to: point)
            }
            path.close()
            self.quadLayer.path = path.cgPath
        }
    }
}
