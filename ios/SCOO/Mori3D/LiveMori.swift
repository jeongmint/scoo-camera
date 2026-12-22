import SwiftUI
import RealityKit
import Combine
import UIKit

/// A living 3D Mori in a square, for the one big Mori of a screen. Lists, widgets and photos use the pictures instead
/// (`SpeciesPortrait`, `BreedPortrait`): renders of the same models from the same camera, so both line up. The picture
/// also stands in until the model is loaded, or when it cannot be.
struct LiveMori<Picture: View>: View {
    let look: MoriLook
    var pattern: UIImage?
    var expression: MoriExpression = .normal
    @ViewBuilder let picture: () -> Picture
    @State private var ready: MoriLook?
    @Environment(\.accessibilityReduceMotion) private var calm

    var body: some View {
        picture()
            .opacity(ready == look ? 0 : 1)
            .aspectRatio(1, contentMode: .fit)
            .overlay {
                GeometryReader { proxy in
                    // A little bigger than the square, so nothing is cut off when it turns and stretches.
                    let side = min(proxy.size.width, proxy.size.height) * CGFloat(MoriStage.margin)
                    MoriCanvas(look: look, pattern: pattern, expression: expression, calm: calm) { ready = $0 }
                        .frame(width: side, height: side)
                        .position(x: proxy.size.width / 2, y: proxy.size.height / 2)
                        .opacity(ready == look ? 1 : 0)
                        .allowsHitTesting(false)
                }
            }
            // The hidden picture and the 3D view take no touches: the square itself does, for the buttons around it.
            .background { Color.clear.contentShape(Rectangle()) }
    }
}

private struct MoriCanvas: UIViewRepresentable {
    let look: MoriLook
    let pattern: UIImage?
    let expression: MoriExpression
    let calm: Bool
    let loaded: (MoriLook) -> Void

    func makeCoordinator() -> MoriStage { MoriStage() }

    func makeUIView(context: Context) -> ARView {
        let stage = context.coordinator
        stage.loaded = loaded
        stage.show(look, pattern: pattern, expression: expression, calm: calm)
        return stage.view
    }

    func updateUIView(_ view: ARView, context: Context) {
        context.coordinator.loaded = loaded
        context.coordinator.show(look, pattern: pattern, expression: expression, calm: calm)
    }

    static func dismantleUIView(_ view: ARView, coordinator: MoriStage) { coordinator.stop() }
}

/// The scene behind `LiveMori`: one model, one light and the camera the pictures were rendered with.
@MainActor
final class MoriStage {
    /// The same numbers as tools/mori3d/app.py: the model's outline fills 96% of the picture.
    static let fieldOfView: Float = 20
    static let fill: Float = 0.96
    static let distance: Float = 0.5 / fill / tan(fieldOfView / 2 * .pi / 180)
    /// The canvas is this much bigger than the picture.
    static let margin: Float = 1.25

    let view: ARView
    var loaded: ((MoriLook) -> Void)?
    private let anchor = AnchorEntity(world: .zero)
    private let holder = Entity()
    private var model: Entity?
    private var eyes: Entity?
    private var look: MoriLook?
    private var pattern: UIImage?
    private var expression = MoriExpression.normal
    private var expressedAt: Double = 0
    private var calm = false
    private var clock: Double = 0
    private var subscription: Cancellable?
    private var task: Task<Void, Never>?

    init() {
        view = ARView(frame: .zero, cameraMode: .nonAR, automaticallyConfigureSession: false)
        view.environment.background = .color(.clear)
        view.backgroundColor = .clear
        view.isOpaque = false
        view.isUserInteractionEnabled = false
        view.renderOptions = [.disableMotionBlur, .disableDepthOfField, .disableCameraGrain, .disableHDR,
                              .disableAREnvironmentLighting, .disablePersonOcclusion, .disableGroundingShadows]
        view.scene.addAnchor(anchor)
        let camera = PerspectiveCamera()
        camera.camera.fieldOfViewInDegrees = 2 * atan(tan(Self.fieldOfView / 2 * .pi / 180) * Self.margin) * 180 / .pi
        camera.look(at: [0, 0.5, 0], from: [0, 0.5, Self.distance], relativeTo: nil)
        anchor.addChild(camera)
        let sun = DirectionalLight()
        sun.light.intensity = 2_200
        sun.look(at: .zero, from: [-1.2, 1.8, 2.2], relativeTo: nil)
        anchor.addChild(sun)
        anchor.addChild(holder)
        subscription = view.scene.subscribe(to: SceneEvents.Update.self) { [weak self] event in
            MainActor.assumeIsolated { self?.tick(event.deltaTime) }
        }
    }

    func show(_ look: MoriLook, pattern: UIImage?, expression: MoriExpression, calm: Bool) {
        self.calm = calm
        if expression != self.expression {
            self.expression = expression
            expressedAt = clock
        }
        if look != self.look {
            self.look = look
            self.pattern = pattern
            task?.cancel()
            task = Task { [weak self] in
                let model = await MoriModel.make(look)
                guard let self, let model, !Task.isCancelled else { return }
                self.model?.removeFromParent()
                self.model = model
                self.eyes = model.findEntity(named: "Eyes")
                MoriModel.wear(self.pattern, on: model)
                self.holder.addChild(model)
                self.loaded?(look)
            }
        } else if pattern !== self.pattern {
            self.pattern = pattern
            if let model { MoriModel.wear(pattern, on: model) }
        }
    }

    func stop() {
        task?.cancel()
        subscription?.cancel()
        subscription = nil
        view.scene.anchors.removeAll()
    }

    private func tick(_ delta: Double) {
        clock += delta
        let motion = MoriMotion.at(clock, expression: expression, since: clock - expressedAt, calm: calm)
        let wide = 1 + (1 - motion.stretch) / 2
        holder.scale = [wide, motion.stretch, wide]
        // It stretches from its feet and turns about its middle.
        let turn = simd_quatf(angle: motion.yaw, axis: [0, 1, 0]) * simd_quatf(angle: motion.nod, axis: [1, 0, 0])
        let middle: SIMD3<Float> = [0, 0.5 * motion.stretch, 0]
        holder.orientation = turn
        holder.position = middle - turn.act(middle)
        eyes?.scale = [1, motion.open * motion.eyes, 1]
    }
}
