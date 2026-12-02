import Foundation
import Combine

/// Bottles nobody sent, so the number of friends can grow without giving one away:
/// - 떠밀려 온 유리병: the sea brings one while you take photos (the first after a few photos, then now and then).
/// - 첫 방문 유리병: the day after the first photo in a new 시군구, a friend of that place comes.
/// Kept on this iPhone; opening one adds the friend (`OwnedFriend.How.drift` / `.explored`).
struct DriftBottle: Codable, Identifiable, Equatable {
    enum Kind: String, Codable { case drift, visit }
    let id: UUID
    let kind: Kind
    let species: String
    /// Where it floated from ("서울 성북구"), if known.
    let origin: String?
    let arrivesAt: Date

    func hasArrived(at now: Date) -> Bool { arrivesAt <= now }
}

enum DriftRules {
    /// The welcome bottle comes after this many photos with a friend.
    static let welcomePhotos = 5
    /// After that, one comes when at least this many photos were taken since the last one…
    static let photosBetween = 3
    /// …and this long has passed (3 days; 3 minutes in the fast test mode).
    static func gap(fast: Bool) -> TimeInterval { fast ? 3 * 60 : 3 * 86_400 }
    /// A new place's friend comes the next day (a minute in the fast test mode).
    static func visitDelay(fast: Bool) -> TimeInterval { fast ? 60 : 86_400 }

    /// Whether the sea brings a bottle after this photo. `waiting`: one is already there, unopened.
    static func shouldDrift(photosSince: Int, lastDrift: Date?, now: Date, fast: Bool, waiting: Bool) -> Bool {
        guard !waiting else { return false }
        guard let lastDrift else { return photosSince >= welcomePhotos }
        return photosSince >= photosBetween && now.timeIntervalSince(lastDrift) >= gap(fast: fast)
    }

    /// Who is in a drifting bottle: someone not met yet (and not already on the way), from anywhere.
    /// nil when the user already has everyone.
    static func driftSpecies<G: RandomNumberGenerator>(owned: Set<String>, pending: Set<String>,
                                                       using generator: inout G) -> Species? {
        Species.all.filter { !$0.isEvent && !owned.contains($0.id) && !pending.contains($0.id) }
            .randomElement(using: &generator)
    }

    /// Who comes from a newly visited place: its own character if not met yet, else one of its five.
    static func visitSpecies<G: RandomNumberGenerator>(_ region: Region, owned: Set<String>, pending: Set<String>,
                                                       using generator: inout G) -> Species? {
        let fresh = region.candidateSpecies.filter { !$0.isEvent && !owned.contains($0.id) && !pending.contains($0.id) }
        if let local = fresh.first(where: { $0.id == region.friendID }) { return local }
        return fresh.randomElement(using: &generator)
    }
}

@MainActor
final class DriftStore: ObservableObject {
    static let shared = DriftStore()
    private static let key = "driftBottles"
    private static let photosKey = "driftPhotosSince"
    private static let lastKey = "driftLastAt"

    @Published private(set) var bottles: [DriftBottle] = []
    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        if let data = defaults.data(forKey: Self.key), let saved = try? JSONDecoder().decode([DriftBottle].self, from: data) {
            bottles = saved
        }
    }

    private var fast: Bool { defaults.bool(forKey: "bottleFastMode") }

    func ready(at now: Date) -> [DriftBottle] { bottles.filter { $0.hasArrived(at: now) } }
    func upcoming(at now: Date) -> [DriftBottle] { bottles.filter { !$0.hasArrived(at: now) }.sorted { $0.arrivesAt < $1.arrivesAt } }

    /// After a photo taken with a friend floating. Returns the bottle if the sea just brought one.
    @discardableResult
    func photoTaken(friends: FriendStore, now: Date = Date()) -> DriftBottle? {
        let photos = defaults.integer(forKey: Self.photosKey) + 1
        defaults.set(photos, forKey: Self.photosKey)
        let last = defaults.object(forKey: Self.lastKey) as? Date
        let waiting = bottles.contains { $0.kind == .drift }
        guard DriftRules.shouldDrift(photosSince: photos, lastDrift: last, now: now, fast: fast, waiting: waiting) else { return nil }
        var generator = SystemRandomNumberGenerator()
        guard let species = DriftRules.driftSpecies(owned: Set(friends.friends.map(\.species)),
                                                    pending: Set(bottles.map(\.species)), using: &generator) else { return nil }
        let origin = Regions.startsIn(species.id).randomElement(using: &generator)?.title
        let bottle = DriftBottle(id: UUID(), kind: .drift, species: species.id, origin: origin, arrivesAt: now)
        defaults.set(0, forKey: Self.photosKey)
        defaults.set(now, forKey: Self.lastKey)
        append(bottle)
        return bottle
    }

    /// The first photo in a 시군구 that is not home: a friend of that place comes the next day.
    @discardableResult
    func visited(_ region: Region, home: String?, friends: FriendStore, now: Date = Date()) -> DriftBottle? {
        guard region.id != home, !bottles.contains(where: { $0.kind == .visit && $0.origin == region.title }) else { return nil }
        var generator = SystemRandomNumberGenerator()
        guard let species = DriftRules.visitSpecies(region, owned: Set(friends.friends.map(\.species)),
                                                    pending: Set(bottles.map(\.species)), using: &generator) else { return nil }
        let bottle = DriftBottle(id: UUID(), kind: .visit, species: species.id, origin: region.title,
                                 arrivesAt: now.addingTimeInterval(DriftRules.visitDelay(fast: fast)))
        append(bottle)
        return bottle
    }

    /// Opens an arrived bottle: the friend joins. Returns who came.
    func open(_ bottle: DriftBottle, friends: FriendStore, now: Date = Date()) -> Species? {
        guard bottle.hasArrived(at: now), let species = Species.find(bottle.species) else { return nil }
        bottles.removeAll { $0.id == bottle.id }
        save()
        if !friends.owns(species.id) {
            friends.add(species, how: bottle.kind == .drift ? .drift : .explored, origin: bottle.origin, now: now)
        }
        return species
    }

    private func append(_ bottle: DriftBottle) {
        bottles.append(bottle)
        save()
    }

    private func save() {
        if let data = try? JSONEncoder().encode(bottles) { defaults.set(data, forKey: Self.key) }
        // The widget's 유리병 badge and the "washed up" notifications follow these bottles too.
        guard defaults === UserDefaults.standard else { return }
        WidgetBridge.updateDrift()
        let current = bottles
        Task { await LocalNotifier.rescheduleDrift(current) }
    }
}
