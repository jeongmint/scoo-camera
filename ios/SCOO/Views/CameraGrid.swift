import SwiftUI

/// Rule-of-thirds guide over the camera preview: two lines across, two down. Only on screen, never in the photo.
struct CameraGrid: View {
    var body: some View {
        GeometryReader { proxy in
            let w = proxy.size.width, h = proxy.size.height
            Path { path in
                for i in 1...2 {
                    let x = w * CGFloat(i) / 3, y = h * CGFloat(i) / 3
                    path.move(to: CGPoint(x: x, y: 0)); path.addLine(to: CGPoint(x: x, y: h))
                    path.move(to: CGPoint(x: 0, y: y)); path.addLine(to: CGPoint(x: w, y: y))
                }
            }
            .stroke(.white.opacity(0.55), lineWidth: 1)
            .shadow(color: .black.opacity(0.35), radius: 0.5)
        }
        .accessibilityHidden(true)
    }
}
