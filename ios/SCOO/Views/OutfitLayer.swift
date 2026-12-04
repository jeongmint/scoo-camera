import SwiftUI

/// The swimsuit-like band around the lower body. One shape for every friend: the friend's own outline cuts it.
struct OutfitBand: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        let top = rect.minY + rect.height * 0.56
        let bottom = rect.minY + rect.height * 0.9
        path.move(to: CGPoint(x: rect.minX, y: top + rect.height * 0.03))
        // A soft curve on top, like cloth around a round body.
        path.addQuadCurve(to: CGPoint(x: rect.maxX, y: top + rect.height * 0.03),
                          control: CGPoint(x: rect.midX, y: top - rect.height * 0.05))
        path.addLine(to: CGPoint(x: rect.maxX, y: bottom))
        path.addLine(to: CGPoint(x: rect.minX, y: bottom))
        path.closeSubpath()
        return path
    }
}

/// Puts the worn outfit on a friend picture: the cloth pattern in the band, cut by the picture's own outline,
/// with a little shade so it looks round.
struct Dressed<Content: View>: View {
    var pattern: UIImage?
    @ViewBuilder let content: () -> Content

    var body: some View {
        if let pattern {
            content().overlay {
                ZStack {
                    Image(uiImage: pattern).resizable().scaledToFill()
                    LinearGradient(colors: [.white.opacity(0.18), .clear, .black.opacity(0.28)], startPoint: .top, endPoint: .bottom)
                }
                .clipShape(OutfitBand())
                .overlay { OutfitBand().stroke(.black.opacity(0.18), lineWidth: 1.5) }
                .mask(content())
            }
        } else {
            content()
        }
    }
}

extension View {
    /// The floating friend in its outfit (nothing changes when it wears none).
    @MainActor func dressed(_ store: OutfitStore? = nil) -> some View {
        Dressed(pattern: (store ?? .shared).worn) { self }
    }
}
