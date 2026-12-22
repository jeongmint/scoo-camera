import Foundation

/// How a Mori up close moves, as plain numbers (tested without RealityKit): it breathes, looks slowly from side to side
/// and blinks, and its face answers the photo. The hop and the squish are `FloatingFriend`'s.
struct MoriMotion: Equatable {
    /// Height against its own (breathing, chewing); the width does the opposite.
    var stretch: Float = 1
    /// Turned to its left (+), radians.
    var yaw: Float = 0
    /// Looking up (−) or down (+).
    var nod: Float = 0
    /// Eyes open 1 … shut near 0, and how big they are.
    var open: Float = 1
    var eyes: Float = 1

    /// `since`: seconds since the expression began. `calm`: 동작 줄이기, only the face moves.
    static func at(_ t: Double, expression: MoriExpression, since: Double, calm: Bool = false) -> MoriMotion {
        func wave(_ period: Double) -> Float { Float(sin(2 * .pi * t / period)) }
        var motion = MoriMotion()
        if !calm {
            motion.stretch = 1 + 0.018 * wave(3)
            motion.yaw = 0.22 * wave(7)
            motion.nod = 0.03 * wave(4.3)
        }
        motion.open = AvatarClip.blink(t)
        // Into the face over a tenth of a second.
        let on = Float(min(1, max(0, since / 0.1)))
        func ease(_ from: Float, _ to: Float) -> Float { from + (to - from) * on }
        switch expression {
        case .normal: break
        case .shutter: motion.open = ease(motion.open, 0.1)
        case .surprised:
            motion.open = 1
            motion.eyes = ease(1, 1.35)
        case .smile: motion.open = ease(motion.open, 0.3)
        case .awe:
            motion.open = 1
            motion.eyes = ease(1, 1.2)
            if !calm { motion.nod = ease(motion.nod, -0.14) }
        case .yum:
            motion.open = ease(motion.open, 0.35)
            if !calm { motion.stretch = 1 + 0.045 * Float(sin(2 * .pi * since / 0.32)) * on }
        }
        // Facing the camera while it is being photographed or reacts.
        if expression != .normal { motion.yaw *= 1 - on }
        return motion
    }
}
