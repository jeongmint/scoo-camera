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
    @State private var showHelp = false

    var body: some View {
        TimelineView(.periodic(from: .now, by: 5)) { context in
            let now = context.date
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    washedUp(now)
                    fromSea(now)
                    arrived(now)
                    send(now)
                    traveling(now)
                    letters(now)
                }
                .padding(20)
            }
            .refreshable { await bottles.load() }
        }
        .glassSheet()
        .navigationTitle("유리병 입양")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button { showHelp = true } label: { Image(systemName: "questionmark.circle") }
                    .accessibilityLabel("유리병 입양 도움말")
                    .popover(isPresented: $showHelp) { help.presentationCompactAdaptation(.popover) }
            }
        }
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

    private var help: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("하루 한 번 모리나 아기를 띄워요", systemImage: "water.waves")
            Label("다음 날 누군가의 유리병이 와요", systemImage: "arrow.down.circle")
            Label("짝이 없으면 바다에서 새 모리가 와요", systemImage: "sparkles")
            Label("보낸 아이는 가끔 편지를 보내요", systemImage: "envelope")
            Label("처음 가 본 동네에서 찍으면 그 동네 모리가 와요", systemImage: "mappin.and.ellipse")
            Label(bottles.isOnline ? "진짜 사람들과 주고받는 중" : "이 기기 안에서 시험하는 중",
                  systemImage: bottles.isOnline ? "globe.asia.australia" : "iphone")
                .foregroundStyle(Palette.sage)
        }
        .font(.caption)
        .padding(16)
        .frame(width: 300, alignment: .leading)
    }

    // MARK: Arrived

    @ViewBuilder
    private func arrived(_ now: Date) -> some View {
        let ready = bottles.bottles.filter { $0.direction == .incoming && $0.hasArrived(at: now) && !$0.opened }
        if !ready.isEmpty {
            section("도착한 유리병") {
                ForEach(ready) { bottle in
                    HStack(spacing: 12) {
                        BottleGlyph().frame(width: 26, height: 40)
                        Text("\(bottle.origin)에서 온 유리병").font(.footnote.weight(.medium))
                        Spacer()
                        pill("열기") { open(bottle) }.disabled(bottles.busy)
                    }
                    .padding(12)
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
                    HStack(spacing: 12) {
                        BottleGlyph().frame(width: 26, height: 40)
                        Text(bottle.kind == .visit ? "\(bottle.origin ?? "새 동네")에서 온 유리병" : "바다가 데려온 유리병")
                            .font(.footnote.weight(.medium))
                        Spacer()
                        pill("열기") {
                            if let species = drift.open(bottle, friends: friends, now: now) {
                                UINotificationFeedbackGenerator().notificationOccurred(.success)
                                gift = .character(species)
                            }
                        }
                    }
                    .padding(12)
                    .background(.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 16))
                }
                ForEach(coming) { bottle in
                    HStack(spacing: 12) {
                        BottleGlyph().frame(width: 20, height: 30).opacity(0.5)
                        Text("\(bottle.origin ?? "어딘가")에서 오는 중").font(.footnote)
                        Spacer()
                        Text(bottle.arrivesAt.formatted(date: .omitted, time: .shortened)).font(.caption2).foregroundStyle(.secondary)
                    }
                    .padding(10)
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
            section("바다에서 온 모리") {
                ForEach(recent) { friend in
                    HStack(spacing: 12) {
                        if let species = friend.character { SpeciesPortrait(species: species).frame(width: 40, height: 40) }
                        Text(friend.name).font(.footnote.weight(.medium))
                        Spacer()
                    }
                    .padding(10)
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
        return section("띄우기") {
            if travellers.isEmpty && breeds.breeds.isEmpty {
                Text("띄울 모리가 없어요").font(.caption).foregroundStyle(.secondary)
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 10) {
                        ForEach(travellers) { friend in
                            choice(id: friend.id, title: friend.character?.name ?? friend.species, note: "모리") {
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
                    HStack(spacing: 6) {
                        Label(place.title, systemImage: "mappin").font(.caption2).foregroundStyle(.secondary)
                        Spacer()
                        ForEach(place.candidateSpecies) { species in
                            SpeciesPortrait(species: species).frame(width: 24, height: 24)
                                .opacity(friends.owns(species.id) ? 0.4 : 1)
                        }
                    }
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("\(place.title)에서 띄워요. 짝이 없으면 이 동네 모리가 와요")
                }
                HStack(spacing: 10) {
                    Button { wantsNews.toggle() } label: {
                        Label("소식 받기", systemImage: wantsNews ? "envelope.fill" : "envelope")
                            .font(.caption.weight(.medium))
                            .padding(.horizontal, 12).padding(.vertical, 9)
                            .background(wantsNews ? Palette.sage.opacity(0.3) : .white.opacity(0.08), in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .accessibilityValue(wantsNews ? "켬" : "끔")
                    Button { sendPicked(now) } label: {
                        Label(allowed || !canPart ? "띄우기" : "오늘은 띄웠어요", systemImage: "water.waves")
                            .font(.subheadline.weight(.semibold))
                            .frame(maxWidth: .infinity).padding(.vertical, 10)
                            .background(picked != nil && allowed && canPart ? Palette.moss : Palette.sage.opacity(0.35), in: Capsule())
                            .foregroundStyle(.white)
                    }
                    .disabled(picked == nil || !allowed || !canPart || bottles.busy)
                }
                if !canPart {
                    Text("모리가 둘 이상일 때 띄울 수 있어요").font(.caption2).foregroundStyle(.secondary)
                } else if allowed && picked != nil {
                    Text("띄운 아이는 돌아오지 않아요").font(.caption2).foregroundStyle(.secondary)
                } else if !allowed {
                    Text("\(BottleRules.until(BottleRules.nextSend(after: now), from: now)) 다시 띄울 수 있어요").font(.caption2).foregroundStyle(.secondary)
                }
            }
        }
    }

    private func choice<Picture: View>(id: UUID, title: String, note: String, @ViewBuilder picture: () -> Picture) -> some View {
        let chosen = picked == id
        return Button { picked = id } label: {
            VStack(spacing: 4) {
                picture().frame(width: 60, height: 60)
                Text(title).font(.system(size: 10)).lineLimit(1).frame(width: 70)
                Text(note).font(.system(size: 8)).foregroundStyle(.secondary)
            }
            .padding(7)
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
            section("보낸 아이들") {
                ForEach(sent) { bottle in
                    let letters = BottleRules.letters(for: [bottle], now: now, fast: fast, moments: bottles.moments).count
                    HStack(spacing: 12) {
                        BottleFace(bottle: bottle).frame(width: 34, height: 34)
                        VStack(alignment: .leading, spacing: 2) {
                            HStack(spacing: 4) {
                                Text(bottle.title).font(.footnote.weight(.medium))
                                Text(bottle.sentAt.formatted(date: .abbreviated, time: .omitted)).font(.caption2).foregroundStyle(.secondary)
                            }
                            Text(BottleRules.sentStatus(bottle, now: now, fast: fast, real: bottles.isOnline, letters: letters))
                                .font(.caption2).foregroundStyle(.secondary)
                        }
                    }
                }
            }
        }
        if !coming.isEmpty {
            section("오는 중") {
                ForEach(coming) { bottle in
                    HStack(spacing: 12) {
                        BottleGlyph().frame(width: 20, height: 30).opacity(0.7)
                        Text("\(BottleRules.until(bottle.arrivesAt, from: now)) 도착").font(.footnote)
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
            section("소식") {
                if all.isEmpty {
                    Text("곧 소식이 올 거예요").font(.caption).foregroundStyle(.secondary)
                }
                ForEach(all) { letter in
                    HStack(alignment: .top, spacing: 12) {
                        BottleFace(bottle: letter.bottle).frame(width: 38, height: 38)
                        VStack(alignment: .leading, spacing: 4) {
                            Text(letter.text).font(.footnote)
                            Text("\(letter.bottle.title) · \(letter.date.formatted(date: .abbreviated, time: .shortened))")
                                .font(.caption2).foregroundStyle(.secondary)
                        }
                    }
                    .padding(10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 14))
                }
            }
        }
    }

    private func section<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title).font(.footnote.weight(.semibold)).foregroundStyle(.secondary)
            content()
        }
    }

    /// The small green button on a bottle card.
    private func pill(_ title: String, action: @escaping () -> Void) -> some View {
        Button(title, action: action)
            .font(.caption.weight(.semibold)).padding(.horizontal, 14).padding(.vertical, 7)
            .background(Palette.moss, in: Capsule()).foregroundStyle(.white)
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
        VStack(spacing: 12) {
            switch gift {
            case .baby(let baby):
                Text("\(baby.origin ?? "어딘가")에서 온 아이").font(.caption).foregroundStyle(.secondary)
                BreedPortrait(breed: baby, live: true).frame(width: 150, height: 150)
                NameEditor(fallback: baby.autoName) { try BreedStore.shared.rename(baby.id, to: $0) }
                Text(baby.title).font(.caption2).foregroundStyle(.secondary)
            case .character(let species):
                Text("새 모리가 왔어요").font(.caption).foregroundStyle(.secondary)
                SpeciesPortrait(species: species, live: true).frame(width: 150, height: 150)
                if let newest = FriendStore.shared.friends.last(where: { $0.species == species.id }) {
                    NameEditor(fallback: species.name) { try FriendStore.shared.rename(newest.id, to: $0) }
                } else {
                    Text(species.name).font(.headline)
                }
            }
            Button("반가워!") { dismiss() }
                .font(.subheadline.weight(.semibold)).padding(.horizontal, 28).padding(.vertical, 9)
                .background(Palette.moss, in: Capsule()).foregroundStyle(.white)
                .padding(.top, 6)
        }
        .padding(24)
        .presentationDetents([.medium])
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
