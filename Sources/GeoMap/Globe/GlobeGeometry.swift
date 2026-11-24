import SceneKit

/// 经纬度 → 球面坐标、球面网格、洋流缎带、点击反算。
enum GeoGeometry {
    // MARK: - 坐标转换

    /// 经度 0° 朝向 +Z，东经向 +X；纬度北正。
    static func position(lat: Double, lon: Double, radius: Float) -> SCNVector3 {
        let latRad = Float(lat * .pi / 180)
        let lonRad = Float(lon * .pi / 180)
        let cosLat = cos(latRad)
        return SCNVector3(radius * cosLat * sin(lonRad),
                          radius * sin(latRad),
                          radius * cosLat * cos(lonRad))
    }

    static func coordinate(from position: SCNVector3) -> GeoCoordinate {
        let len = max(vectorLength(position), 0.000001)
        let y = max(-1, min(1, position.y / len))
        let lat = asin(y) * 180 / .pi
        let lon = atan2(position.x, position.z) * 180 / .pi
        return GeoCoordinate(lat: Double(lat), lon: Double(lon))
    }

    // MARK: - 球体

    static func sphere(radius: Float, latSteps: Int, lonSteps: Int) -> SCNGeometry {
        var vertices: [SCNVector3] = []
        var normals: [SCNVector3] = []
        var uvs: [CGPoint] = []
        vertices.reserveCapacity((latSteps + 1) * (lonSteps + 1))
        normals.reserveCapacity((latSteps + 1) * (lonSteps + 1))
        uvs.reserveCapacity((latSteps + 1) * (lonSteps + 1))

        for i in 0...latSteps {
            let v = Float(i) / Float(latSteps)
            let lat = 90 - Double(v) * 180
            for j in 0...lonSteps {
                let u = Float(j) / Float(lonSteps)
                let lon = -180 + Double(u) * 360
                let p = position(lat: lat, lon: lon, radius: radius)
                vertices.append(p)
                normals.append(vectorNormalize(p))
                uvs.append(CGPoint(x: CGFloat(u), y: CGFloat(v)))
            }
        }

        var indices: [Int32] = []
        indices.reserveCapacity(latSteps * lonSteps * 6)
        let row = lonSteps + 1
        for i in 0..<latSteps {
            for j in 0..<lonSteps {
                let a = Int32(i * row + j)
                let b = Int32((i + 1) * row + j)
                let c = Int32(i * row + j + 1)
                let d = Int32((i + 1) * row + j + 1)
                indices.append(contentsOf: [a, b, c, b, d, c])
            }
        }

        let geometry = SCNGeometry(
            sources: [
                SCNGeometrySource(vertices: vertices),
                SCNGeometrySource(normals: normals),
                SCNGeometrySource(textureCoordinates: uvs)
            ],
            elements: [SCNGeometryElement(indices: indices, primitiveType: .triangles)]
        )
        return geometry
    }

    // MARK: - 洋流缎带

    /// 把 lon/lat 路径加密后生成贴合球面的窄带；失败返回 nil。
    static func ribbon(points: [[Double]], width: Float, radius: Float, segmentsPerLeg: Int = 18) -> SCNGeometry? {
        let coords = points.compactMap { pair -> GeoCoordinate? in
            guard pair.count >= 2 else { return nil }
            return GeoCoordinate(lat: pair[1], lon: pair[0])
        }
        guard coords.count >= 2 else { return nil }

        let dense = densify(coords, segmentsPerLeg: segmentsPerLeg)
        guard dense.count >= 2 else { return nil }

        var vertices: [SCNVector3] = []
        var normals: [SCNVector3] = []
        var uvs: [CGPoint] = []
        vertices.reserveCapacity(dense.count * 2)
        normals.reserveCapacity(dense.count * 2)
        uvs.reserveCapacity(dense.count * 2)

        for i in dense.indices {
            let current = position(lat: dense[i].lat, lon: dense[i].lon, radius: radius)
            let previous = i > 0 ? position(lat: dense[i - 1].lat, lon: dense[i - 1].lon, radius: radius) : current
            let next = i < dense.count - 1 ? position(lat: dense[i + 1].lat, lon: dense[i + 1].lon, radius: radius) : current
            let outward = vectorNormalize(current)

            var tangent = vectorSubtract(next, previous)
            if vectorLength(tangent) < 0.000001 { tangent = SCNVector3(0, 1, 0) }
            tangent = vectorNormalize(tangent)

            var side = vectorCross(tangent, outward)
            if vectorLength(side) < 0.000001 { side = SCNVector3(1, 0, 0) }
            side = vectorNormalize(side)

            let half = width / 2
            let left = vectorScale(vectorNormalize(vectorAdd(current, vectorScale(side, half))), radius)
            let right = vectorScale(vectorNormalize(vectorSubtract(current, vectorScale(side, half))), radius)
            vertices.append(left)
            vertices.append(right)
            normals.append(outward)
            normals.append(outward)

            let u = CGFloat(i) / CGFloat(max(dense.count - 1, 1))
            uvs.append(CGPoint(x: u, y: 0))
            uvs.append(CGPoint(x: u, y: 1))
        }

        var indices: [Int32] = []
        indices.reserveCapacity((dense.count - 1) * 6)
        for i in 0..<(dense.count - 1) {
            let base = Int32(i * 2)
            indices.append(contentsOf: [base, base + 1, base + 2, base + 1, base + 3, base + 2])
        }

        return SCNGeometry(
            sources: [
                SCNGeometrySource(vertices: vertices),
                SCNGeometrySource(normals: normals),
                SCNGeometrySource(textureCoordinates: uvs)
            ],
            elements: [SCNGeometryElement(indices: indices, primitiveType: .triangles)]
        )
    }

    // MARK: - 路径加密

    static func densify(_ coords: [GeoCoordinate], segmentsPerLeg: Int) -> [GeoCoordinate] {
        guard let first = coords.first else { return [] }
        var out: [GeoCoordinate] = [first]
        var previousLat = first.lat
        var previousLon = first.lon

        for index in 1..<coords.count {
            let target = coords[index]
            var lon = target.lon
            while lon - previousLon > 180 { lon -= 360 }
            while lon - previousLon < -180 { lon += 360 }

            for step in 1...max(segmentsPerLeg, 1) {
                let t = Double(step) / Double(max(segmentsPerLeg, 1))
                out.append(GeoCoordinate(lat: previousLat + (target.lat - previousLat) * t,
                                         lon: previousLon + (lon - previousLon) * t))
            }
            previousLat = target.lat
            previousLon = lon
        }
        return out
    }

    // MARK: - 距离与多边形

    static func angularDistanceDeg(lat1: Double, lon1: Double, lat2: Double, lon2: Double) -> Double {
        let p1 = lat1 * .pi / 180
        let p2 = lat2 * .pi / 180
        let dp = (lat2 - lat1) * .pi / 180
        let dl = (lon2 - lon1) * .pi / 180
        let a = sin(dp / 2) * sin(dp / 2) + cos(p1) * cos(p2) * sin(dl / 2) * sin(dl / 2)
        return 2 * atan2(sqrt(a), sqrt(max(0, 1 - a))) * 180 / .pi
    }

    static func contains(lon: Double, lat: Double, rings: [[[Double]]]) -> Bool {
        var inside = false
        for ring in rings where ring.count >= 3 {
            var j = ring.count - 1
            for i in 0..<ring.count {
                let xi = ring[i][0], yi = ring[i][1]
                let xj = ring[j][0], yj = ring[j][1]
                if ((yi > lat) != (yj > lat)) &&
                    (lon < (xj - xi) * (lat - yi) / (yj - yi) + xi) {
                    inside.toggle()
                }
                j = i
            }
        }
        return inside
    }
}

// MARK: - SCNVector3 小工具

func vectorLength(_ v: SCNVector3) -> Float {
    sqrt(v.x * v.x + v.y * v.y + v.z * v.z)
}

func vectorNormalize(_ v: SCNVector3) -> SCNVector3 {
    let length = vectorLength(v)
    guard length > 0.000001 else { return SCNVector3(0, 0, 0) }
    return SCNVector3(v.x / length, v.y / length, v.z / length)
}

func vectorAdd(_ a: SCNVector3, _ b: SCNVector3) -> SCNVector3 {
    SCNVector3(a.x + b.x, a.y + b.y, a.z + b.z)
}

func vectorSubtract(_ a: SCNVector3, _ b: SCNVector3) -> SCNVector3 {
    SCNVector3(a.x - b.x, a.y - b.y, a.z - b.z)
}

func vectorScale(_ v: SCNVector3, _ scale: Float) -> SCNVector3 {
    SCNVector3(v.x * scale, v.y * scale, v.z * scale)
}

func vectorCross(_ a: SCNVector3, _ b: SCNVector3) -> SCNVector3 {
    SCNVector3(a.y * b.z - a.z * b.y,
               a.z * b.x - a.x * b.z,
               a.x * b.y - a.y * b.x)
}
