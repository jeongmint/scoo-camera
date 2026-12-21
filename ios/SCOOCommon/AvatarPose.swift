import Foundation

/// The friend avatar's motion, as plain numbers: a small rig (hips, spine, head, two arms and two legs, each with a
/// bend in the middle), one procedural clip per state, and a state machine that blends between them in 0.4 s, with
/// an in-between move where a straight blend would look wrong (standing ↔ sitting goes through a crouch, lying gets
/// up through sitting). RealityKit only applies the result (`AvatarScene`), so this part is tested on its own.
///
/// Units: the avatar is about 1 tall (hips at 0.5 when standing). Angles in radians; a positive pitch swings a limb
/// forward. The rig faces −Z at yaw 0; the pin camera looks from +Z (south when the map points north), so clips that
/// stay in place turn round (`facingViewer`) to show their face. Facing is world-anchored: the map's heading turns the
/// whole little scene, not the avatar.
enum AvatarJoint: Int, CaseIterable, Sendable {
    case spine, head
    case leftUpperArm, leftForearm, rightUpperArm, rightForearm
    case leftThigh, leftShin, rightThigh, rightShin
}

struct AvatarPose: Equatable, Sendable {
    /// Hips above the ground.
    var height: Float = 0.5
    /// Whole-body tilt: forward lean while running (+), lying on the back (−π/2).
    var bodyPitch: Float = 0
    /// Where the avatar is on its little loop (walking in place is never drawn as a real path) and which way it faces.
    var offsetX: Float = 0
    var offsetZ: Float = 0
    var yaw: Float = 0
    /// Per joint: pitch (forward swing) and roll (out to the side).
    var pitch = [Float](repeating: 0, count: AvatarJoint.allCases.count)
    var roll = [Float](repeating: 0, count: AvatarJoint.allCases.count)
    /// Breathing: chest scale above 1.
    var breath: Float = 0
    /// Which prop shows (stool, mat, bike, car); faded by the blend.
    var prop: AvatarProp = .none
    var propWeight: Float = 0

    subscript(pitch joint: AvatarJoint) -> Float {
        get { pitch[joint.rawValue] }
        set { pitch[joint.rawValue] = newValue }
    }

    subscript(roll joint: AvatarJoint) -> Float {
        get { roll[joint.rawValue] }
        set { roll[joint.rawValue] = newValue }
    }

    /// Straight blend from `a` (w = 0) to `b` (w = 1). The yaw takes the short way round.
    static func mix(_ a: AvatarPose, _ b: AvatarPose, _ w: Float) -> AvatarPose {
        func lerp(_ x: Float, _ y: Float) -> Float { x + (y - x) * w }
        var out = AvatarPose()
        out.height = lerp(a.height, b.height)
        out.bodyPitch = lerp(a.bodyPitch, b.bodyPitch)
        out.offsetX = lerp(a.offsetX, b.offsetX)
        out.offsetZ = lerp(a.offsetZ, b.offsetZ)
        var turn = (b.yaw - a.yaw).truncatingRemainder(dividingBy: 2 * .pi)
        if turn > .pi { turn -= 2 * .pi } else if turn < -.pi { turn += 2 * .pi }
        out.yaw = a.yaw + turn * w
        out.pitch = zip(a.pitch, b.pitch).map { lerp($0, $1) }
        out.roll = zip(a.roll, b.roll).map { lerp($0, $1) }
        out.breath = lerp(a.breath, b.breath)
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
}

enum AvatarProp: String, Sendable { case none, stool, mat, bike, car }

/// One clip: a state, or an in-between move used only inside transitions.
enum AvatarClip: Equatable, Sendable {
    case state(FriendActivity?)
    case crouch

    /// Yaw that turns the rig (facing −Z) toward the pin camera (+Z).
    static let facingViewer: Float = .pi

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
            case .walking: Self.stride(t, period: 1.1, swing: 0.5, knee: 0.7, lean: 0.04, bob: 0.02, loop: 0.35, lap: 12)
            case .running: Self.stride(t, period: 0.62, swing: 0.85, knee: 1.5, lean: 0.18, bob: 0.05, loop: 0.45, lap: 5)
            case .cycling: Self.cycling(t)
            case .vehicle: Self.vehicle(t)
            case .exercising: Self.exercising(t)
            case .standing, .unknown, nil: Self.standing(t)
            }
        }
    }

    private static func breathing(_ t: Double, period: Double = 4) -> Float {
        Float(0.5 + 0.5 * sin(2 * .pi * t / period))
    }

    static func standing(_ t: Double) -> AvatarPose {
        var pose = AvatarPose()
        pose.yaw = facingViewer
        let breath = breathing(t)
        pose.breath = breath * 0.04
        pose[pitch: .spine] = -0.02 * breath
        pose[pitch: .head] = 0.03 * breath
        // Arms hang a little away from the body and sway with the breath.
        pose[roll: .leftUpperArm] = 0.12 + 0.02 * breath
        pose[roll: .rightUpperArm] = -0.12 - 0.02 * breath
        pose[pitch: .leftForearm] = 0.12
        pose[pitch: .rightForearm] = 0.12
        return pose
    }

    static func crouch() -> AvatarPose {
        var pose = AvatarPose()
        pose.yaw = facingViewer
        pose.height = 0.36
        pose.bodyPitch = 0.35
        pose[pitch: .leftThigh] = 1.1
        pose[pitch: .rightThigh] = 1.1
        pose[pitch: .leftShin] = -1.3
        pose[pitch: .rightShin] = -1.3
        pose[pitch: .leftUpperArm] = 0.7
        pose[pitch: .rightUpperArm] = 0.7
        pose[pitch: .head] = -0.2
        pose.prop = .stool
        pose.propWeight = 1
        return pose
    }

    static func sitting(_ t: Double) -> AvatarPose {
        var pose = AvatarPose()
        pose.yaw = facingViewer
        let breath = breathing(t)
        pose.height = 0.27
        pose.breath = breath * 0.04
        pose[pitch: .spine] = -0.03 * breath
        // Thighs flat, shins straight down, hands on the knees.
        pose[pitch: .leftThigh] = .pi / 2
        pose[pitch: .rightThigh] = .pi / 2
        pose[pitch: .leftShin] = -.pi / 2
        pose[pitch: .rightShin] = -.pi / 2
        pose[pitch: .leftUpperArm] = 0.35
        pose[pitch: .rightUpperArm] = 0.35
        pose[pitch: .leftForearm] = 0.9
        pose[pitch: .rightForearm] = 0.9
        pose[pitch: .head] = 0.05 * Float(sin(2 * .pi * t / 9))
        pose.prop = .stool
        pose.propWeight = 1
        return pose
    }

    static func lying(_ t: Double) -> AvatarPose {
        var pose = AvatarPose()
        let breath = breathing(t, period: 5)
        // Yaw 0: on the back, head toward the camera, face up.
        pose.height = 0.12
        pose.bodyPitch = -.pi / 2
        pose.breath = breath * 0.06
        pose[roll: .leftUpperArm] = 0.25
        pose[roll: .rightUpperArm] = -0.25
        pose[roll: .leftThigh] = 0.08
        pose[roll: .rightThigh] = -0.08
        pose[pitch: .head] = 0.15
        pose.prop = .mat
        pose.propWeight = 1
        return pose
    }

    /// Walking and running: legs and arms swing in opposition, knees bend on the back swing, and the avatar goes
    /// round a small loop (`loop` radius, one lap in `lap` seconds) facing where it goes.
    static func stride(_ t: Double, period: Double, swing: Float, knee: Float, lean: Float, bob: Float, loop: Float, lap: Double) -> AvatarPose {
        var pose = AvatarPose()
        let phase = 2 * Double.pi * t / period
        let s = Float(sin(phase))
        pose.height = 0.5 - bob + bob * abs(Float(cos(phase)))
        pose.bodyPitch = lean
        pose[pitch: .leftThigh] = swing * s
        pose[pitch: .rightThigh] = -swing * s
        // The knee bends while the leg travels back (and lifts in front when running fast).
        pose[pitch: .leftShin] = -knee * max(0, Float(sin(phase - .pi / 2)))
        pose[pitch: .rightShin] = -knee * max(0, Float(sin(phase + .pi / 2)))
        pose[pitch: .leftUpperArm] = -swing * 0.8 * s
        pose[pitch: .rightUpperArm] = swing * 0.8 * s
        let elbow: Float = knee > 1 ? 1.3 : 0.35
        pose[pitch: .leftForearm] = elbow
        pose[pitch: .rightForearm] = elbow
        pose[roll: .leftUpperArm] = 0.08
        pose[roll: .rightUpperArm] = -0.08
        loopAround(&pose, t: t, radius: loop, lap: lap)
        return pose
    }

    static func cycling(_ t: Double) -> AvatarPose {
        var pose = AvatarPose()
        let phase = 2 * Double.pi * t / 0.9
        pose.height = 0.45
        pose.bodyPitch = 0.35
        // Pedals: each thigh rises and falls, each knee follows a quarter turn later.
        pose[pitch: .leftThigh] = 1.1 + 0.35 * Float(sin(phase))
        pose[pitch: .rightThigh] = 1.1 + 0.35 * Float(sin(phase + .pi))
        pose[pitch: .leftShin] = -1.2 - 0.35 * Float(sin(phase + .pi / 2))
        pose[pitch: .rightShin] = -1.2 - 0.35 * Float(sin(phase + 3 * .pi / 2))
        pose[pitch: .leftUpperArm] = 0.95
        pose[pitch: .rightUpperArm] = 0.95
        pose[pitch: .leftForearm] = 0.2
        pose[pitch: .rightForearm] = 0.2
        pose.prop = .bike
        pose.propWeight = 1
        loopAround(&pose, t: t, radius: 0.5, lap: 6)
        return pose
    }

    static func vehicle(_ t: Double) -> AvatarPose {
        var pose = sitting(t)
        pose.height = 0.3 + 0.008 * Float(sin(2 * .pi * t / 0.35))
        pose[pitch: .leftUpperArm] = 0.9
        pose[pitch: .rightUpperArm] = 0.9
        pose[pitch: .leftForearm] = 0.3
        pose[pitch: .rightForearm] = 0.3
        pose.prop = .car
        pose.propWeight = 1
        loopAround(&pose, t: t, radius: 0.55, lap: 5)
        return pose
    }

    /// 운동 중 (whatever the workout): jumping jacks in place, facing the viewer.
    static func exercising(_ t: Double) -> AvatarPose {
        var pose = AvatarPose()
        pose.yaw = facingViewer
        // 0 (arms down, feet together) … 1 (arms overhead, feet apart), eased at both ends.
        let open = Float(0.5 - 0.5 * cos(2 * .pi * t / 0.8))
        pose.height = 0.5 + 0.05 * Float(abs(sin(2 * .pi * t / 0.8)))
        pose.breath = 0.04
        pose[roll: .leftUpperArm] = 0.12 + 2.5 * open
        pose[roll: .rightUpperArm] = -0.12 - 2.5 * open
        pose[pitch: .leftForearm] = 0.12 * (1 - open)
        pose[pitch: .rightForearm] = 0.12 * (1 - open)
        pose[roll: .leftThigh] = 0.3 * open
        pose[roll: .rightThigh] = -0.3 * open
        return pose
    }

    /// Counter-clockwise seen from above, facing along the loop.
    private static func loopAround(_ pose: inout AvatarPose, t: Double, radius: Float, lap: Double) {
        let angle = Float(2 * Double.pi * t / lap)
        pose.offsetX = radius * cos(angle)
        pose.offsetZ = -radius * sin(angle)
        // At yaw 0 the avatar faces −Z; turned by `yaw` about +Y it faces (−sin yaw, −cos yaw), the loop's tangent.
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
    static let cameraDistance: Float = 2.9
    /// Where the camera looks: a bit below the standing figure's chest.
    static let lookHeight: Float = 0.4
}
