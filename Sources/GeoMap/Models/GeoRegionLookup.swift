import Foundation

/// 点击经纬度 → 国家 / 大洲。
enum GeoRegionLookup {
    static func selection(at coordinate: GeoCoordinate, store: GeoDataStore) -> GeoSelection? {
        var bestCountry: GeoSelection?
        var bestDistance = Double.greatestFiniteMagnitude

        for file in store.regionFiles {
            guard let continent = file.continent else { continue }
            for country in file.countries ?? [] {
                guard let lat = country.latitude, let lon = country.longitude else { continue }
                let distance = GeoGeometry.angularDistanceDeg(lat1: coordinate.lat,
                                                              lon1: coordinate.lon,
                                                              lat2: lat,
                                                              lon2: lon)
                if distance <= country.hitRadius && distance < bestDistance {
                    bestDistance = distance
                    bestCountry = GeoSelection(region: country, continent: continent)
                }
            }
        }
        if let bestCountry { return bestCountry }

        for file in store.regionFiles {
            guard let continent = file.continent else { continue }
            let polygons = store.land?.polygons ?? []
            let contains = polygons.contains { polygon in
                polygon.regionID == continent.id &&
                    GeoGeometry.contains(lon: coordinate.lon,
                                         lat: coordinate.lat,
                                         rings: polygon.resolvedRings)
            }
            if contains {
                return GeoSelection(region: continent, continent: nil)
            }
        }
        return nil
    }
}
