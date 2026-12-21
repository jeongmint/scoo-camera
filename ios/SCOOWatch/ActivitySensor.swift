import Foundation
import CoreMotion
import WatchKit

/// 지금 상태 공유: reads the wrist and the motion coprocessor, guesses lying · sitting · standing · walking · running ·
/// cycling · vehicle (`PostureHeuristic`, or a learned model once one is in the app), holds each new state for
/// 8 seconds (`ActivityDebouncer`) and hands the confirmed one to the iPhone (`PhoneLink`), which shares it with
/// friends. The same wrist stream feeds the labeled recordings (`SensorRecorder`, week 2).
///
/// watchOS stops apps that leave the screen, so while the sensors run (sharing or recording) the app keeps itself
/// alive with an extended runtime session (physical therapy, up to an hour); after that only while it is in front.
@MainActor
final class ActivitySensor: NSObject, ObservableObject {
    static let shared = ActivitySensor()

    @Published private(set) var isSharing = false
    /// The last confirmed state (sent to the iPhone), and when it began.
    @Published private(set) var confirmed: FriendActivity?
    @Published private(set) var confirmedSince: Date?
    /// The guess right now, before the 8-second hold. For the screen only.
    @Published private(set) var guess: FriendActivity = .unknown
    @Published private(set) var confidence: Double = 0
    @Published private(set) var lastSent: Date?
    @Published private(set) var problem: String?
    /// Where the guess comes from: "규칙" (v0) or "학습 모델" (v1).
    @Published private(set) var source = "규칙"
    /// The workout running on this watch (`WatchActivity` raw value), set by `ExerciseSession`. While one runs that is
    /// not walking, running, hiking or cycling, the state is "운동 중" with the workout's name, not a wrist guess.
    @Published private(set) var workout: String?
    /// The last window's numbers (for the 만드는 사람용 line: is the hand down or up, how steep).
    @Published private(set) var features: WristFeatures?
    /// Battery while sharing (week 2: how much one hour costs).
    @Published private(set) var battery = BatteryMeter()

    /// Readings per second. 5 Hz is enough for posture and costs less than 10 (기획서 리스크: 배터리).
    @Published var rate: Double = UserDefaults.standard.object(forKey: "activityRate") as? Double ?? 5 {
        didSet { UserDefaults.standard.set(rate, forKey: "activityRate"); if isRunning { restartMotion() } }
    }

    /// Seconds of readings one guess looks at.
    static let window: TimeInterval = 10
    /// How often a guess is made.
    static let tick: TimeInterval = 2

    /// Called with every wrist reading while the sensors run (the recorder listens here).
    var onSample: (@MainActor (WristSample, MotionReading?) -> Void)?

    private let motion = CMMotionManager()
    private let coprocessor = CMMotionActivityManager()
    private let queue: OperationQueue = {
        let queue = OperationQueue()
        queue.name = "scoo.wrist"
        queue.maxConcurrentOperationCount = 1
        return queue
    }()
    private var samples: [WristSample] = []
    private var reading: MotionReading?
    private var rules = PostureHeuristic()
    private var learned: LearnedPosture?
    private var debouncer = ActivityDebouncer()
    private var timer: Timer?
    private var runtime: WKExtendedRuntimeSession?
    private var isRunning = false
    /// Why the sensors run: sharing, recording, or both.
    private var users: Set<String> = []

    override init() {
        super.init()
        learned = LearnedPosture.load()
        if learned != nil { source = "학습 모델" }
    }

    // MARK: Sharing

    func startSharing() {
        guard !isSharing else { return }
        guard CMMotionActivityManager.isActivityAvailable(), motion.isDeviceMotionAvailable else {
            problem = "이 워치에서는 움직임을 읽을 수 없어요."
            return
        }
        if CMMotionActivityManager.authorizationStatus() == .denied {
            problem = "설정 › 개인정보 보호 › 동작 및 피트니스에서 스쿠를 켜 주세요."
            return
        }
        problem = nil
        isSharing = true
        debouncer.reset()
        rules = PostureHeuristic()
        battery.start()
        acquire("share")
    }

    func stopSharing() {
        guard isSharing else { return }
        isSharing = false
        battery.stop(rate: rate)
        release("share")
        confirmed = nil
        confirmedSince = nil
        PhoneLink.shared.sendActivityOff()
    }

    // MARK: Sensors

    /// Starts the sensors for `user` (they stop when nobody needs them).
    func acquire(_ user: String) {
        users.insert(user)
        guard !isRunning else { return }
        isRunning = true
        samples = []
        coprocessor.startActivityUpdates(to: .main) { [weak self] activity in
            guard let activity else { return }
            MainActor.assumeIsolated { self?.reading = MotionReading(activity) }
        }
        restartMotion()
        timer = Timer.scheduledTimer(withTimeInterval: Self.tick, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.decide() }
        }
        keepAlive()
    }

    func release(_ user: String) {
        users.remove(user)
        guard users.isEmpty, isRunning else { return }
        isRunning = false
        coprocessor.stopActivityUpdates()
        motion.stopDeviceMotionUpdates()
        timer?.invalidate()
        timer = nil
        samples = []
        runtime?.invalidate()
        runtime = nil
    }

    private func restartMotion() {
        motion.stopDeviceMotionUpdates()
        motion.deviceMotionUpdateInterval = 1 / max(rate, 1)
        let turn = Self.handward()
        motion.startDeviceMotionUpdates(to: queue) { [weak self] data, _ in
            guard let data else { return }
            // Turned half a circle about the screen when worn the other way, so +x always points toward the hand.
            let sample = WristSample(time: data.timestamp,
                                     gravity: (turn * data.gravity.x, turn * data.gravity.y, data.gravity.z),
                                     acceleration: (turn * data.userAcceleration.x, turn * data.userAcceleration.y, data.userAcceleration.z))
            Task { @MainActor in self?.take(sample) }
        }
    }

    /// The watch's +x runs toward the Digital Crown. Worn the usual ways (left wrist with the crown on the right,
    /// right wrist with the crown on the left) the crown faces the hand: 1. Otherwise the watch is turned around: −1.
    private static func handward() -> Double {
        let device = WKInterfaceDevice.current()
        return (device.wristLocation == .left) == (device.crownOrientation == .right) ? 1 : -1
    }

    private func take(_ sample: WristSample) {
        samples.append(sample)
        // Keep one window (plus a little) of readings.
        if let first = samples.first, sample.time - first.time > Self.window + 1 {
            samples.removeAll { sample.time - $0.time > Self.window }
        }
        onSample?(sample, reading)
    }

    /// Workouts whose movement the coprocessor reads itself (and that have their own states and avatars).
    static let movingWorkouts: Set<String> = ["run", "walk", "hike", "cycle"]

    /// A workout started (`raw`) or ended (nil). The next state is sent after its usual hold.
    func workoutChanged(_ raw: String?) {
        guard raw != workout else { return }
        workout = raw
        debouncer.reset()
    }

    /// The workout that decides the state now, if any.
    private var exercise: String? {
        guard let workout, !Self.movingWorkouts.contains(workout) else { return nil }
        return workout
    }

    private func decide() {
        guard isSharing else { return }
        let now = ProcessInfo.processInfo.systemUptime
        let features = WristFeatures(samples)
        self.features = features
        var result = rules.classify(features, motion: reading, now: now)
        // A learned model only decides postures; moving still comes from the coprocessor.
        if let learned, !result.activity.isMoving, let guess = learned.predict(samples) {
            result = guess
        }
        // Swimming or yoga is not a posture: the workout says what is going on.
        if exercise != nil { result = (.exercising, 0.95) }
        guess = result.activity
        confidence = result.confidence
        guard let report = debouncer.feed(result.activity, confidence: result.confidence, at: now) else { return }
        if report.activity != confirmed { confirmedSince = Date() }
        confirmed = report.activity
        lastSent = Date()
        PhoneLink.shared.sendActivity(report.activity, confidence: report.confidence,
                                      detail: report.activity == .exercising ? exercise : nil)
    }

    // MARK: Staying on with the wrist down

    private func keepAlive() {
        let session = WKExtendedRuntimeSession()
        session.delegate = self
        session.start()
        runtime = session
    }
}

extension ActivitySensor: WKExtendedRuntimeSessionDelegate {
    nonisolated func extendedRuntimeSession(_ session: WKExtendedRuntimeSession, didInvalidateWith reason: WKExtendedRuntimeSessionInvalidationReason, error: Error?) {
        Task { @MainActor in
            guard self.runtime === session else { return }
            self.runtime = nil
            if self.isRunning, reason != .none {
                self.problem = "한 시간이 지나 이제 화면을 켜 둘 때만 읽어요."
            }
        }
    }

    nonisolated func extendedRuntimeSessionDidStart(_ session: WKExtendedRuntimeSession) {}
    nonisolated func extendedRuntimeSessionWillExpire(_ session: WKExtendedRuntimeSession) {}
}

extension MotionReading {
    init(_ activity: CMMotionActivity) {
        let kind: Kind
        // Automotive first: at a red light the coprocessor reports stationary and automotive together.
        if activity.automotive { kind = .automotive }
        else if activity.cycling { kind = .cycling }
        else if activity.running { kind = .running }
        else if activity.walking { kind = .walking }
        else if activity.stationary { kind = .stationary }
        else { kind = .unknown }
        self.init(kind: kind, confidence: activity.confidence.rawValue)
    }
}

/// How much battery sharing costs (기획서 2주 차: 1시간 켜 둔 뒤 워치 배터리 감소량). Past runs are kept on the watch.
struct BatteryMeter {
    struct Run: Codable, Equatable, Identifiable {
        var id: Date { started }
        var started: Date
        var minutes: Double
        /// Percentage points used.
        var used: Double
        var rate: Double
        /// Percentage points per hour.
        var perHour: Double { minutes > 0 ? used / minutes * 60 : 0 }
    }

    private(set) var startedAt: Date?
    private(set) var startLevel: Float?
    private(set) var runs: [Run] = BatteryMeter.saved()

    @MainActor mutating func start() {
        WKInterfaceDevice.current().isBatteryMonitoringEnabled = true
        startedAt = Date()
        startLevel = Self.level
    }

    /// Keeps the run when it lasted at least 10 minutes (shorter ones say nothing: the level moves by whole percents).
    @MainActor mutating func stop(rate: Double) {
        defer { startedAt = nil; startLevel = nil }
        guard let startedAt, let startLevel, let level = Self.level else { return }
        let minutes = Date().timeIntervalSince(startedAt) / 60
        guard minutes >= 10 else { return }
        runs.insert(Run(started: startedAt, minutes: minutes, used: Double(startLevel - level) * 100, rate: rate), at: 0)
        runs = Array(runs.prefix(10))
        if let data = try? JSONEncoder().encode(runs) { UserDefaults.standard.set(data, forKey: "batteryRuns") }
    }

    /// "켜 둔 지 42분 · 배터리 -3%"
    @MainActor func label(now: Date) -> String? {
        guard let startedAt, let startLevel, let level = Self.level else { return nil }
        let minutes = Int(now.timeIntervalSince(startedAt) / 60)
        return "켜 둔 지 \(minutes)분 · 배터리 -\(max(0, Int(((startLevel - level) * 100).rounded())))%"
    }

    @MainActor private static var level: Float? {
        let level = WKInterfaceDevice.current().batteryLevel
        return level >= 0 ? level : nil
    }

    private static func saved() -> [Run] {
        UserDefaults.standard.data(forKey: "batteryRuns").flatMap { try? JSONDecoder().decode([Run].self, from: $0) } ?? []
    }
}
