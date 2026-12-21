import CoreLocation
import HealthKit
import SwiftUI
import WatchKit

/// What the watch can do with Mori. Each belongs to a `WorkoutStyle` group, which decides how Mori moves along.
enum WatchActivity: String, CaseIterable, Identifiable {
    case swim, run, walk, cycle, hike, strength, yoga, pilates, dance, tennis, badminton, other

    var id: String { rawValue }

    var type: HKWorkoutActivityType {
        switch self {
        case .swim: .swimming
        case .run: .running
        case .walk: .walking
        case .cycle: .cycling
        case .hike: .hiking
        case .strength: .traditionalStrengthTraining
        case .yoga: .yoga
        case .pilates: .pilates
        case .dance: .cardioDance
        case .tennis: .tennis
        case .badminton: .badminton
        case .other: .other
        }
    }

    var style: WorkoutStyle { WorkoutStyle(type) }

    var title: String {
        switch self {
        case .swim: "수영"
        case .run: "달리기"
        case .walk: "걷기"
        case .cycle: "자전거"
        case .hike: "등산"
        case .strength: "근력 운동"
        case .yoga: "요가"
        case .pilates: "필라테스"
        case .dance: "춤"
        case .tennis: "테니스"
        case .badminton: "배드민턴"
        case .other: "그 외 운동"
        }
    }

    var symbol: String {
        switch self {
        case .swim: "figure.pool.swim"
        case .run: "figure.run"
        case .walk: "figure.walk"
        case .cycle: "figure.outdoor.cycle"
        case .hike: "figure.hiking"
        case .strength: "dumbbell.fill"
        case .yoga: "figure.yoga"
        case .pilates: "figure.pilates"
        case .dance: "figure.dance"
        case .tennis: "figure.tennis"
        case .badminton: "figure.badminton"
        case .other: "figure.mixed.cardio"
        }
    }

    var tint: Color {
        switch self {
        case .swim: .teal
        case .run: .orange
        case .walk, .hike: .green
        case .cycle: .yellow
        case .strength: .red
        case .yoga, .pilates: .mint
        case .dance: .purple
        case .tennis, .badminton: Color(red: 0.8, green: 0.9, blue: 0.2)
        case .other: .pink
        }
    }

    /// The distance Health counts for it; nil when distance does not matter (a strength workout, yoga, …).
    var distanceType: HKQuantityType? {
        switch self {
        case .swim: HKQuantityType(.distanceSwimming)
        case .run, .walk, .hike: HKQuantityType(.distanceWalkingRunning)
        case .cycle: HKQuantityType(.distanceCycling)
        default: nil
        }
    }

    var hasDistance: Bool { distanceType != nil }

    /// Runs, walks and rides can be indoors (treadmill, bike trainer) or out; swims are in a pool.
    var canBeIndoor: Bool { self == .run || self == .walk || self == .cycle }

    /// Where it happens when there is no choice: a hike is outdoors, a mat or a gym indoors, a court either.
    var fixedLocation: HKWorkoutSessionLocationType {
        switch self {
        case .hike: .outdoor
        case .strength, .yoga, .pilates, .dance: .indoor
        default: .unknown
        }
    }
}

/// A workout with Mori, recorded like the 운동 app does (HKWorkoutSession), so the watch keeps the app on screen,
/// counts laps in the pool and distance on land. Saved to Health at the end.
@MainActor
final class ExerciseSession: NSObject, ObservableObject {
    /// `starting`: asking Health and getting the recording ready; the start button is locked until it ends.
    enum Phase { case idle, starting, active, saving, done }

    struct Summary: Equatable {
        var activity: WatchActivity
        var meters: Int
        var laps: Int
        var duration: TimeInterval
        var calories: Int
        /// Average heart rate, nil when the watch could not read it (in the water, often).
        var heartRate: Int?
        /// Whether the workout reached Health. Only then does the iPhone see it and Mori grow.
        var saved: Bool
    }

    @Published private(set) var phase: Phase = .idle {
        // 지금 상태 공유 shows "운동 중 · 수영" while a workout runs.
        didSet { ActivitySensor.shared.workoutChanged(phase == .active ? activity.rawValue : nil) }
    }
    @Published private(set) var activity: WatchActivity = .swim
    @Published private(set) var indoor = false
    @Published private(set) var meters = 0
    @Published private(set) var laps = 0
    /// Active kilocalories so far.
    @Published private(set) var calories = 0
    /// The latest heart rate (beats per minute).
    @Published private(set) var heartRate: Int?
    private var averageHeartRate: Int?
    @Published private(set) var startDate: Date?
    /// When the last lap ended and how long it took: Mori turns at each wall, swims at your pace, rests when you do.
    @Published private(set) var lastLapDate: Date?
    @Published private(set) var lastLapSeconds: TimeInterval?
    private(set) var lapLength: Double = 25
    /// Recent distance readings, for the speed Mori moves at on land.
    @Published private(set) var samples: [DistanceSample] = []
    /// Recent heart rates, for how hard Mori goes (dance, rallies) and rests between sets.
    @Published private(set) var heartSamples: [HeartSample] = []
    @Published private(set) var summary: Summary?
    @Published private(set) var problem: String?

    private let store = HKHealthStore()
    private var session: HKWorkoutSession?
    private var builder: HKLiveWorkoutBuilder?
    private let location = CLLocationManager()
    private var lastCheerMinute = 0
    /// Which start the workout belongs to. A failure or a newer start moves it on, so an older start that is still
    /// waiting on Health finds it changed and leaves the screen and the newer workout alone.
    private var tickets = StartTicket()

    private var readTypes: Set<HKObjectType> {
        let base: [HKObjectType] = [HKQuantityType(.activeEnergyBurned), HKQuantityType(.heartRate),
                                    HKQuantityType(.swimmingStrokeCount), HKObjectType.workoutType()]
        let distances: [HKObjectType] = WatchActivity.allCases.compactMap { $0.distanceType }
        return Set(base + distances)
    }
    private var shareTypes: Set<HKSampleType> {
        let base: [HKSampleType] = [HKObjectType.workoutType(), HKQuantityType(.activeEnergyBurned),
                                    HKQuantityType(.swimmingStrokeCount)]
        let distances: [HKSampleType] = WatchActivity.allCases.compactMap { $0.distanceType }
        return Set(base + distances)
    }

    /// Meters per second lately (nil at first, 0 when stopped).
    func speed(now: Date) -> Double? { MovePace.speed(samples, now: now) }

    /// How hard Mori goes from your heart rate: 1 at 120 bpm (0.6…1.8).
    var effort: Double { MovePace.heartTempo(bpm: heartRate) }

    /// Between sets: the heart rate came down from its recent peak.
    func catchingBreath(now: Date) -> Bool { MovePace.isCatchingBreath(heartSamples, now: now) }

    /// Starts a workout. `lapLength`: the pool's lane length (swims). `indoor`: a treadmill or bike trainer.
    func start(_ activity: WatchActivity, lapLength: Double = 25, indoor: Bool = false) async {
        guard phase == .idle || phase == .done, HKHealthStore.isHealthDataAvailable() else { return }
        // Locked at once: a second tap while Health is still asking must not start another workout.
        phase = .starting
        problem = nil
        let mine = tickets.begin()
        let indoor = activity.canBeIndoor && indoor
        // Outdoors the watch measures distance best with GPS: ask once (the workout starts either way).
        if !indoor, activity.hasDistance, activity != .swim, location.authorizationStatus == .notDetermined {
            location.requestWhenInUseAuthorization()
        }
        var started: (session: HKWorkoutSession, builder: HKLiveWorkoutBuilder)?
        do {
            try await store.requestAuthorization(toShare: shareTypes, read: readTypes)
            guard tickets.isCurrent(mine) else { return }
            let config = HKWorkoutConfiguration()
            config.activityType = activity.type
            if activity == .swim {
                config.swimmingLocationType = .pool
                config.lapLength = HKQuantity(unit: .meter(), doubleValue: lapLength)
            } else if activity.canBeIndoor {
                config.locationType = indoor ? .indoor : .outdoor
            } else {
                config.locationType = activity.fixedLocation
            }
            let session = try HKWorkoutSession(healthStore: store, configuration: config)
            let builder = session.associatedWorkoutBuilder()
            builder.dataSource = HKLiveWorkoutDataSource(healthStore: store, workoutConfiguration: config)
            session.delegate = self
            builder.delegate = self
            started = (session, builder)
            self.session = session
            self.builder = builder
            self.activity = activity
            self.indoor = indoor
            meters = 0
            laps = 0
            self.lapLength = lapLength
            lastLapDate = nil
            lastLapSeconds = nil
            samples = []
            heartSamples = []
            lastCheerMinute = 0
            calories = 0
            heartRate = nil
            averageHeartRate = nil
            summary = nil
            let now = Date()
            session.startActivity(with: now)
            try await builder.beginCollection(at: now)
            // The session failed (or another start began) while the recording was getting ready: this start is over.
            guard tickets.isCurrent(mine), session === self.session else {
                builder.discardWorkout()
                session.end()
                return
            }
            startDate = now
            phase = .active
            WKInterfaceDevice.current().play(.start)
            // In the pool, touches off; turning the Digital Crown unlocks it.
            if activity == .swim { WKInterfaceDevice.current().enableWaterLock() }
        } catch {
            if let started {
                started.builder.discardWorkout()
                started.session.end()
            }
            // An older start failing late must not touch a newer workout or the screen.
            guard tickets.isCurrent(mine) else { return }
            // Let go of a half-started workout first, so its late callbacks find nothing to change and the next tap works.
            session = nil
            builder = nil
            problem = "운동을 시작하지 못했어요. 건강 권한을 확인해 주세요."
            phase = .idle
        }
    }

    func end() {
        guard phase == .active else { return }
        guard let session else {
            // Nothing left to end (it stopped on its own): back to the start rather than a save that never finishes.
            phase = .idle
            return
        }
        phase = .saving
        session.end()
    }

    func reset() {
        phase = .idle
        summary = nil
    }

    private func finish(at date: Date) async {
        guard let builder else {
            phase = .idle
            return
        }
        var saved = true
        do {
            try await builder.endCollection(at: date)
            saved = try await builder.finishWorkout() != nil
        } catch {
            saved = false
        }
        if !saved { problem = "건강 앱에 기록을 저장하지 못했어요." }
        WKInterfaceDevice.current().play(.stop)
        summary = Summary(activity: activity, meters: meters, laps: laps, duration: date.timeIntervalSince(startDate ?? date),
                          calories: calories, heartRate: averageHeartRate, saved: saved)
        phase = .done
        session = nil
        self.builder = nil
    }

    private func collected(_ builder: HKLiveWorkoutBuilder) {
        let total = activity.distanceType.flatMap { builder.statistics(for: $0)?.sumQuantity()?.doubleValue(for: .meter()) } ?? 0
        let before = meters
        meters = Int(total)
        let now = Date()
        if activity.hasDistance, samples.last?.meters != total {
            samples.append(DistanceSample(date: now, meters: total))
            samples.removeAll { now.timeIntervalSince($0.date) > 90 }
        }
        calories = Int(builder.statistics(for: HKQuantityType(.activeEnergyBurned))?.sumQuantity()?.doubleValue(for: .kilocalorie()) ?? 0)
        let bpm = HKUnit.count().unitDivided(by: .minute())
        let heart = builder.statistics(for: HKQuantityType(.heartRate))
        if let latest = heart?.mostRecentQuantity()?.doubleValue(for: bpm) {
            heartRate = Int(latest)
            if heartSamples.last?.bpm != Int(latest) {
                heartSamples.append(HeartSample(date: now, bpm: Int(latest)))
                heartSamples.removeAll { now.timeIntervalSince($0.date) > 120 }
            }
        }
        if let average = heart?.averageQuantity()?.doubleValue(for: bpm) { averageHeartRate = Int(average) }
        // A little cheer every 100 m in the pool, every kilometer on land, every 10 minutes for the rest.
        let cheer: Bool
        if activity == .swim {
            cheer = SwimCheer.crossedHundred(from: before, to: meters)
        } else if activity.hasDistance {
            cheer = MovePace.crossedKilometer(from: Double(before), to: Double(meters))
        } else {
            let minutes = Int(now.timeIntervalSince(startDate ?? now) / 60)
            cheer = minutes > 0 && minutes % 10 == 0 && minutes != lastCheerMinute
            if cheer { lastCheerMinute = minutes }
        }
        if cheer { WKInterfaceDevice.current().play(.success) }
    }

    private func lapEvent(at date: Date) {
        guard activity == .swim else { return }
        laps += 1
        lastLapSeconds = date.timeIntervalSince(lastLapDate ?? startDate ?? date)
        lastLapDate = date
        WKInterfaceDevice.current().play(.click)
    }
}

extension ExerciseSession: HKWorkoutSessionDelegate {
    // Callbacks from an earlier (or abandoned) session are ignored: only the current one changes the workout.
    nonisolated func workoutSession(_ workoutSession: HKWorkoutSession, didChangeTo toState: HKWorkoutSessionState,
                                    from fromState: HKWorkoutSessionState, date: Date) {
        guard toState == .ended else { return }
        Task { @MainActor in
            guard workoutSession === self.session else { return }
            await self.finish(at: date)
        }
    }

    nonisolated func workoutSession(_ workoutSession: HKWorkoutSession, didFailWithError error: Error) {
        Task { @MainActor in
            guard workoutSession === self.session else { return }
            // A start still waiting on the recording belongs to this session: tell it it is over.
            self.tickets.cancel()
            self.builder?.discardWorkout()
            self.session = nil
            self.builder = nil
            self.problem = "운동 기록이 멈췄어요."
            self.phase = .idle
        }
    }
}

extension ExerciseSession: HKLiveWorkoutBuilderDelegate {
    nonisolated func workoutBuilder(_ workoutBuilder: HKLiveWorkoutBuilder, didCollectDataOf collectedTypes: Set<HKSampleType>) {
        Task { @MainActor in
            guard workoutBuilder === self.builder else { return }
            self.collected(workoutBuilder)
        }
    }

    nonisolated func workoutBuilderDidCollectEvent(_ workoutBuilder: HKLiveWorkoutBuilder) {
        guard let event = workoutBuilder.workoutEvents.last, event.type == .lap else { return }
        let date = event.dateInterval.end
        Task { @MainActor in
            guard workoutBuilder === self.builder else { return }
            self.lapEvent(at: date)
        }
    }
}
