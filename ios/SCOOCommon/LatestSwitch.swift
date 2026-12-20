import Foundation

/// Turns something shared on and off (the audio session) away from the main thread, so that the last request is the
/// state that stays. Requests are numbered where they are made (`StartTicket`-style, on the main actor); one that
/// reaches here after a newer one was applied is skipped, so a late "off" from an earlier stop cannot switch off the
/// audio a newer start just turned on, and a late "on" cannot come back after a stop.
actor LatestSwitch {
    private var applied = 0
    private let apply: @Sendable (Bool) throws -> Void

    init(apply: @escaping @Sendable (Bool) throws -> Void) {
        self.apply = apply
    }

    /// Applies `on` unless a newer request was applied already. Returns false when skipped.
    @discardableResult
    func set(_ on: Bool, request: Int) throws -> Bool {
        guard request > applied else { return false }
        applied = request
        try apply(on)
        return true
    }
}
