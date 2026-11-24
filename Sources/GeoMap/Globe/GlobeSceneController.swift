import SceneKit
import UIKit

/// 持有地球场景、图层节点与逐帧动画时钟。
/// P0：地球 + 洋流；其余图层的数据已由 GeoDataStore 读取，渲染在 P1–P2 接入。
final class GlobeSceneController: NSObject, SCNSceneRendererDelegate {
    let scene = SCNScene()
    let cameraNode = SCNNode()

    private let earthRoot = SCNNode()
    private let earthNode = SCNNode()
    private let currentsRoot = SCNNode()
    private var flowMaterials: [FlowBinding] = []
    private var configured = false
    private var startedAt = CACurrentMediaTime()
    private var currentsVisible = true
    private var currentMonth = 7

    private struct FlowBinding {
        let material: SCNMaterial
        let speed: Float
        let phase: Float
    }

    // MARK: - 搭建

    func configureIfNeeded(land: GeoLandFile?, currents: [GeoCurrent], cameraDistance: Double) {
        guard !configured else { return }
        guard let land = land else { return }
        configured = true

        scene.background.contents = UIColor.clear
        scene.rootNode.addChildNode(earthRoot)
        earthRoot.name = "earthRoot"
        earthRoot.eulerAngles = SCNVector3(0, Float(-105 * Double.pi / 180), 0)

        // 地球
        let texture = GlobeTextureFactory.earth(land: land)
        let material = SCNMaterial()
        material.lightingModel = .lambert
        material.diffuse.contents = texture
        material.diffuse.wrapS = .clamp
        material.diffuse.wrapT = .clamp
        material.diffuse.magnificationFilter = .linear
        material.diffuse.minificationFilter = .linear
        material.diffuse.mipFilter = .linear
        material.isDoubleSided = true
        material.locksAmbientWithDiffuse = true

        earthNode.name = "earth"
        earthNode.geometry = GeoGeometry.sphere(radius: 1, latSteps: 96, lonSteps: 192)
        earthNode.geometry?.materials = [material]
        earthNode.categoryBitMask = 1
        earthRoot.addChildNode(earthNode)

        // 相机
        let camera = SCNCamera()
        camera.zNear = 0.01
        camera.zFar = 100
        camera.fieldOfView = 45
        cameraNode.camera = camera
        cameraNode.position = SCNVector3(0, 0, Float(cameraDistance))
        scene.rootNode.addChildNode(cameraNode)

        // 灯光：环境光保留夜间轮廓，方向光给晨昏线打底。
        let ambient = SCNLight()
        ambient.type = .ambient
        ambient.color = UIColor(white: 1, alpha: 1)
        ambient.intensity = 420
        let ambientNode = SCNNode()
        ambientNode.light = ambient
        scene.rootNode.addChildNode(ambientNode)

        let sun = SCNLight()
        sun.type = .directional
        sun.color = UIColor(red: 1, green: 0.96, blue: 0.88, alpha: 1)
        sun.intensity = 900
        let sunNode = SCNNode()
        sunNode.light = sun
        sunNode.position = SCNVector3(2.5, 1.6, 3.0)
        sunNode.look(at: SCNVector3Zero)
        scene.rootNode.addChildNode(sunNode)

        // 洋流层
        currentsRoot.name = "currents"
        currentsRoot.categoryBitMask = 0
        earthRoot.addChildNode(currentsRoot)
        buildCurrents(currents)

        startedAt = CACurrentMediaTime()
    }

    private func buildCurrents(_ currents: [GeoCurrent]) {
        for current in currents {
            let width = Float(current.width ?? 0.008)
            guard let geometry = GeoGeometry.ribbon(points: current.points,
                                                    width: width,
                                                    radius: 1.012) else { continue }

            let tint = current.isWarm
                ? GlobeTextureFactory.color(hex: "#FF5A4E")
                : GlobeTextureFactory.color(hex: "#6FA8FF")

            let material = SCNMaterial()
            material.lightingModel = .constant
            material.diffuse.contents = GlobeTextureFactory.chevrons(color: tint)
            material.diffuse.wrapS = .repeat
            material.diffuse.wrapT = .clamp
            material.diffuse.magnificationFilter = .linear
            material.diffuse.minificationFilter = .linear
            material.diffuse.mipFilter = .linear
            material.diffuse.contentsTransform = SCNMatrix4MakeScale(6, 1, 1)
            material.transparency = 0.95
            material.isDoubleSided = true
            material.writesToDepthBuffer = false
            material.readsFromDepthBuffer = true
            material.blendMode = .alpha
            geometry.materials = [material]

            let node = SCNNode(geometry: geometry)
            node.name = current.id
            node.categoryBitMask = 0
            currentsRoot.addChildNode(node)

            flowMaterials.append(FlowBinding(material: material,
                                             speed: Float(current.speed ?? 1),
                                             phase: Float.random(in: 0..<1)))
        }
    }

    // MARK: - 状态

    func setLayers(_ visible: Set<String>) {
        let on = visible.contains("currents")
        guard on != currentsVisible else { return }
        currentsVisible = on

        if on { currentsRoot.isHidden = false }
        SCNTransaction.begin()
        SCNTransaction.animationDuration = 0.35
        currentsRoot.opacity = on ? 1 : 0
        SCNTransaction.completionBlock = { [weak self] in
            self?.currentsRoot.isHidden = !on
        }
        SCNTransaction.commit()
    }

    func setMonth(_ month: Int) {
        currentMonth = month
        // P1：气压带/季风/雨带/太阳直射点将在这里读取 currentMonth。
    }

    /// 轻点 → 球面经纬度。
    func coordinate(at point: CGPoint, in view: SCNView) -> GeoCoordinate? {
        let options: [SCNHitTestOption: Any] = [
            .categoryBitMask: NSNumber(value: 1),
            .searchMode: NSNumber(value: SCNHitTestSearchMode.closest.rawValue),
            .ignoreHiddenNodes: true
        ]
        guard let hit = view.hitTest(point, options: options).first else { return nil }
        let local = earthRoot.convertPosition(hit.worldCoordinates, from: nil)
        return GeoGeometry.coordinate(from: local)
    }

    // MARK: - 相机距离

    private let minCameraDistance: Float = 1.55
    private let maxCameraDistance: Float = 5.0

    /// SCNCameraController 没有最小/最大距离属性，这里每帧把相机拉回允许的球壳范围，
    /// 防止推进地球内部或拉得过远。
    private func clampCameraDistance() {
        let position = cameraNode.position
        let distance = vectorLength(position)
        guard distance > 0.0001 else { return }
        if distance < minCameraDistance {
            cameraNode.position = vectorScale(vectorNormalize(position), minCameraDistance)
        } else if distance > maxCameraDistance {
            cameraNode.position = vectorScale(vectorNormalize(position), maxCameraDistance)
        }
    }

    // MARK: - 逐帧动画

    func renderer(_ renderer: SCNSceneRenderer, updateAtTime time: TimeInterval) {
        guard configured else { return }
        clampCameraDistance()
        guard !flowMaterials.isEmpty else { return }
        let elapsed = Float(time - startedAt)
        for binding in flowMaterials {
            var offset = elapsed * 0.22 * binding.speed + binding.phase
            offset = offset.truncatingRemainder(dividingBy: 1)
            binding.material.diffuse.contentsTransform =
                SCNMatrix4Mult(SCNMatrix4MakeTranslation(offset, 0, 0),
                               SCNMatrix4MakeScale(6, 1, 1))
        }
    }
}
