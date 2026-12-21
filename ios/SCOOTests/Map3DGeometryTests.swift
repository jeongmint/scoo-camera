import XCTest
@testable import SCOO

final class Map3DGeometryTests: XCTestCase {
    private let origin = GeoPoint(latitude: 37.557, longitude: 126.923)

    func testProjectionIsInMeters() {
        let north = LocalFrame.project(GeoPoint(latitude: 37.558, longitude: 126.923), origin: origin)
        XCTAssertEqual(north.x, 0, accuracy: 1e-6)
        XCTAssertEqual(north.y, -111.32, accuracy: 0.1, "0.001° 북쪽 ≈ 111m, 씬에선 −z")
        let east = LocalFrame.project(GeoPoint(latitude: 37.557, longitude: 126.924), origin: origin)
        XCTAssertEqual(east.x, 111.32 * cos(37.557 * .pi / 180), accuracy: 0.1)
    }

    func testTilesCoverTheRadius() {
        let tile = MapTile(containing: origin)
        let b = tile.bounds
        XCTAssertTrue((b.south...b.north).contains(origin.latitude) && (b.west...b.east).contains(origin.longitude))
        let tiles = MapTile.covering(origin, radius: 300)
        XCTAssertTrue(tiles.contains(tile))
        XCTAssertTrue((1...9).contains(tiles.count), "z16 타일(약 480m)로 반경 300m는 4~9장")
        XCTAssertTrue(OSMBuildings.query(tile).contains("way[\"building\"]"))
    }

    func testHeights() {
        XCTAssertEqual(OSMBuildings.height(["height": "25"]), 25)
        XCTAssertEqual(OSMBuildings.height(["height": "12.5 m"]), 12.5)
        XCTAssertEqual(OSMBuildings.height(["height": "100 ft"]), 30.48, accuracy: 1e-9)
        XCTAssertEqual(OSMBuildings.height(["building:levels": "5"]), 16, accuracy: 1e-9)
        XCTAssertEqual(OSMBuildings.height(["height": "높음", "building:levels": "2"]), 6.4, accuracy: 1e-9)
        XCTAssertEqual(OSMBuildings.height([:]), 12, "기본 12m")
        XCTAssertEqual(OSMBuildings.minHeight(["building:min_level": "2"]), 6.4, accuracy: 1e-9)
    }

    func testParsesOverpass() throws {
        let json = """
        {"elements":[
          {"type":"way","id":1,"tags":{"building":"yes","building:levels":"4"},
           "geometry":[{"lat":37.557,"lon":126.923},{"lat":37.557,"lon":126.9232},{"lat":37.5572,"lon":126.9232},{"lat":37.5572,"lon":126.923},{"lat":37.557,"lon":126.923}]},
          {"type":"way","id":2,"tags":{"building":"yes"},"geometry":[{"lat":37.557,"lon":126.923},{"lat":37.557,"lon":126.9231}]},
          {"type":"node","id":3}
        ]}
        """
        let buildings = try OSMBuildings.parse(Data(json.utf8))
        XCTAssertEqual(buildings.count, 1, "선(점 2개)과 노드는 빼요")
        XCTAssertEqual(buildings[0].ring.count, 4, "닫는 점은 한 번만")
        XCTAssertEqual(buildings[0].height, 12.8, accuracy: 1e-9)
    }

    func testEarClippingHandlesConcaveShapesEitherWay() {
        // An L shape, area 3.
        let l: [SIMD2<Double>] = [[0, 0], [2, 0], [2, 1], [1, 1], [1, 2], [0, 2]]
        for polygon in [l, Array(l.reversed())] {
            let triangles = Extruder.triangulate(polygon)
            XCTAssertEqual(triangles.count, 12, "6각형 → 삼각형 4개")
            var area = 0.0
            for t in stride(from: 0, to: triangles.count, by: 3) {
                let a = polygon[triangles[t]], b = polygon[triangles[t + 1]], c = polygon[triangles[t + 2]]
                let cross = (b.x - a.x) * (c.y - a.y) - (b.y - a.y) * (c.x - a.x)
                XCTAssertLessThan(cross, 0, "위에서 봤을 때 반시계 = (x, z)에서 시계")
                area += abs(cross) / 2
            }
            XCTAssertEqual(area, 3, accuracy: 1e-9)
        }
        XCTAssertEqual(Extruder.triangulate([[0, 0], [1, 0]]), [])
    }

    func testExtrusionFacesOutAndUp() {
        let square: [SIMD2<Double>] = [[0, 0], [10, 0], [10, 10], [0, 10]]
        let mesh = Extruder.extrude(square, bottom: 0, top: 12)
        XCTAssertEqual(mesh.triangleCount, 4 * 2 + 2)
        XCTAssertEqual(mesh.positions.count, mesh.normals.count)
        XCTAssertEqual(mesh.positions.count, mesh.uvs.count)
        let center = SIMD3<Float>(5, 6, 5)
        for t in stride(from: 0, to: mesh.indices.count, by: 3) {
            let a = mesh.positions[Int(mesh.indices[t])], b = mesh.positions[Int(mesh.indices[t + 1])], c = mesh.positions[Int(mesh.indices[t + 2])]
            let u = b - a, v = c - a
            let n = SIMD3(u.y * v.z - u.z * v.y, u.z * v.x - u.x * v.z, u.x * v.y - u.y * v.x)
            let middle = (a + b + c) / 3
            XCTAssertGreaterThan((n * (middle - center)).sum(), 0, "삼각형 \(t / 3)이 밖을 봐요")
        }
        // Stored normals agree with the winding.
        XCTAssertEqual(mesh.normals.last, SIMD3(0, 1, 0))
        XCTAssertTrue(Extruder.extrude(square, bottom: 5, top: 5).isEmpty)
    }

    func testOutlineOnlyAtCorners() {
        let square: [SIMD2<Double>] = [[0, 0], [10, 0], [10, 10], [0, 10]]
        XCTAssertEqual(Extruder.outline(square, bottom: 0, top: 12).positions.count, (4 + 4) * 8, "지붕 4변 + 모서리 4개")
        // A nearly straight point (5° turn) gets no vertical edge.
        let bent: [SIMD2<Double>] = [[0, 0], [10, 0], [20, 0.9], [20, 10], [0, 10]]
        XCTAssertEqual(Extruder.outline(bent, bottom: 0, top: 12).positions.count, (5 + 4) * 8)
    }

    func testCityKeepsTheRadiusAndMerges() {
        func box(_ id: Int, _ lat: Double, _ lng: Double) -> BuildingFootprint {
            let d = 0.0001
            return BuildingFootprint(id: id, ring: [GeoPoint(latitude: lat, longitude: lng), GeoPoint(latitude: lat, longitude: lng + d),
                                                    GeoPoint(latitude: lat + d, longitude: lng + d), GeoPoint(latitude: lat + d, longitude: lng)], height: 12)
        }
        let near = box(1, 37.5571, 126.9231), far = box(2, 37.567, 126.923)
        let city = Extruder.city([near, far, near], origin: origin, radius: 300)
        XCTAssertEqual(city.count, 2, "1km 밖은 빼요")
        XCTAssertEqual(city.body.triangleCount, 20)
        XCTAssertEqual(city.body.indices.max().map(Int.init), city.body.positions.count - 1, "합친 뒤에도 인덱스가 맞아요")
    }

    func testCameraStartsWhereTheMapWas() {
        // Looking north, 45° tilt, 1000 m away, centered 100 m east of the friend.
        let map = Map3DCamera.fromMap(center: [100, 0], distance: 1000, heading: 0, pitch: 45)
        XCTAssertEqual(map.target, SIMD3(100, 0, 0))
        XCTAssertEqual(map.eye.x, 100, accuracy: 1e-9)
        XCTAssertEqual(map.eye.y, 707.1, accuracy: 0.1)
        XCTAssertEqual(map.eye.z, 707.1, accuracy: 0.1, "북쪽을 보면 카메라는 남쪽(+z)")
        let east = Map3DCamera.fromMap(center: [0, 0], distance: 100, heading: 90, pitch: 60)
        XCTAssertLessThan(east.eye.x, 0, "동쪽을 보면 카메라는 서쪽")
        // Straight down stays finite.
        XCTAssertEqual(Map3DCamera.fromMap(center: [0, 0], distance: 500, heading: 0, pitch: 0).eye.y, 500, accuracy: 0.01)
    }

    func testFlightEndsBehindTheFriend() {
        let a = Map3DCamera.fromMap(center: [100, 50], distance: 3000, heading: 30, pitch: 0)
        let b = Map3DCamera.follow(heading: 30)
        XCTAssertEqual(Map3DCamera.blend(a, b, 0), a)
        let end = Map3DCamera.blend(a, b, 1)
        for (x, y) in [(end.eye.x, b.eye.x), (end.eye.y, b.eye.y), (end.eye.z, b.eye.z), (end.target.y, b.target.y)] {
            XCTAssertEqual(x, y, accuracy: 1e-6)
        }
        let offset = b.eye - b.target
        let spherical = Map3DCamera.spherical(offset)
        XCTAssertEqual(spherical.elevation * 180 / .pi, 45, accuracy: 1e-9)
        XCTAssertEqual(spherical.radius, Map3DCamera.followDistance, accuracy: 1e-9)
        // Halfway, the eye is between the two distances (log scale) and never below the ground.
        for t in stride(from: 0.0, through: 1, by: 0.05) {
            XCTAssertGreaterThan(Map3DCamera.blend(a, b, t).eye.y, 0)
        }
        let middle = Map3DCamera.spherical(Map3DCamera.blend(a, b, 0.5).eye - Map3DCamera.blend(a, b, 0.5).target).radius
        XCTAssertEqual(middle, (3000 * Map3DCamera.followDistance).squareRoot(), accuracy: 1)
    }

    /// The review's case: a friend moves within the same block, then to another part of town.
    func testFriendMovesWalkInsideTheCityAndRecenterFarAway() {
        let origin = GeoPoint(latitude: 37.486, longitude: 127.122)
        // Rounded positions jitter by nothing: no move.
        XCTAssertEqual(Map3DMove.plan(origin: origin, current: .zero, to: origin), .stay)
        // One rounding step (0.001° ≈ 111 m north): walk there, inside the loaded city.
        guard case .walk(let p) = Map3DMove.plan(origin: origin, current: .zero, to: GeoPoint(latitude: 37.487, longitude: 127.122)) else {
            return XCTFail("expected a walk")
        }
        XCTAssertEqual(p.y, -111, accuracy: 1)
        XCTAssertEqual(p.x, 0, accuracy: 0.01)
        // Another neighborhood (about 2 km): rebuild there.
        XCTAssertEqual(Map3DMove.plan(origin: origin, current: .zero, to: GeoPoint(latitude: 37.505, longitude: 127.122)), .recenter)
        // Rebuilt around the new place, the friend is at the new origin and stays.
        let far = GeoPoint(latitude: 37.505, longitude: 127.122)
        XCTAssertEqual(Map3DMove.plan(origin: far, current: .zero, to: far), .stay)
        // The camera keeps its place on screen across the rebuild.
        let pose = CameraPose(eye: [10, 60, 80], target: [5, 2, -3], fieldOfView: 40)
        let offset = SIMD3<Double>(0, 0, -111)
        let shifted = Map3DCamera.shifted(pose, by: offset)
        XCTAssertEqual(shifted.eye - shifted.target, pose.eye - pose.target)
        XCTAssertEqual(shifted.target, [5, 2, 108])
    }
}
