import SwiftUI
import SceneKit
import UIKit

/// SwiftUI 包 SCNView：相机拖动/缩放由 SceneKit 自带控制器处理，轻点用于经纬度拾取。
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
        view.antialiasingMode = .multisampling4X
        view.preferredFramesPerSecond = ProcessInfo.processInfo.isLowPowerModeEnabled ? 30 : 60
        view.rendersContinuously = true
        view.autoenablesDefaultLighting = false
        view.delegate = context.coordinator.controller

        context.coordinator.controller.configureIfNeeded(land: land,
                                                         currents: currents,
                                                         cameraDistance: cameraDistance)

        view.pointOfView = context.coordinator.controller.cameraNode
        view.allowsCameraControl = true
        let camera = view.defaultCameraController
        camera.interactionMode = .orbitTurntable
        camera.inertiaEnabled = true
        camera.minimumDistance = 1.55
        camera.maximumDistance = 5.0
        camera.target = SCNVector3Zero
        camera.maximumVerticalAngle = 88
        camera.minimumVerticalAngle = -88

        context.coordinator.view = view
        context.coordinator.controller.setLayers(visibleLayers)
        context.coordinator.controller.setMonth(month)

        let tap = UITapGestureRecognizer(target: context.coordinator,
                                         action: #selector(Coordinator.handleTap(_:)))
        tap.cancelsTouchesInView = false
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
    }
}
