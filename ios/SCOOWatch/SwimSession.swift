import HealthKit
import WatchKit

/// A pool swim, recorded like the 운동 app does (HKWorkoutSession), so the watch keeps the app on screen and
/// counts laps. Saved to Health at the end.
@MainActor
final class SwimSession: NSObject, ObservableObject {
    /// `starting`: asking Health and getting the recording ready; the start button is locked until it ends.
    enum Phase { case idle, starting, swimming, saving, done }

    struct Summary: Equatable {
        var meters: Int
        var laps: Int
        var duration: TimeInterval
        var calories: Int
        /// Average heart rate, nil when the watch could not read it in the water.
        var heartRate: Int?
    }

    @Published private(set) var phase: Phase = .idle
    @Published private(set) var meters = 0
    @Published private(set) var laps = 0
    /// Active kilocalories so far.
    @Published private(set) var calories = 0
    /// The latest heart rate (beats per minute); the watch reads it now and then in the water.
    @Published private(set) var heartRate: Int?
    private var averageHeartRate: Int?
    @Published private(set) var startDate: Date?
    /// When the last lap ended and how long it took: Mori turns at each wall, swims at your pace, rests when you do.
    @Published private(set) var lastLapDate: Date?
    @Published private(set) var lastLapSeconds: TimeInterval?
    private(set) var lapLength: Double = 25
    @Published private(set) var summary: Summary?
    @Published private(set) var problem: String?

    private let store = HKHealthStore()
    private var session: HKWorkoutSession?
    private var builder: HKLiveWorkoutBuilder?

    private let readTypes: Set<HKObjectType> = [
        HKQuantityType(.distanceSwimming), HKQuantityType(.swimmingStrokeCount),
        HKQuantityType(.activeEnergyBurned), HKQuantityType(.heartRate), HKObjectType.workoutType(),
    ]
    private let shareTypes: Set<HKSampleType> = [
        HKObjectType.workoutType(), HKQuantityType(.distanceSwimming), HKQuantityType(.swimmingStrokeCount),
        HKQuantityType(.activeEnergyBurned),
    ]

    /// Starts a pool swim with the pool's lane length (25 or 50 m).
    func start(lapLength: Double) async {
        guard phase == .idle || phase == .done, HKHealthStore.isHealthDataAvailable() else { return }
        // Locked at once: a second tap while Health is still asking must not start another swim.
        phase = .starting
        problem = nil
        var started: (session: HKWorkoutSession, builder: HKLiveWorkoutBuilder)?
        do {
            try await store.requestAuthorization(toShare: shareTypes, read: readTypes)
            let config = HKWorkoutConfiguration()
            config.activityType = .swimming
            config.swimmingLocationType = .pool
            config.lapLength = HKQuantity(unit: .meter(), doubleValue: lapLength)
            let session = try HKWorkoutSession(healthStore: store, configuration: config)
            let builder = session.associatedWorkoutBuilder()
            builder.dataSource = HKLiveWorkoutDataSource(healthStore: store, workoutConfiguration: config)
            session.delegate = self
            builder.delegate = self
            started = (session, builder)
            self.session = session
            self.builder = builder
            meters = 0
            laps = 0
            self.lapLength = lapLength
            lastLapDate = nil
            lastLapSeconds = nil
            calories = 0
            heartRate = nil
            averageHeartRate = nil
            summary = nil
            let now = Date()
            session.startActivity(with: now)
            try await builder.beginCollection(at: now)
            startDate = now
            phase = .swimming
            WKInterfaceDevice.current().play(.start)
            // Touches off in the water; turning the Digital Crown unlocks it.
            WKInterfaceDevice.current().enableWaterLock()
        } catch {
            // Let go of a half-started swim first, so its late callbacks find nothing to change and the next tap works.
            session = nil
            builder = nil
            if let started {
                started.builder.discardWorkout()
                started.session.end()
            }
            problem = "수영을 시작하지 못했어요. 건강 권한을 확인해 주세요."
            phase = .idle
        }
    }

    func end() {
        guard phase == .swimming else { return }
        phase = .saving
        session?.end()
    }

    func reset() {
        phase = .idle
        summary = nil
    }

    private func finish(at date: Date) async {
        guard let builder else { return }
        do {
            try await builder.endCollection(at: date)
            _ = try await builder.finishWorkout()
        } catch {
            problem = "기록을 저장하지 못했어요."
        }
        WKInterfaceDevice.current().play(.stop)
        summary = Summary(meters: meters, laps: laps, duration: date.timeIntervalSince(startDate ?? date),
                          calories: calories, heartRate: averageHeartRate)
        phase = .done
        session = nil
        self.builder = nil
    }

    private func collected(_ builder: HKLiveWorkoutBuilder) {
        let total = builder.statistics(for: HKQuantityType(.distanceSwimming))?.sumQuantity()?.doubleValue(for: .meter()) ?? 0
        let before = meters
        meters = Int(total)
        calories = Int(builder.statistics(for: HKQuantityType(.activeEnergyBurned))?.sumQuantity()?.doubleValue(for: .kilocalorie()) ?? 0)
        let bpm = HKUnit.count().unitDivided(by: .minute())
        let heart = builder.statistics(for: HKQuantityType(.heartRate))
        if let latest = heart?.mostRecentQuantity()?.doubleValue(for: bpm) { heartRate = Int(latest) }
        if let average = heart?.averageQuantity()?.doubleValue(for: bpm) { averageHeartRate = Int(average) }
        // A little cheer every 100 m.
        if SwimCheer.crossedHundred(from: before, to: meters) { WKInterfaceDevice.current().play(.success) }
    }

    private func lapEvent(at date: Date) {
        laps += 1
        lastLapSeconds = date.timeIntervalSince(lastLapDate ?? startDate ?? date)
        lastLapDate = date
        WKInterfaceDevice.current().play(.click)
    }
}

extension SwimSession: HKWorkoutSessionDelegate {
    // Callbacks from an earlier (or abandoned) session are ignored: only the current one changes the swim.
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
            self.builder?.discardWorkout()
            self.session = nil
            self.builder = nil
            self.problem = "수영 기록이 멈췄어요."
            self.phase = .idle
        }
    }
}

extension SwimSession: HKLiveWorkoutBuilderDelegate {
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
