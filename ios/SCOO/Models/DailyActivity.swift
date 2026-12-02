import Foundation
import CoreMotion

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
}
