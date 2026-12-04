import XCTest
@testable import SCOO

final class WorkoutHistoryTests: XCTestCase {
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Seoul")!
        calendar.firstWeekday = 1
        return calendar
    }

    func testMonthCellsStartOnTheRightWeekday() {
        // 2026-12-01 is a Tuesday: two blanks (일, 월) before it, then 31 days.
        let december = calendar.date(from: DateComponents(year: 2026, month: 12, day: 15))!
        let cells = WorkoutHistory.cells(for: december, calendar: calendar)
        XCTAssertEqual(cells.prefix(2).filter { $0 == nil }.count, 2)
        XCTAssertEqual(cells.compactMap { $0 }.count, 31)
        XCTAssertEqual(calendar.component(.day, from: cells[2]!), 1)
    }

    func testSummaryGroupsByKind() {
        let now = Date()
        func entry(_ kind: String, _ meters: Int, _ minutes: Int) -> WorkoutEntry {
            WorkoutEntry(id: UUID(), start: now, kind: kind, symbol: "", minutes: minutes, meters: meters, calories: 0)
        }
        let lines = WorkoutHistory.summary([entry("수영", 800, 40), entry("수영", 1_200, 50), entry("요가", 0, 30)])
        XCTAssertEqual(lines, ["수영 2번 · 2.0km", "요가 1번 · 30분"])
        XCTAssertEqual(entry("수영", 800, 40).detail, "800m · 40분")
    }

    func testGrowthLogAddsUpPerDayAndName() {
        let name = "WorkoutHistoryTests-\(UUID())"
        let defaults = UserDefaults(suiteName: name)!
        defaults.removePersistentDomain(forName: name)
        let log = WorkoutGrowthLog(defaults: defaults, calendar: calendar)
        let day = calendar.date(from: DateComponents(year: 2026, month: 12, day: 4, hour: 9))!
        log.record(name: "모리", exp: 10, on: day)
        log.record(name: "모리", exp: 5, on: day.addingTimeInterval(3_600))
        log.record(name: "쿠르", exp: 5, on: day)
        XCTAssertEqual(log.credits(on: day), [.init(name: "모리", exp: 15), .init(name: "쿠르", exp: 5)])
        XCTAssertEqual(log.credits(on: day.addingTimeInterval(86_400)), [])
    }
}
