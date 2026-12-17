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

    /// Steps walked today → EXP not given yet (0 when nothing new). `steps` is today's total.
    func claimSteps(_ steps: Int, now: Date = Date()) -> Int {
        roll(now)
        let reward = ActivityRules.stepReward(steps: steps, credited: defaults.integer(forKey: "activitySteps"))
        defaults.set(reward.units, forKey: "activitySteps")
        return reward.exp
    }

    /// Today's workout minutes → EXP not given yet. `minutes` is today's total.
    func claimWorkout(minutes: Int, now: Date = Date()) -> Int {
        roll(now)
        let reward = ActivityRules.workoutReward(minutes: minutes, credited: defaults.integer(forKey: "activityWorkout"))
        defaults.set(reward.units, forKey: "activityWorkout")
        return reward.exp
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

    /// Today's steps → EXP for the floating one (and the others' share), if anything new. Returns (steps, EXP).
    func creditSteps(garden: GardenStore, floating raw: String, now: Date = Date()) async -> (steps: Int, exp: Int)? {
        guard garden.snapshot.moments >= 3, let steps = await stepsToday(now: now) else { return nil }
        let exp = claimSteps(steps, now: now)
        guard exp > 0, garden.reward(exp, floating: raw) != nil else { return nil }
        return (steps, exp)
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

    /// Today's workouts → EXP for the floating one, if anything new.
    func creditWorkouts(garden: GardenStore, floating raw: String, now: Date = Date()) async -> (summary: WorkoutSummary, exp: Int)? {
        guard garden.snapshot.moments >= 3, let summary = await workoutsToday(now: now) else { return nil }
        // Wet or sweaty for a while after it (shown even when no EXP is left today).
        if let end = summary.lastEnd, let activity = summary.lastActivity {
            WorkoutAfterglow(defaults: defaults).record(end: end, activity: activity)
        }
        let exp = claimWorkout(minutes: summary.minutes, now: now)
        guard exp > 0, let grower = garden.reward(exp, floating: raw) else { return nil }
        // For the 모리랑 운동한 날 calendar.
        WorkoutGrowthLog(defaults: defaults, calendar: calendar).record(name: grower.name, exp: exp, on: now)
        return (summary, exp)
    }

    /// Today's workouts from Health (Apple Watch's 운동 app or any app that saves workouts).
    /// The first call shows Health's permission sheet. nil when off, unavailable or nothing today.
    func workoutsToday(now: Date = Date()) async -> WorkoutSummary? {
        guard workoutOn, HKHealthStore.isHealthDataAvailable() else { return nil }
        let types: Set<HKObjectType> = [HKObjectType.workoutType()]
        do { try await health.requestAuthorization(toShare: [], read: types) } catch { return nil }
        let start = calendar.startOfDay(for: now)
        let predicate = HKQuery.predicateForSamples(withStart: start, end: now)
        let workouts: [HKWorkout] = await withCheckedContinuation { continuation in
            let query = HKSampleQuery(sampleType: .workoutType(), predicate: predicate, limit: HKObjectQueryNoLimit,
                                      sortDescriptors: nil) { _, samples, _ in
                continuation.resume(returning: (samples as? [HKWorkout]) ?? [])
            }
            health.execute(query)
        }
        return WorkoutSummary(workouts)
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

    /// "오늘 수영 800m" / "오늘 달리기 30분"
    var phrase: String {
        if kind == "수영", swimMeters > 0 { return "오늘 수영 \(swimMeters.formatted())m" }
        return "오늘 \(kind) \(minutes)분"
    }
}
