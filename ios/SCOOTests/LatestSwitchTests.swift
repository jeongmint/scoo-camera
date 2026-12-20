import XCTest
@testable import SCOO

final class LatestSwitchTests: XCTestCase {
    private final class Calls: @unchecked Sendable {
        var made: [Bool] = []
    }

    func testALateOlderRequestIsSkipped() async throws {
        let calls = Calls()
        let audio = LatestSwitch { calls.made.append($0) }
        // start (1) → stop (2) → start again (3), but the stop's "off" arrives last.
        let first = try await audio.set(true, request: 1)
        let third = try await audio.set(true, request: 3)
        let second = try await audio.set(false, request: 2)
        XCTAssertTrue(first)
        XCTAssertTrue(third)
        XCTAssertFalse(second, "끈 요청이 늦게 와도 새 대화의 오디오를 끄지 않아요")
        XCTAssertEqual(calls.made, [true, true])
    }

    func testALateStartDoesNotComeBackAfterAStop() async throws {
        let calls = Calls()
        let audio = LatestSwitch { calls.made.append($0) }
        try await audio.set(false, request: 2)
        let late = try await audio.set(true, request: 1)
        XCTAssertFalse(late)
        XCTAssertEqual(calls.made, [false], "마지막 요청이 끄기면 꺼진 채로 남아요")
    }

    func testAFailedSwitchThrows() async {
        let audio = LatestSwitch { _ in throw SCOOError.message("마이크") }
        do {
            try await audio.set(true, request: 1)
            XCTFail("던져야 해요")
        } catch {}
    }
}
