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
        // In the outfit it wears on the camera (the widget and the watch show it too).
        if let baby {
            BreedPortrait(breed: baby, stage: baby.stage(moments: moments)).dressed(fit: babyFit(baby, moments: moments))
        } else {
            Image(picked?.assetName ?? "Companion-mori").resizable().scaledToFit().dressed(fit: .of(asset: picked?.assetName ?? "Companion-mori"))
        }
    }

    private struct BottleState: Codable { var ready: Int; var upcoming: [Date] }
    private static let bottleKey = "widgetBottleState"

    /// The sent/received bottles' part, kept so a change in the drifting ones can be added to it (and back).
    private static let sentKey = "widgetSentBottleState"

    /// Call when the bottles change: the widget shows how many can be opened, and when more will.
    static func updateBottles(_ bottles: [Bottle], now: Date = Date()) {
        let fast = UserDefaults.standard.bool(forKey: "bottleFastMode")
        let state = BottleReminders.readiness(bottles, now: now, fast: fast)
        if let data = try? JSONEncoder().encode(BottleState(ready: state.ready, upcoming: state.upcoming)) {
            UserDefaults.standard.set(data, forKey: sentKey)
        }
        publishBottles(now: now)
    }

    /// Call when the bottles nobody sent (`DriftStore`) change.
    static func updateDrift(now: Date = Date()) { publishBottles(now: now) }

    /// Sent bottles plus drifting ones: what the widget counts (it adds the upcoming ones as their time comes).
    private static func publishBottles(now: Date) {
        let sent = UserDefaults.standard.data(forKey: sentKey).flatMap { try? JSONDecoder().decode(BottleState.self, from: $0) }
            ?? BottleState(ready: 0, upcoming: [])
        // Arrival times already passed since the sent part was written count as ready now.
        let sentReady = sent.ready + sent.upcoming.filter { $0 <= now }.count
        let drift = DriftStore.shared
        let combined = BottleState(ready: sentReady + drift.ready(at: now).count,
                                   upcoming: Array((sent.upcoming.filter { $0 > now } + drift.upcoming(at: now).map(\.arrivesAt)).sorted().prefix(20)))
        if let data = try? JSONEncoder().encode(combined) { UserDefaults.standard.set(data, forKey: bottleKey) }
        refresh()
    }

    private static func bottleState() -> BottleState? {
        UserDefaults.standard.data(forKey: bottleKey).flatMap { try? JSONDecoder().decode(BottleState.self, from: $0) }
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
        // The first friend, with the name the user gave it (older installs only kept its kind).
        let first = FriendStore.shared.starter
        let friend = first?.character ?? Species.find(UserDefaults.standard.string(forKey: "assignedCompanion") ?? "")
        // The character picked in 같이 찍기 floats in Mori's place in the app, so it leads the widget too.
        // (FriendStore clears the pick when that character leaves.)
        let raw = UserDefaults.standard.string(forKey: "companion") ?? ""
        // The same one the camera shows: the pick, or whoever takes over when it left (see `Floater.current`).
        let current = Floater.current(raw, babies: BreedStore.shared.breeds)
        let floatingBaby = current?.baby
        let picked = current?.species
        // Everyone grows by themselves.
        let growth = GrowthRules.growth(for: floatingBaby?.xp(moments: garden.moments) ?? current?.friend?.xp ?? garden.experience)
        let firstFloats = first.map { $0.id == current?.friend?.id } ?? (picked == friend)
        let sidekick = firstFloats ? nil : friend
        // The floating baby is already the big picture, so the baby line shows another one.
        let baby = BreedStore.shared.breeds.first { $0.id != floatingBaby?.id }
        let bottles = bottleState()
        var snapshot = WidgetSnapshot(
            name: floatingBaby?.name ?? current?.friend?.name ?? garden.name, level: growth.level, progress: growth.progress, moments: garden.moments,
            todayCount: garden.photos.filter { calendar.isDateInToday($0.date) }.count,
            today: calendar.startOfDay(for: Date()),
            friendName: sidekick.map { first?.name ?? $0.name },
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
        // The watch swims with the same one.
        WatchBridge.shared.send(name: snapshot.name, image: png(hero(picked: picked, baby: floatingBaby, moments: garden.moments), side: 120))
    }

    /// Widgets must stay small in memory, so images are rendered at a fixed small size.
    private static func writeImage<Content: View>(_ content: Content, as name: String, side: CGFloat = imageSide) {
        guard let url = WidgetShared.imageURL(name), let data = png(content, side: side) else { return }
        try? data.write(to: url, options: .atomic)
    }

    private static func png<Content: View>(_ content: Content, side: CGFloat) -> Data? {
        let renderer = ImageRenderer(content: content.frame(width: side, height: side))
        renderer.scale = 1
        renderer.isOpaque = false
        return renderer.uiImage?.pngData()
    }
}
