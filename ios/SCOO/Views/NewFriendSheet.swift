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

/// The first meeting while the 시군구 is being found, or what went wrong.
enum FirstMeeting: Equatable {
    case looking
    case trouble(DistrictLocator.Failure)

    var trouble: DistrictLocator.Failure? {
        if case .trouble(let failure) = self { return failure }
        return nil
    }
}

/// The place could not be found for the first 모리: allow location, try again, or take one from anywhere.
struct FirstMeetingTrouble: View {
    let failure: DistrictLocator.Failure
    let retry: () -> Void
    let anywhere: () -> Void

    private var message: String {
        switch failure {
        case .denied: return "첫 모리는 지금 있는 동네(시군구)에서 와요. 위치를 허용하면 그 동네 모리가 찾아와요."
        case .unavailable: return "아직 위치를 못 잡았어요. 창가나 밖에서 다시 찾아보면 동네 모리가 와요."
        case .outside: return "국내 시군구를 찾지 못했어요. 한국에 있다면 다시 찾아볼게요."
        }
    }

    var body: some View {
        VStack(spacing: 14) {
            Image(systemName: failure == .denied ? "location.slash" : "location.magnifyingglass")
                .font(.system(size: 34)).foregroundStyle(.secondary)
            Text("어느 동네인지 알아야 해요").font(.title3.weight(.semibold))
            Text(message).font(.subheadline).foregroundStyle(.secondary).multilineTextAlignment(.center)
            if failure == .denied {
                Button {
                    if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
                } label: { Text("위치 허용하러 가기").frame(maxWidth: .infinity) }
                    .buttonStyle(.borderedProminent)
            }
            Button(action: retry) { Text("다시 찾기").frame(maxWidth: .infinity) }
                .buttonStyle(.bordered)
            Button("동네 상관없이 아무 모리나 데려오기", action: anywhere)
                .font(.footnote).foregroundStyle(.secondary)
        }
        .padding(24)
    }
}
