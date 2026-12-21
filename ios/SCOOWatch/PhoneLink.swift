import SwiftUI
import WatchConnectivity

/// Who floats on the iPhone right now (name and picture), sent by the iPhone's `WatchBridge`.
/// Kept on the watch so it still shows at the pool when the iPhone is in the locker.
final class PhoneLink: NSObject, ObservableObject, WCSessionDelegate {
    static let shared = PhoneLink()

    @Published private(set) var name: String
    @Published private(set) var image: UIImage?

    private let defaults = UserDefaults.standard
    /// A state waiting for the session to come up.
    private var pendingPayload: [String: Any]?

    override init() {
        name = defaults.string(forKey: "moriName") ?? "모리"
        image = defaults.data(forKey: "moriImage").flatMap(UIImage.init(data:))
        super.init()
    }

    func activate() {
        guard WCSession.isSupported(), WCSession.default.activationState != .activated else { return }
        WCSession.default.delegate = self
        WCSession.default.activate()
    }

    private func apply(_ context: [String: Any]) {
        guard let name = context["name"] as? String, !name.isEmpty else { return }
        let data = context["image"] as? Data
        defaults.set(name, forKey: "moriName")
        if let data { defaults.set(data, forKey: "moriImage") }
        DispatchQueue.main.async {
            self.name = name
            if let data, let image = UIImage(data: data) { self.image = image }
        }
    }

    func session(_ session: WCSession, activationDidCompleteWith state: WCSessionActivationState, error: Error?) {
        apply(session.receivedApplicationContext)
        guard state == .activated else { return }
        Task { @MainActor in self.sendUnsentRecordings() }
        DispatchQueue.main.async {
            guard let payload = self.pendingPayload else { return }
            self.pendingPayload = nil
            self.deliver(payload)
        }
    }

    func session(_ session: WCSession, didReceiveApplicationContext context: [String: Any]) {
        apply(context)
    }

    // MARK: 지금 상태 공유 (watch → iPhone)

    /// Sends a confirmed state to the iPhone. `sendMessage` wakes the iPhone app so it can upload at once; when the
    /// iPhone cannot be reached the latest state waits in the application context (only the last one matters).
    /// `detail`: the workout's raw value with `exercising` ("swim"), shown to friends as "운동 중 · 수영".
    func sendActivity(_ activity: FriendActivity, confidence: Double, detail: String? = nil) {
        var payload: [String: Any] = ["activity": activity.rawValue, "confidence": confidence, "at": Date().timeIntervalSince1970]
        if let detail { payload["detail"] = detail }
        deliver(payload)
    }

    /// Sharing was turned off on the watch: the iPhone takes the state (and the rounded position) off the server.
    func sendActivityOff() {
        deliver(["activityOff": true, "at": Date().timeIntervalSince1970])
    }

    private func deliver(_ payload: [String: Any]) {
        guard WCSession.isSupported() else { return }
        let session = WCSession.default
        guard session.activationState == .activated else {
            // Sent once the session is up (only the latest).
            pendingPayload = payload
            activate()
            return
        }
        let fallback = { try? session.updateApplicationContext(payload) }
        if session.isReachable {
            session.sendMessage(payload, replyHandler: nil) { _ in _ = fallback() }
        } else {
            _ = fallback()
        }
    }

    /// Hands a finished recording (CSV) to the iPhone, which keeps it in the Files app (week 2). Queued by the
    /// system, so it arrives even if the iPhone is away right now. A file that could not be handed over yet (the
    /// session was not up, or a transfer failed) stays in the watch's Recordings folder and is sent again by
    /// `sendUnsentRecordings` once the session is up.
    func sendRecording(_ url: URL, metadata: [String: Any]) {
        guard WCSession.isSupported() else { return }
        guard WCSession.default.activationState == .activated else {
            activate()
            return
        }
        WCSession.default.transferFile(url, metadata: metadata)
    }

    /// Every finished recording still on the watch that is not already on its way.
    @MainActor
    func sendUnsentRecordings() {
        guard WCSession.isSupported(), WCSession.default.activationState == .activated else { return }
        let session = WCSession.default
        let moving = Set(session.outstandingFileTransfers.map { $0.file.fileURL.lastPathComponent })
        for url in SensorRecorder.shared.finishedRecordings() where !moving.contains(url.lastPathComponent) {
            let label = url.deletingPathExtension().lastPathComponent.split(separator: "_").first.map(String.init) ?? ""
            session.transferFile(url, metadata: ["label": label])
        }
    }

    /// The transfer reached the iPhone (or failed). The original stays until the iPhone says it saved the file
    /// (`recordingSaved`), because a delivered file can still fail to be kept there.
    func session(_ session: WCSession, didFinish fileTransfer: WCSessionFileTransfer, error: Error?) {
        guard error != nil else { return }
        Task { @MainActor in
            SensorRecorder.shared.transferProblem = "iPhone으로 못 보냈어요. 1분 뒤 다시 보낼게요."
            self.retryLater()
        }
    }

    /// The iPhone's answer about one recording, by file name (the recording's id). Saving twice is harmless:
    /// a second "saved" finds nothing left to delete.
    func session(_ session: WCSession, didReceiveUserInfo userInfo: [String: Any]) {
        if let name = userInfo["recordingSaved"] as? String {
            Task { @MainActor in
                SensorRecorder.shared.delivered(name)
            }
        } else if let name = userInfo["recordingFailed"] as? String {
            Task { @MainActor in
                SensorRecorder.shared.transferProblem = "iPhone에 저장하지 못했어요(\(name)). 1분 뒤 다시 보낼게요."
                self.retryLater()
            }
        }
    }

    /// Sends the unsent recordings again in a minute (not at once, so a lasting failure does not spin).
    @MainActor
    private func retryLater() {
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(60))
            self.sendUnsentRecordings()
        }
    }
}
