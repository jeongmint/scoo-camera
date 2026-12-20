import Foundation
import CoreLocation
import UIKit

/// 내 상태 공유: takes the state the Apple Watch confirmed (`WatchBridge`) and, when the user turned it on in the map
/// guestbook, stores it with a rounded position (about 100 m) for friends only (`share_status`, with the chosen
/// sharing time so the server hides it once that is over). Turning it off — here, on the watch or by the time
/// running out — clears it on the server (`stop_status`), leaving 주변 친구 보기 (`FriendRadar`) alone. Only the
/// current state is ever stored; nothing is kept as history.
/// Server calls run one at a time in the order they were asked for, and an upload asked before the user turned
/// sharing off is dropped, so a slow GPS fix can never put the user back on friends' maps.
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
    /// When the newest message from the watch was sent (kept across launches, so an old one replayed at launch
    /// from the application context cannot override a newer one).
    private var latest = UserDefaults.standard.object(forKey: "shareActivityLatest") as? Date {
        didSet { UserDefaults.standard.set(latest, forKey: "shareActivityLatest") }
    }
    private var waiting: [CheckedContinuation<CLLocation?, Never>] = []
    /// Moves on every off, so uploads asked for before it are dropped.
    private var generation = 0
    /// The last server call; the next one waits for it.
    private var queue: Task<Void, Never>?
    /// Turns sharing off at `until`, even when no watch message comes and the map stays open.
    private var expiry: Task<Void, Never>?
    private var activeObserver: NSObjectProtocol?

    override init() {
        super.init()
        location.delegate = self
        location.desiredAccuracy = kCLLocationAccuracyHundredMeters
        // A sleep in the background can wake late: check again whenever the app comes back.
        activeObserver = NotificationCenter.default.addObserver(forName: UIApplication.didBecomeActiveNotification,
                                                                object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.expireIfNeeded()
                self?.scheduleExpiry()
            }
        }
        expireIfNeeded()
        scheduleExpiry()
    }

    func setOn(_ on: Bool, for span: Span = .untilOff) {
        let previousUntil = until
        until = on ? span.end(from: Date()) : nil
        UserDefaults.standard.set(until, forKey: "shareActivityUntil")
        scheduleExpiry()
        guard on != isOn else {
            // A new sharing time while already on: tell the server too, so it hides the state at the new time.
            if on, until != previousUntil, let mine { Task { await upload(mine, confidence: 0.5) } }
            return
        }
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

    /// Sleeps until the sharing time ends, then turns sharing off. Replaced whenever the time changes.
    private func scheduleExpiry() {
        expiry?.cancel()
        expiry = nil
        guard isOn, let until else { return }
        expiry = Task { [weak self] in
            let wait = until.timeIntervalSinceNow
            if wait > 0 { try? await Task.sleep(for: .seconds(wait)) }
            guard !Task.isCancelled else { return }
            self?.expireIfNeeded()
        }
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

    /// The watch turned sharing off. An old "off" (left in the application context and replayed at launch) only
    /// clears what this phone shows; it does not take a newer share off the server.
    func watchStopped(at date: Date) {
        guard date > (latest ?? .distantPast) else { return }
        latest = date
        mine = nil
        mineSince = nil
        guard isOn, Date().timeIntervalSince(date) < Self.stale else { return }
        Task { await remove() }
    }

    /// Runs server calls one after another.
    private func enqueue(_ work: @escaping @MainActor () async -> Void) async {
        let previous = queue
        let next = Task { @MainActor in
            await previous?.value
            await work()
        }
        queue = next
        await next.value
    }

    private func upload(_ activity: FriendActivity, confidence: Double) async {
        guard SupabaseConfig.isConfigured else { problem = "서버에 연결해야 상태를 공유할 수 있어요."; return }
        // Never create an account just for this.
        guard await SupabaseClient.shared.currentUserID != nil else {
            problem = "설정에서 서버에 연결하면 친구에게 상태가 보여요."
            return
        }
        let asked = generation
        // Woken in the background by the watch: ask for a little time to finish.
        let task = UIApplication.shared.beginBackgroundTask(withName: "share-activity")
        defer { if task != .invalid { UIApplication.shared.endBackgroundTask(task) } }
        let here = await position()
        await enqueue { [self] in
            // Turned off (or turned off and on again) while waiting for the fix: this upload is out of date.
            guard isOn, generation == asked else { return }
            var params: [String: Any] = ["p_activity": activity.rawValue, "p_confidence": confidence]
            if let here {
                params["p_lat"] = here.coordinate.latitude
                params["p_lng"] = here.coordinate.longitude
            }
            if let until { params["p_until"] = ISO8601DateFormatter().string(from: until) }
            do {
                let stored = try await SupabaseClient.shared.rpc("share_status", params, as: Bool.self)
                if stored {
                    lastUpload = Date()
                    problem = nil
                } else if problem == nil {
                    // No position has ever been stored (no fix yet, or the app was in the background).
                    problem = "아직 위치를 못 받아서 친구에게 안 보여요. 지도 방명록을 한 번 열어 주세요."
                }
            } catch {
                problem = error.localizedDescription
            }
        }
    }

    private func remove() async {
        generation += 1
        lastUpload = nil
        guard SupabaseConfig.isConfigured, await SupabaseClient.shared.currentUserID != nil else { return }
        await enqueue {
            try? await SupabaseClient.shared.call(rpc: "stop_status", [:])
        }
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
