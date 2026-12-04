import Foundation
import WatchConnectivity

/// Sends who floats now (name and a small picture) to the Apple Watch app, so it swims with the same one.
/// Only the latest matters, so it goes as application context. Does nothing without a paired watch app.
final class WatchBridge: NSObject, WCSessionDelegate {
    static let shared = WatchBridge()
    private var pending: [String: Any]?
    private var lastName: String?
    private var lastImage: Data?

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
        guard state == .activated, let pending else { return }
        self.pending = nil
        DispatchQueue.main.async {
            self.send(name: pending["name"] as? String ?? "", image: pending["image"] as? Data)
        }
    }

    func sessionDidBecomeInactive(_ session: WCSession) {}
    func sessionDidDeactivate(_ session: WCSession) { session.activate() }
}
