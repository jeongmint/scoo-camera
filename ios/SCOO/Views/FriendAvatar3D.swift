import SwiftUI
import RealityKit
import UIKit

/// 지도 위 3D 아바타 (방식 A): a tiny RealityKit scene inside a map annotation. Each friend gets a low-poly figure
/// (about 30 boxes and spheres, well under 2,000 vertices) driven by `AvatarAnimator` — one procedural clip per
/// state, 0.4-second blends, a crouch between standing and sitting — through a RealityKit system that runs every
/// frame. The little scene is anchored to the world: the map's heading turns it and the map's pitch lowers the
/// camera, so a walking friend's loop stays put on the ground while the map rotates.
///
/// Drawn with `ARView` in non-AR mode rather than `RealityView`: it runs on iOS 17 (the app's minimum) and has a
/// known way to a transparent background (`environment.background = .color(.clear)`).
///
/// Ready for a real character: put `Avatar-standing.usdz` (model + its idle) and `Avatar-<state>.usdz` for the
/// others (same skeleton, one animation each, e.g. Mixamo → Blender → USDZ) in `ios/SCOO/Resources/Avatar/`, and
/// the files' animations play instead of the procedural rig, with the same 0.4-second transitions.
struct FriendAvatar3D: UIViewRepresentable {
    let activity: FriendActivity?
    /// Seeds the friend's color.
    let seed: UUID
    /// Map camera heading (degrees clockwise from north) and pitch (degrees from straight down).
    let heading: Double
    let pitch: Double

    func makeUIView(context: Context) -> ARView {
        AvatarScene.registerOnce()
        let view = ARView(frame: .zero, cameraMode: .nonAR, automaticallyConfigureSession: false)
        view.environment.background = .color(.clear)
        view.backgroundColor = .clear
        view.isOpaque = false
        view.isUserInteractionEnabled = false
        // Nothing camera-like is needed for a tiny figure: fewer passes, less GPU per pin.
        view.renderOptions = [.disableMotionBlur, .disableDepthOfField, .disableCameraGrain, .disableHDR,
                              .disableAREnvironmentLighting, .disablePersonOcclusion, .disableGroundingShadows]
        let scene = AvatarScene(seed: seed, activity: activity)
        view.scene.addAnchor(scene.anchor)
        context.coordinator.scene = scene
        scene.aim(heading: heading, pitch: pitch)
        return view
    }

    func updateUIView(_ view: ARView, context: Context) {
        context.coordinator.scene?.show(activity)
        context.coordinator.scene?.aim(heading: heading, pitch: pitch)
    }

    static func dismantleUIView(_ view: ARView, coordinator: Coordinator) {
        view.scene.anchors.removeAll()
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    final class Coordinator {
        var scene: AvatarScene?
    }
}

/// The entities of one avatar: a world root (turned by the map's heading), a mover (its place on the loop), the
/// body's joints, the props, a soft shadow and the camera.
final class AvatarScene {
    let anchor = AnchorEntity(world: .zero)
    private let world = Entity()
    private let camera = PerspectiveCamera()
    private let figure: Entity

    private static var registered = false

    static func registerOnce() {
        guard !registered else { return }
        registered = true
        AvatarComponent.registerComponent()
        AvatarSystem.registerSystem()
    }

    init(seed: UUID, activity: FriendActivity?) {
        let animator = AvatarAnimator(activity, at: 0)
        if let usdz = UsdzAvatar.load() {
            var component = AvatarComponent(animator: animator)
            component.usdz = usdz
            usdz.root.components.set(component)
            usdz.play(activity, transition: 0)
            figure = usdz.root
        } else {
            figure = AvatarRig.build(tint: Self.tint(for: seed), animator: animator)
        }
        anchor.addChild(world)
        anchor.addChild(camera)
        camera.camera.fieldOfViewInDegrees = 34
        // A key light from the front left, above; the default image-based light fills the rest.
        let sun = DirectionalLight()
        sun.light.intensity = 2_500
        sun.look(at: .zero, from: [-1.5, 3, 2], relativeTo: nil)
        anchor.addChild(sun)
        world.addChild(Self.shadow())
        world.addChild(figure)
    }

    func show(_ activity: FriendActivity?) {
        guard var component = figure.components[AvatarComponent.self], component.requested != activity else { return }
        component.requested = activity
        component.hasRequest = true
        figure.components.set(component)
    }

    /// Follows the map: the heading turns the ground (north stays where the map's north is), the pitch moves the
    /// camera from 45° above (flat map) down to 22° (map tilted all the way). Close enough that the figure fills
    /// most of the pin (`AvatarFraming`).
    func aim(heading: Double, pitch: Double) {
        world.orientation = simd_quatf(angle: Float(heading * .pi / 180), axis: [0, 1, 0])
        let elevation = Float(AvatarFraming.elevation(mapPitch: pitch) * .pi / 180)
        let distance = AvatarFraming.cameraDistance
        let target: SIMD3<Float> = [0, AvatarFraming.lookHeight, 0]
        camera.look(at: target, from: target + [0, distance * sin(elevation), distance * cos(elevation)], relativeTo: nil)
    }

    private static func shadow() -> Entity {
        var material = UnlitMaterial(color: .black)
        material.blending = .transparent(opacity: 0.22)
        let disc = ModelEntity(mesh: .generateSphere(radius: 0.55), materials: [material])
        disc.scale = [1, 0.015, 1]
        disc.position.y = 0.005
        return disc
    }

    /// A friend keeps one soft color (from their account id), so two friends are told apart.
    static func tint(for seed: UUID) -> UIColor {
        let palette: [UIColor] = [
            UIColor(red: 0.42, green: 0.62, blue: 0.47, alpha: 1), UIColor(red: 0.93, green: 0.62, blue: 0.45, alpha: 1),
            UIColor(red: 0.47, green: 0.60, blue: 0.85, alpha: 1), UIColor(red: 0.86, green: 0.55, blue: 0.66, alpha: 1),
            UIColor(red: 0.95, green: 0.78, blue: 0.40, alpha: 1), UIColor(red: 0.62, green: 0.52, blue: 0.82, alpha: 1),
        ]
        let value = seed.uuid.0 ^ seed.uuid.5 ^ seed.uuid.15
        return palette[Int(value) % palette.count]
    }
}

// MARK: - The procedural rig

/// Builds the figure: hips → spine → head, shoulders → upper arms → elbows → forearms, hips → thighs → knees → shins.
/// Every joint is a pivot entity at the joint; the mesh hangs off it, so a rotation swings the limb about the joint.
enum AvatarRig {
    struct Joints {
        var mover: Entity
        var hips: Entity
        var torso: Entity
        var joints: [AvatarJoint: Entity]
        var props: [AvatarProp: Entity]
    }

    static func build(tint: UIColor, animator: AvatarAnimator) -> Entity {
        let mover = Entity()
        let hips = Entity()
        mover.addChild(hips)
        let body = SimpleMaterial(color: tint, roughness: 0.6, isMetallic: false)
        let skin = SimpleMaterial(color: UIColor(red: 0.98, green: 0.91, blue: 0.84, alpha: 1), roughness: 0.7, isMetallic: false)
        let dark = SimpleMaterial(color: UIColor(white: 0.22, alpha: 1), roughness: 0.8, isMetallic: false)
        let legs = SimpleMaterial(color: tint.darker(0.65), roughness: 0.7, isMetallic: false)

        func pivot(_ parent: Entity, at position: SIMD3<Float>) -> Entity {
            let entity = Entity()
            entity.position = position
            parent.addChild(entity)
            return entity
        }
        @discardableResult
        func box(_ parent: Entity, size: SIMD3<Float>, at position: SIMD3<Float>, _ material: SimpleMaterial, corner: Float = 0.025) -> ModelEntity {
            let model = ModelEntity(mesh: .generateBox(size: size, cornerRadius: corner), materials: [material])
            model.position = position
            parent.addChild(model)
            return model
        }
        func ball(_ parent: Entity, radius: Float, at position: SIMD3<Float>, _ material: SimpleMaterial) {
            let model = ModelEntity(mesh: .generateSphere(radius: radius), materials: [material])
            model.position = position
            parent.addChild(model)
        }

        var joints: [AvatarJoint: Entity] = [:]
        let spine = pivot(hips, at: .zero)
        joints[.spine] = spine
        let torso = box(spine, size: [0.26, 0.36, 0.17], at: [0, 0.17, 0], body, corner: 0.07)
        let head = pivot(spine, at: [0, 0.36, 0])
        joints[.head] = head
        ball(head, radius: 0.135, at: [0, 0.13, 0], skin)
        // Eyes on the front (−Z) so you can tell which way the friend faces.
        ball(head, radius: 0.018, at: [-0.05, 0.15, -0.125], dark)
        ball(head, radius: 0.018, at: [0.05, 0.15, -0.125], dark)

        for (side, x) in [(-1, Float(-0.17)), (1, Float(0.17))] {
            let shoulder = pivot(spine, at: [x, 0.32, 0])
            box(shoulder, size: [0.075, 0.2, 0.075], at: [0, -0.1, 0], body)
            let elbow = pivot(shoulder, at: [0, -0.2, 0])
            box(elbow, size: [0.065, 0.17, 0.065], at: [0, -0.085, 0], skin)
            ball(elbow, radius: 0.04, at: [0, -0.18, 0], skin)
            joints[side < 0 ? .leftUpperArm : .rightUpperArm] = shoulder
            joints[side < 0 ? .leftForearm : .rightForearm] = elbow

            let hip = pivot(hips, at: [x * 0.42, 0, 0])
            box(hip, size: [0.095, 0.25, 0.095], at: [0, -0.125, 0], legs)
            let knee = pivot(hip, at: [0, -0.25, 0])
            box(knee, size: [0.085, 0.23, 0.085], at: [0, -0.115, 0], legs)
            box(knee, size: [0.085, 0.035, 0.13], at: [0, -0.235, -0.025], dark, corner: 0.012)
            joints[side < 0 ? .leftThigh : .rightThigh] = hip
            joints[side < 0 ? .leftShin : .rightShin] = knee
        }

        let props = Self.props(tint: tint)
        for prop in props.values { prop.scale = .zero; mover.addChild(prop) }

        var component = AvatarComponent(animator: animator)
        component.rig = Joints(mover: mover, hips: hips, torso: torso, joints: joints, props: props)
        mover.components.set(component)
        return mover
    }

    /// Stool (sitting), mat (lying), bike (cycling), car (vehicle). Faded in and out by scale.
    private static func props(tint: UIColor) -> [AvatarProp: Entity] {
        let wood = SimpleMaterial(color: UIColor(red: 0.72, green: 0.55, blue: 0.38, alpha: 1), roughness: 0.8, isMetallic: false)
        let cloth = SimpleMaterial(color: UIColor(red: 0.85, green: 0.88, blue: 0.93, alpha: 1), roughness: 0.9, isMetallic: false)
        let metal = SimpleMaterial(color: UIColor(white: 0.35, alpha: 1), roughness: 0.4, isMetallic: true)
        let tire = SimpleMaterial(color: UIColor(white: 0.12, alpha: 1), roughness: 0.9, isMetallic: false)
        let paint = SimpleMaterial(color: tint.darker(0.85), roughness: 0.35, isMetallic: false)
        var glass = SimpleMaterial(color: UIColor(red: 0.7, green: 0.85, blue: 0.95, alpha: 1), roughness: 0.1, isMetallic: false)
        glass.color = .init(tint: UIColor(red: 0.7, green: 0.85, blue: 0.95, alpha: 0.35))

        func part(_ mesh: MeshResource, _ material: RealityKit.Material, at position: SIMD3<Float>, scale: SIMD3<Float> = [1, 1, 1]) -> ModelEntity {
            let model = ModelEntity(mesh: mesh, materials: [material])
            model.position = position
            model.scale = scale
            return model
        }
        func wheel(_ z: Float, radius: Float, x: Float = 0) -> ModelEntity {
            part(.generateSphere(radius: radius), tire, at: [x, radius, z], scale: [0.18, 1, 1])
        }

        let stool = Entity()
        // Under the thighs (they point forward, −Z), not behind the hips.
        stool.addChild(part(.generateBox(size: [0.3, 0.06, 0.3], cornerRadius: 0.02), wood, at: [0, 0.2, -0.09]))
        stool.addChild(part(.generateBox(size: [0.06, 0.2, 0.06]), wood, at: [0, 0.1, -0.09]))

        let mat = Entity()
        mat.addChild(part(.generateBox(size: [0.55, 0.05, 1.25], cornerRadius: 0.02), cloth, at: [0, 0.025, 0.06]))
        mat.addChild(part(.generateBox(size: [0.34, 0.06, 0.16], cornerRadius: 0.03), cloth, at: [0, 0.07, 0.55]))

        let bike = Entity()
        bike.addChild(wheel(-0.36, radius: 0.2))
        bike.addChild(wheel(0.36, radius: 0.2))
        bike.addChild(part(.generateBox(size: [0.04, 0.04, 0.72]), metal, at: [0, 0.32, 0]))
        bike.addChild(part(.generateBox(size: [0.04, 0.24, 0.04]), metal, at: [0, 0.32, 0.12]))
        bike.addChild(part(.generateBox(size: [0.12, 0.04, 0.16], cornerRadius: 0.015), tire, at: [0, 0.45, 0.12]))
        bike.addChild(part(.generateBox(size: [0.34, 0.03, 0.03]), metal, at: [0, 0.55, -0.32]))

        let car = Entity()
        car.addChild(part(.generateBox(size: [0.6, 0.22, 1.0], cornerRadius: 0.08), paint, at: [0, 0.2, 0]))
        car.addChild(part(.generateBox(size: [0.54, 0.2, 0.5], cornerRadius: 0.07), glass, at: [0, 0.4, 0.08]))
        for (x, z) in [(-0.3, -0.32), (0.3, -0.32), (-0.3, 0.32), (0.3, 0.32)] as [(Float, Float)] {
            car.addChild(wheel(z, radius: 0.1, x: x))
        }
        return [.stool: stool, .mat: mat, .bike: bike, .car: car]
    }

    /// Puts a pose on the rig. Angle signs follow `AvatarPose`: a positive pitch swings a hanging limb forward (−Z),
    /// so the upward spine and head use the opposite rotation; a positive roll moves a limb out to its side.
    static func apply(_ pose: AvatarPose, to rig: Joints) {
        rig.mover.position = [pose.offsetX, 0, pose.offsetZ]
        rig.mover.orientation = simd_quatf(angle: pose.yaw, axis: [0, 1, 0])
        rig.hips.position = [0, pose.height, 0]
        rig.hips.orientation = simd_quatf(angle: -pose.bodyPitch, axis: [1, 0, 0])
        for (joint, entity) in rig.joints {
            let upward = joint == .spine || joint == .head
            let pitch = upward ? -pose[pitch: joint] : pose[pitch: joint]
            entity.orientation = simd_quatf(angle: pitch, axis: [1, 0, 0]) * simd_quatf(angle: -pose[roll: joint], axis: [0, 0, 1])
        }
        let chest = 1 + pose.breath
        rig.torso.scale = [chest, 1, chest]
        for (prop, entity) in rig.props {
            let weight = prop == pose.prop ? max(0, min(1, pose.propWeight)) : 0
            entity.scale = SIMD3(repeating: weight)
            entity.isEnabled = weight > 0.001
        }
    }
}

// MARK: - ECS

/// Per-avatar state the system reads every frame.
struct AvatarComponent: Component {
    var animator: AvatarAnimator
    var clock: Double = 0
    var requested: FriendActivity?
    var hasRequest = false
    var rig: AvatarRig.Joints?
    var usdz: UsdzAvatar?

    init(animator: AvatarAnimator) {
        self.animator = animator
        requested = nil
    }
}

/// Advances every avatar's clock, applies state changes, and poses the rig (or switches the USDZ animation).
final class AvatarSystem: System {
    private static let query = EntityQuery(where: .has(AvatarComponent.self))

    init(scene: RealityKit.Scene) {}

    func update(context: SceneUpdateContext) {
        for entity in context.scene.performQuery(Self.query) {
            guard var component = entity.components[AvatarComponent.self] else { continue }
            component.clock += context.deltaTime
            let t = component.clock
            if component.hasRequest {
                component.hasRequest = false
                component.animator.set(component.requested, at: t)
                component.usdz?.play(component.requested, transition: AvatarAnimator.blend)
            }
            component.animator.advance(to: t)
            if let rig = component.rig {
                AvatarRig.apply(component.animator.pose(at: t), to: rig)
            } else if let usdz = component.usdz {
                // The file animates the body; the loop (walking in place) still comes from the procedural clip.
                let pose = component.animator.pose(at: t)
                usdz.root.position = [pose.offsetX, 0, pose.offsetZ]
                usdz.root.orientation = simd_quatf(angle: pose.yaw, axis: [0, 1, 0])
            }
            entity.components.set(component)
        }
    }
}

// MARK: - A real character (USDZ), when one is in the app

/// `Avatar-standing.usdz` gives the model; `Avatar-<state>.usdz` give one animation each (same skeleton).
struct UsdzAvatar {
    let root: Entity
    let model: Entity
    let animations: [FriendActivity: AnimationResource]

    static func load() -> UsdzAvatar? {
        func url(_ name: String) -> URL? {
            Bundle.main.url(forResource: "Avatar-\(name)", withExtension: "usdz")
                ?? Bundle.main.url(forResource: "Avatar-\(name)", withExtension: "usdz", subdirectory: "Avatar")
        }
        guard let base = url("standing"), let model = try? Entity.load(contentsOf: base) else { return nil }
        var animations: [FriendActivity: AnimationResource] = [:]
        if let idle = model.availableAnimations.first { animations[.standing] = idle }
        for activity in FriendActivity.allCases where activity != .standing {
            guard let file = url(activity.rawValue), let clip = try? Entity.load(contentsOf: file),
                  let animation = clip.availableAnimations.first else { continue }
            animations[activity] = animation
        }
        let root = Entity()
        // Fit the character to the rig's height (about 1.1).
        let bounds = model.visualBounds(relativeTo: nil)
        let height = max(bounds.extents.y, 0.001)
        model.scale = SIMD3(repeating: 1.1 / height)
        root.addChild(model)
        return UsdzAvatar(root: root, model: model, animations: animations)
    }

    func play(_ activity: FriendActivity?, transition: TimeInterval) {
        guard let animation = animations[activity ?? .standing] ?? animations[.standing] else { return }
        model.playAnimation(animation.repeat(), transitionDuration: transition, startsPaused: false)
    }
}

private extension UIColor {
    func darker(_ factor: CGFloat) -> UIColor {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        getRed(&r, green: &g, blue: &b, alpha: &a)
        return UIColor(red: r * factor, green: g * factor, blue: b * factor, alpha: a)
    }
}
