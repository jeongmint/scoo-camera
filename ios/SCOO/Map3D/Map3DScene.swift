import Foundation
import RealityKit
import UIKit
import Combine
import Metal

/// 3D 지도 (방식 C): the friend's surroundings redrawn as a dark, stylized 3D city. Buildings within 300 m come
/// from OpenStreetMap, extruded into one translucent mesh and one outline mesh per map tile; a grid floor and fog come
/// from custom Metal surface shaders (`Map3DShaders.metal`); the friend is the same animated figure as on the map,
/// larger, with a glow at the feet; my own guestbook photos nearby float as cards. The camera starts exactly where
/// the MapKit camera was and settles behind the friend (`Map3DCamera`).
@MainActor
final class Map3DScene: ObservableObject {
    struct PhotoCard {
        let image: UIImage
        let coordinate: GeoPoint
    }

    enum Status: Equatable {
        case loading
        /// The friend went far: the city is being rebuilt around the new position.
        case moving
        case ready(buildings: Int, tiles: Int, drawCalls: Int)
        case offline
    }

    /// My guestbook photos near a point, as cards (made off the main thread by the caller).
    typealias PhotoSource = @MainActor (GeoPoint) async -> [PhotoCard]

    @Published private(set) var status: Status = .loading
    @Published var showsStatistics = false { didSet { applyDebug() } }
    /// Outlines only (no wall faces): the demo's "wireframe" shot.
    @Published var outlinesOnly = false { didSet { cityBodies.forEach { $0.isEnabled = !outlinesOnly } } }

    let view: ARView
    /// The scene's (0, 0): the friend's position when the scene was built, or when it was last rebuilt.
    private(set) var origin: GeoPoint
    private let anchor = AnchorEntity(world: .zero)
    private let camera = PerspectiveCamera()
    private let figure: Entity
    /// The figure and its glow, moved together when the friend walks inside the loaded city.
    private let friendHolder = Entity()
    private var groundPlane: ModelEntity?
    private var cityBodies: [ModelEntity] = []
    private var cityEntities: [Entity] = []
    private var fogged: [ModelEntity] = []
    private var cards: [Entity] = []
    private var subscription: Cancellable?
    private var clock: TimeInterval = 0
    private var start: CameraPose
    private var lastPose: CameraPose
    /// Where the camera follows (scene coordinates), easing toward `focusGoal` when the friend moves.
    private var focus = SIMD3<Double>.zero
    private var focusGoal = SIMD3<Double>.zero
    /// Moves on every rebuild, so a city or cards still loading for an older position are dropped.
    private var generation = 0
    private let photoSource: PhotoSource?
    /// Extra turn from dragging, degrees.
    private var orbit: Double = 0
    private let heading: Double
    private let materials = Map3DMaterials()

    /// The friend is drawn this many times life size, so a 1.1-unit figure reads at city scale (a car navigation's
    /// car is never to scale either).
    static let avatarScale: Float = 6
    /// Fog is complete at this distance from the camera.
    static let fogDistance: Float = 650

    init(friend: FriendMap.Friend, mapCenter: GeoPoint, mapDistance: Double, mapHeading: Double, mapPitch: Double,
         photos: [PhotoCard], photoSource: PhotoSource? = nil) {
        let origin = GeoPoint(latitude: friend.latitude, longitude: friend.longitude)
        self.origin = origin
        heading = mapHeading
        self.photoSource = photoSource
        let start = Map3DCamera.fromMap(center: LocalFrame.project(mapCenter, origin: origin), distance: mapDistance,
                                        heading: mapHeading, pitch: mapPitch)
        self.start = start
        lastPose = start
        AvatarScene.registerOnce()
        view = ARView(frame: .zero, cameraMode: .nonAR, automaticallyConfigureSession: false)
        view.environment.background = .color(UIColor(red: 0.043, green: 0.055, blue: 0.075, alpha: 1))
        view.renderOptions = [.disableMotionBlur, .disableDepthOfField, .disableCameraGrain, .disableAREnvironmentLighting,
                              .disablePersonOcclusion, .disableGroundingShadows]

        let holder = Entity()
        holder.scale = SIMD3(repeating: Self.avatarScale)
        figure = AvatarRig.build(tint: AvatarScene.tint(for: friend.id), animator: AvatarAnimator(friend.activity, at: 0))
        holder.addChild(figure)

        view.scene.addAnchor(anchor)
        anchor.addChild(camera)
        let sun = DirectionalLight()
        sun.light.intensity = 3_000
        sun.look(at: .zero, from: [-40, 80, 50], relativeTo: nil)
        anchor.addChild(sun)
        let plane = ground()
        groundPlane = plane
        anchor.addChild(plane)
        friendHolder.addChild(glow())
        friendHolder.addChild(holder)
        anchor.addChild(friendHolder)
        showCards(photos)
        place(Map3DCamera.blend(start, Map3DCamera.follow(heading: heading), 0))

        subscription = view.scene.subscribe(to: SceneEvents.Update.self) { [weak self] event in
            MainActor.assumeIsolated { self?.tick(event.deltaTime) }
        }
        Task { await loadCity(generation: generation) }
    }

    /// The friend's shared position changed: walk there inside the loaded city, or rebuild around it.
    func moveFriend(to point: GeoPoint) {
        switch Map3DMove.plan(origin: origin, current: SIMD2(focusGoal.x, focusGoal.z), to: point) {
        case .stay:
            break
        case .walk(let p):
            focusGoal = SIMD3(p.x, 0, p.y)
        case .recenter:
            recenter(on: point)
        }
    }

    /// Rebuilds the city and the cards around `point`. The camera keeps its place on screen (shifted into the new
    /// scene) and flies to the friend again, so the jump reads as a move rather than a cut.
    private func recenter(on point: GeoPoint) {
        let offset = LocalFrame.project(point, origin: origin)
        start = Map3DCamera.shifted(lastPose, by: SIMD3(offset.x, 0, offset.y))
        clock = 0
        origin = point
        focus = .zero
        focusGoal = .zero
        generation += 1
        cityEntities.forEach { $0.removeFromParent() }
        cityEntities = []
        cityBodies = []
        fogged = groundPlane.map { [$0] } ?? []
        showCards([])
        status = .moving
        let generation = generation
        Task { await loadCity(generation: generation) }
        if let photoSource {
            Task {
                let photos = await photoSource(point)
                guard generation == self.generation else { return }
                showCards(photos)
            }
        }
    }

    private func showCards(_ photos: [PhotoCard]) {
        cards.forEach { $0.removeFromParent() }
        cards = []
        for card in photos.prefix(6) {
            if let entity = Self.card(card, origin: origin) { cards.append(entity); anchor.addChild(entity) }
        }
    }

    func show(_ activity: FriendActivity?) {
        guard var component = figure.components[AvatarComponent.self], component.requested != activity else { return }
        component.requested = activity
        component.hasRequest = true
        figure.components.set(component)
    }

    /// Dragging turns the follow camera round the friend.
    func turn(by degrees: Double) {
        orbit += degrees
        // Skip the rest of the landing flight once the user takes over.
        clock = max(clock, Map3DCamera.transition)
    }

    func stop() {
        subscription?.cancel()
        subscription = nil
        view.scene.anchors.removeAll()
    }

    // MARK: Frame

    private func tick(_ delta: TimeInterval) {
        clock += delta
        // The friend walks to a new position over a couple of seconds; the camera follows.
        focus += (focusGoal - focus) * min(1, delta * 1.2)
        friendHolder.position = SIMD3(Float(focus.x), 0, Float(focus.z))
        let follow = Map3DCamera.follow(heading: heading + orbit, around: focus)
        place(Map3DCamera.blend(start, follow, clock / Map3DCamera.transition))
        // Photo cards turn to face the camera (yaw only, so they stay upright).
        let eye = camera.position(relativeTo: nil)
        for card in cards {
            let p = card.position(relativeTo: nil)
            card.orientation = simd_quatf(angle: atan2(eye.x - p.x, eye.z - p.z), axis: [0, 1, 0])
        }
    }

    private func place(_ pose: CameraPose) {
        lastPose = pose
        let eye = SIMD3<Float>(Float(pose.eye.x), Float(pose.eye.y), Float(pose.eye.z))
        let target = SIMD3<Float>(Float(pose.target.x), Float(pose.target.y), Float(pose.target.z))
        camera.look(at: target, from: eye, relativeTo: nil)
        camera.camera.fieldOfViewInDegrees = Float(pose.fieldOfView)
        camera.camera.far = 3_000
        // The shaders fog by distance from the camera.
        materials.camera = SIMD4(eye, Self.fogDistance)
        for model in fogged { materials.refresh(model) }
    }

    private func applyDebug() {
        if showsStatistics { view.debugOptions.insert(.showStatistics) } else { view.debugOptions.remove(.showStatistics) }
    }

    // MARK: City

    private func loadCity(generation: Int) async {
        let origin = self.origin
        let (tiles, failed) = await CityTiles.shared.around(origin)
        // Geometry off the main thread; only the GPU upload happens here.
        let built = await Task.detached(priority: .userInitiated) {
            tiles.map { Extruder.city($0.value, origin: origin, radius: CityTiles.radius) }
        }.value
        // The friend moved far again while this was loading: this city is for an old position.
        guard generation == self.generation else { return }
        var buildings = 0
        for city in built where city.count > 0 {
            buildings += city.count
            if let body = Self.model(city.body, material: materials.building) {
                cityBodies.append(body)
                fogged.append(body)
                body.isEnabled = !outlinesOnly
                cityEntities.append(body)
                anchor.addChild(body)
            }
            if let lines = Self.model(city.outline, material: materials.edge) {
                fogged.append(lines)
                cityEntities.append(lines)
                anchor.addChild(lines)
            }
        }
        if buildings == 0, failed > 0 {
            status = .offline
        } else {
            // Bodies + outlines + ground + glow + the figure's parts (about 30) + cards.
            status = .ready(buildings: buildings, tiles: built.count, drawCalls: fogged.count + 2)
        }
    }

    private static func model(_ mesh: CityMesh, material: RealityKit.Material) -> ModelEntity? {
        guard !mesh.isEmpty else { return nil }
        var descriptor = MeshDescriptor(name: "city")
        descriptor.positions = MeshBuffers.Positions(mesh.positions)
        descriptor.normals = MeshBuffers.Normals(mesh.normals)
        descriptor.textureCoordinates = MeshBuffers.TextureCoordinates(mesh.uvs)
        descriptor.primitives = .triangles(mesh.indices)
        guard let resource = try? MeshResource.generate(from: [descriptor]) else { return nil }
        return ModelEntity(mesh: resource, materials: [material])
    }

    private func ground() -> ModelEntity {
        let plane = ModelEntity(mesh: .generatePlane(width: 1_600, depth: 1_600), materials: [materials.ground])
        plane.position.y = -0.05
        fogged.append(plane)
        return plane
    }

    private func glow() -> ModelEntity {
        let disc = ModelEntity(mesh: .generatePlane(width: 14, depth: 14), materials: [materials.glow])
        disc.position.y = 0.05
        return disc
    }

    /// A floating photo on a thin stem, 18 m up where the photo was taken.
    private static func card(_ card: PhotoCard, origin: GeoPoint) -> Entity? {
        guard let cgImage = card.image.cgImage,
              let texture = try? TextureResource.generate(from: cgImage, options: .init(semantic: .color)) else { return nil }
        let p = LocalFrame.project(card.coordinate, origin: origin)
        guard (p.x * p.x + p.y * p.y).squareRoot() <= CityTiles.radius else { return nil }
        let aspect = Float(card.image.size.width / max(card.image.size.height, 1))
        let height: Float = 12
        var material = UnlitMaterial()
        material.color = .init(tint: .white, texture: .init(texture))
        let holder = Entity()
        holder.position = [Float(p.x), 0, Float(p.y)]
        let photo = ModelEntity(mesh: .generatePlane(width: height * aspect, height: height, cornerRadius: 0.8), materials: [material])
        photo.position.y = 18 + height / 2
        let frame = ModelEntity(mesh: .generatePlane(width: height * aspect + 1, height: height + 1, cornerRadius: 1.1),
                                materials: [UnlitMaterial(color: .white)])
        frame.position = [0, photo.position.y, -0.05]
        let stem = ModelEntity(mesh: .generateBox(size: [0.25, 18, 0.25]), materials: [UnlitMaterial(color: UIColor(white: 1, alpha: 0.6))])
        stem.position.y = 9
        holder.addChild(stem)
        holder.addChild(frame)
        holder.addChild(photo)
        return holder
    }
}

/// The scene's materials: Metal surface shaders when the app's Metal library has them, plain RealityKit
/// materials otherwise (simulator without Metal, a shader that failed to load).
@MainActor
final class Map3DMaterials {
    var camera = SIMD4<Float>(0, 100, 100, Map3DScene.fogDistance)
    let building: RealityKit.Material
    let edge: RealityKit.Material
    let ground: RealityKit.Material
    let glow: RealityKit.Material
    let usesShaders: Bool

    init() {
        let library = MTLCreateSystemDefaultDevice()?.makeDefaultLibrary()
        func custom(_ name: String, transparent: Bool) -> CustomMaterial? {
            guard let library else { return nil }
            let shader = CustomMaterial.SurfaceShader(named: name, in: library)
            guard var material = try? CustomMaterial(surfaceShader: shader, lightingModel: .unlit) else { return nil }
            if transparent { material.blending = .transparent(opacity: .init(scale: 1)) }
            return material
        }
        if let building = custom("map3DBuilding", transparent: true), let edge = custom("map3DEdge", transparent: true),
           let ground = custom("map3DGround", transparent: false), let glow = custom("map3DGlow", transparent: true) {
            self.building = building
            self.edge = edge
            self.ground = ground
            self.glow = glow
            usesShaders = true
        } else {
            var building = SimpleMaterial(color: UIColor(red: 0.58, green: 0.63, blue: 0.70, alpha: 1), roughness: 0.8, isMetallic: false)
            building.color = .init(tint: UIColor(red: 0.58, green: 0.63, blue: 0.70, alpha: 0.5))
            self.building = building
            edge = UnlitMaterial(color: UIColor(red: 0.55, green: 0.86, blue: 1, alpha: 1))
            ground = UnlitMaterial(color: UIColor(red: 0.06, green: 0.08, blue: 0.11, alpha: 1))
            var glow = UnlitMaterial(color: UIColor(red: 0.35, green: 0.95, blue: 0.75, alpha: 1))
            glow.blending = .transparent(opacity: 0.35)
            self.glow = glow
            usesShaders = false
        }
    }

    /// Puts the camera position into the model's shader parameter (fog).
    func refresh(_ model: ModelEntity) {
        guard usesShaders, var materials = model.model?.materials else { return }
        for index in materials.indices {
            guard var material = materials[index] as? CustomMaterial else { continue }
            material.custom.value = camera
            materials[index] = material
        }
        model.model?.materials = materials
    }
}
