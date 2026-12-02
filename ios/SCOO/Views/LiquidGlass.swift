import SwiftUI

/// iOS 26's Liquid Glass where the iPhone has it, and the earlier see-through look everywhere else.
/// Built with Xcode 26 (Swift 6.2) the glass is compiled in; older Xcode builds keep the fallback only.
extension View {
    /// Behind small controls floating over the camera (name tag, mission, mode menu, notices).
    /// `fallback`: how dark the see-through capsule is before iOS 26.
    @ViewBuilder
    func cameraGlass<S: Shape>(in shape: S, fallback: Double = 0.25) -> some View {
        #if compiler(>=6.2)
        if #available(iOS 26.0, *) {
            self.glassEffect(.regular, in: shape)
        } else {
            self.background(.black.opacity(fallback), in: shape)
        }
        #else
        self.background(.black.opacity(fallback), in: shape)
        #endif
    }

    /// A sheet over the camera: iOS 26 gives sheets Liquid Glass by itself, so the old thin material is only set
    /// before that (setting it on iOS 26 would cover the system glass).
    @ViewBuilder
    func glassPresentation() -> some View {
        #if compiler(>=6.2)
        if #available(iOS 26.0, *) {
            self
        } else {
            self.presentationBackground(.ultraThinMaterial)
        }
        #else
        self.presentationBackground(.ultraThinMaterial)
        #endif
    }
}
