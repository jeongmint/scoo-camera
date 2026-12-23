import Foundation

/// How Mori shows a state on the watch's 내 상태 page: its picture, moved as a whole, with a 3D-rendered prop. The same
/// ideas as the map's `AvatarPose` (a cushion to sit on, a mat to lie on, …), for a picture instead of a model.
/// Lengths are in parts of the scene's height.
struct StatusPose: Equatable, Sendable {
    enum Prop: Equatable, Sendable { case none, cushion, mat, bike, car }

    /// Mori's height.
    var size: Double = 0.78
    /// How far its lowest point is above the scene's bottom.
    var lift: Double = 0.06
    /// How far it is to the right of the middle.
    var side: Double = 0
    /// Clockwise.
    var degrees: Double = 0
    /// Taller (above 1) or squashed; it gets as much narrower or wider.
    var stretch: Double = 1
    var prop: Prop = .none

    init(_ activity: FriendActivity, at t: Double) {
        let breath = sin(t * 2.1)
        switch activity {
        case .lying:
            // On its side, its head on the pillow, breathing slowly.
            prop = .mat
            size = 0.66
            lift = 0.12
            side = -0.24
            degrees = -82
            stretch = 1 + 0.025 * sin(t * 1.3)
        case .sitting:
            prop = .cushion
            size = 0.7
            lift = 0.2
            stretch = 0.95 + 0.015 * breath
        case .standing, .unknown:
            stretch = 1 + 0.02 * breath
        case .walking:
            // Waddles from side to side.
            let wave = sin(t * .pi * 1.6)
            degrees = 7 * wave
            lift += 0.05 * abs(wave)
        case .running, .exercising:
            // Hops, squashing as it lands.
            let wave = sin(t * .pi * (activity == .running ? 2.4 : 1.6))
            let hop = abs(wave)
            size = 0.72
            lift += (activity == .running ? 0.12 : 0.18) * hop
            degrees = activity == .running ? 6 + 2 * wave : 0
            stretch = 1 - 0.08 * max(0, 1 - hop * 5)
        case .cycling:
            prop = .bike
            size = 0.56
            lift = 0.36 + 0.015 * sin(t * 2 * .pi)
            degrees = 6
        case .vehicle:
            // Looks out over the car, shaken a little by the road.
            prop = .car
            size = 0.62
            lift = 0.36 + 0.012 * sin(t * 9)
        }
    }
}
