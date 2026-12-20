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
        var late = WorkoutSummary(minutes: 30, kind: "달리기", swimMeters: 0)
        late.when = "어제"
        XCTAssertEqual(late.phrase, "어제 달리기 30분")
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        XCTAssertEqual(WorkoutSummary.when(now, now: now), "오늘")
        XCTAssertEqual(WorkoutSummary.when(now.addingTimeInterval(-86_400), now: now), "어제")
        XCTAssertEqual(WorkoutSummary.when(now.addingTimeInterval(-2 * 86_400), now: now), "그저께")
    }

    private var seoul: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Seoul")!
        return calendar
    }

    private func activity(calendar: Calendar) -> (DailyActivity, UserDefaults) {
        let name = "DailyActivityLate-\(UUID())"
        let defaults = UserDefaults(suiteName: name)!
        defaults.removePersistentDomain(forName: name)
        return (DailyActivity(defaults: defaults, calendar: calendar), defaults)
    }

    func testAWorkoutThatArrivesLateTheSameDayCountsOnce() {
        let (day, _) = activity(calendar: seoul)
        let noon = seoul.date(from: DateComponents(year: 2026, month: 12, day: 17, hour: 12))!
        // The first check: nothing yet. Then the watch's 30 minutes show up in Health.
        XCTAssertEqual(day.claimWorkout(minutes: 0, on: noon, now: noon), 0)
        XCTAssertEqual(day.claimWorkout(minutes: 30, on: noon, now: noon.addingTimeInterval(600)), 15)
        XCTAssertEqual(day.claimWorkout(minutes: 30, on: noon, now: noon.addingTimeInterval(900)), 0, "한 번만")
    }

    func testAWorkoutThatArrivesAfterMidnightCountsOnItsOwnDay() {
        let (day, _) = activity(calendar: seoul)
        let evening = seoul.date(from: DateComponents(year: 2026, month: 12, day: 17, hour: 23))!
        let afterMidnight = seoul.date(from: DateComponents(year: 2026, month: 12, day: 18, hour: 0, minute: 20))!
        // Yesterday already had 50 minutes rewarded (25 EXP); the late 20 minutes fill it up to its cap of 30.
        XCTAssertEqual(day.claimWorkout(minutes: 50, on: evening, now: evening), 25)
        XCTAssertEqual(day.claimWorkout(minutes: 70, on: evening, now: afterMidnight), 5, "어제 한도 안에서")
        XCTAssertEqual(day.claimWorkout(minutes: 70, on: evening, now: afterMidnight.addingTimeInterval(60)), 0, "한 번만")
        // Today is its own day.
        XCTAssertEqual(day.claimWorkout(minutes: 10, on: afterMidnight, now: afterMidnight), 5)
    }

    func testOldDaysAndDaysBeforeTheUpdateGiveNothing() {
        let (day, defaults) = activity(calendar: seoul)
        let now = seoul.date(from: DateComponents(year: 2026, month: 12, day: 17, hour: 9))!
        // The version before paid today's 20 minutes already.
        defaults.set("2026-12-17", forKey: "activityDay")
        defaults.set(2, forKey: "activityWorkout")
        XCTAssertEqual(day.claimWorkout(minutes: 30, on: now, now: now), 5, "이미 받은 2칸은 빼고")
        let yesterday = now.addingTimeInterval(-86_400)
        XCTAssertEqual(day.claimWorkout(minutes: 60, on: yesterday, now: now), 0, "업데이트 전 날짜는 예전 방식으로 받았어요")
        // Later on, a day more than three days back gives nothing either.
        let later = now.addingTimeInterval(4 * 86_400)
        XCTAssertEqual(day.claimWorkout(minutes: 60, on: now, now: later), 0)
        XCTAssertEqual(day.claimWorkout(minutes: 60, on: later.addingTimeInterval(-2 * 86_400), now: later), 30)
    }

    func testAWorkoutRewardThatWasNotSavedStaysOwed() {
        let (day, _) = activity(calendar: seoul)
        let noon = seoul.date(from: DateComponents(year: 2026, month: 12, day: 17, hour: 12))!
        XCTAssertEqual(day.workoutOwed(minutes: 30, on: noon, now: noon)?.exp, 15)
        // The baby's record could not be saved, so nothing was marked: the next check still owes the 15.
        XCTAssertEqual(day.workoutOwed(minutes: 30, on: noon, now: noon.addingTimeInterval(60))?.exp, 15)
        XCTAssertEqual(day.claimWorkout(minutes: 30, on: noon, now: noon.addingTimeInterval(120)), 15)
        XCTAssertEqual(day.claimWorkout(minutes: 30, on: noon, now: noon.addingTimeInterval(180)), 0, "한 번만")
    }

    func testTheRecordStartsOnAFirstDayWithoutWorkouts() {
        let (day, _) = activity(calendar: seoul)
        let evening = seoul.date(from: DateComponents(year: 2026, month: 12, day: 17, hour: 21))!
        let nextMorning = seoul.date(from: DateComponents(year: 2026, month: 12, day: 18, hour: 7))!
        // The first check found nothing; the watch's 30 minutes reach Health only after midnight.
        day.startWorkoutLedger(now: evening)
        XCTAssertEqual(day.claimWorkout(minutes: 30, on: evening, now: nextMorning), 15)
        XCTAssertEqual(day.claimWorkout(minutes: 30, on: evening, now: nextMorning.addingTimeInterval(60)), 0)
    }

    func testStartingTheRecordKeepsWhatTheOldVersionPaid() {
        let (day, defaults) = activity(calendar: seoul)
        let evening = seoul.date(from: DateComponents(year: 2026, month: 12, day: 17, hour: 21))!
        defaults.set("2026-12-17", forKey: "activityDay")
        defaults.set(2, forKey: "activityWorkout")
        day.startWorkoutLedger(now: evening)
        let nextMorning = evening.addingTimeInterval(10 * 3600)
        XCTAssertEqual(day.claimWorkout(minutes: 30, on: evening, now: nextMorning), 5, "이미 받은 2칸은 빼고")
    }

    func testOwedStepsAreNotMarkedUntilClaimed() {
        let day = activity()
        let now = Date()
        XCTAssertEqual(day.stepsOwed(2_500, now: now).exp, 10)
        XCTAssertEqual(day.stepsOwed(2_500, now: now).exp, 10)
        XCTAssertEqual(day.claimSteps(2_500, now: now), 10)
        XCTAssertEqual(day.claimSteps(2_500, now: now), 0)
    }

    func testABabyThatCouldNotBeSavedReportsIt() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let breeds = BreedStore(directory: folder)
        let baby = try breeds.hatch(a: "tori", b: "sia", moments: 0)
        breeds.failWrites = true
        XCTAssertFalse(breeds.absorb(15, id: baby.id, moments: 0))
        breeds.failWrites = false
        XCTAssertTrue(breeds.absorb(15, id: baby.id, moments: 0))
        XCTAssertEqual(breeds.breeds.first?.xp(moments: 0), 15, "정확히 한 번")
    }
}
