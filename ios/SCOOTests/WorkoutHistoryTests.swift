import XCTest
import HealthKit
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

    func testAfterglowLastsThreeHoursAndKeepsTheLatest() {
        let name = "WorkoutAfterglowTests-\(UUID())"
        let defaults = UserDefaults(suiteName: name)!
        defaults.removePersistentDomain(forName: name)
        let glow = WorkoutAfterglow(defaults: defaults)
        let end = Date(timeIntervalSince1970: 1_800_000_000)
        XCTAssertNil(glow.current(now: end))
        glow.record(end: end, activity: .swimming)
        let wet = WorkoutAfterglow.Glow(style: .water)
        XCTAssertEqual(glow.current(now: end.addingTimeInterval(60)), wet)
        XCTAssertEqual(glow.current(now: end.addingTimeInterval(2.9 * 3_600)), wet)
        XCTAssertNil(glow.current(now: end.addingTimeInterval(3.1 * 3_600)))
        // An older run does not replace the swim; a newer one does.
        glow.record(end: end.addingTimeInterval(-3_600), activity: .running)
        XCTAssertEqual(glow.current(now: end.addingTimeInterval(60)), wet)
        glow.record(end: end.addingTimeInterval(1_800), activity: .running)
        XCTAssertEqual(glow.current(now: end.addingTimeInterval(1_900)), WorkoutAfterglow.Glow(style: .stride))
        // A walk is in the same group, with its own line.
        glow.record(end: end.addingTimeInterval(2_000), activity: .walking)
        let walk = glow.current(now: end.addingTimeInterval(2_100))
        XCTAssertEqual(walk, WorkoutAfterglow.Glow(style: .stride, walking: true))
        XCTAssertEqual(walk.map(WorkoutAfterglow.line), "많이 걸었다~ 다리가 뿌듯해")
    }

    func testTheFirstVersionsAfterglowStillReads() {
        let name = "WorkoutAfterglowLegacy-\(UUID())"
        let defaults = UserDefaults(suiteName: name)!
        defaults.removePersistentDomain(forName: name)
        let end = Date(timeIntervalSince1970: 1_800_000_000)
        defaults.set(["end": end.timeIntervalSince1970, "kind": "wet"], forKey: "workoutAfterglow")
        XCTAssertEqual(WorkoutAfterglow(defaults: defaults).current(now: end)?.style, .water)
        defaults.set(["end": end.timeIntervalSince1970, "kind": "sweaty"], forKey: "workoutAfterglow")
        XCTAssertEqual(WorkoutAfterglow(defaults: defaults).current(now: end)?.style, .other)
    }

    func testEveryKindOfWorkoutFindsItsGroup() {
        XCTAssertEqual(WorkoutStyle(.swimming), .water)
        XCTAssertEqual(WorkoutStyle(.running), .stride)
        XCTAssertEqual(WorkoutStyle(.walking), .stride)
        XCTAssertEqual(WorkoutStyle(.hiking), .climb)
        XCTAssertEqual(WorkoutStyle(.stairClimbing), .climb)
        XCTAssertEqual(WorkoutStyle(.cycling), .wheel)
        XCTAssertEqual(WorkoutStyle(.traditionalStrengthTraining), .strength)
        XCTAssertEqual(WorkoutStyle(.highIntensityIntervalTraining), .strength)
        XCTAssertEqual(WorkoutStyle(.yoga), .flow)
        XCTAssertEqual(WorkoutStyle(.pilates), .flow)
        XCTAssertEqual(WorkoutStyle(.cardioDance), .dance)
        XCTAssertEqual(WorkoutStyle(.tennis), .rally)
        XCTAssertEqual(WorkoutStyle(.soccer), .rally)
        XCTAssertEqual(WorkoutStyle(.archery), .other)
        // Every group has its own line.
        XCTAssertEqual(Set(WorkoutStyle.allCases.map { WorkoutAfterglow.line(.init(style: $0)) }).count, WorkoutStyle.allCases.count)
    }
}
