import Foundation

/// 테슬라 모드의 도시: OpenStreetMap building outlines around a friend, extruded into one mesh per map tile (plus one
/// mesh of outline edges), so a few thousand buildings cost a handful of draw calls. Plain Foundation and SIMD, so it is
/// tested without a device. RealityKit only uploads the arrays (`TeslaScene`).
///
/// Scene axes: x east, y up, z south (−z north), in meters, with the friend's rounded position at the origin.
struct GeoPoint: Equatable, Hashable, Sendable {
    var latitude: Double
    var longitude: Double
}

enum LocalFrame {
    static let earthRadius = 6_378_137.0

    /// East-north-up around `origin` (equirectangular: well under a centimeter off within a few hundred meters).
    static func project(_ point: GeoPoint, origin: GeoPoint) -> SIMD2<Double> {
        let east = (point.longitude - origin.longitude) * .pi / 180 * earthRadius * cos(origin.latitude * .pi / 180)
        let north = (point.latitude - origin.latitude) * .pi / 180 * earthRadius
        return SIMD2(east, -north)
    }
}

/// A slippy-map tile (z/x/y). Buildings are fetched and cached per tile, which also means the server only ever learns
/// which ~600 m square was looked at, never the friend's point.
struct MapTile: Hashable, Sendable, CustomStringConvertible {
    static let zoom = 16
    var x: Int
    var y: Int

    var description: String { "\(Self.zoom)/\(x)/\(y)" }

    init(x: Int, y: Int) {
        self.x = x
        self.y = y
    }

    init(containing point: GeoPoint) {
        let n = Double(1 << Self.zoom)
        let lat = point.latitude * .pi / 180
        x = Int(floor((point.longitude + 180) / 360 * n))
        y = Int(floor((1 - log(tan(lat) + 1 / cos(lat)) / .pi) / 2 * n))
    }

    /// South, west, north, east.
    var bounds: (south: Double, west: Double, north: Double, east: Double) {
        let n = Double(1 << Self.zoom)
        func latitude(_ y: Int) -> Double { atan(sinh(.pi * (1 - 2 * Double(y) / n))) * 180 / .pi }
        return (latitude(y + 1), Double(x) / n * 360 - 180, latitude(y), Double(x + 1) / n * 360 - 180)
    }

    /// Every tile that touches the square of `radius` meters around `center`.
    static func covering(_ center: GeoPoint, radius: Double) -> [MapTile] {
        let dLat = radius / LocalFrame.earthRadius * 180 / .pi
        let dLng = dLat / cos(center.latitude * .pi / 180)
        let a = MapTile(containing: GeoPoint(latitude: center.latitude + dLat, longitude: center.longitude - dLng))
        let b = MapTile(containing: GeoPoint(latitude: center.latitude - dLat, longitude: center.longitude + dLng))
        return (a.y...b.y).flatMap { y in (a.x...b.x).map { MapTile(x: $0, y: y) } }
    }
}

struct BuildingFootprint: Equatable, Sendable {
    var id: Int
    /// Closed or open ring; the last point is dropped when it repeats the first.
    var ring: [GeoPoint]
    var height: Double
    var minHeight: Double = 0
}

enum OSMBuildings {
    /// 기획서: 높이가 없으면 기본 12m.
    static let defaultHeight = 12.0
    static let levelHeight = 3.2

    /// The Overpass query for one tile: building ways with their geometry and tags.
    static func query(_ tile: MapTile) -> String {
        let b = tile.bounds
        return "[out:json][timeout:25];way[\"building\"](\(b.south),\(b.west),\(b.north),\(b.east));out geom tags;"
    }

    /// "12", "12 m", "12.5m", "40 ft" → meters; otherwise levels × 3.2 m; otherwise 12 m.
    static func height(_ tags: [String: String]) -> Double {
        if let raw = tags["height"], let meters = meters(raw), meters > 0 { return meters }
        if let raw = tags["building:levels"], let levels = Double(raw.trimmingCharacters(in: .whitespaces)), levels > 0 {
            return levels * levelHeight
        }
        return defaultHeight
    }

    static func minHeight(_ tags: [String: String]) -> Double {
        if let raw = tags["min_height"], let meters = meters(raw) { return max(0, meters) }
        if let raw = tags["building:min_level"], let levels = Double(raw) { return max(0, levels * levelHeight) }
        return 0
    }

    private static func meters(_ raw: String) -> Double? {
        let text = raw.lowercased().replacingOccurrences(of: ",", with: ".").trimmingCharacters(in: .whitespaces)
        let number = text.prefix { $0.isNumber || $0 == "." }
        guard let value = Double(number) else { return nil }
        return text.hasSuffix("ft") || text.hasSuffix("'") ? value * 0.3048 : value
    }

    /// Parses an Overpass JSON answer (`out geom tags`).
    static func parse(_ data: Data) throws -> [BuildingFootprint] {
        struct Answer: Decodable {
            struct Element: Decodable {
                struct Point: Decodable { let lat: Double; let lon: Double }
                let type: String
                let id: Int
                let tags: [String: String]?
                let geometry: [Point]?
            }
            let elements: [Element]
        }
        let answer = try JSONDecoder().decode(Answer.self, from: data)
        return answer.elements.compactMap { element in
            guard element.type == "way", let geometry = element.geometry, geometry.count >= 3 else { return nil }
            var ring = geometry.map { GeoPoint(latitude: $0.lat, longitude: $0.lon) }
            if ring.first == ring.last { ring.removeLast() }
            guard ring.count >= 3 else { return nil }
            let tags = element.tags ?? [:]
            return BuildingFootprint(id: element.id, ring: ring, height: height(tags), minHeight: minHeight(tags))
        }
    }
}

/// Triangles ready for a GPU: positions, normals, uv (meters along the face, for shaders) and 32-bit indices.
struct CityMesh: Equatable, Sendable {
    var positions: [SIMD3<Float>] = []
    var normals: [SIMD3<Float>] = []
    var uvs: [SIMD2<Float>] = []
    var indices: [UInt32] = []

    var isEmpty: Bool { indices.isEmpty }
    var triangleCount: Int { indices.count / 3 }

    mutating func append(_ other: CityMesh) {
        let base = UInt32(positions.count)
        positions += other.positions
        normals += other.normals
        uvs += other.uvs
        indices += other.indices.map { $0 + base }
    }
}

enum Extruder {
    /// Ear clipping for a simple polygon (no holes), either winding. Returns triangles as index triples into
    /// `polygon`, wound counter-clockwise seen from above (+y). Empty for fewer than 3 points or a degenerate shape.
    static func triangulate(_ polygon: [SIMD2<Double>]) -> [Int] {
        let n = polygon.count
        guard n >= 3 else { return [] }
        // Seen from above with x east and z south, "counter-clockwise from above" is clockwise in (x, z).
        var order = Array(0..<n)
        if signedArea(polygon) > 0 { order.reverse() }
        var triangles: [Int] = []
        var guardCount = 0
        while order.count > 3, guardCount < n * n {
            guardCount += 1
            var clipped = false
            for i in 0..<order.count {
                let a = order[(i + order.count - 1) % order.count], b = order[i], c = order[(i + 1) % order.count]
                guard cross(polygon[a], polygon[b], polygon[c]) < -1e-12 else { continue }
                let inside = order.contains { p in
                    p != a && p != b && p != c && contains(polygon[p], polygon[a], polygon[b], polygon[c])
                }
                if inside { continue }
                triangles += [a, b, c]
                order.remove(at: i)
                clipped = true
                break
            }
            if !clipped { break }
        }
        if order.count == 3, cross(polygon[order[0]], polygon[order[1]], polygon[order[2]]) < -1e-12 {
            triangles += order
        }
        return triangles
    }

    /// Shoelace area in (x, z); positive when the points go counter-clockwise in (x, z).
    static func signedArea(_ polygon: [SIMD2<Double>]) -> Double {
        var sum = 0.0
        for i in polygon.indices {
            let p = polygon[i], q = polygon[(i + 1) % polygon.count]
            sum += p.x * q.y - q.x * p.y
        }
        return sum / 2
    }

    private static func cross(_ a: SIMD2<Double>, _ b: SIMD2<Double>, _ c: SIMD2<Double>) -> Double {
        (b.x - a.x) * (c.y - a.y) - (b.y - a.y) * (c.x - a.x)
    }

    private static func contains(_ p: SIMD2<Double>, _ a: SIMD2<Double>, _ b: SIMD2<Double>, _ c: SIMD2<Double>) -> Bool {
        let d1 = cross(a, b, p), d2 = cross(b, c, p), d3 = cross(c, a, p)
        let negative = d1 < 0 || d2 < 0 || d3 < 0, positive = d1 > 0 || d2 > 0 || d3 > 0
        return !(negative && positive)
    }

    /// Walls (a quad per edge, facing out) and a flat roof for one building, in scene meters.
    static func extrude(_ ring: [SIMD2<Double>], bottom: Double, top: Double) -> CityMesh {
        var mesh = CityMesh()
        guard ring.count >= 3, top > bottom else { return mesh }
        // Walk the ring counter-clockwise in (x, z) so the outward normal is (dz, −dx) of each edge.
        let points = signedArea(ring) > 0 ? ring : ring.reversed()
        let y0 = Float(bottom), y1 = Float(top)
        for i in points.indices {
            let p = points[i], q = points[(i + 1) % points.count]
            let edge = q - p
            let length = (edge.x * edge.x + edge.y * edge.y).squareRoot()
            guard length > 1e-6 else { continue }
            let normal = SIMD3<Float>(Float(edge.y / length), 0, Float(-edge.x / length))
            let base = UInt32(mesh.positions.count)
            mesh.positions += [SIMD3(Float(p.x), y0, Float(p.y)), SIMD3(Float(q.x), y0, Float(q.y)),
                               SIMD3(Float(q.x), y1, Float(q.y)), SIMD3(Float(p.x), y1, Float(p.y))]
            mesh.normals += Array(repeating: normal, count: 4)
            mesh.uvs += [SIMD2(0, 0), SIMD2(Float(length), 0), SIMD2(Float(length), y1 - y0), SIMD2(0, y1 - y0)]
            // Counter-clockwise seen from outside.
            mesh.indices += [base, base + 2, base + 1, base, base + 3, base + 2]
        }
        let roof = triangulate(points)
        let base = UInt32(mesh.positions.count)
        for p in points {
            mesh.positions.append(SIMD3(Float(p.x), y1, Float(p.y)))
            mesh.normals.append(SIMD3(0, 1, 0))
            mesh.uvs.append(SIMD2(Float(p.x), Float(p.y)))
        }
        mesh.indices += roof.map { base + UInt32($0) }
        return mesh
    }

    /// The outline: the roof's edges and the corners where the wall turns, as thin square bars (8 vertices each),
    /// drawn in one bright unlit mesh.
    static func outline(_ ring: [SIMD2<Double>], bottom: Double, top: Double, width: Float = 0.35, corner: Double = 20) -> CityMesh {
        var mesh = CityMesh()
        guard ring.count >= 3, top > bottom else { return mesh }
        let y0 = Float(bottom), y1 = Float(top)
        for i in ring.indices {
            let p = ring[i], q = ring[(i + 1) % ring.count], o = ring[(i + ring.count - 1) % ring.count]
            mesh.append(bar(SIMD3(Float(p.x), y1, Float(p.y)), SIMD3(Float(q.x), y1, Float(q.y)), width: width))
            // A vertical edge only where the outline turns by more than `corner` degrees.
            let a = p - o, b = q - p
            let la = (a.x * a.x + a.y * a.y).squareRoot(), lb = (b.x * b.x + b.y * b.y).squareRoot()
            guard la > 1e-6, lb > 1e-6 else { continue }
            let turn = acos(max(-1, min(1, (a.x * b.x + a.y * b.y) / (la * lb)))) * 180 / .pi
            if turn > corner {
                mesh.append(bar(SIMD3(Float(p.x), y0, Float(p.y)), SIMD3(Float(p.x), y1, Float(p.y)), width: width))
            }
        }
        return mesh
    }

    /// A square bar from `a` to `b`.
    static func bar(_ a: SIMD3<Float>, _ b: SIMD3<Float>, width: Float) -> CityMesh {
        let axis = b - a
        let length = (axis * axis).sum().squareRoot()
        guard length > 1e-5 else { return CityMesh() }
        let dir = axis / length
        // Any vector not parallel to the bar, then two sides perpendicular to it.
        let helper: SIMD3<Float> = abs(dir.y) < 0.9 ? SIMD3(0, 1, 0) : SIMD3(1, 0, 0)
        var u = cross3(dir, helper)
        u /= (u * u).sum().squareRoot()
        let v = cross3(dir, u)
        let h = width / 2
        let signs: [(Float, Float)] = [(-1, -1), (1, -1), (1, 1), (-1, 1)]
        var corners: [SIMD3<Float>] = []
        for (s, t) in signs {
            let side: SIMD3<Float> = u * (h * s)
            let up: SIMD3<Float> = v * (h * t)
            corners.append(side + up)
        }
        var mesh = CityMesh()
        mesh.positions = corners.map { a + $0 } + corners.map { b + $0 }
        mesh.normals = Array(repeating: SIMD3<Float>(0, 1, 0), count: 8)
        mesh.uvs = Array(repeating: SIMD2<Float>(0, 0), count: 8)
        // Four sides (both windings, so the unlit bar shows from any side without changing face culling), two caps.
        for i in 0..<4 {
            let j = (i + 1) % 4
            let quad: [UInt32] = [UInt32(i), UInt32(j), UInt32(j + 4), UInt32(i), UInt32(j + 4), UInt32(i + 4)]
            mesh.indices += quad + [quad[0], quad[2], quad[1], quad[3], quad[5], quad[4]]
        }
        mesh.indices += [0, 2, 1, 0, 3, 2, 4, 5, 6, 4, 6, 7]
        return mesh
    }

    private static func cross3(_ a: SIMD3<Float>, _ b: SIMD3<Float>) -> SIMD3<Float> {
        let x: Float = a.y * b.z - a.z * b.y
        let y: Float = a.z * b.x - a.x * b.z
        let z: Float = a.x * b.y - a.y * b.x
        return SIMD3(x, y, z)
    }

    /// Everything inside `radius` meters of the origin, one body mesh and one outline mesh.
    static func city(_ buildings: [BuildingFootprint], origin: GeoPoint, radius: Double) -> (body: CityMesh, outline: CityMesh, count: Int) {
        var body = CityMesh(), lines = CityMesh(), count = 0
        for building in buildings {
            let ring = building.ring.map { LocalFrame.project($0, origin: origin) }
            let center = ring.reduce(SIMD2<Double>(0, 0), +) / Double(ring.count)
            guard (center.x * center.x + center.y * center.y).squareRoot() <= radius else { continue }
            body.append(extrude(ring, bottom: building.minHeight, top: building.height))
            lines.append(outline(ring, bottom: building.minHeight, top: building.height))
            count += 1
        }
        return (body, lines, count)
    }
}
