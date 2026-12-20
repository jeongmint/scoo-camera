import Foundation
import CoreMotion
import HealthKit

/// Growing without a photo, a little each day: walking together, talking, petting. Photos stay the main way;
/// these are capped so a day of them is worth about three photos.
enum ActivityRules {
    static let stepsPerUnit = 1_000
    static let expPerUnit = 5
    /// 6,000 steps (+30 EXP) a day at most.
    static let maxUnits = 6
    /// The first talk of the day.
    static let talkEXP = 10
    /// The first pat of the day (the friend's page).
    static let petEXP = 5

    static func units(steps: Int) -> Int { min(maxUnits, max(0, steps) / stepsPerUnit) }

    /// Workouts (수영·달리기·자전거…) from Health: every 10 minutes +5, up to +30 a day, apart from steps.
    static let workoutMinutesPerUnit = 10
    static let maxWorkoutUnits = 6

    static func workoutUnits(minutes: Int) -> Int { min(maxWorkoutUnits, max(0, minutes) / workoutMinutesPerUnit) }

    /// A watch workout can reach the iPhone's Health late, even after midnight: today and the two days before still
    /// count, each under its own day's cap.
    static let workoutLookbackDays = 3

    /// EXP for today's workout minutes not yet rewarded.
    static func workoutReward(minutes: Int, credited: Int) -> (exp: Int, units: Int) {
        let units = workoutUnits(minutes: minutes)
        return (max(0, units - credited) * expPerUnit, max(units, credited))
    }

    /// EXP for steps walked today not yet rewarded: the new 1,000-step units since `credited`.
    static func stepReward(steps: Int, credited: Int) -> (exp: Int, units: Int) {
        let units = units(steps: steps)
        return (max(0, units - credited) * expPerUnit, max(units, credited))
    }
}

/// What was already rewarded today (kept per day on this iPhone).
@MainActor
final class DailyActivity {
    static let shared = DailyActivity()
    private let defaults: UserDefaults
    private let calendar: Calendar
    private let pedometer = CMPedometer()

    init(defaults: UserDefaults = .standard, calendar: Calendar = .current) {
        self.defaults = defaults
        self.calendar = calendar
    }

    private func dayKey(_ date: Date) -> String {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        return "\(parts.year ?? 0)-\(parts.month ?? 0)-\(parts.day ?? 0)"
    }

    /// Starts a new day's record when the day changed.
    private func roll(_ now: Date) {
        let today = dayKey(now)
        guard defaults.string(forKey: "activityDay") != today else { return }
        defaults.set(today, forKey: "activityDay")
        defaults.set(0, forKey: "activitySteps")
        defaults.set(0, forKey: "activityWorkout")
        defaults.set(false, forKey: "activityTalk")
        defaults.set(false, forKey: "activityPet")
    }

    // Owed EXP is marked as given only once the floating one got it: when its record cannot be saved, the EXP
    // stays owed and the next check gives it, once.

    /// Steps walked today → EXP not given yet, and the units it brings today to. Marks nothing.
    func stepsOwed(_ steps: Int, now: Date = Date()) -> (exp: Int, units: Int) {
        roll(now)
        return ActivityRules.stepReward(steps: steps, credited: defaults.integer(forKey: "activitySteps"))
    }

    private func markSteps(_ units: Int, now: Date) {
        roll(now)
        defaults.set(max(units, defaults.integer(forKey: "activitySteps")), forKey: "activitySteps")
    }

    /// Steps walked today → EXP not given yet (0 when nothing new), marked as given. `steps` is today's total.
    func claimSteps(_ steps: Int, now: Date = Date()) -> Int {
        let owed = stepsOwed(steps, now: now)
        markSteps(owed.units, now: now)
        return owed.exp
    }

    /// What each recent day's workouts were already rewarded (units per day), from `workoutLedgerSince` on.
    private static let workoutLedgerKey = "activityWorkoutDays"
    private static let workoutLedgerSinceKey = "activityWorkoutSince"

    private var workoutLedger: [String: Int] { defaults.dictionary(forKey: Self.workoutLedgerKey) as? [String: Int] ?? [:] }

    /// The oldest day (yyyy-MM-dd) whose workouts still count.
    private func oldestWorkoutDay(now: Date) -> String {
        let firstDay = calendar.date(byAdding: .day, value: 1 - ActivityRules.workoutLookbackDays, to: calendar.startOfDay(for: now)) ?? now
        return WorkoutGrowthLog.dayKey(firstDay, calendar: calendar)
    }

    /// Starts the per-day workout record the first time workouts can be rewarded, even on a day with none yet, so
    /// a workout that reaches Health only after midnight still counts on its own day.
    func startWorkoutLedger(now: Date = Date()) {
        guard defaults.string(forKey: Self.workoutLedgerSinceKey) == nil else { return }
        roll(now)
        let today = WorkoutGrowthLog.dayKey(now, calendar: calendar)
        // The version before kept only today's count: carry it over, and leave earlier days as they were paid.
        var ledger = workoutLedger
        ledger[today] = max(ledger[today] ?? 0, defaults.integer(forKey: "activityWorkout"))
        defaults.set(ledger, forKey: Self.workoutLedgerKey)
        defaults.set(today, forKey: Self.workoutLedgerSinceKey)
    }

    /// What a day's workouts still owe: the day (yyyy-MM-dd), the units it comes to, and the EXP. Marks nothing.
    struct WorkoutOwed: Equatable {
        let day: String
        let units: Int
        let exp: Int
    }

    /// A day's workout minutes → what is not given yet for that day. `minutes` is that day's total; `day` defaults
    /// to today. Days older than `ActivityRules.workoutLookbackDays`, or before the record began, owe nothing (nil).
    func workoutOwed(minutes: Int, on day: Date? = nil, now: Date = Date()) -> WorkoutOwed? {
        roll(now)
        startWorkoutLedger(now: now)
        let today = WorkoutGrowthLog.dayKey(now, calendar: calendar)
        let since = defaults.string(forKey: Self.workoutLedgerSinceKey) ?? today
        let key = WorkoutGrowthLog.dayKey(day ?? now, calendar: calendar)
        // The keys are yyyy-MM-dd, so they compare as dates.
        guard key >= since, key >= oldestWorkoutDay(now: now), key <= today else { return nil }
        let reward = ActivityRules.workoutReward(minutes: minutes, credited: workoutLedger[key] ?? 0)
        return WorkoutOwed(day: key, units: reward.units, exp: reward.exp)
    }

    private func markWorkout(_ owed: WorkoutOwed, now: Date) {
        var ledger = workoutLedger
        ledger[owed.day] = max(ledger[owed.day] ?? 0, owed.units)
        let oldest = oldestWorkoutDay(now: now)
        defaults.set(ledger.filter { $0.key >= oldest }, forKey: Self.workoutLedgerKey)
    }

    /// A day's workout minutes → EXP not given yet for that day, marked as given (see `workoutOwed`).
    func claimWorkout(minutes: Int, on day: Date? = nil, now: Date = Date()) -> Int {
        guard let owed = workoutOwed(minutes: minutes, on: day, now: now) else { return 0 }
        markWorkout(owed, now: now)
        return owed.exp
    }

    /// The first talk today: `ActivityRules.talkEXP`, then 0.
    func claimTalk(now: Date = Date()) -> Int { claimOnce("activityTalk", exp: ActivityRules.talkEXP, now: now) }

    /// The first pat today: `ActivityRules.petEXP`, then 0.
    func claimPet(now: Date = Date()) -> Int { claimOnce("activityPet", exp: ActivityRules.petEXP, now: now) }

    private func claimOnce(_ key: String, exp: Int, now: Date) -> Int {
        roll(now)
        guard !defaults.bool(forKey: key) else { return 0 }
        defaults.set(true, forKey: key)
        return exp
    }

    /// The first talk today → EXP for the floating one. Returns the EXP given (0 when already given or not saved).
    func giveTalk(garden: GardenStore, floating raw: String, now: Date = Date()) -> Int {
        giveOnce("activityTalk", exp: ActivityRules.talkEXP, garden: garden, floating: raw, now: now)
    }

    /// The first pat today → EXP for the floating one. Returns the EXP given (0 when already given or not saved).
    func givePet(garden: GardenStore, floating raw: String, now: Date = Date()) -> Int {
        giveOnce("activityPet", exp: ActivityRules.petEXP, garden: garden, floating: raw, now: now)
    }

    private func giveOnce(_ key: String, exp: Int, garden: GardenStore, floating raw: String, now: Date) -> Int {
        roll(now)
        guard !defaults.bool(forKey: key), garden.reward(exp, floating: raw) != nil else { return 0 }
        defaults.set(true, forKey: key)
        return exp
    }

    /// Today's steps → EXP for the floating one (and the others' share), if anything new. Returns (steps, EXP).
    func creditSteps(garden: GardenStore, floating raw: String, now: Date = Date()) async -> (steps: Int, exp: Int)? {
        guard garden.snapshot.moments >= 3, let steps = await stepsToday(now: now), walkingOn else { return nil }
        let owed = stepsOwed(steps, now: now)
        guard owed.exp > 0, garden.reward(owed.exp, floating: raw) != nil else { return nil }
        markSteps(owed.units, now: now)
        return (steps, owed.exp)
    }

    /// Settings → '걸어서 자라기'. On by default; nothing is read before the user took a few photos.
    var walkingOn: Bool { defaults.object(forKey: "stepGrowth") as? Bool ?? true }

    /// Today's steps from the iPhone's motion chip (no Health app). nil when off, unavailable or not allowed.
    /// The first call shows the system's 동작 및 피트니스 permission.
    func stepsToday(now: Date = Date()) async -> Int? {
        guard walkingOn, CMPedometer.isStepCountingAvailable() else { return nil }
        let status = CMPedometer.authorizationStatus()
        guard status != .denied, status != .restricted else { return nil }
        let start = calendar.startOfDay(for: now)
        return await withCheckedContinuation { continuation in
            pedometer.queryPedometerData(from: start, to: now) { data, _ in
                continuation.resume(returning: data?.numberOfSteps.intValue)
            }
        }
    }

    // MARK: Workouts (운동하며 자라기, Health)

    private let health = HKHealthStore()

    /// Settings → '운동하며 자라기'. On by default; nothing is read before a few photos.
    var workoutOn: Bool { defaults.object(forKey: "workoutGrowth") as? Bool ?? true }

    /// Recent workouts → EXP for the floating one, if anything new. Each day is counted under its own cap, so a
    /// workout that reached Health late (after the last check, or after midnight) still counts, once.
    /// The summary is the latest day that gave EXP ("어제 수영 800m" when only yesterday's was new).
    func creditWorkouts(garden: GardenStore, floating raw: String, now: Date = Date()) async -> (summary: WorkoutSummary, exp: Int)? {
        guard garden.snapshot.moments >= 3, workoutOn, let workouts = await recentWorkouts(now: now) else { return nil }
        // Turned off, or the camera stopped watching, while Health was being read: give nothing.
        guard workoutOn, !Task.isCancelled else { return nil }
        startWorkoutLedger(now: now)
        guard !workouts.isEmpty else { return nil }
        // Wet or sweaty for a while after it (shown even when no EXP is left today).
        if let latest = workouts.max(by: { $0.endDate < $1.endDate }) {
            WorkoutAfterglow(defaults: defaults).record(end: latest.endDate, activity: latest.workoutActivityType)
        }
        let days = Dictionary(grouping: workouts) { calendar.startOfDay(for: $0.startDate) }
        var total = 0
        var shown: WorkoutSummary?
        for (day, list) in days.sorted(by: { $0.key < $1.key }) {
            guard var summary = WorkoutSummary(list),
                  let owed = workoutOwed(minutes: summary.minutes, on: day, now: now), owed.exp > 0 else { continue }
            // Marked as given only after the floating one got it (a failed save is given again next time).
            guard let grower = garden.reward(owed.exp, floating: raw) else { continue }
            markWorkout(owed, now: now)
            let exp = owed.exp
            // For the 모리랑 운동한 날 calendar, on the day of the workout.
            WorkoutGrowthLog(defaults: defaults, calendar: calendar).record(id: grower.tag, name: grower.name, exp: exp, on: day)
            summary.when = WorkoutSummary.when(day, now: now, calendar: calendar)
            total += exp
            shown = summary
        }
        guard total > 0, let shown else { return nil }
        return (shown, total)
    }

    /// Calls back whenever Health's workouts change (a watch workout reaches the iPhone a while after it ends),
    /// for as long as the stream is read.
    func workoutUpdates() -> AsyncStream<Void> {
        AsyncStream { continuation in
            guard self.workoutOn, HKHealthStore.isHealthDataAvailable() else {
                continuation.finish()
                return
            }
            let query = HKObserverQuery(sampleType: .workoutType(), predicate: nil) { _, completion, error in
                if error == nil { continuation.yield() }
                completion()
            }
            let store = self.health
            continuation.onTermination = { _ in store.stop(query) }
            store.execute(query)
        }
    }

    /// Today's and the last few days' workouts from Health (Apple Watch's 운동 app or any app that saves workouts).
    /// The first call shows Health's permission sheet. nil when off or unavailable, empty when there are none.
    func recentWorkouts(now: Date = Date()) async -> [HKWorkout]? {
        guard workoutOn, HKHealthStore.isHealthDataAvailable() else { return nil }
        let types: Set<HKObjectType> = [HKObjectType.workoutType()]
        do { try await health.requestAuthorization(toShare: [], read: types) } catch { return nil }
        let today = calendar.startOfDay(for: now)
        let start = calendar.date(byAdding: .day, value: 1 - ActivityRules.workoutLookbackDays, to: today) ?? today
        let predicate = HKQuery.predicateForSamples(withStart: start, end: now)
        let workouts: [HKWorkout] = await withCheckedContinuation { continuation in
            let query = HKSampleQuery(sampleType: .workoutType(), predicate: predicate, limit: HKObjectQueryNoLimit,
                                      sortDescriptors: nil) { _, samples, _ in
                continuation.resume(returning: (samples as? [HKWorkout]) ?? [])
            }
            health.execute(query)
        }
        return workouts
    }
}

/// What today's workouts add up to, for the EXP and the line the friend says.
struct WorkoutSummary: Equatable {
    var minutes: Int
    /// The longest kind today, e.g. 수영.
    var kind: String
    /// Meters swum today (0 without a swim).
    var swimMeters: Int
    /// When the latest workout ended and what it was (Mori shows it for a while after, see `WorkoutAfterglow`).
    var lastEnd: Date?
    var lastActivity: HKWorkoutActivityType?
    /// Which day it was: 오늘, or 어제 / 그저께 for a workout that reached Health late.
    var when = "오늘"

    init(minutes: Int, kind: String, swimMeters: Int, lastEnd: Date? = nil, lastActivity: HKWorkoutActivityType? = nil) {
        self.minutes = minutes; self.kind = kind; self.swimMeters = swimMeters
        self.lastEnd = lastEnd; self.lastActivity = lastActivity
    }

    init?(_ workouts: [HKWorkout]) {
        guard !workouts.isEmpty else { return nil }
        minutes = Int(workouts.reduce(0) { $0 + $1.duration } / 60)
        let longest = workouts.max { $0.duration < $1.duration }!
        kind = WorkoutSummary.name(longest.workoutActivityType)
        let latest = workouts.max { $0.endDate < $1.endDate }!
        lastEnd = latest.endDate
        lastActivity = latest.workoutActivityType
        let swimType = HKQuantityType(.distanceSwimming)
        swimMeters = Int(workouts.filter { $0.workoutActivityType == .swimming }.reduce(0.0) {
            $0 + ($1.statistics(for: swimType)?.sumQuantity()?.doubleValue(for: .meter()) ?? 0)
        })
    }

    static func name(_ type: HKWorkoutActivityType) -> String {
        switch type {
        case .swimming: "수영"
        case .running: "달리기"
        case .walking: "걷기"
        case .hiking: "등산"
        case .cycling: "자전거"
        case .yoga: "요가"
        case .pilates: "필라테스"
        case .traditionalStrengthTraining, .functionalStrengthTraining: "근력 운동"
        case .dance, .cardioDance, .socialDance: "춤"
        case .tennis: "테니스"
        case .badminton: "배드민턴"
        case .climbing: "클라이밍"
        default: "운동"
        }
    }

    /// "오늘 수영 800m" / "어제 달리기 30분"
    var phrase: String {
        if kind == "수영", swimMeters > 0 { return "\(when) 수영 \(swimMeters.formatted())m" }
        return "\(when) \(kind) \(minutes)분"
    }

    static func when(_ day: Date, now: Date, calendar: Calendar = .current) -> String {
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: day), to: calendar.startOfDay(for: now)).day ?? 0
        switch days {
        case ...0: return "오늘"
        case 1: return "어제"
        case 2: return "그저께"
        default: return "\(days)일 전"
        }
    }
}
