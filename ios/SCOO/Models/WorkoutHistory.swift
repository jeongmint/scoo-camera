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
    struct Credit: Codable, Equatable, Identifiable {
        /// The Mori it went to (`Floater.tag`); nil in records from before, which only kept the name.
        var mori: String?
        /// Its name when it got the EXP (the latest one that day), for showing.
        var name: String
        var exp: Int

        init(mori: String? = nil, name: String, exp: Int) { self.mori = mori; self.name = name; self.exp = exp }

        var id: String { mori ?? "name:" + name }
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

    /// Adds to that day's credit for the Mori `id` (several claims in a day add up, even across a rename; two Mori
    /// with the same name stay apart). A line saved before ids, with the same name, is taken over.
    func record(id: String, name: String, exp: Int, on date: Date = Date()) {
        guard exp > 0 else { return }
        var log = all()
        let key = Self.dayKey(date, calendar: calendar)
        var credits = log[key] ?? []
        if let index = credits.firstIndex(where: { $0.mori == id })
            ?? credits.firstIndex(where: { $0.mori == nil && $0.name == name }) {
            credits[index].mori = id
            credits[index].name = name
            credits[index].exp += exp
        } else {
            credits.append(Credit(mori: id, name: name, exp: exp))
        }
        log[key] = credits
        if let data = try? JSONEncoder().encode(log) { defaults.set(data, forKey: Self.key) }
    }

    func credits(on date: Date) -> [Credit] { all()[Self.dayKey(date, calendar: calendar)] ?? [] }
}

/// After a workout Mori shows it for a few hours, in the way of its group (`WorkoutStyle`): wet after a swim,
/// hearts after a run, wind after a ride, music notes after dancing, … and says a line about it.
struct WorkoutAfterglow {
    /// How Mori looks now: the workout's group, and whether it was a walk (a walk has its own line).
    struct Glow: Equatable {
        var style: WorkoutStyle
        var walking = false

        init(style: WorkoutStyle, walking: Bool = false) { self.style = style; self.walking = walking }
        init(_ type: HKWorkoutActivityType) {
            style = WorkoutStyle(type)
            walking = type == .walking || type == .wheelchairWalkPace
        }
    }

    /// How long Mori stays wet or sweaty after the workout ends.
    static let duration: TimeInterval = 3 * 3600
    private static let key = "workoutAfterglow"
    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) { self.defaults = defaults }

    /// When the current look wears off (the latest workout's end + `duration`), nil when there is none.
    func ends() -> Date? {
        guard let end = defaults.dictionary(forKey: Self.key)?["end"] as? Double else { return nil }
        return Date(timeIntervalSince1970: end).addingTimeInterval(Self.duration)
    }

    /// Remembers the latest workout's end (an older one never replaces a newer one).
    func record(end: Date, activity: HKWorkoutActivityType) {
        if let stored = defaults.dictionary(forKey: Self.key), let old = stored["end"] as? Double,
           old > end.timeIntervalSince1970 { return }
        let glow = Glow(activity)
        defaults.set(["end": end.timeIntervalSince1970, "style": glow.style.rawValue, "walking": glow.walking], forKey: Self.key)
    }

    /// How Mori looks within `duration` of the last workout's end, else nil.
    func current(now: Date = Date()) -> Glow? {
        guard let stored = defaults.dictionary(forKey: Self.key), let end = stored["end"] as? Double else { return nil }
        let glow: Glow
        if let style = (stored["style"] as? String).flatMap(WorkoutStyle.init(rawValue:)) {
            glow = Glow(style: style, walking: stored["walking"] as? Bool ?? false)
        } else if let kind = stored["kind"] as? String {
            // Saved by the first version: wet (a swim) or sweaty (anything else).
            glow = Glow(style: kind == "wet" ? .water : .other)
        } else {
            return nil
        }
        let since = now.timeIntervalSince1970 - end
        return since >= 0 && since < Self.duration ? glow : nil
    }

    /// What Mori says on its screen meanwhile.
    static func line(_ glow: Glow) -> String {
        switch glow.style {
        case .water: return "수영하고 와서 아직 촉촉해… 조금 졸려"
        case .stride: return glow.walking ? "많이 걸었다~ 다리가 뿌듯해" : "같이 달렸더니 심장이 콩콩!"
        case .climb: return "높이 올라갔다 왔어! 공기가 달랐어"
        case .wheel: return "바람 가르고 왔어! 아직 시원해"
        case .strength: return "나 근육 생긴 것 같아… 만져볼래?"
        case .flow: return "몸이 가벼워… 마음도 말랑해"
        case .dance: return "아직 노래가 머릿속에 남아 있어♪"
        case .rally: return "한 판 더 할래? 이번엔 내가 이길 거야"
        case .other: return "같이 운동해서 땀났어! 개운해"
        }
    }
}
