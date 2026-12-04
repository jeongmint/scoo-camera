import SwiftUI

struct NewFriend: Identifiable {
    enum Kind { case starter, sea, adopted }
    let species: Species
    let region: Region?
    var kind: Kind = .starter
    /// Why the friend came at random (no location), shown under the name.
    var note: String? = nil
    var id: String { species.id }
}

/// Shown when the first photo in a new district meets someone.
struct NewFriendSheet: View {
    let meeting: NewFriend
    @Environment(\.dismiss) private var dismiss

    private var heading: String {
        switch meeting.kind {
        case .starter: return meeting.region.map { "\($0.title)에서 시작해요" } ?? "반가워요"
        case .sea: return "바다에서 떠내려왔어요"
        case .adopted: return "유리병을 타고 왔어요"
        }
    }
    var body: some View {
        VStack(spacing: 16) {
            Text(heading).font(.subheadline).foregroundStyle(.secondary)
            SpeciesPortrait(species: meeting.species).frame(width: 200, height: 200)
            Text(meeting.kind == .starter ? "첫 모리, \(meeting.species.name)" : "새 모리, \(meeting.species.name)")
                .font(.title3.weight(.semibold))
            if let region = meeting.region, meeting.kind == .starter {
                HStack(spacing: 6) {
                    ForEach(region.candidateSpecies) { other in
                        SpeciesPortrait(species: other).frame(width: 34, height: 34)
                            .opacity(other.id == meeting.species.id ? 1 : 0.35)
                    }
                }
                Text("\(region.title)의 다섯 모리 중 하나가 왔어요").font(.caption).foregroundStyle(.secondary)
            }
            if let note = meeting.note { Text(note).font(.caption).foregroundStyle(.secondary).multilineTextAlignment(.center) }
            Text(meeting.kind == .starter
                 ? "\(LetterWords.withSubject(meeting.species.name)) 카메라 위에 떠 있어요. 눌러서 같이 첫 사진을 찍으면 \(LetterWords.withSubject(meeting.species.name)) 자라요."
                 : "모리 도감에 들어갔고, 이제 교배할 때 부모로 고를 수 있어요.")
                .font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.center)
            Button(meeting.kind == .starter ? "같이 첫 사진 찍기" : "반가워!") { dismiss() }
                .font(.headline).padding(.horizontal, 36).padding(.vertical, 12)
                .background(Palette.moss, in: Capsule()).foregroundStyle(.white)
        }
        .padding(28)
        .foregroundStyle(Palette.ink)
        .presentationDetents([.medium])
        .presentationBackground(Palette.cream)
    }
}
