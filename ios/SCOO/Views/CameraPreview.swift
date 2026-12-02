import SwiftUI
import MetalKit

/// The live camera picture with the Eternal look, drawn by `PreviewRenderer`.
struct CameraPreview: UIViewRepresentable {
    let renderer: PreviewRenderer
    func makeUIView(context: Context) -> MTKView { renderer.makeView() }
    func updateUIView(_ view: MTKView, context: Context) { }
}
