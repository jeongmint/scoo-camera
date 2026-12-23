import RealityKit
import Combine
import UIKit

/// How a Mori looks in 3D: its species, a baby's color, the bloom daisy.
struct MoriLook: Hashable {
    let species: Species
    /// A bred baby takes its shape from `species` and its main color from this one.
    var color: Species? = nil
    var daisy = false

    init(species: Species, color: Species? = nil, daisy: Bool = false) {
        self.species = species
        self.color = color
        self.daisy = daisy
    }

    init(_ hero: MoriHero) { self.init(species: hero.species, color: hero.color) }
}

/// The 3D models, `Resources/Mori/Mori-<id>.usdz` (made by tools/mori3d). In a model the front is +Z, up is +Y, and its
/// outline fills the square x −0.5…0.5, y 0…1. Its parts are entities by name: `Body`, `Fur`, `FurLow` (the fur an
/// outfit covers), `Extra`, `Glass`, `Eyes`, `Face` (mouth and nose), `Cloth` (an outfit's cloth) and `Daisy`.
@MainActor
enum MoriModel {
    /// The models read last. Only a few are kept: a copy on screen holds on to its own meshes and textures.
    private static var originals = Recent<Entity>(limit: 6)
    private static var loading: [String: Task<Entity?, Never>] = [:]
    private static var grays = Recent<TextureResource>(limit: 3)

    /// Lets go of every model that is not on screen.
    static func forget() {
        originals.removeAll()
        grays.removeAll()
    }

    static func url(_ id: String) -> URL? { Bundle.main.url(forResource: "Mori-\(id)", withExtension: "usdz") }

    /// A fresh copy of the model, dressed as `look`. Nil when it cannot be read (the caller keeps showing the picture).
    static func make(_ look: MoriLook) async -> Entity? {
        guard let original = await original(look.species.id) else { return nil }
        let model = original.clone(recursive: true)
        for name in ["Fur", "FurLow"] {
            each(model.findEntity(named: name)) { material in
                // Blades are single triangles, seen from both sides.
                guard var fur = material as? PhysicallyBasedMaterial else { return material }
                fur.faceCulling = .none
                return fur
            }
        }
        model.findEntity(named: "Daisy")?.isEnabled = look.daisy
        if let color = look.color { paint(model, look.species.id, UIColor(BodyColor.of(color.assetName) ?? .white)) }
        wear(nil, on: model)
        return model
    }

    /// Puts the outfit's cloth on (its pattern comes from the user's photo), or takes it off.
    static func wear(_ pattern: UIImage?, on model: Entity) {
        let cloth = model.findEntity(named: "Cloth")
        var dressed = false
        if let cloth, let image = pattern?.cgImage,
           let texture = try? TextureResource.generate(from: image, options: .init(semantic: .color)) {
            each(cloth) { _ in
                var material = PhysicallyBasedMaterial()
                material.baseColor = .init(tint: .white, texture: .init(texture))
                material.roughness = 0.9
                material.metallic = 0.0
                material.faceCulling = .none
                return material
            }
            dressed = true
        }
        cloth?.isEnabled = dressed
        model.findEntity(named: "FurLow")?.isEnabled = !dressed
    }

    private static func original(_ id: String) async -> Entity? {
        forgetWhenLow()
        if let ready = originals[id] { return ready }
        if let task = loading[id] { return await task.value }
        let task = Task { () -> Entity? in
            guard let url = url(id) else { return nil }
            do {
                for try await entity in Entity.loadAsync(contentsOf: url).values { return entity }
            } catch {}
            return nil
        }
        loading[id] = task
        let entity = await task.value
        loading[id] = nil
        originals[id] = entity
        return entity
    }

    /// A baby: the shape's own light and dark (`MoriGray-<id>.jpg`) in its father's color; the face keeps its colors.
    private static func paint(_ model: Entity, _ id: String, _ color: UIColor) {
        guard let gray = gray(id) else { return }
        for name in ["Body", "Fur", "FurLow", "Extra"] {
            each(model.findEntity(named: name)) { material in
                guard var painted = material as? PhysicallyBasedMaterial else { return material }
                painted.baseColor = .init(tint: color, texture: .init(gray))
                return painted
            }
        }
    }

    private static func gray(_ id: String) -> TextureResource? {
        if let ready = grays[id] { return ready }
        guard let url = Bundle.main.url(forResource: "MoriGray-\(id)", withExtension: "jpg"),
              let image = UIImage(contentsOfFile: url.path)?.cgImage,
              let texture = try? TextureResource.generate(from: image, options: .init(semantic: .color)) else { return nil }
        grays[id] = texture
        return texture
    }

    private static var listening = false
    private static func forgetWhenLow() {
        guard !listening else { return }
        listening = true
        NotificationCenter.default.addObserver(forName: UIApplication.didReceiveMemoryWarningNotification, object: nil,
                                               queue: .main) { _ in
            MainActor.assumeIsolated { forget() }
        }
    }

    /// Changes every material under `entity`.
    private static func each(_ entity: Entity?, _ change: (RealityKit.Material) -> RealityKit.Material) {
        guard let entity else { return }
        if var model = entity.components[ModelComponent.self] {
            model.materials = model.materials.map(change)
            entity.components.set(model)
        }
        for child in entity.children { each(child, change) }
    }
}
