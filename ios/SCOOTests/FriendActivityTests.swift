import XCTest
@testable import SCOO

final class FriendActivityTests: XCTestCase {
    private let start = Date(timeIntervalSince1970: 1_800_000_000)

    func testRawValuesMatchTheServer() {
        // friend_presence.activity check constraint (20261220113044_friend_activity.sql, 20261221051731_exercising.sql)
        XCTAssertEqual(FriendActivity.allCases.map(\.rawValue),
                       ["lying", "sitting", "standing", "walking", "running", "cycling", "vehicle", "exercising", "unknown"])
        XCTAssertFalse(FriendActivity.recordable.contains(.unknown), "녹화 라벨에 '멈춤'은 없어요")
        XCTAssertFalse(FriendActivity.recordable.contains(.exercising), "운동 중은 워치 운동이 정해요")
        XCTAssertTrue(FriendActivity.pickable.contains(.exercising))
        // Workout names fit the server's activity_detail check (^[a-z]{1,20}$).
        for key in FriendActivity.exerciseNames.keys {
            XCTAssertNotNil(key.range(of: "^[a-z]{1,20}$", options: .regularExpression), key)
        }
    }

    func testCaptions() {
        XCTAssertEqual(FriendActivity.durationLabel(since: start, now: start.addingTimeInterval(30)), "방금")
        XCTAssertEqual(FriendActivity.durationLabel(since: start, now: start.addingTimeInterval(-90)), "방금", "시계가 어긋나도 방금")
        XCTAssertEqual(FriendActivity.durationLabel(since: start, now: start.addingTimeInterval(12 * 60 + 59)), "12분째")
        XCTAssertEqual(FriendActivity.durationLabel(since: start, now: start.addingTimeInterval(60 * 60)), "1시간째")
        XCTAssertEqual(FriendActivity.durationLabel(since: start, now: start.addingTimeInterval(65 * 60)), "1시간 5분째")
        XCTAssertEqual(FriendActivity.sitting.caption(since: start, now: start.addingTimeInterval(12 * 60)), "앉아 있어요 · 12분째")
        XCTAssertEqual(FriendActivity.exercising.caption(detail: "swim", since: start, now: start.addingTimeInterval(12 * 60)), "운동 중 · 수영 · 12분째")
        XCTAssertEqual(FriendActivity.exercising.caption(detail: "curling", since: nil, now: start), "운동 중", "모르는 운동은 이름 없이")
        XCTAssertEqual(FriendActivity.sitting.caption(detail: "swim", since: nil, now: start), "앉아 있어요", "운동 중일 때만 이름")
        XCTAssertEqual(FriendActivity.walking.caption(since: nil, now: start), "걷는 중")
    }

    private func samples(gravity: (Double, Double, Double), wobble: Double, count: Int = 50) -> [WristSample] {
        (0..<count).map { index in
            let sign = index.isMultiple(of: 2) ? 1.0 : -1.0
            return WristSample(time: Double(index) * 0.2, gravity: gravity, acceleration: (0.02 + sign * wobble, 0, 0))
        }
    }

    func testFeaturesReadTheArm() throws {
        let hanging = try XCTUnwrap(WristFeatures(samples(gravity: (0.98, 0.1, 0.1), wobble: 0.01)))
        XCTAssertGreaterThan(hanging.armTilt, 75)
        XCTAssertEqual(hanging.sway, 0.01, accuracy: 0.0001)
        XCTAssertGreaterThan(hanging.handDown, 0.95)
        // Hand raised (holding the phone up): just as steep, but up.
        let raised = try XCTUnwrap(WristFeatures(samples(gravity: (-0.98, 0.1, 0.1), wobble: 0.01)))
        XCTAssertEqual(raised.armTilt, hanging.armTilt, accuracy: 0.0001)
        XCTAssertLessThan(raised.handDown, -0.95)
        let flat = try XCTUnwrap(WristFeatures(samples(gravity: (0.05, 0, -1), wobble: 0)))
        XCTAssertLessThan(flat.armTilt, 5)
        XCTAssertEqual(flat.sway, 0, accuracy: 1e-9)
        XCTAssertNil(WristFeatures([]))
    }

    func testMovingComesFromTheCoprocessor() {
        var rules = PostureHeuristic()
        let flat = WristFeatures(armTilt: 10, sway: 0.05)
        XCTAssertEqual(rules.classify(flat, motion: MotionReading(kind: .walking, confidence: 2), now: 0).activity, .walking)
        XCTAssertEqual(rules.classify(flat, motion: MotionReading(kind: .automotive, confidence: 1), now: 0).activity, .vehicle)
        XCTAssertEqual(rules.classify(flat, motion: MotionReading(kind: .cycling, confidence: 1), now: 0).confidence, 0.7)
        // Not sure enough: falls back to the wrist.
        XCTAssertEqual(rules.classify(flat, motion: MotionReading(kind: .running, confidence: 0), now: 0).activity, .sitting)
    }

    func testPostures() {
        var rules = PostureHeuristic()
        XCTAssertEqual(rules.classify(WristFeatures(armTilt: 80, sway: 0.01), motion: nil, now: 0).activity, .standing)
        // Lying in bed looking at the phone: the forearm is steep but the hand is up. Not "standing".
        XCTAssertEqual(rules.classify(WristFeatures(armTilt: 80, sway: 0.01, handDown: false), motion: nil, now: 0).activity, .unknown)
        XCTAssertEqual(rules.classify(WristFeatures(armTilt: 40, sway: 0.01), motion: nil, now: 0).activity, .unknown, "애매하면 '가만히 있어요'")
        XCTAssertEqual(rules.classify(WristFeatures(armTilt: 10, sway: 0.02), motion: nil, now: 0).activity, .sitting)
        XCTAssertEqual(rules.classify(WristFeatures(armTilt: 10, sway: 0.01, count: 3), motion: nil, now: 0).activity, .unknown, "읽은 게 너무 적으면 모름")
        let standing = rules.classify(WristFeatures(armTilt: 90, sway: 0.01), motion: nil, now: 0).confidence
        XCTAssertLessThanOrEqual(standing, 0.8, "손목만으로는 서 있음을 0.8 넘게 확신하지 않아요")
    }

    func testLyingNeedsFiveStillMinutes() {
        var rules = PostureHeuristic()
        let still = WristFeatures(armTilt: 5, sway: 0.001, sideways: 0.9)
        XCTAssertEqual(rules.classify(still, motion: nil, now: 0).activity, .sitting)
        XCTAssertEqual(rules.classify(still, motion: nil, now: 299).activity, .sitting)
        let lying = rules.classify(still, motion: nil, now: 300)
        XCTAssertEqual(lying.activity, .lying)
        XCTAssertEqual(lying.confidence, 0.75, "옆으로 누우면 워치도 옆으로")
        // A movement starts the count again.
        XCTAssertEqual(rules.classify(WristFeatures(armTilt: 5, sway: 0.03), motion: nil, now: 301).activity, .sitting)
        XCTAssertEqual(rules.classify(still, motion: nil, now: 302).activity, .sitting)
        XCTAssertEqual(rules.classify(still, motion: nil, now: 601).activity, .sitting)
        XCTAssertEqual(rules.classify(still, motion: nil, now: 602).activity, .lying)
    }

    func testDebounceHoldsEightSeconds() {
        var debouncer = ActivityDebouncer()
        XCTAssertNil(debouncer.feed(.walking, confidence: 0.9, at: 0))
        XCTAssertNil(debouncer.feed(.walking, confidence: 0.9, at: 7.9))
        XCTAssertEqual(debouncer.feed(.walking, confidence: 0.9, at: 8), .init(activity: .walking, confidence: 0.9))
        XCTAssertNil(debouncer.feed(.walking, confidence: 0.9, at: 9), "같은 상태는 바로 다시 보내지 않아요")
        // A short stop does not count.
        XCTAssertNil(debouncer.feed(.standing, confidence: 0.6, at: 10))
        XCTAssertNil(debouncer.feed(.walking, confidence: 0.9, at: 14))
        XCTAssertNil(debouncer.feed(.standing, confidence: 0.6, at: 15))
        XCTAssertNil(debouncer.feed(.standing, confidence: 0.6, at: 22))
        XCTAssertEqual(debouncer.feed(.standing, confidence: 0.6, at: 23)?.activity, .standing)
        XCTAssertEqual(debouncer.confirmed, .standing)
    }

    func testSameStateIsSentAgainEveryFiveMinutes() {
        var debouncer = ActivityDebouncer()
        _ = debouncer.feed(.sitting, confidence: 0.6, at: 0)
        XCTAssertNotNil(debouncer.feed(.sitting, confidence: 0.6, at: 8))
        XCTAssertNil(debouncer.feed(.sitting, confidence: 0.6, at: 8 + 299))
        XCTAssertNotNil(debouncer.feed(.sitting, confidence: 0.6, at: 8 + 300))
        XCTAssertGreaterThanOrEqual(ActivityDebouncer.heartbeat, ActivityDebouncer.minimumGap)
        debouncer.reset()
        XCTAssertNil(debouncer.confirmed)
        XCTAssertNil(debouncer.feed(.sitting, confidence: 0.6, at: 400))
    }
}
