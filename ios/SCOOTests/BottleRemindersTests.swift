import XCTest
@testable import SCOO

final class BottleRemindersTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    private func bottle(_ direction: Bottle.Direction, arrives offset: TimeInterval, news: Bool = false, opened: Bool = false) -> Bottle {
        Bottle(id: UUID(), direction: direction, parentA: "nyamo", parentB: "mori", origin: "마포구",
               sentAt: now.addingTimeInterval(-3600), arrivesAt: now.addingTimeInterval(offset), wantsNews: news, opened: opened)
    }

    func testIncomingBottleRingsWhenItArrives() {
        let incoming = bottle(.incoming, arrives: 600)
        let plan = BottleReminders.plan([incoming], now: now, fast: false)
        XCTAssertEqual(plan.count, 1)
        XCTAssertEqual(plan[0].date, incoming.arrivesAt)
        XCTAssertEqual(plan[0].title, "유리병이 도착했어요")
        XCTAssertTrue(plan[0].body.contains("마포구"))
    }

    func testArrivedOrOpenedBottlesStayQuiet() {
        let arrived = bottle(.incoming, arrives: -10)
        let opened = bottle(.incoming, arrives: 600, opened: true)
        XCTAssertTrue(BottleReminders.plan([arrived, opened], now: now, fast: false).isEmpty)
    }

    func testEveryFutureLetterOfASentBabyIsScheduledInOrder() {
        let sent = bottle(.outgoing, arrives: 600, news: true)
        let plan = BottleReminders.plan([sent], now: now, fast: false)
        XCTAssertEqual(plan.count, BottleRules.maxLetters)
        XCTAssertEqual(plan.map(\.date), (0..<BottleRules.maxLetters).map { BottleRules.letterDate(sent, index: $0, fast: false) })
        XCTAssertTrue(plan[0].title.contains(sent.title))
        XCTAssertEqual(Set(plan.map(\.id)).count, plan.count, "ids must be unique so rescheduling replaces")
    }

    func testLettersAlreadyReadAreNotScheduledAgain() {
        // arrived four days ago: the first two letters (6 h, 3 d 6 h) are past
        let sent = bottle(.outgoing, arrives: -4 * 24 * 3600, news: true)
        XCTAssertEqual(BottleReminders.plan([sent], now: now, fast: false).count, BottleRules.maxLetters - 2)
        XCTAssertTrue(BottleReminders.plan([bottle(.outgoing, arrives: 600)], now: now, fast: false).isEmpty, "no news asked")
    }

    func testPlanStaysUnderTheSystemLimit() {
        let many = (0..<20).map { _ in bottle(.outgoing, arrives: 600, news: true) }
        XCTAssertEqual(BottleReminders.plan(many, now: now, fast: false).count, BottleReminders.limit)
    }

    func testLettersReadInTheAppMatchTheSchedule() {
        let sent = bottle(.outgoing, arrives: -4 * 24 * 3600, news: true)
        XCTAssertEqual(BottleRules.letters(for: [sent], now: now, fast: false).count, 2)
    }

    func testAWaitingBottleRingsWhenTheSeaAnswers() {
        let waiting = Bottle(id: UUID(), direction: .outgoing, parentA: "mori", parentB: "mori", origin: "서울 마포구",
                             sentAt: now.addingTimeInterval(-3600), arrivesAt: .distantFuture, wantsNews: true)
        let plan = BottleReminders.plan([waiting], now: now, fast: false)
        XCTAssertEqual(plan.count, 1, "편지는 아직, 바다의 답만")
        XCTAssertEqual(plan[0].date, waiting.sentAt.addingTimeInterval(BottleRules.travelTime(fast: false)))
        var settled = waiting
        settled.settled = true
        XCTAssertTrue(BottleReminders.plan([settled], now: now, fast: false).isEmpty)
    }

    func testWithRealPeopleOnlyTheFirstLetterIsAnnouncedAhead() {
        let sent = bottle(.outgoing, arrives: 600, news: true)
        let plan = BottleReminders.plan([sent], now: now, fast: false, real: true)
        XCTAssertEqual(plan.map(\.date), [BottleRules.letterDate(sent, index: 0, fast: false)])
    }

    func testWidgetCountsBottlesReadyNowAndLater() {
        let arrived = bottle(.incoming, arrives: -60)
        let opened = bottle(.incoming, arrives: -60, opened: true)
        let coming = bottle(.incoming, arrives: 600)
        let answered = Bottle(id: UUID(), direction: .outgoing, parentA: "mori", parentB: "mori", origin: "서울 마포구",
                              sentAt: now.addingTimeInterval(-2 * 86_400), arrivesAt: .distantFuture, wantsNews: false)
        var settled = answered
        settled.settled = true
        let state = BottleReminders.readiness([arrived, opened, coming, answered, settled], now: now, fast: false)
        XCTAssertEqual(state.ready, 2, "도착한 병 하나, 바다의 답이 온 병 하나")
        XCTAssertEqual(state.upcoming, [coming.arrivesAt])
    }

    func testWidgetTurnsToArrivedOnTimeWithoutTheApp() {
        var snapshot = WidgetSnapshot.placeholder
        snapshot.bottlesReady = 1
        snapshot.bottleTimes = [now.addingTimeInterval(600)]
        XCTAssertEqual(snapshot.bottles(at: now), 1)
        XCTAssertEqual(snapshot.bottles(at: now.addingTimeInterval(601)), 2)
        XCTAssertEqual(WidgetSnapshot.placeholder.bottles(at: now), 0)
    }

    func testWidgetBabyLineFollowsTheGrowthRules() {
        var baby = WidgetSnapshot.Baby(title: "토리 × 시아", photosLeft: 3, adult: false)
        XCTAssertEqual(baby.line, "아기 · 사진 3장 더", "예전 위젯 기록")
        baby.level = 2; baby.stage = "아기"; baby.toNextStage = 55
        XCTAssertEqual(baby.line, "LV.2 아기 · 성장기까지 55 EXP")
        baby.adult = true
        XCTAssertEqual(baby.line, "만개했어요")
    }
}
