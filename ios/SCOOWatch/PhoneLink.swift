import SwiftUI
import WatchConnectivity

/// Who floats on the iPhone right now (name and picture), sent by the iPhone's `WatchBridge`.
/// Kept on the watch so it still shows at the pool when the iPhone is in the locker.
final class PhoneLink: NSObject, ObservableObject, WCSessionDelegate {
    static let shared = PhoneLink()

    @Published private(set) var name: String
    @Published private(set) var image: UIImage?

    private let defaults = UserDefaults.standard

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
    }

    func session(_ session: WCSession, didReceiveApplicationContext context: [String: Any]) {
        apply(context)
    }
}
