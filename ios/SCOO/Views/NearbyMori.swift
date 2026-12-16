import SwiftUI

/// 근처 친구 찾기 on the camera: people nearby who also have it on show up with the 모리 they raise, floating in a
/// row above the controls. One tap on 친구 신청 sends a friend request; friends already show as friends.
struct NearbyMoriRow: View {
    let people: [NearbyFinder.Person]
    /// Friend codes of people who are already friends, and of those asked just now.
    let friends: Set<String>
    let asked: Set<String>
    let ask: (NearbyFinder.Person) -> Void

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 10) {
                ForEach(people) { person in card(person) }
            }
            .padding(.horizontal, 16)
        }
        .scrollClipDisabled()
        .transition(.move(edge: .bottom).combined(with: .opacity))
    }

    private func card(_ person: NearbyFinder.Person) -> some View {
        let isFriend = friends.contains(person.code), sent = asked.contains(person.code)
        return VStack(spacing: 5) {
            Bobbing(seed: Double(person.code.hashValue % 100) / 100) {
                if let species = person.species {
                    SpeciesPortrait(species: species)
                } else {
                    Image("Daisy").resizable().scaledToFit().padding(6)
                }
            }
            .frame(width: 58, height: 58)
            Text(person.name).font(.system(size: 11, weight: .semibold)).lineLimit(1)
            Text([person.moriName, person.level.map { "LV.\($0)" }].compactMap { $0 }.joined(separator: " · "))
                .font(.system(size: 9)).opacity(0.75).lineLimit(1)
            Button {
                ask(person)
            } label: {
                Text(isFriend ? "친구" : sent ? "보냄" : "친구 신청")
                    .font(.system(size: 10, weight: .semibold))
                    .padding(.horizontal, 10).padding(.vertical, 5)
                    .background(.white.opacity(isFriend || sent ? 0.15 : 0.9), in: Capsule())
                    .foregroundStyle(isFriend || sent ? .white : .black)
            }
            .disabled(isFriend || sent)
        }
        .frame(width: 96)
        .padding(.vertical, 10)
        .cameraGlass(in: RoundedRectangle(cornerRadius: 18))
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(person.name)의 모리 \(person.moriName ?? ""), \(isFriend ? "이미 친구" : sent ? "친구 신청 보냄" : "친구 신청하기")")
    }
}

/// A gentle up-and-down float, each one a little out of step.
private struct Bobbing<Content: View>: View {
    let seed: Double
    @ViewBuilder let content: () -> Content
    @State private var up = false
    var body: some View {
        content()
            .offset(y: up ? -3 : 3)
            .animation(.easeInOut(duration: 1.8 + seed).repeatForever(autoreverses: true), value: up)
            .onAppear { up = true }
    }
}
