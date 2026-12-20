import Foundation
import WatchConnectivity

/// The iPhone end of the watch link.
/// - Sends who floats now (name and a small picture) to the Apple Watch app, so it swims with the same one. Only the
///   latest matters, so it goes as application context.
/// - Receives the watch's confirmed state (지금 상태 공유) and hands it to `ActivityShare`, which uploads it. The watch
///   uses `sendMessage` (wakes this app in the background) or, when the iPhone was away, application context.
/// - Receives labeled sensor recordings (`transferFile`, week 2) into `SensorRecordings`.
/// Does nothing without a paired watch app.
final class WatchBridge: NSObject, WCSessionDelegate {
    static let shared = WatchBridge()
    private var pending: [String: Any]?
    private var lastName: String?
    private var lastImage: Data?

    /// Called at launch so states and recordings from the watch arrive even before anything is sent to it.
    func activate() {
        guard WCSession.isSupported(), WCSession.default.activationState == .notActivated else { return }
        WCSession.default.delegate = self
        WCSession.default.activate()
    }

    func send(name: String, image: Data?) {
        guard WCSession.isSupported(), name != lastName || image != lastImage else { return }
        var context: [String: Any] = ["name": name]
        if let image { context["image"] = image }
        let session = WCSession.default
        guard session.activationState == .activated else {
            pending = context
            session.delegate = self
            session.activate()
            return
        }
        guard session.isPaired, session.isWatchAppInstalled else { return }
        do {
            try session.updateApplicationContext(context)
            lastName = name
            lastImage = image
        } catch {}
    }

    func session(_ session: WCSession, activationDidCompleteWith state: WCSessionActivationState, error: Error?) {
        guard state == .activated else { return }
        // A state the watch left while this app was not running.
        receive(session.receivedApplicationContext)
        guard let pending else { return }
        self.pending = nil
        DispatchQueue.main.async {
            self.send(name: pending["name"] as? String ?? "", image: pending["image"] as? Data)
        }
    }

    func session(_ session: WCSession, didReceiveMessage message: [String: Any]) {
        receive(message)
    }

    func session(_ session: WCSession, didReceiveApplicationContext applicationContext: [String: Any]) {
        receive(applicationContext)
    }

    func session(_ session: WCSession, didReceive file: WCSessionFile) {
        // The file is deleted when this returns, so it is moved now.
        SensorRecordings.keep(file.fileURL, metadata: file.metadata ?? [:])
    }

    private func receive(_ payload: [String: Any]) {
        guard let at = payload["at"] as? TimeInterval else { return }
        let date = Date(timeIntervalSince1970: at)
        if payload["activityOff"] as? Bool == true {
            Task { @MainActor in ActivityShare.shared.watchStopped(at: date) }
            return
        }
        guard let raw = payload["activity"] as? String, let activity = FriendActivity(rawValue: raw) else { return }
        let confidence = payload["confidence"] as? Double ?? 0.5
        Task { @MainActor in ActivityShare.shared.received(activity, confidence: confidence, at: date) }
    }

    func sessionDidBecomeInactive(_ session: WCSession) {}
    func sessionDidDeactivate(_ session: WCSession) { session.activate() }
}
