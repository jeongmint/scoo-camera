import Foundation
import CoreLocation
import UIKit

/// 내 상태 공유: takes the state the Apple Watch confirmed (`WatchBridge`) and, when the user turned it on in the map
/// guestbook, puts it next to a rounded position (about 100 m, `share_presence`) for friends only (`share_activity`).
/// Turning it off — here or on the watch — removes both from the server (`stop_presence`). Only the current state
/// is ever stored; nothing is kept as history.
@MainActor
final class ActivityShare: NSObject, ObservableObject {
    static let shared = ActivityShare()

    /// How long sharing lasts once turned on (시간 제한 공유).
    enum Span: CaseIterable {
        case hour, today, untilOff

        var title: String {
            switch self {
            case .hour: "1시간"
            case .today: "오늘까지"
            case .untilOff: "끌 때까지"
            }
        }

        /// When sharing stops by itself, counted from `now`.
        func end(from now: Date, calendar: Calendar = .current) -> Date? {
            switch self {
            case .hour: now.addingTimeInterval(60 * 60)
            case .today: calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: now))
            case .untilOff: nil
            }
        }
    }

    /// Off until the user turns it on. Remembered.
    @Published private(set) var isOn = UserDefaults.standard.bool(forKey: "shareActivity")
    /// When sharing turns itself off (nil: when the user turns it off).
    @Published private(set) var until = UserDefaults.standard.object(forKey: "shareActivityUntil") as? Date
    /// My state as the watch last said, and since when (shown on my own map).
    @Published private(set) var mine: FriendActivity?
    @Published private(set) var mineSince: Date?
    @Published private(set) var lastUpload: Date?
    @Published var problem: String?

    /// A state older than this (left in the application context while the iPhone was away) is not uploaded.
    static let stale: TimeInterval = 15 * 60
    /// A cached position older than this is not shared.
    static let positionAge: TimeInterval = 15 * 60

    private let location = CLLocationManager()
    private var latest: Date?
    private var waiting: [CheckedContinuation<CLLocation?, Never>] = []

    override init() {
        super.init()
        location.delegate = self
        location.desiredAccuracy = kCLLocationAccuracyHundredMeters
    }

    func setOn(_ on: Bool, for span: Span = .untilOff) {
        until = on ? span.end(from: Date()) : nil
        UserDefaults.standard.set(until, forKey: "shareActivityUntil")
        guard on != isOn else { return }
        isOn = on
        UserDefaults.standard.set(on, forKey: "shareActivity")
        problem = nil
        if on {
            if location.authorizationStatus == .notDetermined { location.requestWhenInUseAuthorization() }
            if let mine { Task { await upload(mine, confidence: 0.5) } }
        } else {
            Task { await remove() }
        }
    }

    /// Turns sharing off (and takes it off the server) once its time is up.
    func expireIfNeeded(now: Date = Date()) {
        guard isOn, let until, now >= until else { return }
        setOn(false)
    }

    /// From the watch. Out-of-order deliveries (a message and an older application context) keep the newest.
    func received(_ activity: FriendActivity, confidence: Double, at date: Date) {
        guard date > (latest ?? .distantPast) else { return }
        latest = date
        if activity != mine { mineSince = date }
        mine = activity
        expireIfNeeded()
        guard isOn, Date().timeIntervalSince(date) < Self.stale else { return }
        Task { await upload(activity, confidence: confidence) }
    }

    /// The watch turned sharing off.
    func watchStopped(at date: Date) {
        guard date > (latest ?? .distantPast) else { return }
        latest = date
        mine = nil
        mineSince = nil
        if isOn { Task { await remove() } }
    }

    private func upload(_ activity: FriendActivity, confidence: Double) async {
        guard SupabaseConfig.isConfigured else { problem = "서버에 연결해야 상태를 공유할 수 있어요."; return }
        // Never create an account just for this.
        guard await SupabaseClient.shared.currentUserID != nil else {
            problem = "설정에서 서버에 연결하면 친구에게 상태가 보여요."
            return
        }
        // Woken in the background by the watch: ask for a little time to finish the two calls.
        let task = UIApplication.shared.beginBackgroundTask(withName: "share-activity")
        defer { if task != .invalid { UIApplication.shared.endBackgroundTask(task) } }
        do {
            if let here = await position() {
                try await SupabaseClient.shared.call(rpc: "share_presence", ["p_lat": here.coordinate.latitude, "p_lng": here.coordinate.longitude])
            }
            // Without a position row this changes nothing on the server (share_activity only updates).
            try await SupabaseClient.shared.call(rpc: "share_activity", ["p_activity": activity.rawValue, "p_confidence": confidence])
            lastUpload = Date()
            problem = nil
        } catch {
            problem = error.localizedDescription
        }
    }

    private func remove() async {
        guard SupabaseConfig.isConfigured, await SupabaseClient.shared.currentUserID != nil else { return }
        try? await SupabaseClient.shared.call(rpc: "stop_presence", [:])
        lastUpload = nil
    }

    /// A fresh position when the app is in front and allowed; otherwise the last one the phone knows, if recent.
    private func position() async -> CLLocation? {
        let status = location.authorizationStatus
        guard status == .authorizedWhenInUse || status == .authorizedAlways else {
            problem = "설정에서 위치를 허용해야 친구 지도에 보여요."
            return nil
        }
        if UIApplication.shared.applicationState == .active {
            let fix: CLLocation? = await withCheckedContinuation { continuation in
                waiting.append(continuation)
                if waiting.count == 1 { location.requestLocation() }
                // Do not wait forever for a fix.
                Task { @MainActor in
                    try? await Task.sleep(for: .seconds(6))
                    self.answer(nil)
                }
            }
            if let fix { return fix }
        }
        guard let cached = location.location, Date().timeIntervalSince(cached.timestamp) < Self.positionAge else { return nil }
        return cached
    }

    private func answer(_ fix: CLLocation?) {
        let waiting = self.waiting
        self.waiting = []
        waiting.forEach { $0.resume(returning: fix) }
    }
}

extension ActivityShare: CLLocationManagerDelegate {
    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        let last = locations.last
        Task { @MainActor in self.answer(last) }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        Task { @MainActor in self.answer(nil) }
    }
}
