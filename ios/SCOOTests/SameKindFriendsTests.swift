import XCTest
@testable import SCOO

@MainActor
final class SameKindFriendsTests: XCTestCase {
    private func twoLunas() throws -> (FriendStore, OwnedFriend, OwnedFriend) {
        let name = "SameKindFriendsTests-\(UUID())"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        defaults.removePersistentDomain(forName: name)
        let friends = FriendStore(defaults: defaults)
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        let first = friends.add(Species.find("luna")!, how: .sea, origin: nil, now: start)
        let second = friends.add(Species.find("luna")!, how: .adopted, origin: nil, now: start.addingTimeInterval(86_400))
        try friends.rename(first.id, to: "달님")
        try friends.rename(second.id, to: "별님")
        return (friends, first, second)
    }

    func testTheOneOnTheShutterIsTheOneThatGrows() throws {
        let (friends, first, second) = try twoLunas()
        let floating = try XCTUnwrap(Floater.resolve(Floater.tag(second), friends: friends.friends, babies: []))
        XCTAssertEqual(floating.friend?.id, second.id, "나중에 온 친구를 골랐으면 그 친구")
        XCTAssertEqual(floating.name, "별님")
        friends.gain(16, id: second.id)
        friends.share(FriendGrowth.share(of: 16), exceptID: second.id)
        XCTAssertEqual(friends.friends.first { $0.id == second.id }?.xp, 16)
        XCTAssertEqual(friends.friends.first { $0.id == second.id }?.photos, 1)
        XCTAssertEqual(friends.friends.first { $0.id == first.id }?.xp, 4, "같은 종류인 다른 친구는 함께 자라기 몫")
        XCTAssertEqual(friends.friends.first { $0.id == first.id }?.photos ?? 0, 0)
    }

    func testPhotosBelongToTheFriendTheyNameAndOlderOnesOnlyWhenCertain() throws {
        let (friends, first, second) = try twoLunas()
        func photo(_ tag: String, at date: Date) -> PhotoRecord {
            PhotoRecord(id: UUID(), date: date, filename: "x.jpg", filter: "Eternal", isFood: false, mode: .daily, experience: 12,
                        bonus: 0, classificationNote: "", friend: tag)
        }
        let newOne = photo(Floater.tag(second), at: second.since.addingTimeInterval(60))
        XCTAssertTrue(newOne.taken(with: second, among: friends.friends))
        XCTAssertFalse(newOne.taken(with: first, among: friends.friends), "다른 친구 상세에는 안 보여요")
        let beforeSecond = photo("luna", at: first.since.addingTimeInterval(60))
        XCTAssertTrue(beforeSecond.taken(with: first, among: friends.friends), "둘째가 오기 전 종류 기록은 첫째 것")
        XCTAssertFalse(beforeSecond.taken(with: second, among: friends.friends))
        let afterBoth = photo("luna", at: second.since.addingTimeInterval(60))
        XCTAssertFalse(afterBoth.taken(with: first, among: friends.friends), "둘 다 있을 때의 종류 기록은 확정할 수 없어요")
        XCTAssertFalse(afterBoth.taken(with: second, among: friends.friends))
    }
}
