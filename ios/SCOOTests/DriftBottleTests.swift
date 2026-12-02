import XCTest
@testable import SCOO

final class DriftBottleTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    func testWelcomeBottleComesAfterAFewPhotos() {
        XCTAssertFalse(DriftRules.shouldDrift(photosSince: DriftRules.welcomePhotos - 1, lastDrift: nil, now: now, fast: false, waiting: false))
        XCTAssertTrue(DriftRules.shouldDrift(photosSince: DriftRules.welcomePhotos, lastDrift: nil, now: now, fast: false, waiting: false))
    }

    func testLaterBottlesNeedTimeAndPhotos() {
        let last = now.addingTimeInterval(-DriftRules.gap(fast: false) + 60)
        XCTAssertFalse(DriftRules.shouldDrift(photosSince: 10, lastDrift: last, now: now, fast: false, waiting: false), "too soon")
        let longAgo = now.addingTimeInterval(-DriftRules.gap(fast: false) - 60)
        XCTAssertFalse(DriftRules.shouldDrift(photosSince: DriftRules.photosBetween - 1, lastDrift: longAgo, now: now, fast: false, waiting: false))
        XCTAssertTrue(DriftRules.shouldDrift(photosSince: DriftRules.photosBetween, lastDrift: longAgo, now: now, fast: false, waiting: false))
        XCTAssertFalse(DriftRules.shouldDrift(photosSince: 50, lastDrift: longAgo, now: now, fast: false, waiting: true), "one unopened at a time")
    }

    func testDriftBringsSomeoneNotMetAndNeverAnEventFriend() {
        var generator = SystemRandomNumberGenerator()
        let owned = Set(Species.all.filter { !$0.isEvent }.dropFirst().map(\.id))
        let only = Species.all.first { !$0.isEvent }!
        for _ in 0..<20 {
            XCTAssertEqual(DriftRules.driftSpecies(owned: owned, pending: [], using: &generator)?.id, only.id)
        }
        XCTAssertNil(DriftRules.driftSpecies(owned: owned, pending: [only.id], using: &generator), "already on the way")
    }

    func testVisitBringsThatPlacesOwnFriendFirst() {
        var generator = SystemRandomNumberGenerator()
        let region = Regions.all.first { $0.name == "성북구" }!
        XCTAssertEqual(DriftRules.visitSpecies(region, owned: [], pending: [], using: &generator)?.id, region.friendID)
        let next = DriftRules.visitSpecies(region, owned: [region.friendID], pending: [], using: &generator)
        XCTAssertNotNil(next)
        XCTAssertNotEqual(next?.id, region.friendID)
        XCTAssertTrue(region.candidates.contains(next!.id))
        XCTAssertNil(DriftRules.visitSpecies(region, owned: Set(region.candidates), pending: [], using: &generator))
    }
}
