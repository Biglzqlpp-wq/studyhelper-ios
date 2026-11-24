import SwiftUI
import SceneKit
import UIKit

/// SwiftUI 包 SCNView：单指拖动转地球、双指捏合推拉、轻点拾取经纬度。
/// 不用 `allowsCameraControl`：自带控制器会和轻点抢手势，也没有缩放距离上限。
struct GlobeSceneView: UIViewRepresentable {
    let land: GeoLandFile?
    let currents: [GeoCurrent]
    let visibleLayers: Set<String>
    let month: Int
    let cameraDistance: Double
    let onPick: (GeoCoordinate) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(onPick: onPick)
    }

    func makeUIView(context: Context) -> SCNView {
        let view = SCNView(frame: .zero)
        view.scene = context.coordinator.controller.scene
        view.backgroundColor = .clear
        // 不透明视图在背景透明时会渲染成纯黑，透明必须显式声明。
        view.isOpaque = false
        view.antialiasingMode = .multisampling4X
        view.preferredFramesPerSecond = ProcessInfo.processInfo.isLowPowerModeEnabled ? 30 : 60
        view.rendersContinuously = true
        view.autoenablesDefaultLighting = false
        view.delegate = context.coordinator.controller

        context.coordinator.controller.configureIfNeeded(land: land,
                                                         currents: currents,
                                                         cameraDistance: cameraDistance)

        view.pointOfView = context.coordinator.controller.cameraNode

        context.coordinator.view = view
        context.coordinator.controller.setLayers(visibleLayers)
        context.coordinator.controller.setMonth(month)

        let pan = UIPanGestureRecognizer(target: context.coordinator,
                                         action: #selector(Coordinator.handlePan(_:)))
        pan.maximumNumberOfTouches = 1
        let pinch = UIPinchGestureRecognizer(target: context.coordinator,
                                             action: #selector(Coordinator.handlePinch(_:)))
        let tap = UITapGestureRecognizer(target: context.coordinator,
                                         action: #selector(Coordinator.handleTap(_:)))
        tap.cancelsTouchesInView = false
        view.addGestureRecognizer(pan)
        view.addGestureRecognizer(pinch)
        view.addGestureRecognizer(tap)
        return view
    }

    func updateUIView(_ view: SCNView, context: Context) {
        context.coordinator.onPick = onPick
        context.coordinator.controller.configureIfNeeded(land: land,
                                                         currents: currents,
                                                         cameraDistance: cameraDistance)
        context.coordinator.controller.setLayers(visibleLayers)
        context.coordinator.controller.setMonth(month)
    }

    final class Coordinator: NSObject {
        let controller = GlobeSceneController()
        var onPick: (GeoCoordinate) -> Void
        weak var view: SCNView?

        init(onPick: @escaping (GeoCoordinate) -> Void) {
            self.onPick = onPick
        }

        @objc func handleTap(_ gesture: UITapGestureRecognizer) {
            guard let view = view else { return }
            let point = gesture.location(in: view)
            if let coordinate = controller.coordinate(at: point, in: view) {
                onPick(coordinate)
            }
        }

        @objc func handlePan(_ gesture: UIPanGestureRecognizer) {
            guard let view = view else { return }
            let translation = gesture.translation(in: view)
            gesture.setTranslation(.zero, in: view)
            controller.orbit(deltaX: Float(translation.x), deltaY: Float(translation.y))
        }

        @objc func handlePinch(_ gesture: UIPinchGestureRecognizer) {
            guard gesture.state == .changed else { return }
            let factor = Float(gesture.scale)
            gesture.scale = 1
            controller.zoom(by: factor)
        }
    }
}
