import XCTest
@testable import SCOO

@MainActor
final class StarterAndSeasonTests: XCTestCase {
    private func store() throws -> (FriendStore, UserDefaults) {
        let name = "StarterAndSeasonTests-\(UUID())"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        defaults.removePersistentDomain(forName: name)
        return (FriendStore(defaults: defaults), defaults)
    }

    func testSendingTheFirstFriendAwayDoesNotStartTheFirstMeetingAgain() throws {
        let (friends, defaults) = try store()
        XCTAssertFalse(friends.hasMetStarter)
        friends.setStarter(Species.find("tori")!, origin: "서울 성북구")
        friends.add(Species.find("kuru")!, how: .adopted, origin: nil)
        let first = try XCTUnwrap(friends.starter)
        friends.remove(first.id)   // left in a bottle
        XCTAssertFalse(friends.hasStarter)
        XCTAssertTrue(friends.hasMetStarter, "첫 친구를 보내도 첫 만남은 다시 안 와요")
        XCTAssertEqual(FriendStore(defaults: defaults).hasMetStarter, true, "앱을 다시 켜도")
        XCTAssertEqual(friends.fallbackFloater?.id, "kuru", "남은 친구가 셔터에 떠요")
    }

    func testOlderInstallsWithAnAssignedFriendCountAsMet() throws {
        let (_, defaults) = try store()
        defaults.set("tori", forKey: "assignedCompanion")
        XCTAssertTrue(FriendStore(defaults: defaults).hasMetStarter)
    }

    func testEachSeasonsFriendComesOnce() throws {
        let (friends, _) = try store()
        var winter = DateComponents(); winter.year = 2026; winter.month = 12; winter.day = 20
        var spring = DateComponents(); spring.year = 2027; spring.month = 4; spring.day = 2
        let calendar = Calendar.current
        let winterDay = try XCTUnwrap(calendar.date(from: winter)), springDay = try XCTUnwrap(calendar.date(from: spring))
        XCTAssertEqual(friends.addSeasonFriends(at: winterDay).map(\.id), Species.openEvents(at: winterDay))
        XCTAssertTrue(friends.addSeasonFriends(at: winterDay).isEmpty, "같은 계절엔 한 번만")
        let springCame = friends.addSeasonFriends(at: springDay)
        XCTAssertEqual(springCame.map(\.id), Species.openEvents(at: springDay), "봄이 오면 봄 친구가")
        XCTAssertTrue(friends.addSeasonFriends(at: springDay).isEmpty)
        XCTAssertEqual(friends.friends.filter { $0.how == .event }.count, 2)
    }
}
