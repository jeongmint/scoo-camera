import Foundation

/// Agreement to send what is said in talk mode to an outside AI (OpenAI, through the SCOO server).
/// Asked once before the first reply that would leave the iPhone; nothing is sent without it. iPhones with the
/// on-device model (Apple Intelligence) never need it: their replies stay on the iPhone.
enum AIConsent {
    /// Bump when what is sent, or to whom, changes: everyone is asked again.
    static let version = 1
    private static let versionKey = "aiTalkConsentVersion"
    private static let dateKey = "aiTalkConsentDate"

    static func given(_ defaults: UserDefaults = .standard) -> Bool { defaults.integer(forKey: versionKey) >= version }

    /// When the user agreed (for the settings page), nil if not.
    static func date(_ defaults: UserDefaults = .standard) -> Date? {
        guard given(defaults) else { return nil }
        let seconds = defaults.double(forKey: dateKey)
        return seconds > 0 ? Date(timeIntervalSince1970: seconds) : nil
    }

    static func agree(_ defaults: UserDefaults = .standard, now: Date = Date()) {
        defaults.set(version, forKey: versionKey)
        defaults.set(now.timeIntervalSince1970, forKey: dateKey)
    }

    /// Turning AI replies off takes the agreement back; turning them on again asks again.
    static func withdraw(_ defaults: UserDefaults = .standard) {
        defaults.removeObject(forKey: versionKey)
        defaults.removeObject(forKey: dateKey)
    }

    /// Whether to ask before talking: AI replies are on, this iPhone has no on-device model, and no agreement yet.
    static func needsAsking(aiOn: Bool, onDevice: Bool, defaults: UserDefaults = .standard) -> Bool {
        aiOn && !onDevice && !given(defaults)
    }

    /// Whether replies may go to the server AI now.
    static func mayUseServer(aiOn: Bool, defaults: UserDefaults = .standard) -> Bool { aiOn && given(defaults) }
}
