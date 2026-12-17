import Foundation

/// A distance reading during a workout on the watch.
struct DistanceSample: Equatable {
    var date: Date
    var meters: Double
}

/// Speed, pace and how fast Mori moves along, for the watch's workouts with Mori (kept here so the iPhone's
/// tests can check them).
enum MovePace {
    /// Meters per second over the last `window` seconds of readings: nil until there are 10 s of them,
    /// 0 when nothing new came for a while (stopped).
    static func speed(_ samples: [DistanceSample], now: Date, window: TimeInterval = 45) -> Double? {
        let recent = samples.filter { now.timeIntervalSince($0.date) <= window }
        guard let last = samples.last else { return nil }
        if now.timeIntervalSince(last.date) > 20 { return 0 }
        guard let first = recent.first, last.date.timeIntervalSince(first.date) >= 10 else { return nil }
        return max(0, last.meters - first.meters) / last.date.timeIntervalSince(first.date)
    }

    /// Stopped: moving slower than a slow shuffle.
    static func isStopped(_ speed: Double?) -> Bool { (speed ?? 1) < 0.3 }

    /// How fast Mori steps along: 1 at an easy pace (a walk 1.3 m/s, a run 2.8 m/s), 0.5…1.8.
    static func strideTempo(speed: Double?, walking: Bool) -> Double {
        guard let speed, speed > 0 else { return 1 }
        return min(1.8, max(0.5, speed / (walking ? 1.3 : 2.8)))
    }

    /// How fast the wheels turn: 1 at 20 km/h, 0.3…2.
    static func wheelTempo(speed: Double?) -> Double {
        guard let speed, speed > 0 else { return 1 }
        return min(2, max(0.3, speed / (20 / 3.6)))
    }

    /// Whether another whole kilometer was passed (a little cheer each time).
    static func crossedKilometer(from before: Double, to after: Double) -> Bool { Int(after / 1_000) > Int(before / 1_000) }

    /// Pace per kilometer, "5:32", or "--:--" before the first 50 m.
    static func perKilometer(meters: Double, seconds: TimeInterval) -> String {
        guard meters >= 50, seconds > 0 else { return "--:--" }
        let perKm = Int((seconds / meters * 1_000).rounded())
        guard perKm < 6_000 else { return "--:--" }
        return String(format: "%d:%02d", perKm / 60, perKm % 60)
    }

    /// Kilometers per hour, "18.4".
    static func kilometersPerHour(meters: Double, seconds: TimeInterval) -> String {
        guard meters >= 50, seconds > 0 else { return "--" }
        return String(format: "%.1f", meters / seconds * 3.6)
    }

    /// "2.41" km, or "850" m under a kilometer (with its unit).
    static func distance(_ meters: Double) -> (value: String, unit: String) {
        meters < 1_000 ? ("\(Int(meters))", "m") : (String(format: "%.2f", meters / 1_000), "km")
    }
}
