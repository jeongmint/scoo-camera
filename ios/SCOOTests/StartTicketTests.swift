import XCTest
@testable import SCOO

final class StartTicketTests: XCTestCase {
    /// The watch: the first session fails while its recording is getting ready, a second one starts, and then the
    /// first start's wait ends (well or badly). Only the second may change the workout or the screen.
    func testAnOlderStartThatEndsLateIsNoLongerCurrent() {
        var tickets = StartTicket()
        let first = tickets.begin()
        XCTAssertTrue(tickets.isCurrent(first))
        tickets.cancel()            // the first session's failure arrives
        XCTAssertFalse(tickets.isCurrent(first), "실패 뒤 첫 시작은 끝난 것")
        let second = tickets.begin()
        XCTAssertFalse(tickets.isCurrent(first), "늦게 끝난 첫 시작은 두 번째를 건드리지 않아요")
        XCTAssertTrue(tickets.isCurrent(second))
    }

    func testAFailureWithNoNewStartStillEndsTheWaitingOne() {
        var tickets = StartTicket()
        let first = tickets.begin()
        tickets.cancel()
        XCTAssertFalse(tickets.isCurrent(first), "세션 없이 운동 화면으로 들어가지 않아요")
    }
}
