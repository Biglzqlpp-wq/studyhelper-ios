import Foundation
import Combine

/// 地理地图数据入口：只读 Bundle，按需解码，失败只影响单个文件。
final class GeoDataStore: ObservableObject {
    @Published private(set) var manifest: GeoManifest?
    @Published private(set) var land: GeoLandFile?
    @Published private(set) var currents: [GeoCurrent] = []
    @Published private(set) var regionFiles: [GeoRegionFile] = []
    @Published private(set) var layerCounts: [String: Int] = [:]
    @Published private(set) var errors: [String] = []

    private var pressureWind: GeoPressureWindFile?
    private var monsoon: GeoMonsoonFile?
    private var climate: GeoClimateFile?
    private var precipitation: GeoPrecipitationFile?
    private var insolation: GeoInsolationFile?

    init() {
        load()
    }

    var layerRefs: [GeoLayerRef] { manifest?.layerRefs ?? [] }

    var defaultLayerIDs: Set<String> {
        let ids = Set(layerRefs.filter(\.isDefaultOn).map(\.id))
        return ids.isEmpty ? ["currents"] : ids
    }

    var loadedLayerCount: Int { layerCounts.count }
    var continentCount: Int { regionFiles.count }

    var countryCount: Int {
        regionFiles.reduce(0) { $0 + ($1.countries?.count ?? 0) }
    }

    var dataNote: String {
        manifest?.dataNote ?? "教学口径；人口与经济为量级描述，不作为实时统计。"
    }

    func regionFile(forContinent id: String) -> GeoRegionFile? {
        regionFiles.first { $0.continent?.id == id }
    }

    // MARK: - 加载

    private func load() {
        guard let manifest = decode(GeoManifest.self, path: "manifest.json") else {
            errors.append("manifest.json 缺失或格式错误")
            return
        }
        self.manifest = manifest

        let landPath = manifest.earth?.landFile ?? "base/land.json"
        land = decode(GeoLandFile.self, path: landPath)
        if land == nil { errors.append("\(landPath) 缺失或格式错误") }

        for ref in manifest.layerRefs {
            loadLayer(ref)
        }

        for ref in manifest.regionRefs {
            guard let file = decode(GeoRegionFile.self, path: ref.file),
                  file.continent != nil else {
                errors.append("\(ref.file) 缺失或格式错误")
                continue
            }
            regionFiles.append(file)
        }
    }

    private func loadLayer(_ ref: GeoLayerRef) {
        switch ref.id {
        case "currents":
            guard let file = decode(GeoCurrentFile.self, path: ref.file) else {
                errors.append("\(ref.file) 缺失或格式错误")
                return
            }
            currents = file.items ?? []
            layerCounts[ref.id] = currents.count

        case "pressureWinds":
            guard let file = decode(GeoPressureWindFile.self, path: ref.file) else {
                errors.append("\(ref.file) 缺失或格式错误")
                return
            }
            pressureWind = file
            layerCounts[ref.id] = (file.belts?.count ?? 0) + (file.windBelts?.count ?? 0)

        case "monsoon":
            guard let file = decode(GeoMonsoonFile.self, path: ref.file) else {
                errors.append("\(ref.file) 缺失或格式错误")
                return
            }
            monsoon = file
            layerCounts[ref.id] = file.systems?.count ?? 0

        case "climate":
            guard let file = decode(GeoClimateFile.self, path: ref.file) else {
                errors.append("\(ref.file) 缺失或格式错误")
                return
            }
            climate = file
            layerCounts[ref.id] = file.zones?.count ?? 0

        case "precipitation":
            guard let file = decode(GeoPrecipitationFile.self, path: ref.file) else {
                errors.append("\(ref.file) 缺失或格式错误")
                return
            }
            precipitation = file
            layerCounts[ref.id] = file.bands?.count ?? 0

        case "insolation":
            guard let file = decode(GeoInsolationFile.self, path: ref.file) else {
                errors.append("\(ref.file) 缺失或格式错误")
                return
            }
            insolation = file
            layerCounts[ref.id] = file.months?.count ?? 0

        default:
            // 未知图层不阻断页面；后续新增图层只需加数据与对应渲染器。
            layerCounts[ref.id] = 0
        }
    }

    private func decode<T: Decodable>(_ type: T.Type, path: String) -> T? {
        guard let url = Self.resourceURL(for: path) else {
            errors.append("找不到资源 \(path)")
            return nil
        }
        do {
            let data = try Data(contentsOf: url)
            let value = try JSONDecoder().decode(type, from: data)
            return value
        } catch {
            errors.append("\(path): \(error.localizedDescription)")
            return nil
        }
    }

    /// `Resources/Geo` 以 folder 形式进 Bundle，目录层级会保留。
    /// 兼容 `Geo/layers/currents.json` 与扁平化后的 `currents.json`。
    private static func resourceURL(for path: String) -> URL? {
        let nsPath = path as NSString
        let ext = nsPath.pathExtension
        let withoutExt = nsPath.deletingPathExtension
        let full = "Geo/" + withoutExt
        let directory = (full as NSString).deletingLastPathComponent
        let name = (full as NSString).lastPathComponent

        if let url = Bundle.main.url(forResource: name, withExtension: ext, subdirectory: directory) {
            return url
        }
        if let url = Bundle.main.url(forResource: name, withExtension: ext) {
            return url
        }
        let flat = nsPath.lastPathComponent as NSString
        return Bundle.main.url(forResource: flat.deletingPathExtension,
                               withExtension: flat.pathExtension)
    }
}
