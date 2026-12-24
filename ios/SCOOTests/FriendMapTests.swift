import XCTest
@testable import SCOO

final class FriendMapTests: XCTestCase {
    /// What friends_nearby_v2 returns (columns and Postgres timestamp shapes as PostgREST sends them).
    private let json = """
    [
      {"user_id":"bbbbbbbb-0000-4000-8000-000000000002","nickname":"졸린 모리","hero":"mori","lat":37.557,"lng":126.923,
       "updated_at":"2026-12-20T11:39:21.559018+00:00","activity":"sitting","activity_since":"2026-12-20T11:27:21.5+00:00",
       "activity_manual":false},
      {"user_id":"aaaaaaaa-0000-4000-8000-000000000001","nickname":null,"hero":null,"lat":37.5,"lng":126.9,
       "updated_at":"2026-12-20T11:39:00+00:00","activity":null,"activity_since":null},
      {"user_id":"cccccccc-0000-4000-8000-000000000003","nickname":"가나","hero":null,"lat":37.5,"lng":126.9,
       "updated_at":"2026-12-20T11:39:00+00:00","activity":"teleporting","activity_since":"2026-12-20T11:39:00+00:00"},
      {"user_id":"dddddddd-0000-4000-8000-000000000004","nickname":"라마","hero":null,"lat":37.5,"lng":126.9,
       "updated_at":"2026-12-20T11:39:00+00:00","activity":"lying","activity_since":"2026-12-20T10:39:00+00:00",
       "activity_manual":true},
      {"user_id":"eeeeeeee-0000-4000-8000-000000000005","nickname":"마루","hero":null,"lat":37.5,"lng":126.9,
       "updated_at":"2026-12-20T11:39:00+00:00","activity":"exercising","activity_since":"2026-12-20T11:27:30+00:00",
       "activity_manual":false,"activity_detail":"swim"}
    ]
    """

    func testRowsBecomeFriends() throws {
        let rows = try SupabaseClient.decoder.decode([FriendMap.Row].self, from: Data(json.utf8))
        let friends = FriendMap.arrange(rows)
        XCTAssertEqual(friends.map(\.name), ["가나", "라마", "마루", "졸린 모리", "친구"])
        let sitting = try XCTUnwrap(friends.first { $0.name == "졸린 모리" })
        XCTAssertEqual(sitting.activity, .sitting)
        XCTAssertEqual(sitting.coordinate.latitude, 37.557, accuracy: 1e-9)
        let now = try XCTUnwrap(SupabaseClient.parseTimestamp("2026-12-20T11:39:30+00:00"))
        XCTAssertEqual(sitting.caption(now: now), "앉아 있어요 · 12분째")
        // Position only (주변 친구 보기), or a value this app version does not know: no state, still on the map.
        XCTAssertEqual(friends.first { $0.name == "친구" }?.caption(now: now), "이 근처에 있어요")
        XCTAssertNil(friends.first { $0.name == "가나" }?.activity)
        // Picked by hand on an iPhone without a watch: friends can tell.
        XCTAssertEqual(friends.first { $0.name == "라마" }?.caption(now: now), "누워 있어요 · 1시간째 · 직접")
        // A workout on the watch.
        XCTAssertEqual(friends.first { $0.name == "마루" }?.caption(now: now), "운동 중 · 수영 · 12분째")
    }

    func testMyOwnMoriOnMyMap() throws {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let hero = try XCTUnwrap(MoriHero(tag: "tori+sia"))
        func me(_ activity: FriendActivity?, manual: Bool, minutesAgo: Double?) -> FriendMap.Friend {
            .me(hero: hero, at: PhotoLocation(latitude: 37.5, longitude: 127), activity: activity, since: now.addingTimeInterval(-720),
                detail: nil, manual: manual, sentAt: minutesAgo.map { now.addingTimeInterval(-$0 * 60) }, now: now)
        }
        let sitting = me(.sitting, manual: true, minutesAgo: 90)
        XCTAssertEqual(sitting.name, "나")
        XCTAssertEqual(sitting.mori, hero, "카메라에 띄운 모리 그대로")
        XCTAssertEqual(sitting.caption(now: now), "앉아 있어요 · 12분째")
        XCTAssertNil(me(.sitting, manual: true, minutesAgo: 121).activity, "직접 고른 상태는 2시간까지")
        XCTAssertEqual(me(.walking, manual: false, minutesAgo: 29).activity, .walking)
        XCTAssertNil(me(.walking, manual: false, minutesAgo: 31).activity, "워치가 보낸 상태는 30분까지")
        XCTAssertEqual(me(nil, manual: false, minutesAgo: nil).caption(now: now), "여기 있어요")
    }

    func testMyPinStaysPutUntilIReallyMove() throws {
        XCTAssertFalse(DistrictLocator.hasMoved(40, accuracy: 65, previous: 65), "오차 안에서는 가만히")
        XCTAssertTrue(DistrictLocator.hasMoved(80, accuracy: 65, previous: 65))
        XCTAssertFalse(DistrictLocator.hasMoved(10, accuracy: 5, previous: 5))
        XCTAssertTrue(DistrictLocator.hasMoved(40, accuracy: 10, previous: 65), "훨씬 정확한 위치가 오면 바로잡아요")
        let hero = MoriHero.mori, place = PhotoLocation(latitude: 37.5, longitude: 127)
        func line(_ accuracy: Double) -> String {
            FriendMap.Friend.me(hero: hero, at: place, accuracy: accuracy, activity: nil, since: nil, detail: nil, manual: false, sentAt: nil)
                .caption(now: Date())
        }
        XCTAssertEqual(line(65), "여기 있어요")
        XCTAssertEqual(line(3_000), "이 근처에 있어요", "정확한 위치가 꺼져 있을 때")
    }

    func testSharingSpans() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try XCTUnwrap(TimeZone(identifier: "Asia/Seoul"))
        let now = try XCTUnwrap(SupabaseClient.parseTimestamp("2026-12-20T13:30:00+09:00"))
        XCTAssertEqual(ActivityShare.Span.hour.end(from: now, calendar: calendar), now.addingTimeInterval(3600))
        XCTAssertEqual(ActivityShare.Span.today.end(from: now, calendar: calendar), SupabaseClient.parseTimestamp("2026-12-21T00:00:00+09:00"))
        XCTAssertNil(ActivityShare.Span.untilOff.end(from: now, calendar: calendar))
    }
}
