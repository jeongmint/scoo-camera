import Foundation
import HealthKit

/// One workout from Health, for the 모리랑 운동한 날 calendar.
struct WorkoutEntry: Identifiable, Equatable {
    let id: UUID
    let start: Date
    let kind: String
    let symbol: String
    let minutes: Int
    /// Distance swum, run, walked or ridden (0 when it has none).
    let meters: Int
    let calories: Int

    /// "800m · 40분" or "30분".
    var detail: String {
        let time = "\(minutes)분"
        guard meters > 0 else { return time }
        let distance = meters >= 1_000 ? String(format: "%.1fkm", Double(meters) / 1_000) : "\(meters.formatted())m"
        return "\(distance) · \(time)"
    }
}

/// Workouts read from Health a month at a time (nothing is copied into the app), and who got EXP for them.
enum WorkoutHistory {
    private static let store = HKHealthStore()

    /// The SF Symbol for a kind of workout.
    static func symbol(_ type: HKWorkoutActivityType) -> String {
        switch type {
        case .swimming: "figure.pool.swim"
        case .running: "figure.run"
        case .walking: "figure.walk"
        case .hiking: "figure.hiking"
        case .cycling: "figure.outdoor.cycle"
        case .yoga: "figure.yoga"
        case .pilates: "figure.pilates"
        case .traditionalStrengthTraining, .functionalStrengthTraining: "dumbbell.fill"
        case .dance, .cardioDance, .socialDance: "figure.dance"
        case .tennis: "figure.tennis"
        case .badminton: "figure.badminton"
        case .climbing: "figure.climbing"
        default: "figure.mixed.cardio"
        }
    }

    /// Every workout in the month containing `date`, oldest first. Empty when Health is not available or allowed.
    static func month(containing date: Date, calendar: Calendar = .current) async -> [WorkoutEntry] {
        guard HKHealthStore.isHealthDataAvailable(),
              let range = calendar.dateInterval(of: .month, for: date) else { return [] }
        let distances: [HKQuantityTypeIdentifier] = [.distanceSwimming, .distanceWalkingRunning, .distanceCycling]
        let types: [HKObjectType] = [HKObjectType.workoutType(), HKQuantityType(.activeEnergyBurned)]
            + distances.map { HKQuantityType($0) as HKObjectType }
        let read = Set(types)
        do { try await store.requestAuthorization(toShare: [], read: read) } catch { return [] }
        let predicate = HKQuery.predicateForSamples(withStart: range.start, end: range.end)
        let workouts: [HKWorkout] = await withCheckedContinuation { continuation in
            let query = HKSampleQuery(sampleType: .workoutType(), predicate: predicate, limit: HKObjectQueryNoLimit,
                                      sortDescriptors: [NSSortDescriptor(key: HKSampleSortIdentifierStartDate, ascending: true)]) { _, samples, _ in
                continuation.resume(returning: (samples as? [HKWorkout]) ?? [])
            }
            store.execute(query)
        }
        return workouts.map { workout in
            let meters = distances.lazy
                .compactMap { workout.statistics(for: HKQuantityType($0))?.sumQuantity()?.doubleValue(for: .meter()) }
                .first { $0 > 0 } ?? 0
            let calories = workout.statistics(for: HKQuantityType(.activeEnergyBurned))?.sumQuantity()?.doubleValue(for: .kilocalorie()) ?? 0
            return WorkoutEntry(id: workout.uuid, start: workout.startDate, kind: WorkoutSummary.name(workout.workoutActivityType),
                                symbol: symbol(workout.workoutActivityType), minutes: Int(workout.duration / 60),
                                meters: Int(meters), calories: Int(calories))
        }
    }

    /// "수영 6번 · 4.2km", one line per kind, most frequent first.
    static func summary(_ entries: [WorkoutEntry]) -> [String] {
        let kinds = Dictionary(grouping: entries, by: \.kind)
        return kinds.sorted { $0.value.count != $1.value.count ? $0.value.count > $1.value.count : $0.key < $1.key }.map { kind, list in
            let meters = list.reduce(0) { $0 + $1.meters }
            let minutes = list.reduce(0) { $0 + $1.minutes }
            let amount = meters > 0 ? (meters >= 1_000 ? String(format: "%.1fkm", Double(meters) / 1_000) : "\(meters)m") : "\(minutes)분"
            return "\(kind) \(list.count)번 · \(amount)"
        }
    }

    /// The month's days in week rows: nil for the blanks before the 1st (weeks start on the calendar's first weekday).
    static func cells(for month: Date, calendar: Calendar = .current) -> [Date?] {
        guard let range = calendar.dateInterval(of: .month, for: month),
              let days = calendar.range(of: .day, in: .month, for: month) else { return [] }
        let weekday = calendar.component(.weekday, from: range.start)
        let blanks = (weekday - calendar.firstWeekday + 7) % 7
        return Array(repeating: nil, count: blanks)
            + days.compactMap { calendar.date(byAdding: .day, value: $0 - 1, to: range.start) }
    }
}

/// Who got EXP from workouts on which day. Health keeps the workouts; only this is kept in the app,
/// from the day the calendar came in.
struct WorkoutGrowthLog {
    struct Credit: Codable, Equatable {
        var name: String
        var exp: Int
    }

    private let defaults: UserDefaults
    private let calendar: Calendar
    private static let key = "workoutGrowthLog"

    init(defaults: UserDefaults = .standard, calendar: Calendar = .current) {
        self.defaults = defaults
        self.calendar = calendar
    }

    static func dayKey(_ date: Date, calendar: Calendar = .current) -> String {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }

    private func all() -> [String: [Credit]] {
        defaults.data(forKey: Self.key).flatMap { try? JSONDecoder().decode([String: [Credit]].self, from: $0) } ?? [:]
    }

    /// Adds to that day's credit for `name` (several claims in a day add up).
    func record(name: String, exp: Int, on date: Date = Date()) {
        guard exp > 0 else { return }
        var log = all()
        let key = Self.dayKey(date, calendar: calendar)
        var credits = log[key] ?? []
        if let index = credits.firstIndex(where: { $0.name == name }) { credits[index].exp += exp } else { credits.append(Credit(name: name, exp: exp)) }
        log[key] = credits
        if let data = try? JSONEncoder().encode(log) { defaults.set(data, forKey: Self.key) }
    }

    func credits(on date: Date) -> [Credit] { all()[Self.dayKey(date, calendar: calendar)] ?? [] }
}

/// After a workout Mori stays wet (a swim) or sweaty (anything else) for a few hours: drops on Mori and a line.
struct WorkoutAfterglow {
    enum Kind: String { case wet, sweaty }

    /// How long Mori stays wet or sweaty after the workout ends.
    static let duration: TimeInterval = 3 * 3600
    private static let key = "workoutAfterglow"
    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) { self.defaults = defaults }

    /// Remembers the latest workout's end (an older one never replaces a newer one).
    func record(end: Date, swim: Bool) {
        if let stored = defaults.dictionary(forKey: Self.key), let old = stored["end"] as? Double,
           old > end.timeIntervalSince1970 { return }
        defaults.set(["end": end.timeIntervalSince1970, "kind": swim ? Kind.wet.rawValue : Kind.sweaty.rawValue], forKey: Self.key)
    }

    /// wet / sweaty within `duration` of the last workout's end, else nil.
    func current(now: Date = Date()) -> Kind? {
        guard let stored = defaults.dictionary(forKey: Self.key), let end = stored["end"] as? Double,
              let kind = (stored["kind"] as? String).flatMap(Kind.init(rawValue:)) else { return nil }
        let since = now.timeIntervalSince1970 - end
        return since >= 0 && since < Self.duration ? kind : nil
    }

    /// What Mori says on its screen meanwhile.
    static func line(_ kind: Kind) -> String {
        switch kind {
        case .wet: return "수영하고 와서 아직 촉촉해… 조금 졸려"
        case .sweaty: return "같이 운동해서 땀났어! 개운해"
        }
    }
}
