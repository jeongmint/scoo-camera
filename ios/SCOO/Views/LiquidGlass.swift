import SwiftUI

/// iOS 26's Liquid Glass where the iPhone has it, and the earlier see-through look everywhere else.
/// Built with Xcode 26 (Swift 6.2) the glass is compiled in; older Xcode builds keep the fallback only.
extension View {
    /// Behind small controls floating over the camera (name tag, mission, mode menu, notices).
    /// `fallback`: how dark the see-through capsule is before iOS 26.
    @ViewBuilder
    func cameraGlass<S: Shape>(in shape: S, fallback: Double = 0.18) -> some View {
        #if compiler(>=6.2)
        if #available(iOS 26.0, *) {
            // .clear is the see-through kind of Liquid Glass: the camera picture shows through more than .regular.
            self.glassEffect(.clear, in: shape)
        } else {
            self.background(.black.opacity(fallback), in: shape)
        }
        #else
        self.background(.black.opacity(fallback), in: shape)
        #endif
    }

    /// A sheet over the camera, see-through so the camera stays visible behind it. iOS 26's own sheet glass turns
    /// nearly opaque at full height, so the thin material is set on every version.
    func glassPresentation() -> some View {
        presentationBackground(.ultraThinMaterial)
    }
}
