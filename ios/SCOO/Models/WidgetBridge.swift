import SwiftUI
import UIKit
import WidgetKit

/// Keeps the home-screen widget up to date: writes a small snapshot and three small PNGs into the app group,
/// then asks WidgetKit to reload. Does nothing if the App Groups capability is not set up yet.
@MainActor
enum WidgetBridge {
    private static var lastGarden: GardenSnapshot?
    private static let imageSide: CGFloat = 300

    /// Call whenever the garden changes.
    static func publish(_ garden: GardenSnapshot) {
        lastGarden = garden
        refresh()
    }

    /// The floating one's picture: a bred baby's portrait, a friend, or Mori.
    @ViewBuilder
    private static func hero(picked: Species?, baby: Breed?, moments: Int) -> some View {
        if let baby {
            BreedPortrait(breed: baby, stage: baby.stage(moments: moments))
        } else {
            Image(picked?.assetName ?? "Companion-mori").resizable().scaledToFit()
        }
    }

    private struct BottleState: Codable { var ready: Int; var upcoming: [Date] }
    private static let bottleKey = "widgetBottleState"

    /// Call when the bottles change: the widget shows how many can be opened, and when more will.
    static func updateBottles(_ bottles: [Bottle], now: Date = Date()) {
        let fast = UserDefaults.standard.bool(forKey: "bottleFastMode")
        let state = BottleReminders.readiness(bottles, now: now, fast: fast)
        if let data = try? JSONEncoder().encode(BottleState(ready: state.ready, upcoming: state.upcoming)) {
            UserDefaults.standard.set(data, forKey: bottleKey)
        }
        refresh()
    }

    private static func bottleState() -> BottleState? {
        UserDefaults.standard.data(forKey: bottleKey).flatMap { try? JSONDecoder().decode(BottleState.self, from: $0) }
    }

    /// The picked friend (its own EXP and name), read straight from storage (FriendStore calls `refresh` while it
    /// starts up).
    private static func ownFriend(_ species: Species) -> OwnedFriend? {
        struct Saved: Decodable { let friends: [OwnedFriend] }
        guard let data = UserDefaults.standard.data(forKey: FriendStore.key),
              let saved = try? JSONDecoder().decode(Saved.self, from: data) else { return nil }
        return saved.friends.first { $0.species == species.id }
    }

    /// Call when something outside the garden changes (the user's friend, a new baby).
    static func refresh() {
        guard let garden = lastGarden else { return }
        // The walk Live Activity counts photos since it started; it works even without the app group.
        if let started = WalkMode.startedAt {
            WalkMode.update(photos: garden.photos.filter { $0.date >= started }.count)
        }
        guard WidgetShared.container != nil else { return }
        let calendar = Calendar.current
        let friend = Species.find(UserDefaults.standard.string(forKey: "assignedCompanion") ?? "")
        // The character picked in 같이 찍기 floats in Mori's place in the app, so it leads the widget too.
        // (FriendStore clears the pick when that character leaves.)
        let raw = UserDefaults.standard.string(forKey: "companion") ?? ""
        // A floating bred baby leads the widget too.
        let floatingBaby: Breed? = Floater.babyID(raw).flatMap { id in BreedStore.shared.breeds.first { $0.id == id } }
        // Nothing (or no one the user still has) picked: the first friend floats.
        let picked = Species.find(raw).flatMap { FriendStore.shared.owns($0.id) ? $0 : nil }
            ?? (floatingBaby == nil ? FriendStore.shared.fallbackFloater : nil)
        // Everyone grows by themselves.
        let growth = GrowthRules.growth(for: floatingBaby?.xp(moments: garden.moments) ?? picked.flatMap { ownFriend($0)?.xp } ?? garden.experience)
        let sidekick = picked == friend ? nil : friend
        // The floating baby is already the big picture, so the baby line shows another one.
        let baby = BreedStore.shared.breeds.first { $0.id != floatingBaby?.id }
        let bottles = bottleState()
        var snapshot = WidgetSnapshot(
            name: floatingBaby?.name ?? picked.map { ownFriend($0)?.name ?? $0.name } ?? garden.name, level: growth.level, progress: growth.progress, moments: garden.moments,
            todayCount: garden.photos.filter { calendar.isDateInToday($0.date) }.count,
            today: calendar.startOfDay(for: Date()),
            friendName: sidekick?.name,
            baby: baby.map { item in
                let xp = item.xp(moments: garden.moments)
                return WidgetSnapshot.Baby(title: item.title, photosLeft: item.photosLeft(moments: garden.moments),
                                           adult: item.isAdult(moments: garden.moments), name: item.name,
                                           level: item.growth(moments: garden.moments).level,
                                           stage: item.stage(moments: garden.moments).title,
                                           toNextStage: FriendGrowth.toNextStage(xp: xp))
            },
            updated: Date())
        writeImage(hero(picked: picked, baby: floatingBaby, moments: garden.moments), as: "hero")
        // Live Activities only take tiny images.
        writeImage(hero(picked: picked, baby: floatingBaby, moments: garden.moments), as: "hero-small", side: 64)
        if let sidekick { writeImage(Image(sidekick.assetName).resizable().scaledToFit(), as: "friend") }
        if let baby { writeImage(BreedPortrait(breed: baby, stage: baby.stage(moments: garden.moments)), as: "baby") }
        snapshot.bottlesReady = bottles?.ready
        snapshot.bottleTimes = bottles?.upcoming
        snapshot.save()
        WidgetCenter.shared.reloadAllTimelines()
    }

    /// Widgets must stay small in memory, so images are rendered at a fixed small size.
    private static func writeImage<Content: View>(_ content: Content, as name: String, side: CGFloat = imageSide) {
        guard let url = WidgetShared.imageURL(name) else { return }
        let renderer = ImageRenderer(content: content.frame(width: side, height: side))
        renderer.scale = 1
        renderer.isOpaque = false
        guard let data = renderer.uiImage?.pngData() else { return }
        try? data.write(to: url, options: .atomic)
    }
}
