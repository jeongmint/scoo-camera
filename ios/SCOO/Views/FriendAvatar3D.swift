import SwiftUI
import RealityKit
import UIKit

/// 지도 위 3D 모리: a tiny RealityKit scene inside a map annotation, with the Mori the friend is with. It is driven by
/// `AvatarAnimator` — one procedural clip per state, 0.4-second blends, a crouch between standing and sitting — through
/// a RealityKit system that runs every frame. The little scene is anchored to the world: the map's heading turns it and
/// the map's pitch lowers the camera, so a walking Mori's loop stays put on the ground while the map rotates.
///
/// Drawn with `ARView` in non-AR mode rather than `RealityView`: it runs on iOS 17 (the app's minimum) and has a
/// known way to a transparent background (`environment.background = .color(.clear)`).
struct FriendAvatar3D: UIViewRepresentable {
    let activity: FriendActivity?
    /// The Mori the friend is with.
    let hero: MoriHero
    /// Seeds the color of the friend's cushion, bike and car.
    let seed: UUID
    /// Map camera heading (degrees clockwise from north) and pitch (degrees from straight down).
    let heading: Double
    let pitch: Double

    func makeUIView(context: Context) -> ARView {
        let view = ARView(frame: .zero, cameraMode: .nonAR, automaticallyConfigureSession: false)
        view.environment.background = .color(.clear)
        view.backgroundColor = .clear
        view.isOpaque = false
        view.isUserInteractionEnabled = false
        // Nothing camera-like is needed for a tiny figure: fewer passes, less GPU per pin.
        view.renderOptions = [.disableMotionBlur, .disableDepthOfField, .disableCameraGrain, .disableHDR,
                              .disableAREnvironmentLighting, .disablePersonOcclusion, .disableGroundingShadows]
        let scene = AvatarScene(hero: hero, seed: seed, activity: activity)
        view.scene.addAnchor(scene.anchor)
        context.coordinator.scene = scene
        scene.aim(heading: heading, pitch: pitch)
        return view
    }

    func updateUIView(_ view: ARView, context: Context) {
        context.coordinator.scene?.figure.become(hero)
        context.coordinator.scene?.figure.show(activity)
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

/// The entities of one pin: a world root (turned by the map's heading), the Mori with its props, a soft shadow and the
/// camera.
@MainActor
final class AvatarScene {
    let anchor = AnchorEntity(world: .zero)
    let figure: MoriFigure
    private let world = Entity()
    private let camera = PerspectiveCamera()

    init(hero: MoriHero, seed: UUID, activity: FriendActivity?) {
        figure = MoriFigure(hero: hero, seed: seed, activity: activity)
        anchor.addChild(world)
        anchor.addChild(camera)
        camera.camera.fieldOfViewInDegrees = 34
        // A key light from the front left, above; the default image-based light fills the rest.
        let sun = DirectionalLight()
        sun.light.intensity = 2_500
        sun.look(at: .zero, from: [-1.5, 3, 2], relativeTo: nil)
        anchor.addChild(sun)
        world.addChild(figure.root)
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
}

// MARK: - The figure

/// One Mori on the map (the pins and 3D 지도 use the same one): `root` stays on the friend's spot, the mover goes round
/// the little loop with the props, and the body hops, tips and squashes about its own middle.
@MainActor
final class MoriFigure {
    let root = Entity()
    private(set) var hero: MoriHero
    private let rig: MoriRig
    private var task: Task<Void, Never>?

    init(hero: MoriHero, seed: UUID, activity: FriendActivity?) {
        AvatarSystem.registerOnce()
        self.hero = hero
        rig = MoriRig(mover: Entity(), body: Entity(), shadow: Self.shadow(), props: Self.props(tint: Self.tint(for: seed)))
        root.addChild(rig.mover)
        rig.mover.addChild(rig.shadow)
        rig.mover.addChild(rig.body)
        for prop in rig.props.values { prop.scale = .zero; rig.mover.addChild(prop) }
        root.components.set(AvatarComponent(animator: AvatarAnimator(activity, at: 0), requested: activity, rig: rig))
        load(hero)
    }

    deinit { task?.cancel() }

    func show(_ activity: FriendActivity?) {
        guard var component = root.components[AvatarComponent.self], component.requested != activity else { return }
        component.requested = activity
        component.hasRequest = true
        root.components.set(component)
    }

    /// The friend floats another Mori now.
    func become(_ hero: MoriHero) {
        guard hero != self.hero else { return }
        self.hero = hero
        load(hero)
    }

    private func load(_ hero: MoriHero) {
        task?.cancel()
        task = Task { [weak self] in
            var model = await MoriModel.make(MoriLook(hero))
            // A model that cannot be read: 모리, rather than nobody.
            if model == nil, hero != .mori { model = await MoriModel.make(MoriLook(.mori)) }
            guard let self, let model, !Task.isCancelled else { return }
            self.put(model)
        }
    }

    private func put(_ model: Entity) {
        for old in Array(rig.body.children) { old.removeFromParent() }
        let size = AvatarFraming.moriSize
        // The figure faces −Z, the model +Z, and it turns about its own middle.
        // (Only the body: hidden parts, like the cloth, would count too.)
        var bounds = BoundingBox(min: [-0.5, 0, -0.5], max: [0.5, 1, 0.5])
        if let body = model.findEntity(named: "Body") { bounds = body.visualBounds(relativeTo: model) }
        if let glass = model.findEntity(named: "Glass") { bounds = bounds.union(glass.visualBounds(relativeTo: model)) }
        let holder = Entity()
        holder.addChild(model)
        model.position -= bounds.center
        holder.orientation = simd_quatf(angle: .pi, axis: [0, 1, 0])
        holder.scale = SIMD3(repeating: size)
        rig.body.addChild(holder)
        guard var component = root.components[AvatarComponent.self] else { return }
        component.rig.half = bounds.extents * size / 2
        component.rig.eyes = model.findEntity(named: "Eyes")
        root.components.set(component)
    }

    private static func shadow() -> Entity {
        var material = UnlitMaterial(color: .black)
        material.blending = .transparent(opacity: 0.22)
        let disc = ModelEntity(mesh: .generateSphere(radius: 0.5), materials: [material])
        disc.position.y = 0.005
        return disc
    }

    /// A friend keeps one soft color (from their account id) for the cushion, the bike and the car, so two friends with
    /// the same Mori are told apart.
    static func tint(for seed: UUID) -> UIColor {
        let palette: [UIColor] = [
            UIColor(red: 0.42, green: 0.62, blue: 0.47, alpha: 1), UIColor(red: 0.93, green: 0.62, blue: 0.45, alpha: 1),
            UIColor(red: 0.47, green: 0.60, blue: 0.85, alpha: 1), UIColor(red: 0.86, green: 0.55, blue: 0.66, alpha: 1),
            UIColor(red: 0.95, green: 0.78, blue: 0.40, alpha: 1), UIColor(red: 0.62, green: 0.52, blue: 0.82, alpha: 1),
        ]
        let value = seed.uuid.0 ^ seed.uuid.5 ^ seed.uuid.15
        return palette[Int(value) % palette.count]
    }

    /// Cushion (sitting), mat (lying), bike (cycling), open car (vehicle), sized for one round Mori. Faded in and out by
    /// scale. The heights go with `AvatarClip.cushionTop` and the others.
    private static func props(tint: UIColor) -> [AvatarProp: Entity] {
        let soft = SimpleMaterial(color: tint, roughness: 0.9, isMetallic: false)
        let cloth = SimpleMaterial(color: UIColor(red: 0.85, green: 0.88, blue: 0.93, alpha: 1), roughness: 0.9, isMetallic: false)
        let metal = SimpleMaterial(color: UIColor(white: 0.35, alpha: 1), roughness: 0.4, isMetallic: true)
        let tire = SimpleMaterial(color: UIColor(white: 0.12, alpha: 1), roughness: 0.9, isMetallic: false)
        let paint = SimpleMaterial(color: tint, roughness: 0.35, isMetallic: false)
        let lamp = UnlitMaterial(color: UIColor(red: 1, green: 0.95, blue: 0.75, alpha: 1))
        var glass = SimpleMaterial(color: UIColor(red: 0.7, green: 0.85, blue: 0.95, alpha: 1), roughness: 0.1, isMetallic: false)
        glass.color = .init(tint: UIColor(red: 0.7, green: 0.85, blue: 0.95, alpha: 0.35))

        func part(_ mesh: MeshResource, _ material: RealityKit.Material, at position: SIMD3<Float>, scale: SIMD3<Float> = [1, 1, 1]) -> ModelEntity {
            let model = ModelEntity(mesh: mesh, materials: [material])
            model.position = position
            model.scale = scale
            return model
        }
        func wheel(_ z: Float, radius: Float, x: Float = 0) -> ModelEntity {
            part(.generateSphere(radius: radius), tire, at: [x, radius, z], scale: [0.25, 1, 1])
        }

        let cushion = Entity()
        cushion.addChild(part(.generateSphere(radius: 0.4), soft, at: [0, 0.07, 0], scale: [1, 0.2, 1]))

        let mat = Entity()
        mat.addChild(part(.generateBox(size: [1.0, 0.05, 0.7], cornerRadius: 0.024), cloth, at: [0, 0.025, 0]))

        let bike = Entity()
        bike.addChild(wheel(-0.4, radius: 0.19))
        bike.addChild(wheel(0.4, radius: 0.19))
        bike.addChild(part(.generateBox(size: [0.05, 0.05, 0.8], cornerRadius: 0.02), paint, at: [0, 0.22, 0]))
        bike.addChild(part(.generateBox(size: [0.24, 0.05, 0.24], cornerRadius: 0.024), tire, at: [0, 0.28, 0.02]))
        bike.addChild(part(.generateBox(size: [0.04, 0.36, 0.04]), metal, at: [0, 0.37, -0.42]))
        bike.addChild(part(.generateBox(size: [0.46, 0.04, 0.04], cornerRadius: 0.015), metal, at: [0, 0.55, -0.42]))

        let car = Entity()
        car.addChild(part(.generateBox(size: [0.72, 0.26, 0.92], cornerRadius: 0.12), paint, at: [0, 0.22, 0]))
        car.addChild(part(.generateBox(size: [0.6, 0.18, 0.03], cornerRadius: 0.012), glass, at: [0, 0.42, -0.37]))
        for x in [Float(-0.22), 0.22] { car.addChild(part(.generateSphere(radius: 0.06), lamp, at: [x, 0.25, -0.45])) }
        for (x, z) in [(-0.34, -0.28), (0.34, -0.28), (-0.34, 0.28), (0.34, 0.28)] as [(Float, Float)] {
            car.addChild(wheel(z, radius: 0.13, x: x))
        }
        return [.cushion: cushion, .mat: mat, .bike: bike, .car: car]
    }
}

/// The entities a pose moves.
struct MoriRig {
    /// Goes round the little loop.
    let mover: Entity
    /// At the body's middle: tipped and squashed here.
    let body: Entity
    let shadow: Entity
    let props: [AvatarProp: Entity]
    var eyes: Entity?
    /// Half the body's width, height and depth.
    var half = SIMD3<Float>(repeating: AvatarFraming.moriSize / 2)

    /// Puts a pose on the figure.
    static func apply(_ pose: AvatarPose, to rig: MoriRig) {
        rig.mover.position = [pose.offsetX, 0, pose.offsetZ]
        rig.mover.orientation = simd_quatf(angle: pose.yaw, axis: [0, 1, 0])
        rig.body.position = [0, pose.centerHeight(half: rig.half), 0]
        // Facing −Z: leaning forward turns about −X; tipping to its right about −Z.
        rig.body.orientation = simd_quatf(angle: -pose.lean, axis: [1, 0, 0]) * simd_quatf(angle: -pose.tilt, axis: [0, 0, 1])
        let wide = 1 + pose.squash / 2
        rig.body.scale = [wide, 1 - pose.squash, wide]
        rig.eyes?.scale = [1, max(0.05, pose.eyes), 1]
        // The shadow shrinks as it hops.
        let near = max(0.55, 1 - pose.lift)
        rig.shadow.scale = [near * rig.half.x * 2, 0.012, near * rig.half.z * 2]
        for (prop, entity) in rig.props {
            let weight = prop == pose.prop ? max(0, min(1, pose.propWeight)) : 0
            entity.scale = SIMD3(repeating: weight)
            entity.isEnabled = weight > 0.001
        }
    }
}

// MARK: - ECS

/// Per-figure state the system reads every frame.
struct AvatarComponent: Component {
    var animator: AvatarAnimator
    var clock: Double = 0
    var requested: FriendActivity?
    var hasRequest = false
    var rig: MoriRig

    init(animator: AvatarAnimator, requested: FriendActivity?, rig: MoriRig) {
        self.animator = animator
        self.requested = requested
        self.rig = rig
    }
}

/// Advances every figure's clock, applies state changes, and poses it.
final class AvatarSystem: System {
    private static let query = EntityQuery(where: .has(AvatarComponent.self))
    private static var registered = false

    static func registerOnce() {
        guard !registered else { return }
        registered = true
        AvatarComponent.registerComponent()
        AvatarSystem.registerSystem()
    }

    init(scene: RealityKit.Scene) {}

    func update(context: SceneUpdateContext) {
        for entity in context.scene.performQuery(Self.query) {
            guard var component = entity.components[AvatarComponent.self] else { continue }
            component.clock += context.deltaTime
            let t = component.clock
            if component.hasRequest {
                component.hasRequest = false
                component.animator.set(component.requested, at: t)
            }
            component.animator.advance(to: t)
            MoriRig.apply(component.animator.pose(at: t), to: component.rig)
            entity.components.set(component)
        }
    }
}
