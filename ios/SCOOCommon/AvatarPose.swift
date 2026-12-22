import Foundation

/// A Mori's motion on the map, as plain numbers: the whole body hops, leans, tips over and squashes (a Mori is one
/// soft ball, with no arms or legs to swing), one procedural clip per state, and a state machine that blends between
/// them in 0.4 s, with an in-between move where a straight blend would look wrong (standing ↔ sitting goes through a
/// crouch, lying gets up through sitting). RealityKit only applies the result (`MoriFigure`), so this part is tested
/// on its own.
///
/// Units: a Mori fills a square of side `AvatarFraming.moriSize`. Angles in radians. The figure faces −Z at yaw 0; the
/// pin camera looks from +Z (south when the map points north), so clips that stay in place turn round
/// (`facingViewer`) to show their face. Facing is world-anchored: the map's heading turns the whole little scene, not
/// the figure.
struct AvatarPose: Equatable, Sendable {
    /// The body's lowest point above the ground (a hop, a cushion, a saddle).
    var lift: Float = 0
    /// Forward tip (+), in the direction it faces.
    var lean: Float = 0
    /// Sideways tip: the waddle, or lying on its side.
    var tilt: Float = 0
    /// Flattened (+) or stretched (−), as a share of its height; it widens or narrows to match.
    var squash: Float = 0
    /// Eyes open (1) … shut (0).
    var eyes: Float = 1
    /// Where it is on its little loop (walking in place is never drawn as a real path) and which way it faces.
    var offsetX: Float = 0
    var offsetZ: Float = 0
    var yaw: Float = 0
    /// Which prop shows (cushion, mat, bike, car); faded by the blend.
    var prop: AvatarProp = .none
    var propWeight: Float = 0

    /// Straight blend from `a` (w = 0) to `b` (w = 1). The yaw takes the short way round.
    static func mix(_ a: AvatarPose, _ b: AvatarPose, _ w: Float) -> AvatarPose {
        func lerp(_ x: Float, _ y: Float) -> Float { x + (y - x) * w }
        var out = AvatarPose()
        out.lift = lerp(a.lift, b.lift)
        out.lean = lerp(a.lean, b.lean)
        out.tilt = lerp(a.tilt, b.tilt)
        out.squash = lerp(a.squash, b.squash)
        out.eyes = lerp(a.eyes, b.eyes)
        out.offsetX = lerp(a.offsetX, b.offsetX)
        out.offsetZ = lerp(a.offsetZ, b.offsetZ)
        var turn = (b.yaw - a.yaw).truncatingRemainder(dividingBy: 2 * .pi)
        if turn > .pi { turn -= 2 * .pi } else if turn < -.pi { turn += 2 * .pi }
        out.yaw = a.yaw + turn * w
        // The prop of whichever side weighs more, faded in and out around the middle.
        if a.prop == b.prop {
            out.prop = a.prop
            out.propWeight = lerp(a.propWeight, b.propWeight)
        } else if w < 0.5 {
            out.prop = a.prop
            out.propWeight = a.propWeight * (1 - 2 * w)
        } else {
            out.prop = b.prop
            out.propWeight = b.propWeight * (2 * w - 1)
        }
        return out
    }

    /// How high the body's center sits so that its lowest point is at `lift`: an upright ball rests on its bottom, one
    /// lying on its side on its flank. `half` is half the body's width, height and depth.
    func centerHeight(half: SIMD3<Float>) -> Float {
        let tall = half.y * (1 - squash), wide = half.x * (1 + squash / 2), deep = half.z * (1 + squash / 2)
        let side = SIMD2(wide * sin(tilt), tall * cos(tilt))
        let upright = (side.x * side.x + side.y * side.y).squareRoot()
        let front = SIMD2(deep * sin(lean), upright * cos(lean))
        return lift + (front.x * front.x + front.y * front.y).squareRoot()
    }
}

enum AvatarProp: String, Sendable { case none, cushion, mat, bike, car }

/// One clip: a state, or an in-between move used only inside transitions.
enum AvatarClip: Equatable, Sendable {
    case state(FriendActivity?)
    case crouch

    /// Yaw that turns the figure (facing −Z) toward the pin camera (+Z).
    static let facingViewer: Float = .pi
    /// In place it looks up a little, at the camera above it.
    static let lookUp: Float = -0.36
    /// The top of the cushion, the mat, the bike's saddle and the car's seat.
    static let cushionTop: Float = 0.12, matTop: Float = 0.05, saddle: Float = 0.3, seat: Float = 0.2

    /// How long an in-between move plays before the next clip starts blending in.
    var hold: Double {
        switch self {
        case .crouch: 0.45
        case .state: 0.7
        }
    }

    /// The pose at time `t` (seconds, any origin: clips loop).
    func pose(at t: Double) -> AvatarPose {
        switch self {
        case .crouch: Self.crouch()
        case .state(let activity):
            switch activity {
            case .sitting: Self.sitting(t)
            case .lying: Self.lying(t)
            case .walking: Self.stride(t, period: 1.1, waddle: 0.16, lean: 0.05, hop: 0.05, land: 0.05, loop: 0.24, lap: 12)
            case .running: Self.stride(t, period: 0.62, waddle: 0.09, lean: 0.28, hop: 0.14, land: 0.14, loop: 0.3, lap: 5)
            case .cycling: Self.cycling(t)
            case .vehicle: Self.vehicle(t)
            case .exercising: Self.exercising(t)
            case .standing, .unknown, nil: Self.standing(t)
            }
        }
    }

    private static func wave(_ t: Double, period: Double, shift: Double = 0) -> Float {
        Float(sin(2 * .pi * t / period + shift))
    }

    /// A quick blink every few seconds.
    static func blink(_ t: Double, every: Double = 3.7) -> Float {
        let phase = t.truncatingRemainder(dividingBy: every)
        guard phase >= 0, phase < 0.2 else { return 1 }
        return max(0.1, abs(Float(phase) - 0.1) / 0.1)
    }

    static func standing(_ t: Double) -> AvatarPose {
        var pose = AvatarPose()
        pose.yaw = facingViewer
        pose.lean = lookUp
        pose.squash = 0.025 * wave(t, period: 3)
        pose.tilt = 0.04 * wave(t, period: 5)
        pose.eyes = blink(t)
        return pose
    }

    static func crouch() -> AvatarPose {
        var pose = AvatarPose()
        pose.yaw = facingViewer
        pose.lift = cushionTop / 2
        pose.squash = 0.28
        pose.lean = lookUp / 2
        pose.prop = .cushion
        pose.propWeight = 1
        return pose
    }

    /// Settled on a cushion, a little flat, looking slowly from side to side.
    static func sitting(_ t: Double) -> AvatarPose {
        var pose = AvatarPose()
        pose.yaw = facingViewer + 0.18 * wave(t, period: 9)
        pose.lift = cushionTop
        pose.lean = lookUp
        pose.squash = 0.11 + 0.02 * wave(t, period: 4)
        pose.eyes = blink(t)
        pose.prop = .cushion
        pose.propWeight = 1
        return pose
    }

    /// Asleep on its side on a mat, the face still toward the viewer.
    static func lying(_ t: Double) -> AvatarPose {
        var pose = AvatarPose()
        pose.yaw = facingViewer
        pose.lift = matTop
        pose.lean = lookUp
        pose.tilt = 1.35
        pose.squash = 0.035 * wave(t, period: 5)
        pose.eyes = 0.1
        pose.prop = .mat
        pose.propWeight = 1
        return pose
    }

    /// Walking and running: a hop per step, tipping to one side and then the other, flat for a moment as it lands,
    /// going round a small loop (`loop` radius, one lap in `lap` seconds) facing where it goes.
    static func stride(_ t: Double, period: Double, waddle: Float, lean: Float, hop: Float, land: Float, loop: Float, lap: Double) -> AvatarPose {
        var pose = AvatarPose()
        let step = wave(t, period: period)
        let up = abs(step)
        pose.lift = hop * up
        pose.tilt = waddle * step
        pose.lean = lean
        pose.squash = land * (1 - up) * (1 - up) - land * 0.4 * up
        pose.eyes = blink(t)
        loopAround(&pose, t: t, radius: loop, lap: lap)
        return pose
    }

    static func cycling(_ t: Double) -> AvatarPose {
        var pose = AvatarPose()
        pose.lift = saddle
        pose.lean = 0.16
        // Pushing the pedals one after the other.
        pose.tilt = 0.09 * wave(t, period: 0.9)
        pose.squash = 0.03 * abs(wave(t, period: 0.9))
        pose.eyes = blink(t)
        pose.prop = .bike
        pose.propWeight = 1
        loopAround(&pose, t: t, radius: 0.3, lap: 6)
        return pose
    }

    static func vehicle(_ t: Double) -> AvatarPose {
        var pose = AvatarPose()
        pose.lift = seat + 0.008 * wave(t, period: 0.35)
        pose.squash = 0.06
        pose.tilt = 0.03 * wave(t, period: 1.7)
        pose.eyes = blink(t)
        pose.prop = .car
        pose.propWeight = 1
        loopAround(&pose, t: t, radius: 0.3, lap: 5)
        return pose
    }

    /// 운동 중 (whatever the workout): jumping in place, facing the viewer: flat on the ground, long in the air.
    static func exercising(_ t: Double) -> AvatarPose {
        var pose = AvatarPose()
        pose.yaw = facingViewer
        pose.lean = lookUp
        let beat = wave(t, period: 0.8)
        let air = max(0, beat), ground = max(0, -beat)
        pose.lift = 0.26 * air
        pose.squash = 0.24 * ground - 0.1 * air
        pose.tilt = 0.12 * air * (Int((t / 0.8).rounded(.down)) % 2 == 0 ? 1 : -1)
        return pose
    }

    /// Counter-clockwise seen from above, facing along the loop.
    private static func loopAround(_ pose: inout AvatarPose, t: Double, radius: Float, lap: Double) {
        let angle = Float(2 * Double.pi * t / lap)
        pose.offsetX = radius * cos(angle)
        pose.offsetZ = -radius * sin(angle)
        // At yaw 0 the figure faces −Z; turned by `yaw` about +Y it faces (−sin yaw, −cos yaw), the loop's tangent.
        pose.yaw = angle
    }
}

/// Which clip plays and the 0.4-second blends between them. Call `set` when the friend's state changes and
/// `pose(at:)` every frame; `advance(to:)` moves past in-between moves once they have played.
struct AvatarAnimator: Sendable {
    static let blend: Double = 0.4

    private(set) var current: AvatarClip
    private var previous: AvatarClip?
    /// Where a blend was when a new one interrupted it, so the avatar never jumps.
    private var frozen: AvatarPose?
    private var changedAt: Double
    /// Clips still to come (after an in-between move).
    private(set) var queue: [AvatarClip] = []

    init(_ activity: FriendActivity?, at t: Double) {
        current = .state(activity)
        changedAt = t - Self.blend
    }

    /// The state to end up in. Does nothing if it is already where things are heading.
    mutating func set(_ activity: FriendActivity?, at t: Double) {
        let target = AvatarClip.state(activity)
        guard (queue.last ?? current) != target else { return }
        let from = queue.isEmpty ? current : (queue.last ?? current)
        queue = Self.route(from: from, to: target)
        if queue.isEmpty { return }
        start(queue.removeFirst(), at: t)
    }

    /// Steps through in-between moves whose time is up.
    mutating func advance(to t: Double) {
        while !queue.isEmpty, t - changedAt >= max(current.hold, Self.blend) {
            start(queue.removeFirst(), at: changedAt + max(current.hold, Self.blend))
        }
    }

    func pose(at t: Double) -> AvatarPose {
        let target = current.pose(at: t)
        guard let previous else { return target }
        let w = min(max((t - changedAt) / Self.blend, 0), 1)
        if w >= 1 { return target }
        // Smoothstep so blends ease in and out.
        let eased = Float(w * w * (3 - 2 * w))
        return AvatarPose.mix(frozen ?? previous.pose(at: t), target, eased)
    }

    /// The clips that take `from` to `to`: in-between moves first, the target last.
    static func route(from: AvatarClip, to: AvatarClip) -> [AvatarClip] {
        func posture(_ clip: AvatarClip) -> FriendActivity? {
            if case .state(let activity) = clip { return activity ?? .standing }
            return nil
        }
        let upright: Set<FriendActivity> = [.standing, .unknown, .walking, .running, .exercising]
        switch (posture(from), posture(to)) {
        case (let a?, .sitting?) where upright.contains(a): return [.crouch, to]
        case (.sitting?, let b?) where upright.contains(b): return [.crouch, to]
        case (let a?, .lying?) where upright.contains(a): return [.crouch, .state(.sitting), to]
        case (.lying?, let b?) where upright.contains(b): return [.state(.sitting), .crouch, to]
        default: return [to]
        }
    }

    private mutating func start(_ clip: AvatarClip, at t: Double) {
        frozen = t - changedAt < Self.blend ? pose(at: t) : nil
        previous = current
        current = clip
        changedAt = t
    }
}

/// How a friend pin is framed on the map guestbook. Pure numbers, so they are tested without RealityKit.
enum AvatarFraming {
    /// The pin's side in points for a map camera `distance` meters away: 84 when the map shows a neighborhood
    /// (1.2 km and farther), growing as the user zooms in, up to 200.
    static func pinSide(mapDistance distance: Double) -> Double {
        guard distance.isFinite, distance > 0 else { return 84 }
        return min(200, max(84, 84 * (1_200 / distance).squareRoot()))
    }

    /// The little camera's angle above the ground, degrees: 45° over a flat map, lower as the map tilts.
    static func elevation(mapPitch pitch: Double) -> Double {
        max(22, min(45, 45 - pitch * 0.4))
    }

    /// Distance from the little camera to the figure (its loops stay inside the frame at this distance).
    static let cameraDistance: Float = 2.75
    /// Where the camera looks: about a standing Mori's chin.
    static let lookHeight: Float = 0.36
    /// A Mori's longer side (width or height) in the little scene.
    static let moriSize: Float = 0.76
}
