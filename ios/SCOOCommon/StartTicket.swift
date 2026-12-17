import Foundation

/// Which try at starting something is still the current one. A failure, or a newer try, moves it on, so an older try
/// that is still waiting (on Health, say) finds out it is over and leaves the newer one alone.
struct StartTicket {
    private(set) var current = 0

    /// A new try; keep the number and ask `isCurrent` after each wait.
    mutating func begin() -> Int {
        current += 1
        return current
    }

    /// Whatever try is waiting is over (the thing it was starting failed).
    mutating func cancel() { current += 1 }

    func isCurrent(_ ticket: Int) -> Bool { ticket == current }
}
