import SwiftUI

/// A picked friend floating in Mori's place. PNG friends have no drawn faces, so they react with their body:
/// a small squish while the photo is taken and a hop when it reacts.
struct FloatingFriend<Picture: View>: View {
    let size: CGFloat
    let expression: MoriExpression
    var floats = true
    @ViewBuilder let picture: () -> Picture
    @State private var floating = false

    private var reacting: Bool { expression != .normal && expression != .shutter }

    var body: some View {
        picture()
            .frame(width: size, height: size)
            .scaleEffect(x: expression == .shutter ? 1.05 : 1, y: expression == .shutter ? 0.93 : 1, anchor: .bottom)
            .scaleEffect(reacting ? 1.08 : 1)
            .offset(y: reacting ? -size * 0.08 : 0)
            .animation(.spring(response: 0.3, dampingFraction: 0.55), value: expression)
            .offset(y: floats ? (floating ? -4 : 3) : 0)
            .rotationEffect(.degrees(floats ? (floating ? 2 : -2) : 0))
            .animation(.easeInOut(duration: 2.5).repeatForever(autoreverses: true), value: floating)
            .onAppear { floating = true }
    }
}
