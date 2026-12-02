import SwiftUI
import UIKit

/// 유리병 입양: once a day, send one of my characters or babies off. The next day either someone else's bottle
/// comes back (adoption), or, if nobody came, the sea brings a new character. Letters come from those that left.
/// With the server configured the other side is real people; otherwise it is simulated on this device (`LocalOcean`).
struct BottleScreen: View {
    @EnvironmentObject private var garden: GardenStore
    @ObservedObject private var breeds = BreedStore.shared
    @StateObject private var bottles = BottleStore.preferred()
    @ObservedObject private var friends = FriendStore.shared
    @ObservedObject private var drift = DriftStore.shared
    @StateObject private var locator = DistrictLocator()
    /// Where the user is now: a bottle sent from here brings this place's friends if nobody swaps.
    @State private var here: Region?
    @AppStorage("bottleFastMode") private var fast = false
    @AppStorage("district") private var districtRaw = ""
    /// A character (OwnedFriend id) or a baby (Breed id).
    @State private var picked: UUID?
    @State private var wantsNews = true
    @State private var drifting = false
    @State private var gift: BottleGift?
    @State private var error: String?

    var body: some View {
        TimelineView(.periodic(from: .now, by: 5)) { context in
            let now = context.date
            ScrollView {
                VStack(alignment: .leading, spacing: 26) {
                    Text("하루에 한 번, 친구나 아기 하나를 유리병에 담아 띄워요. 다음 날 누군가의 유리병이 떠내려오거나, 아무도 없으면 바다에서 새 친구가 와요. 보낸 아이는 가끔 편지를 보내요.\n보내지 않아도, 친구와 사진을 찍다 보면 가끔 유리병이 떠밀려 오고, 처음 가 본 동네에서 사진을 찍으면 다음 날 그 동네 친구가 와요.")
                        .font(.footnote).foregroundStyle(.secondary)
                    Label(bottles.isOnline ? "진짜 사람들과 주고받는 중" : "이 기기 안에서 시험하는 중",
                          systemImage: bottles.isOnline ? "globe.asia.australia" : "iphone")
                        .font(.caption2).foregroundStyle(Palette.sage)
                    washedUp(now)
                    fromSea(now)
                    arrived(now)
                    send(now)
                    traveling(now)
                    letters(now)
                }
                .padding(22)
            }
            .refreshable { await bottles.load() }
        }
        .glassSheet()
        .navigationTitle("유리병 입양")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { breeds.load() }
        .task {
            if let spot = await locator.quickLocation() { here = await locator.region(at: spot) }
            await bottles.load()
            await settle()
            // Online, bottles can be matched by other people at any time: look again every half minute.
            while bottles.isOnline && !Task.isCancelled {
                try? await Task.sleep(for: .seconds(30))
                await bottles.load()
                await settle()
            }
        }
        .overlay { if drifting { DriftingBottle().transition(.opacity) } }
        .sheet(item: $gift) { gift in AdoptedSheet(gift: gift) }
        .alert("유리병", isPresented: Binding(get: { error != nil || bottles.message != nil },
                                           set: { if !$0 { error = nil; bottles.message = nil } })) {
            Button("확인", role: .cancel) { }
        } message: { Text(error ?? bottles.message ?? "") }
    }

    // MARK: Arrived

    @ViewBuilder
    private func arrived(_ now: Date) -> some View {
        let ready = bottles.bottles.filter { $0.direction == .incoming && $0.hasArrived(at: now) && !$0.opened }
        if !ready.isEmpty {
            section("도착한 유리병") {
                ForEach(ready) { bottle in
                    HStack(spacing: 14) {
                        BottleGlyph().frame(width: 34, height: 52)
                        VStack(alignment: .leading, spacing: 3) {
                            Text("\(bottle.origin)에서 온 유리병").font(.subheadline.weight(.medium))
                            Text("안에서 무언가 꼼지락거려요").font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button("열어보기") { open(bottle) }
                            .disabled(bottles.busy)
                            .font(.caption.weight(.semibold)).padding(.horizontal, 14).padding(.vertical, 8)
                            .background(Palette.moss, in: Capsule()).foregroundStyle(.white)
                    }
                    .padding(14)
                    .background(.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 16))
                }
            }
        }
    }

    private func open(_ bottle: Bottle) {
        Task {
            do {
                gift = try await bottles.open(bottle, breeds: breeds, friends: friends, moments: garden.snapshot.moments)
                UINotificationFeedbackGenerator().notificationOccurred(.success)
            } catch {
                self.error = error.localizedDescription
            }
        }
    }

    // MARK: Bottles nobody sent

    /// 떠밀려 온 유리병 and 첫 방문 유리병 (`DriftStore`): opened here, and the ones still on the way.
    @ViewBuilder
    private func washedUp(_ now: Date) -> some View {
        let ready = drift.ready(at: now)
        let coming = drift.upcoming(at: now)
        if !ready.isEmpty || !coming.isEmpty {
            section("떠밀려 온 유리병") {
                ForEach(ready) { bottle in
                    HStack(spacing: 14) {
                        BottleGlyph().frame(width: 34, height: 52)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(bottle.kind == .visit ? "\(bottle.origin ?? "새 동네")에서 온 유리병" : "바다가 데려온 유리병")
                                .font(.subheadline.weight(.medium))
                            Text(bottle.kind == .visit ? "처음 가 본 동네의 친구가 들어 있어요" : "아직 못 만난 친구가 들어 있어요")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button("열어보기") {
                            if let species = drift.open(bottle, friends: friends, now: now) {
                                UINotificationFeedbackGenerator().notificationOccurred(.success)
                                gift = .character(species)
                            }
                        }
                        .font(.caption.weight(.semibold)).padding(.horizontal, 14).padding(.vertical, 8)
                        .background(Palette.moss, in: Capsule()).foregroundStyle(.white)
                    }
                    .padding(14)
                    .background(.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 16))
                }
                ForEach(coming) { bottle in
                    HStack(spacing: 14) {
                        BottleGlyph().frame(width: 26, height: 40).opacity(0.5)
                        VStack(alignment: .leading, spacing: 3) {
                            Text("\(bottle.origin ?? "어딘가")에서 오는 중").font(.subheadline)
                            Text("\(bottle.arrivesAt.formatted(date: .omitted, time: .shortened))쯤 도착해요 · 처음 사진을 찍은 동네의 친구")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                    }
                    .padding(12)
                    .background(.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 16))
                }
            }
        }
    }

    // MARK: From the sea

    /// Characters the sea brought in the last three days (bottles nobody came for).
    @ViewBuilder
    private func fromSea(_ now: Date) -> some View {
        let recent = friends.friends.filter { $0.how == .sea && now.timeIntervalSince($0.since) < 3 * 86_400 }
        if !recent.isEmpty {
            section("바다에서 온 친구") {
                ForEach(recent) { friend in
                    HStack(spacing: 14) {
                        if let species = friend.character { SpeciesPortrait(species: species).frame(width: 52, height: 52) }
                        VStack(alignment: .leading, spacing: 3) {
                            Text(friend.character?.name ?? "새 친구").font(.subheadline.weight(.medium))
                            Text("띄운 유리병의 짝이 없어서 바다가 새 친구를 데려왔어요").font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    .padding(12)
                    .background(.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 16))
                }
            }
        }
    }

    private func settle() async {
        let came = await bottles.settleWaiting(home: Regions.resolve(districtRaw), friends: friends, fast: fast)
        if let first = came.first {
            UINotificationFeedbackGenerator().notificationOccurred(.success)
            gift = .character(first)
        }
    }

    // MARK: Send

    private func send(_ now: Date) -> some View {
        let allowed = bottles.canSend(now: now, fast: fast)
        let travellers = friends.friends.filter(\.canTravel)
        let canPart = BottleStore.canPart(friends: friends.friends.count, babies: breeds.breeds.count)
        return section("유리병 띄우기") {
            if travellers.isEmpty && breeds.breeds.isEmpty {
                Text("띄울 친구가 없어요.").font(.footnote).foregroundStyle(.secondary)
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 10) {
                        ForEach(travellers) { friend in
                            choice(id: friend.id, title: friend.character?.name ?? friend.species, note: "친구") {
                                if let species = friend.character { SpeciesPortrait(species: species) }
                            }
                        }
                        ForEach(breeds.breeds) { baby in
                            choice(id: baby.id, title: baby.title, note: "아기") {
                                BreedPortrait(breed: baby, stage: baby.stage(moments: garden.snapshot.moments))
                            }
                        }
                    }
                }
                if let place = here ?? Regions.resolve(districtRaw) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("\(place.title)에서 띄워요 · 짝이 없으면 이 동네 친구 중 하나가 와요").font(.caption)
                        HStack(spacing: 6) {
                            ForEach(place.candidateSpecies) { species in
                                SpeciesPortrait(species: species).frame(width: 30, height: 30)
                                    .opacity(friends.owns(species.id) ? 0.4 : 1)
                            }
                        }
                    }
                    .foregroundStyle(.secondary)
                }
                Toggle("가끔 소식 전해줘", isOn: $wantsNews).font(.subheadline).tint(Palette.sage)
                Button { sendPicked(now) } label: {
                    Label("유리병에 담아 띄우기", systemImage: "water.waves").font(.headline)
                        .frame(maxWidth: .infinity).padding(.vertical, 13)
                        .background(picked != nil && allowed && canPart ? Palette.moss : Palette.sage.opacity(0.35), in: Capsule())
                        .foregroundStyle(.white)
                }
                .disabled(picked == nil || !allowed || !canPart || bottles.busy)
                Text(!canPart ? "마지막 한 마리는 보낼 수 없어요. 친구가 둘 이상일 때 띄울 수 있어요."
                     : allowed ? "띄운 아이는 내 목록에서 떠나요. 되돌릴 수 없어요. 내일 이맘때 답이 오고, 보낸 아이는 아래 '내가 보낸 아이들'에서 볼 수 있어요."
                     : "오늘은 이미 유리병을 띄웠어요. 자정이 지나면(\(BottleRules.until(BottleRules.nextSend(after: now), from: now))) 또 띄울 수 있어요.")
                    .font(.caption).foregroundStyle(allowed || !canPart ? Color.secondary : Palette.moss)
            }
        }
    }

    private func choice<Picture: View>(id: UUID, title: String, note: String, @ViewBuilder picture: () -> Picture) -> some View {
        let chosen = picked == id
        return Button { picked = id } label: {
            VStack(spacing: 4) {
                picture().frame(width: 74, height: 74)
                Text(title).font(.system(size: 10)).lineLimit(1).frame(width: 84)
                Text(note).font(.system(size: 8)).foregroundStyle(.secondary)
            }
            .padding(8)
            .background(chosen ? Palette.sage.opacity(0.25) : .white.opacity(0.08), in: RoundedRectangle(cornerRadius: 14))
        }
        .buttonStyle(.plain)
    }

    private func sendPicked(_ now: Date) {
        guard let id = picked else { return }
        Task {
            do {
                let from = here?.id ?? (districtRaw.isEmpty ? nil : districtRaw)
                if let friend = friends.friends.first(where: { $0.id == id }) {
                    try await bottles.send(friend, wantsNews: wantsNews, from: from, friends: friends, babies: breeds.breeds.count,
                                           fast: fast, now: now)
                } else if let baby = breeds.breeds.first(where: { $0.id == id }) {
                    try await bottles.send(baby, wantsNews: wantsNews, from: from, breeds: breeds, friends: friends.friends.count,
                                           fast: fast, now: now)
                } else { return }
                picked = nil
                UIImpactFeedbackGenerator(style: .soft).impactOccurred()
                withAnimation { drifting = true }
                try? await Task.sleep(for: .seconds(1.8))
                withAnimation { drifting = false }
            } catch {
                self.error = error.localizedDescription
            }
        }
    }

    // MARK: Traveling

    /// Every bottle I sent, where it is now and when its news comes, and the ones still drifting to me.
    @ViewBuilder
    private func traveling(_ now: Date) -> some View {
        let sent = bottles.bottles.filter { $0.direction == .outgoing }.sorted { $0.sentAt > $1.sentAt }
        let coming = bottles.bottles.filter { $0.direction == .incoming && !$0.hasArrived(at: now) }
        if !sent.isEmpty {
            section("내가 보낸 아이들") {
                ForEach(sent) { bottle in
                    let letters = BottleRules.letters(for: [bottle], now: now, fast: fast, moments: bottles.moments).count
                    HStack(spacing: 12) {
                        BottleFace(bottle: bottle).frame(width: 40, height: 40)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("\(bottle.title) · \(bottle.sentAt.formatted(date: .abbreviated, time: .omitted))에 보냄")
                                .font(.subheadline)
                            Text(BottleRules.sentStatus(bottle, now: now, fast: fast, real: bottles.isOnline, letters: letters))
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
            }
        }
        if !coming.isEmpty {
            section("떠내려오는 유리병") {
                ForEach(coming) { bottle in
                    HStack(spacing: 12) {
                        BottleGlyph().frame(width: 22, height: 34).opacity(0.7)
                        Text("어딘가에서 떠내려오는 중 · \(BottleRules.until(bottle.arrivesAt, from: now)) 도착")
                            .font(.subheadline)
                    }
                }
            }
        }
    }

    // MARK: Letters

    @ViewBuilder
    private func letters(_ now: Date) -> some View {
        let all = BottleRules.letters(for: bottles.bottles, now: now, fast: fast, moments: bottles.moments)
        let sent = bottles.bottles.filter { $0.direction == .outgoing && $0.hasArrived(at: now) }
        if !all.isEmpty || !sent.isEmpty {
            section("입양 간 아이들의 소식") {
                if all.isEmpty {
                    Text("도착했다는 소식이 곧 올 거예요.").font(.footnote).foregroundStyle(.secondary)
                }
                ForEach(all) { letter in
                    HStack(alignment: .top, spacing: 12) {
                        BottleFace(bottle: letter.bottle).frame(width: 46, height: 46)
                        VStack(alignment: .leading, spacing: 4) {
                            Text(letter.text).font(.subheadline)
                            Text("\(letter.bottle.title) · \(letter.date.formatted(date: .abbreviated, time: .shortened))")
                                .font(.caption2).foregroundStyle(.secondary)
                        }
                    }
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 14))
                }
            }
        }
    }

    private func section<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title).font(.subheadline.weight(.semibold))
            content()
        }
    }
}

// MARK: - Pieces

/// A little glass bottle with a cork.
private struct BottleGlyph: View {
    var body: some View {
        GeometryReader { proxy in
            let w = proxy.size.width, h = proxy.size.height
            ZStack(alignment: .top) {
                RoundedRectangle(cornerRadius: w * 0.35)
                    .fill(LinearGradient(colors: [Color(red: 0.78, green: 0.9, blue: 0.88).opacity(0.9), Color(red: 0.6, green: 0.78, blue: 0.8).opacity(0.8)],
                                         startPoint: .topLeading, endPoint: .bottomTrailing))
                    .overlay { RoundedRectangle(cornerRadius: w * 0.35).stroke(.white.opacity(0.8), lineWidth: 1) }
                    .frame(width: w, height: h * 0.72)
                    .offset(y: h * 0.28)
                RoundedRectangle(cornerRadius: 2).fill(Color(red: 0.7, green: 0.85, blue: 0.84).opacity(0.9))
                    .frame(width: w * 0.42, height: h * 0.2).offset(y: h * 0.1)
                RoundedRectangle(cornerRadius: 2).fill(Color(red: 0.72, green: 0.55, blue: 0.38))
                    .frame(width: w * 0.36, height: h * 0.12)
            }
            .frame(width: w, height: h)
        }
        .accessibilityHidden(true)
    }
}

/// The bottle bobbing off to sea after it is sent.
private struct DriftingBottle: View {
    @State private var away = false
    var body: some View {
        ZStack {
            Color.black.opacity(0.15).ignoresSafeArea()
            VStack(spacing: 14) {
                BottleGlyph().frame(width: 60, height: 92)
                    .rotationEffect(.degrees(away ? 24 : -8))
                    .offset(x: away ? 260 : 0, y: away ? -30 : 0)
                    .opacity(away ? 0 : 1)
                Image(systemName: "water.waves").font(.largeTitle).foregroundStyle(Palette.sage)
                Text("둥실둥실, 잘 다녀와!").font(.subheadline.weight(.medium))
                Text("내일 이맘때 답이 와요").font(.caption).foregroundStyle(.secondary)
            }
            .padding(30)
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 24))
            .environment(\.colorScheme, .dark)
        }
        .onAppear { withAnimation(.easeIn(duration: 1.5)) { away = true } }
    }
}

private struct AdoptedSheet: View {
    let gift: BottleGift
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        VStack(spacing: 16) {
            switch gift {
            case .baby(let baby):
                BreedPortrait(breed: baby).frame(width: 200, height: 200)
                Text("\(baby.origin ?? "어딘가")에서 온 아이").font(.title3.weight(.semibold))
                Text(baby.title).font(.subheadline).foregroundStyle(.secondary)
                NameEditor(fallback: baby.autoName) { try BreedStore.shared.rename(baby.id, to: $0) }.frame(maxWidth: 300)
                Text("우리 아기들에 들어왔어요. 카메라에 띄워 두고 함께 찍으면 자라서, 레벨 \(FriendGrowth.growingLevel)에 성장기, \(FriendGrowth.bloomLevel)에 데이지를 단 만개가 돼요.")
                    .font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.center)
            case .character(let species):
                SpeciesPortrait(species: species).frame(width: 200, height: 200)
                Text("새 친구, \(species.name)").font(.title3.weight(.semibold))
                if let newest = FriendStore.shared.friends.last(where: { $0.species == species.id }) {
                    NameEditor(fallback: species.name) { try FriendStore.shared.rename(newest.id, to: $0) }.frame(maxWidth: 300)
                }
                Text("내 친구가 됐어요. 카메라에 띄워 두고 함께 찍으면 자라고, 만개하면 교배할 때 부모로 고를 수 있어요.")
                    .font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.center)
            }
            Button("반가워!") { dismiss() }
                .font(.headline).padding(.horizontal, 36).padding(.vertical, 12)
                .background(Palette.moss, in: Capsule()).foregroundStyle(.white)
        }
        .padding(28)
        .presentationDetents([.medium, .large])
        .glassPresentation()
        .preferredColorScheme(.dark)
    }
}

/// The one inside a bottle: a character, or a bred baby.
struct BottleFace: View {
    let bottle: Bottle
    var body: some View {
        if let species = bottle.character { SpeciesPortrait(species: species) } else { BreedPortrait(breed: bottle.baby) }
    }
}
