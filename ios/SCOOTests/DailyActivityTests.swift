import XCTest
@testable import SCOO

@MainActor
final class DailyActivityTests: XCTestCase {
    private func activity() -> DailyActivity {
        let name = "DailyActivityTests-\(UUID())"
        let defaults = UserDefaults(suiteName: name)!
        defaults.removePersistentDomain(forName: name)
        return DailyActivity(defaults: defaults)
    }

    func testStepsGiveFivePerThousandUpToThirty() {
        XCTAssertEqual(ActivityRules.units(steps: 999), 0)
        XCTAssertEqual(ActivityRules.units(steps: 4_200), 4)
        XCTAssertEqual(ActivityRules.units(steps: 20_000), ActivityRules.maxUnits)
        let day = activity()
        let morning = Date(timeIntervalSince1970: 1_800_000_000)
        XCTAssertEqual(day.claimSteps(2_500, now: morning), 10)
        XCTAssertEqual(day.claimSteps(2_900, now: morning), 0, "같은 1,000걸음은 두 번 안 쳐요")
        XCTAssertEqual(day.claimSteps(9_000, now: morning), 20, "하루 최대 6칸(30 EXP)")
        XCTAssertEqual(day.claimSteps(12_000, now: morning), 0)
        let tomorrow = morning.addingTimeInterval(86_400)
        XCTAssertEqual(day.claimSteps(1_000, now: tomorrow), 5, "다음 날은 처음부터")
    }

    func testTalkAndPetOnceADay() {
        let day = activity()
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        XCTAssertEqual(day.claimTalk(now: now), ActivityRules.talkEXP)
        XCTAssertEqual(day.claimTalk(now: now), 0)
        XCTAssertEqual(day.claimPet(now: now), ActivityRules.petEXP)
        XCTAssertEqual(day.claimPet(now: now), 0)
        XCTAssertEqual(day.claimTalk(now: now.addingTimeInterval(86_400)), ActivityRules.talkEXP)
    }

    func testWorkoutsGiveFivePerTenMinutesApartFromSteps() {
        XCTAssertEqual(ActivityRules.workoutUnits(minutes: 9), 0)
        XCTAssertEqual(ActivityRules.workoutUnits(minutes: 45), 4)
        XCTAssertEqual(ActivityRules.workoutUnits(minutes: 200), ActivityRules.maxWorkoutUnits)
        let day = activity()
        let morning = Date(timeIntervalSince1970: 1_800_000_000)
        XCTAssertEqual(day.claimSteps(9_000, now: morning), 30)
        XCTAssertEqual(day.claimWorkout(minutes: 25, now: morning), 10, "걸음 수 상한과 따로 세요")
        XCTAssertEqual(day.claimWorkout(minutes: 28, now: morning), 0)
        XCTAssertEqual(day.claimWorkout(minutes: 90, now: morning), 20, "하루 최대 30")
        XCTAssertEqual(day.claimWorkout(minutes: 10, now: morning.addingTimeInterval(86_400)), 5)
    }

    func testWorkoutPhrase() {
        XCTAssertEqual(WorkoutSummary(minutes: 40, kind: "수영", swimMeters: 800).phrase, "오늘 수영 800m")
        XCTAssertEqual(WorkoutSummary(minutes: 30, kind: "달리기", swimMeters: 0).phrase, "오늘 달리기 30분")
    }
}
