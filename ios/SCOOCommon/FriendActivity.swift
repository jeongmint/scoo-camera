import Foundation

/// What a friend is doing right now, as the Apple Watch recognizes it. The raw values are the server's
/// `friend_presence.activity` values (`20261220113044_friend_activity`, `exercising` from `20261221051731_exercising`).
/// Shared by the iPhone app and the watch app.
/// Plain Foundation only, so the rules can be tested anywhere.
enum FriendActivity: String, CaseIterable, Codable, Sendable {
    case lying, sitting, standing, walking, running, cycling, vehicle
    /// A workout runs on the watch that is not one of the moving states (swimming, yoga, tennis…). Which one goes
    /// alongside as `detail` (the watch workout's raw value, `exerciseName`).
    case exercising
    /// Stopped, but the posture is not clear enough to say which (low confidence). Shown as "가만히 있어요".
    case unknown

    /// The week-1 pin, before the 3D avatar.
    var emoji: String {
        switch self {
        case .lying: "🛌"
        case .sitting: "🪑"
        case .standing: "🧍"
        case .walking: "🚶"
        case .running: "🏃"
        case .cycling: "🚴"
        case .vehicle: "🚗"
        case .exercising: "🤸"
        case .unknown: "🙂"
        }
    }

    /// "앉아 있어요"
    var title: String {
        switch self {
        case .lying: "누워 있어요"
        case .sitting: "앉아 있어요"
        case .standing: "서 있어요"
        case .walking: "걷는 중"
        case .running: "뛰는 중"
        case .cycling: "자전거 타는 중"
        case .vehicle: "차로 이동 중"
        case .exercising: "운동 중"
        case .unknown: "가만히 있어요"
        }
    }

    /// One word for small places (the watch, a picker).
    var short: String {
        switch self {
        case .lying: "누움"
        case .sitting: "앉음"
        case .standing: "서 있음"
        case .walking: "걷기"
        case .running: "뛰기"
        case .cycling: "자전거"
        case .vehicle: "차량"
        case .exercising: "운동"
        case .unknown: "멈춤"
        }
    }

    /// Moving states come straight from the motion coprocessor; the rest are postures guessed from the wrist.
    var isMoving: Bool { [.walking, .running, .cycling, .vehicle].contains(self) }

    /// The postures a recording can be labeled with (week 2), in the order they are offered.
    static let recordable: [FriendActivity] = [.lying, .sitting, .standing, .walking, .running, .cycling, .vehicle]
    /// What can be picked by hand on an iPhone with no watch.
    static let pickable: [FriendActivity] = recordable + [.exercising]

    /// The watch workouts (`WatchActivity` raw values) and their names, for "운동 중 · 수영". Unknown ones show no name.
    static let exerciseNames: [String: String] = [
        "swim": "수영", "run": "달리기", "walk": "걷기", "cycle": "자전거", "hike": "등산", "strength": "근력 운동",
        "yoga": "요가", "pilates": "필라테스", "dance": "춤", "tennis": "테니스", "badminton": "배드민턴",
    ]

    static func exerciseName(_ detail: String?) -> String? { detail.flatMap { exerciseNames[$0] } }

    /// "방금", "12분째", "1시간 5분째". Under a minute is "방금"; a time in the future (clock skew) is "방금" too.
    static func durationLabel(since: Date, now: Date) -> String {
        let minutes = Int(now.timeIntervalSince(since) / 60)
        if minutes < 1 { return "방금" }
        if minutes < 60 { return "\(minutes)분째" }
        let hours = minutes / 60, rest = minutes % 60
        return rest == 0 ? "\(hours)시간째" : "\(hours)시간 \(rest)분째"
    }

    /// "앉아 있어요 · 12분째", "운동 중 · 수영 · 12분째", or without the time when the start is not known.
    func caption(detail: String? = nil, since: Date?, now: Date) -> String {
        var line = title
        if self == .exercising, let name = Self.exerciseName(detail) { line += " · \(name)" }
        guard let since else { return line }
        return "\(line) · \(Self.durationLabel(since: since, now: now))"
    }
}

// MARK: - Recognition (v0 heuristic)

/// What the motion coprocessor says (`CMMotionActivity`), without CoreMotion types.
struct MotionReading: Equatable, Sendable {
    enum Kind: String, Sendable { case stationary, walking, running, cycling, automotive, unknown }
    var kind: Kind
    /// 0 low, 1 medium, 2 high (`CMMotionActivityConfidence`).
    var confidence: Int
}

/// One wrist reading from device motion, in g. On the wrist the watch's x axis runs along the forearm, so how much of
/// gravity falls on x says how steep the arm is. The watch turns its readings so that +x always points toward the hand
/// (`ActivitySensor`): then gravity on +x means the hand hangs down, on −x that it is raised.
struct WristSample: Equatable, Sendable {
    var time: TimeInterval
    var gravity: (x: Double, y: Double, z: Double)
    var acceleration: (x: Double, y: Double, z: Double)

    init(time: TimeInterval, gravity: (Double, Double, Double), acceleration: (Double, Double, Double)) {
        self.time = time
        self.gravity = (gravity.0, gravity.1, gravity.2)
        self.acceleration = (acceleration.0, acceleration.1, acceleration.2)
    }

    static func == (a: WristSample, b: WristSample) -> Bool {
        a.time == b.time && a.gravity == b.gravity && a.acceleration == b.acceleration
    }
}

/// Window features: the same numbers feed the heuristic, the recordings' evaluation (`tools/activity`) and a learned
/// model's inputs, so they are worked out in one place.
struct WristFeatures: Equatable, Sendable {
    /// Forearm angle above or below horizontal, degrees, 0 (flat) … 90 (hanging straight down or up).
    var armTilt: Double
    /// Spread of the motion (user acceleration magnitude), g. Standing sways a little; lying still hardly at all.
    var sway: Double
    /// How far the screen faces sideways, 0 (up or down) … 1 (on its side), from gravity on the y axis.
    var sideways: Double
    /// −1 (hand straight up) … 0 (forearm flat) … 1 (hand hanging straight down).
    var handDown: Double
    var count: Int

    init?(_ window: [WristSample]) {
        guard !window.isEmpty else { return nil }
        let n = Double(window.count)
        let gx = window.map(\.gravity.x).reduce(0, +) / n
        let gy = window.map(\.gravity.y).reduce(0, +) / n
        let gz = window.map(\.gravity.z).reduce(0, +) / n
        let length = max((gx * gx + gy * gy + gz * gz).squareRoot(), 1e-6)
        armTilt = asin(min(abs(gx) / length, 1)) * 180 / .pi
        handDown = max(-1, min(gx / length, 1))
        sideways = min(abs(gy) / length, 1)
        let magnitudes = window.map { ($0.acceleration.x * $0.acceleration.x + $0.acceleration.y * $0.acceleration.y + $0.acceleration.z * $0.acceleration.z).squareRoot() }
        let mean = magnitudes.reduce(0, +) / n
        sway = (magnitudes.map { ($0 - mean) * ($0 - mean) }.reduce(0, +) / n).squareRoot()
        count = window.count
    }

    init(armTilt: Double, sway: Double, sideways: Double = 0, handDown: Bool = true, count: Int = 50) {
        self.armTilt = armTilt
        self.sway = sway
        self.sideways = sideways
        self.handDown = (handDown ? 1 : -1) * sin(armTilt * .pi / 180)
        self.count = count
    }
}

/// The v0 rules (기획서 · 워치 상태 인식):
/// - moving: what the coprocessor says, when it is at least medium sure;
/// - arm hanging down → standing; arm flat (desk, lap) → sitting; flat and very still for 5 minutes → lying;
/// - hand raised steeply (holding the phone up, in bed or anywhere) says nothing about the body → `unknown`;
/// - in between, or too few readings → `unknown` ("가만히 있어요") with a low confidence.
/// Keeps how long the wrist has been still, so feed it windows in order.
struct PostureHeuristic: Sendable {
    /// Degrees. At or above: the arm hangs (standing).
    static let hangingTilt = 50.0
    /// Degrees. At or below: the arm lies flat (sitting, or lying when still long enough).
    static let flatTilt = 30.0
    /// g. Below this the wrist counts as very still.
    static let stillSway = 0.006
    /// Seconds of flat and very still before "sitting" becomes "lying".
    static let lyingAfter: TimeInterval = 5 * 60
    /// Fewer readings than this in a window (about 2 s at 5 Hz) tell nothing.
    static let minimumCount = 10

    private(set) var stillSince: TimeInterval?

    init() {}

    mutating func classify(_ features: WristFeatures?, motion: MotionReading?, now: TimeInterval) -> (activity: FriendActivity, confidence: Double) {
        if let motion, motion.confidence >= 1 {
            let sure = motion.confidence >= 2 ? 0.9 : 0.7
            switch motion.kind {
            case .walking: stillSince = nil; return (.walking, sure)
            case .running: stillSince = nil; return (.running, sure)
            case .cycling: stillSince = nil; return (.cycling, sure)
            // Stopped at a red light is still "in a car": the coprocessor keeps automotive on.
            case .automotive: stillSince = nil; return (.vehicle, sure)
            case .stationary, .unknown: break
            }
        }
        guard let features, features.count >= Self.minimumCount else {
            stillSince = nil
            return (.unknown, 0.2)
        }
        if features.armTilt >= Self.hangingTilt {
            stillSince = nil
            // Hand up, not down: lying in bed holding the phone looks the same as standing with it. Not "standing".
            guard features.handDown > 0 else { return (.unknown, 0.3) }
            // Steeper is surer, up to 0.8: the wrist alone cannot rule out sitting with the arm hanging off a chair.
            return (.standing, min(0.5 + (features.armTilt - Self.hangingTilt) / 40 * 0.3, 0.8))
        }
        if features.armTilt <= Self.flatTilt {
            if features.sway < Self.stillSway {
                let since = stillSince ?? now
                stillSince = since
                if now - since >= Self.lyingAfter {
                    // Lying on the side often turns the watch on its side too.
                    return (.lying, features.sideways > 0.5 ? 0.75 : 0.6)
                }
            } else {
                stillSince = nil
            }
            return (.sitting, 0.6)
        }
        stillSince = nil
        return (.unknown, 0.3)
    }
}

// MARK: - Debounce

/// Turns a stream of guesses into a few uploads: a new state must hold for 8 seconds before it counts, and the same
/// state is sent again at most every 5 minutes, which keeps the presence row (30-minute cut-off) alive without
/// sending more than once a minute.
struct ActivityDebouncer: Sendable {
    struct Report: Equatable, Sendable {
        var activity: FriendActivity
        var confidence: Double
    }

    static let hold: TimeInterval = 8
    /// The same state is never sent again sooner than this (기획서: 1분).
    static let minimumGap: TimeInterval = 60
    static let heartbeat: TimeInterval = 5 * 60

    private(set) var confirmed: FriendActivity?
    private var candidate: FriendActivity?
    private var candidateSince: TimeInterval = 0
    private var lastSent: TimeInterval = -.infinity

    init() {}

    /// Feed every guess; returns what to send now, if anything.
    mutating func feed(_ activity: FriendActivity, confidence: Double, at now: TimeInterval) -> Report? {
        if activity != candidate {
            candidate = activity
            candidateSince = now
        }
        if activity != confirmed {
            guard now - candidateSince >= Self.hold else { return nil }
            confirmed = activity
            lastSent = now
            return Report(activity: activity, confidence: confidence)
        }
        guard now - lastSent >= max(Self.heartbeat, Self.minimumGap) else { return nil }
        lastSent = now
        return Report(activity: activity, confidence: confidence)
    }

    /// Forget everything (sharing was turned off), so the next state is sent after its hold.
    mutating func reset() { self = ActivityDebouncer() }
}
