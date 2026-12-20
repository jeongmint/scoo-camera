import Foundation

/// Building outlines from OpenStreetMap (Overpass API), fetched per z16 tile and kept for a week in Caches.
/// The request carries only the tile's square (about 600 m), never an account, a friend or a point. Shown with
/// "© OpenStreetMap contributors" (ODbL), as OSM requires.
actor CityTiles {
    static let shared = CityTiles()
    static let endpoint = URL(string: "https://overpass-api.de/api/interpreter")!
    static let keep: TimeInterval = 7 * 24 * 60 * 60
    /// 기획서: 친구 주변 반경 300m.
    static let radius = 300.0

    private var inFlight: [MapTile: Task<[BuildingFootprint], Error>] = [:]

    private var folder: URL {
        let folder = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("osm", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }

    /// Buildings around `center`, each once (a building crossing a tile edge comes back from both tiles), grouped by
    /// the tile its middle falls in, so the scene makes one mesh per tile. Tiles that fail are left out.
    func around(_ center: GeoPoint) async -> (tiles: [MapTile: [BuildingFootprint]], failed: Int) {
        let tiles = MapTile.covering(center, radius: Self.radius)
        var seen = Set<Int>()
        var grouped: [MapTile: [BuildingFootprint]] = [:]
        var failed = 0
        await withTaskGroup(of: (MapTile, [BuildingFootprint]?).self) { group in
            for tile in tiles {
                group.addTask { (tile, try? await self.buildings(tile)) }
            }
            for await (_, buildings) in group {
                guard let buildings else { failed += 1; continue }
                for building in buildings where seen.insert(building.id).inserted {
                    let middle = building.ring.reduce((0.0, 0.0)) { ($0.0 + $1.latitude, $0.1 + $1.longitude) }
                    let n = Double(building.ring.count)
                    grouped[MapTile(containing: GeoPoint(latitude: middle.0 / n, longitude: middle.1 / n)), default: []].append(building)
                }
            }
        }
        return (grouped, failed)
    }

    func buildings(_ tile: MapTile) async throws -> [BuildingFootprint] {
        if let running = inFlight[tile] { return try await running.value }
        let file = folder.appendingPathComponent("\(MapTile.zoom)_\(tile.x)_\(tile.y).json")
        if let attributes = try? FileManager.default.attributesOfItem(atPath: file.path),
           let modified = attributes[.modificationDate] as? Date, Date().timeIntervalSince(modified) < Self.keep,
           let data = try? Data(contentsOf: file), let cached = try? OSMBuildings.parse(data) {
            return cached
        }
        let task = Task<[BuildingFootprint], Error> {
            var request = URLRequest(url: Self.endpoint, timeoutInterval: 30)
            request.httpMethod = "POST"
            request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
            request.setValue("SCOO-iOS (map guestbook)", forHTTPHeaderField: "User-Agent")
            var allowed = CharacterSet.alphanumerics
            allowed.insert(charactersIn: "-._~")
            let query = OSMBuildings.query(tile).addingPercentEncoding(withAllowedCharacters: allowed) ?? ""
            request.httpBody = Data("data=\(query)".utf8)
            let (data, response) = try await URLSession.shared.data(for: request)
            guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
            let buildings = try OSMBuildings.parse(data)
            try? data.write(to: file, options: .atomic)
            return buildings
        }
        inFlight[tile] = task
        defer { inFlight[tile] = nil }
        return try await task.value
    }
}
