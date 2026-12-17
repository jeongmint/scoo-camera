import XCTest
@testable import SCOO

final class MovePaceTests: XCTestCase {
    private let start = Date(timeIntervalSince1970: 1_800_000_000)

    private func samples(_ points: [(TimeInterval, Double)]) -> [DistanceSample] {
        points.map { DistanceSample(date: start.addingTimeInterval($0.0), meters: $0.1) }
    }

    func testSpeedComesFromTheLastReadings() {
        // 3 m/s for a while.
        let run = samples([(0, 0), (10, 30), (20, 60), (30, 90)])
        XCTAssertEqual(MovePace.speed(run, now: start.addingTimeInterval(31))!, 3, accuracy: 0.001)
        // Too little to tell yet.
        XCTAssertNil(MovePace.speed(samples([(0, 0), (5, 15)]), now: start.addingTimeInterval(6)))
        XCTAssertNil(MovePace.speed([], now: start))
        // Nothing new for half a minute: stopped.
        XCTAssertEqual(MovePace.speed(run, now: start.addingTimeInterval(60)), 0)
        XCTAssertTrue(MovePace.isStopped(0))
        XCTAssertFalse(MovePace.isStopped(nil), "처음엔 멈춘 걸로 보지 않아요")
    }

    func testMoriKeepsUpWithYou() {
        XCTAssertEqual(MovePace.strideTempo(speed: 2.8, walking: false), 1, accuracy: 0.001)
        XCTAssertEqual(MovePace.strideTempo(speed: 1.3, walking: true), 1, accuracy: 0.001)
        XCTAssertEqual(MovePace.strideTempo(speed: 10, walking: false), 1.8, "아주 빨라도 1.8배까지")
        XCTAssertEqual(MovePace.strideTempo(speed: nil, walking: false), 1)
        XCTAssertEqual(MovePace.wheelTempo(speed: 20 / 3.6), 1, accuracy: 0.001)
        XCTAssertEqual(MovePace.wheelTempo(speed: 1), 0.3)
    }

    func testNumbersOnTheWatch() {
        XCTAssertEqual(MovePace.perKilometer(meters: 1_000, seconds: 332), "5:32")
        XCTAssertEqual(MovePace.perKilometer(meters: 20, seconds: 30), "--:--")
        XCTAssertEqual(MovePace.kilometersPerHour(meters: 5_000, seconds: 900), "20.0")
        XCTAssertEqual(MovePace.distance(850).value, "850")
        XCTAssertEqual(MovePace.distance(850).unit, "m")
        XCTAssertEqual(MovePace.distance(3_214).value, "3.21")
        XCTAssertEqual(MovePace.distance(3_214).unit, "km")
        XCTAssertTrue(MovePace.crossedKilometer(from: 990, to: 1_010))
        XCTAssertFalse(MovePace.crossedKilometer(from: 1_010, to: 1_990))
    }

    func testHeartSetsHowHardMoriGoesAndWhenItRests() {
        XCTAssertEqual(MovePace.heartTempo(bpm: 120), 1, accuracy: 0.001)
        XCTAssertEqual(MovePace.heartTempo(bpm: 60), 0.6)
        XCTAssertEqual(MovePace.heartTempo(bpm: nil), 1)
        func beats(_ points: [(TimeInterval, Int)]) -> [HeartSample] {
            points.map { HeartSample(date: start.addingTimeInterval($0.0), bpm: $0.1) }
        }
        // A set pushes it up to 140, then it drops to 125: resting.
        let set = beats([(0, 110), (20, 132), (40, 140), (60, 125)])
        XCTAssertTrue(MovePace.isCatchingBreath(set, now: start.addingTimeInterval(62)))
        // Still going.
        XCTAssertFalse(MovePace.isCatchingBreath(beats([(0, 110), (20, 132), (40, 140), (60, 138)]), now: start.addingTimeInterval(62)))
        // The peak was long ago, and nothing new for a while.
        XCTAssertFalse(MovePace.isCatchingBreath(set, now: start.addingTimeInterval(200)))
    }
}
