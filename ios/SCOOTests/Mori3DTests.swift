import XCTest
@testable import SCOO

final class Mori3DTests: XCTestCase {
    @MainActor
    func testEverySpeciesHasItsModel() {
        for species in Species.all {
            XCTAssertNotNil(MoriModel.url(species.id), "\(species.name) 3D 모델이 없어요")
            XCTAssertNotNil(Bundle.main.url(forResource: "MoriGray-\(species.id)", withExtension: "jpg"), "\(species.name) 아기 색칠용 텍스처가 없어요")
        }
    }

    @MainActor
    func testModelsLoadWithTheirParts() async throws {
        for id in ["mori", "tori", "rora"] {
            let species = try XCTUnwrap(Species.find(id))
            let made = await MoriModel.make(MoriLook(species: species, color: Species.find("sia"), daisy: true))
            let model = try XCTUnwrap(made, id)
            for part in ["Body", "Eyes", "Cloth", "Daisy"] { XCTAssertNotNil(model.findEntity(named: part), "\(id) \(part)") }
            XCTAssertEqual(model.findEntity(named: "Cloth")?.isEnabled, false, "옷은 입혔을 때만")
            XCTAssertEqual(model.findEntity(named: "Daisy")?.isEnabled, true)
        }
    }

    func testHeroTags() throws {
        XCTAssertEqual(MoriHero(tag: "tori")?.species.id, "tori")
        XCTAssertNil(MoriHero(tag: "tori")?.color)
        let baby = try XCTUnwrap(MoriHero(tag: "tori+sia"))
        XCTAssertEqual(baby.species.id, "tori")
        XCTAssertEqual(baby.color?.id, "sia")
        XCTAssertEqual(baby.tag, "tori+sia")
        // Nobody, or a species from a newer app.
        XCTAssertNil(MoriHero(tag: nil))
        XCTAssertNil(MoriHero(tag: ""))
        XCTAssertNil(MoriHero(tag: "someone-new"))
        // The server keeps 30 characters at most.
        for a in Species.all { for b in Species.all { XCTAssertLessThanOrEqual(MoriHero(species: a, color: b).tag.count, 30) } }
    }

    func testTheFaceAnswersThePhoto() {
        let still = MoriMotion.at(1, expression: .normal, since: 1)
        XCTAssertEqual(still.open, 1)
        XCTAssertLessThan(MoriMotion.at(1, expression: .shutter, since: 0.2).open, 0.2, "찰칵 할 때 눈을 감아요")
        XCTAssertGreaterThan(MoriMotion.at(1, expression: .surprised, since: 0.2).eyes, 1.2)
        XCTAssertLessThan(MoriMotion.at(1, expression: .smile, since: 0.2).open, 0.5)
        // Looks at the camera while it is photographed.
        XCTAssertEqual(MoriMotion.at(1.7, expression: .shutter, since: 0.2).yaw, 0, accuracy: 1e-6)
        // 동작 줄이기: only the face moves.
        let calm = MoriMotion.at(1.7, expression: .yum, since: 0.4, calm: true)
        XCTAssertEqual(calm.stretch, 1)
        XCTAssertEqual(calm.yaw, 0)
    }

    func testBlinks() {
        XCTAssertEqual(AvatarClip.blink(1), 1)
        XCTAssertLessThan(AvatarClip.blink(0.1), 0.2)
        XCTAssertLessThan(AvatarClip.blink(3.7 + 0.1), 0.2)
    }

    func testRecentKeepsTheLastUsed() {
        var cache = Recent<Int>(limit: 2)
        cache["a"] = 1; cache["b"] = 2
        XCTAssertEqual(cache["a"], 1)
        cache["c"] = 3
        XCTAssertEqual(cache.keys, ["a", "c"])
        XCTAssertNil(cache["b"])
        cache["a"] = nil
        XCTAssertEqual(cache.keys, ["c"])
        cache.removeAll()
        XCTAssertNil(cache["c"])
    }
}
