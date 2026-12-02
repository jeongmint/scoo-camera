import SwiftUI

/// Shown under the floating friend for a moment after a photo: the bar filling up, and what comes next.
struct GrowthPop: Equatable, Identifiable {
    let id = UUID()
    /// Progress inside the level before and after the photo, 0...1 (0 before after a level up).
    let from: Double
    let to: Double
    let note: String
    let milestone: String?
}

struct GrowthPopView: View {
    let pop: GrowthPop
    @State private var filled = false

    var body: some View {
        VStack(spacing: 4) {
            if let milestone = pop.milestone {
                Text(milestone).font(.system(size: 11, weight: .bold))
            }
            ZStack(alignment: .leading) {
                Capsule().fill(.white.opacity(0.25))
                Capsule().fill(.white)
                    .frame(width: 96 * (filled ? pop.to : pop.from))
            }
            .frame(width: 96, height: 5)
            Text(pop.note).font(.system(size: 10, weight: .medium)).monospacedDigit()
        }
        .padding(.horizontal, 10).padding(.vertical, 7)
        .background(.black.opacity(0.45), in: RoundedRectangle(cornerRadius: 12))
        .foregroundStyle(.white)
        .onAppear { withAnimation(.easeOut(duration: 0.9).delay(0.15)) { filled = true } }
        .accessibilityElement(children: .combine)
    }
}
