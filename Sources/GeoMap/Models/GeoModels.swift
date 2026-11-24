import Foundation

// MARK: - 地理地图数据模型
//
// 所有内容来自 Bundle 内的 Resources/Geo/*.json，视图与场景代码不写死地理数据。
// 解码规则：数组/对象字段尽量可选，缺字段不崩；schemaVersion > 1 由加载器跳过。

struct GeoManifest: Decodable {
    let schemaVersion: Int?
    let generatedAt: String?
    let dataNote: String?
    let earth: GeoEarthConfig?
    let layers: [GeoLayerRef]?
    let regions: [GeoRegionRef]?

    var layerRefs: [GeoLayerRef] { layers ?? [] }
    var regionRefs: [GeoRegionRef] { regions ?? [] }
}

struct GeoEarthConfig: Decodable {
    let landFile: String?
    let textureSize: Int?
    let initialCameraDistance: Double?
}

struct GeoLayerRef: Decodable, Identifiable {
    let id: String
    let title: String
    let file: String
    let defaultOn: Bool?

    var isDefaultOn: Bool { defaultOn ?? false }
}

struct GeoRegionRef: Decodable, Identifiable {
    let id: String
    let title: String
    let file: String
}

// MARK: - 基础地理

struct GeoLandFile: Decodable {
    let schemaVersion: Int?
    let polygons: [GeoLandPolygon]?
}

struct GeoLandPolygon: Decodable, Identifiable {
    let id: String
    let name: String?
    /// 所属大洲 id，用于点击命中；缺省时退回 id。
    let region: String?
    /// [[ [lon, lat], ... ], ...]，一个多边形可以有多个环。
    let rings: [[[Double]]]?

    var regionID: String { region ?? id }
    var resolvedRings: [[[Double]]] { rings ?? [] }
}

struct GeoCoordinate: Equatable {
    let lat: Double
    let lon: Double

    var formatted: String {
        let ns = lat >= 0 ? "N" : "S"
        let ew = lon >= 0 ? "E" : "W"
        return String(format: "%.1f°%@  %.1f°%@", abs(lat), ns, abs(lon), ew)
    }
}

// MARK: - 洋流

struct GeoCurrentFile: Decodable {
    let schemaVersion: Int?
    let items: [GeoCurrent]?
}

struct GeoCurrent: Decodable, Identifiable {
    let id: String
    let name: String
    let kind: String
    let path: [[Double]]?
    let width: Double?
    let speed: Double?
    let note: String?

    var isWarm: Bool { kind.lowercased() == "warm" }
    var points: [[Double]] { path ?? [] }
}

// MARK: - 气压带风带

struct GeoPressureWindFile: Decodable {
    let schemaVersion: Int?
    let belts: [GeoPressureBelt]?
    let windBelts: [GeoWindBelt]?
    let season: GeoSeasonRule?
}

struct GeoPressureBelt: Decodable, Identifiable {
    let id: String
    let name: String
    let centerLat: Double
    let heightLat: Double
    let kind: String
}

struct GeoWindBelt: Decodable, Identifiable {
    let id: String
    let name: String
    let fromLat: Double
    let toLat: Double
    let bearing: Double
}

struct GeoSeasonRule: Decodable {
    let maxShiftLat: Double?
    let shiftFormula: String?
}

// MARK: - 季风

struct GeoMonsoonFile: Decodable {
    let schemaVersion: Int?
    let systems: [GeoMonsoonSystem]?
}

struct GeoMonsoonSystem: Decodable, Identifiable {
    let id: String
    let name: String
    let branches: [GeoMonsoonBranch]?
}

struct GeoMonsoonBranch: Decodable, Identifiable {
    let id: String
    let season: String
    let months: [Int]?
    let label: String?
    let path: [[Double]]?
}

// MARK: - 气候

struct GeoClimateFile: Decodable {
    let schemaVersion: Int?
    let zones: [GeoClimateZone]?
    let patches: [GeoClimatePatch]?
}

struct GeoClimateZone: Decodable, Identifiable {
    let id: String
    let name: String
    let latRanges: [[Double]]?
    let color: String?
    let summary: String?
}

struct GeoClimatePatch: Decodable, Identifiable {
    let id: String
    let name: String
    let zoneId: String
    let center: [Double]?
    let radiusDeg: Double?
}

// MARK: - 降水

struct GeoPrecipitationFile: Decodable {
    let schemaVersion: Int?
    let bands: [GeoPrecipitationBand]?
    let itcz: GeoITCZRule?
    let hotspots: [GeoPrecipitationHotspot]?
}

struct GeoPrecipitationBand: Decodable, Identifiable {
    let id: String
    let name: String
    let latRange: [Double]?
    let latRanges: [[Double]]?
    let annualMm: [Double]?
    let kind: String?
}

struct GeoITCZRule: Decodable {
    let baseLat: Double?
    let shiftLat: Double?
    let northwardMonths: [Int]?
    let southwardMonths: [Int]?
}

struct GeoPrecipitationHotspot: Decodable, Identifiable {
    let id: String
    let name: String
    let center: [Double]?
    let radiusDeg: Double?
    let intensity: Double?
}

// MARK: - 日照

struct GeoInsolationFile: Decodable {
    let schemaVersion: Int?
    let months: [GeoInsolationMonth]?
    let subsolarLongitude: Double?
    let terminatorSoftness: Double?
}

struct GeoInsolationMonth: Decodable, Identifiable {
    let month: Int
    let declination: Double
    let label: String?

    var id: Int { month }
}

// MARK: - 区域

struct GeoRegionFile: Decodable {
    let schemaVersion: Int?
    let continent: GeoRegion?
    let countries: [GeoRegion]?
}

struct GeoRegion: Decodable, Identifiable {
    let id: String
    let name: String
    let en: String?
    let center: [Double]?
    let capital: String?
    let area: String?
    let summary: String?
    let natural: GeoNatural?
    let human: GeoHuman?
    let keywords: [String]?
    /// 点击命中半径（度）。大国有更大的容差；缺省 10°。
    let hitRadiusDeg: Double?

    var latitude: Double? { center?.count == 2 ? center?[1] : nil }
    var longitude: Double? { center?.count == 2 ? center?[0] : nil }
    var hitRadius: Double { hitRadiusDeg ?? 10 }
}

struct GeoNatural: Decodable {
    let landform: String?
    let climate: String?
    let hydrology: String?
    let vegetation: String?
}

struct GeoHuman: Decodable {
    let population: String?
    let economy: String?
    let agriculture: String?
    let cities: [String]?
}

/// 一次点击命中的结果：国家时 continent 为所属大洲；大洲时 continent 为 nil。
struct GeoSelection: Identifiable {
    let region: GeoRegion
    let continent: GeoRegion?

    var id: String { region.id }
    var isCountry: Bool { continent != nil }
}
