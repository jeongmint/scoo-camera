import XCTest
@testable import SCOO

final class GrowthStageTests: XCTestCase {
    func testThreeStagesByPhotosSinceHatching() {
        XCTAssertEqual(GrowthStage.of(photos: 0), .baby)
        XCTAssertEqual(GrowthStage.of(photos: BreedRules.photosToGrowing - 1), .baby)
        XCTAssertEqual(GrowthStage.of(photos: BreedRules.photosToGrowing), .growing)
        XCTAssertEqual(GrowthStage.of(photos: BreedRules.photosToGrow), .bloom)
        XCTAssertEqual(GrowthStage.photosToNext(after: 2), BreedRules.photosToGrowing - 2)
        XCTAssertEqual(GrowthStage.photosToNext(after: BreedRules.photosToGrowing), BreedRules.photosToGrow - BreedRules.photosToGrowing)
        XCTAssertEqual(GrowthStage.photosToNext(after: 99), 0)
        // bloom is the old "adult"
        let baby = Breed(id: UUID(), parentA: "mori", parentB: "nyamo", born: Date(), bornAtMoment: 3)
        XCTAssertEqual(baby.stage(moments: 3 + BreedRules.photosToGrow) == .bloom, baby.isAdult(moments: 3 + BreedRules.photosToGrow))
    }

    func testOnlyBabiesInBloomCanBeParents() {
        let young = Breed(id: UUID(), parentA: "mori", parentB: "nyamo", born: Date(), bornAtMoment: 10)
        var grown = Breed(id: UUID(), parentA: "tori", parentB: "sia", born: Date(), bornAtMoment: 0)
        grown.experience = (FriendGrowth.bloomLevel - 1) * 100
        let parents = BreedRules.parents(species: [Species.find("mori")!, Species.find("kuru")!], breeds: [young, grown], moments: 12)
        XCTAssertEqual(parents.map(\.id), ["mori", "kuru", grown.parentID])
        XCTAssertTrue(grown.parentID.hasPrefix("b_"))
        XCTAssertNotNil(grown.parentID.range(of: "^[a-z0-9_]{1,30}$", options: .regularExpression), "the server accepts it")
    }

    func testRebredBabyKeepsRootsAndGeneration() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let store = BreedStore(directory: directory)
        let first = try store.hatch(a: "tori", b: "sia", moments: 0)
        let grownUp = BreedParent(first)
        let kuru = BreedParent(Species.find("kuru")!)
        let second = try store.hatch(grownUp, kuru, moments: BreedRules.photosToGrow)
        XCTAssertEqual(second.generation, 2)
        XCTAssertEqual(second.mother?.id, "tori", "shape comes from parent A's root species")
        XCTAssertEqual(second.father?.id, "kuru")
        XCTAssertEqual(second.artA, first.key)
        XCTAssertEqual(second.title, "\(first.title) × 쿠르")
        // a third generation is the last one
        let third = BreedParent(Breed(id: UUID(), parentA: "x", parentB: "y", born: Date(), bornAtMoment: 0, generation: 3))
        XCTAssertEqual(BreedRules.problem(a: third, b: kuru, available: [third, kuru]), .tooDeep)
        XCTAssertNil(BreedRules.problem(a: grownUp, b: kuru, available: [grownUp, kuru]))
        XCTAssertEqual(BreedRules.problem(a: grownUp, b: grownUp, available: [grownUp]), .sameParent)
    }

    func testOldRecordsStillDecode() throws {
        let old = #"[{"id":"aaaaaaaa-0000-4000-8000-000000000001","parentA":"tori","parentB":"sia","born":0,"bornAtMoment":2}]"#
        let breeds = try JSONDecoder().decode([Breed].self, from: Data(old.utf8))
        XCTAssertNil(breeds[0].generation)
        XCTAssertNil(breeds[0].experience, "예전 아기는 그동안 자란 만큼을 나중에 경험치로 바꿔요")
        XCTAssertEqual(breeds[0].stage(moments: 2 + BreedRules.photosToGrowing), .growing, "예전 기준 5장이면 성장기")
        XCTAssertEqual(breeds[0].stage(moments: 2 + BreedRules.photosToGrow), .bloom, "예전 기준 10장이면 만개")
        XCTAssertEqual(breeds[0].title, "토리 × 시아")
    }

    @MainActor
    func testOldBabiesKeepWhatTheyGrewAndThenGrowOnlyWhenFloating() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let old = #"[{"id":"aaaaaaaa-0000-4000-8000-000000000002","parentA":"tori","parentB":"sia","born":0,"bornAtMoment":0}]"#
        try Data(old.utf8).write(to: directory.appendingPathComponent("breeds.json"))
        let store = BreedStore(directory: directory)
        store.freezeLegacy(moments: BreedRules.photosToGrowing)
        let frozen = try XCTUnwrap(store.breeds.first)
        XCTAssertEqual(frozen.experience, 100, "예전 기준 5장 = 만개까지의 절반")
        XCTAssertEqual(frozen.stage(moments: 999), .growing, "얼린 뒤엔 다른 사진으로는 자라지 않아요")
        store.gain(250, id: frozen.id, moments: 999)
        XCTAssertEqual(store.breeds.first?.experience, 350)
        XCTAssertEqual(store.breeds.first?.together, 1)
        XCTAssertEqual(store.breeds.first?.stage(moments: 0), .bloom)
    }

    func testFloaterTagsFindFriendsAndBabies() {
        let baby = Breed(id: UUID(), parentA: "tori", parentB: "sia", born: Date(), bornAtMoment: 0)
        let tag = Floater.tag(baby)
        XCTAssertEqual(Floater.babyID(tag), baby.id)
        XCTAssertNil(Floater.babyID("mori"))
        let mello = OwnedFriend(id: UUID(), species: "mello", how: .starter, since: Date())
        XCTAssertEqual(Floater.resolve(tag, friends: [], babies: [baby]), .baby(baby))
        XCTAssertNil(Floater.resolve(tag, friends: [mello], babies: []), "떠난 아기는 resolve에서 nil (그다음은 첫 친구가 떠요)")
        XCTAssertEqual(Floater.resolve("mello", friends: [mello], babies: []), .friend(mello), "예전 종류 기록은 그 종류의 첫 친구")
        XCTAssertEqual(Floater.resolve(Floater.tag(mello), friends: [mello], babies: []), .friend(mello))
        XCTAssertNil(Floater.resolve("luna", friends: [mello], babies: []))
        XCTAssertEqual(Floater.resolve(tag, friends: [], babies: [baby])?.tag, tag)
    }

    func testPhotosToBloomCountsDownAndStopsInBloom() {
        XCTAssertEqual(FriendGrowth.photosToBloom(xp: 0), 13, "200 EXP at about 16 a photo")
        XCTAssertEqual(FriendGrowth.photosToBloom(xp: 199), 1)
        XCTAssertNil(FriendGrowth.photosToBloom(xp: 200))
        XCTAssertEqual(FriendGrowth.bloomNote(xp: 184), "만개까지 약 1장")
        XCTAssertNil(FriendGrowth.bloomNote(xp: 1000))
    }
}
