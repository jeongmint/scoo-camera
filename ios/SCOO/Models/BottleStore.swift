import Foundation
import Combine

/// Where bottles come from: the device alone (simulated sea) or the SCOO server (real people).
protocol BottleBackend {
    var isOnline: Bool { get }
    func load() async throws -> [Bottle]
    /// Sends a baby; returns the new bottle's id and the updated list. Throws only when the bottle did not (surely)
    /// leave; a failed reload after that returns `current`.
    func send(_ baby: Breed, origin: String, wantsNews: Bool, fast: Bool, now: Date, current: [Bottle]) async throws -> (UUID, [Bottle])
    /// Marks an arrived bottle opened; returns the updated list (`current` with it marked, when only the reload failed).
    func open(_ bottle: Bottle, now: Date, current: [Bottle]) async throws -> [Bottle]
    /// Words the new families shared for babies this account sent away; nil on the simulated sea.
    func moments() async throws -> [BottleMoment]?
    /// Nobody came for this bottle in time: marks it settled so the sea can bring a new character instead.
    /// True only once, and only when it is due.
    func settle(_ bottle: Bottle, fast: Bool, now: Date, current: [Bottle]) async throws -> (Bool, [Bottle])
}

extension BottleBackend {
    func moments() async throws -> [BottleMoment]? { nil }
}

/// What came out of an opened bottle.
enum BottleGift: Identifiable, Equatable {
    case baby(Breed)
    case character(Species)
    var id: String {
        switch self {
        case .baby(let baby): return baby.id.uuidString
        case .character(let species): return species.id
        }
    }
    /// What it is called (for "다시 받아 왔어요").
    var name: String {
        switch self {
        case .baby(let baby): return baby.name
        case .character(let species): return species.name
        }
    }
}

/// Bottles sent and received. Babies move between this and `BreedStore`: sending removes one, opening adopts one.
@MainActor
final class BottleStore: ObservableObject {
    @Published private(set) var bottles: [Bottle] = [] {
        // Keep the phone's own arrival and letter notifications in step with the bottles.
        didSet {
            guard bottles != oldValue else { return }
            let current = bottles, real = backend.isOnline
            WidgetBridge.updateBottles(current)
            Task { await LocalNotifier.reschedule(current, real: real) }
        }
    }
    @Published var message: String?
    @Published private(set) var busy = false
    /// Words for adopted babies' letters (server); nil = the simulated sea makes them up.
    @Published private(set) var moments: [BottleMoment]?
    let backend: BottleBackend
    /// What this iPhone already applied (`BottleLedger`), so a lost connection never loses or doubles a friend.
    private var ledger: BottleLedger

    init(backend: BottleBackend, ledgerURL: URL = PhotoRepository.directory.appendingPathComponent("bottle-ledger.json")) {
        self.backend = backend
        ledger = BottleLedger(url: ledgerURL)
    }

    convenience init(directory: URL = PhotoRepository.directory, ocean: BottleOcean = LocalOcean(),
                     luck: @escaping (UUID) -> Bool = LocalBottleBackend.someoneCame) {
        self.init(backend: LocalBottleBackend(directory: directory, ocean: ocean, luck: luck),
                  ledgerURL: directory.appendingPathComponent("bottle-ledger.json"))
    }

    /// Real people through the server. The simulated sea is only for builds without server keys (and tests).
    static func preferred() -> BottleStore {
        if SupabaseConfig.isConfigured { return BottleStore(backend: SupabaseBottleBackend()) }
        return BottleStore()
    }

    var isOnline: Bool { backend.isOnline }

    /// Loads the bottles, then applies anything the server finished that this iPhone has not (`reconcile`).
    func load(friends: FriendStore = .shared, breeds: BreedStore = .shared, now: Date = Date()) async {
        do {
            bottles = try await backend.load()
            // Letters still work without the words, so a failure here only drops them.
            moments = backend.isOnline ? ((try? await backend.moments()) ?? []) : nil
            let recovered = reconcile(friends: friends, breeds: breeds, now: now)
            if !recovered.isEmpty {
                message = "연결이 끊겼던 유리병을 마저 받아 왔어요: " + recovered.joined(separator: ", ")
            }
        }
        catch { message = backend.isOnline ? "유리병을 불러오지 못했어요. \(error.localizedDescription)" : "유리병 기록을 읽지 못했어요. 기존 파일은 그대로 두었어요." }
    }

    /// Makes this iPhone match what the server already did, each bottle exactly once:
    /// - an incoming bottle opened on the server but never added here → its friend or baby comes now;
    /// - a sea reward settled on the server but never given here → the sea's new friend comes now;
    /// - a send that reached the server but whose friend or baby is still here → it leaves now.
    /// The first time (an install from before the ledger), what is already there is taken as applied.
    /// Returns the names of what came back.
    @discardableResult
    func reconcile(friends: FriendStore, breeds: BreedStore, now: Date = Date()) -> [String] {
        if !ledger.started {
            ledger.received.formUnion(bottles.filter { ($0.direction == .incoming && $0.opened) || $0.seaReward == true }.map(\.id))
            ledger.started = true
            ledger.save()
            return []
        }
        sortLegacy(friends: friends)
        var recovered: [String] = []
        for bottle in bottles where bottle.direction == .incoming && bottle.opened && !ledger.received.contains(bottle.id) {
            // A baby that could not be saved stays unreceived and is tried again next time.
            if let gift = try? apply(bottle, breeds: breeds, friends: friends, moments: 0, now: now) { recovered.append(gift.name) }
        }
        for bottle in bottles where bottle.direction == .outgoing && bottle.seaReward == true && !ledger.received.contains(bottle.id) {
            recovered.append(giveSeaFriend(for: bottle, home: nil, friends: friends, now: now).name)
        }
        for pending in ledger.pending {
            let taken = ledger.sent
            if let sent = bottles.first(where: { $0.direction == .outgoing && !taken.contains($0.id)
                && $0.parentA == pending.parentA && $0.parentB == pending.parentB
                && $0.sentAt >= pending.at.addingTimeInterval(-120) }) {
                finishSend(pending, bottle: sent.id, friends: friends, breeds: breeds)
            } else if now.timeIntervalSince(pending.at) > 600 {
                // It never reached the server: it stays home.
                ledger.pending.removeAll { $0.localID == pending.localID }
                ledger.save()
            }
        }
        return recovered
    }

    /// The friend or baby inside an opened bottle joins, once per bottle (the friend keeps the bottle's id).
    /// Marked received only after it is saved here; a baby that could not be saved throws and is tried again later.
    private func apply(_ bottle: Bottle, breeds: BreedStore, friends: FriendStore, moments: Int, now: Date) throws -> BottleGift {
        if let species = bottle.character {
            if !ledger.received.contains(bottle.id) {
                friends.add(species, how: .adopted, origin: bottle.origin, now: now, id: bottle.id)
                markReceived(bottle.id)
            }
            return .character(species)
        }
        let baby = Breed(id: bottle.id, parentA: bottle.parentA, parentB: bottle.parentB, born: now, bornAtMoment: moments,
                         origin: bottle.origin, adopted: true)
        if !ledger.received.contains(bottle.id) {
            try breeds.adopt(baby)
            markReceived(bottle.id)
        }
        return .baby(baby)
    }

    private func markReceived(_ id: UUID) {
        ledger.received.insert(id)
        ledger.save()
    }

    /// Ledgers from the first version kept one set for everything. Sort it once the friends are known: an incoming
    /// bottle was received; an outgoing one left from here, and its sea friend came only if a friend has its id.
    private func sortLegacy(friends: FriendStore) {
        guard !ledger.legacy.isEmpty else { return }
        for id in ledger.legacy {
            guard let bottle = bottles.first(where: { $0.id == id }) else { ledger.sent.insert(id); continue }
            if bottle.direction == .incoming {
                ledger.received.insert(id)
            } else {
                ledger.sent.insert(id)
                if friends.friends.contains(where: { $0.id == id }) { ledger.received.insert(id) }
            }
        }
        ledger.legacy = []
        ledger.save()
    }

    /// The sea's new friend for a bottle nobody came for, once per bottle (the friend keeps the bottle's id).
    private func giveSeaFriend(for bottle: Bottle, home: Region?, friends: FriendStore, now: Date) -> Species {
        var generator = SystemRandomNumberGenerator()
        let place = Regions.resolve(bottle.origin) ?? home
        let species = friends.seaFriend(near: place, using: &generator)
        friends.add(species, how: .sea, origin: place?.title, now: now, id: bottle.id)
        markReceived(bottle.id)
        return species
    }

    /// The bottle reached the server: the one who left goes from this iPhone, once. If a baby's record could not
    /// be changed, the send stays pending and the next load tries again. Returns whether it is done.
    @discardableResult
    private func finishSend(_ pending: BottleLedger.Pending, bottle: UUID, friends: FriendStore, breeds: BreedStore) -> Bool {
        if pending.isBaby {
            do { try breeds.remove(pending.localID) } catch { return false }
        } else {
            friends.remove(pending.localID)
        }
        ledger.pending.removeAll { $0.localID == pending.localID }
        ledger.sent.insert(bottle)
        ledger.save()
        return true
    }

    /// Sends one (friend or baby) through the ledger: noted before the server call, applied right after it, and
    /// settled on the next load if the app stopped in between.
    private func depart(_ traveller: Breed, localID: UUID, isBaby: Bool, origin: String, wantsNews: Bool, fast: Bool, now: Date,
                        friends: FriendStore, breeds: BreedStore) async throws {
        let pending = BottleLedger.Pending(localID: localID, isBaby: isBaby, parentA: traveller.parentA, parentB: traveller.parentB, at: now)
        ledger.pending.append(pending)
        ledger.save()
        do {
            let (id, list) = try await backend.send(traveller, origin: origin, wantsNews: wantsNews, fast: fast, now: now, current: bottles)
            bottles = list
            if !finishSend(pending, bottle: id, friends: friends, breeds: breeds) {
                message = "유리병은 떠났지만 목록을 정리하지 못했어요. 다시 열면 정리돼요."
            }
        } catch {
            // The answer may have been lost after the server took it: check now (and on every later load).
            await load(friends: friends, breeds: breeds, now: now)
            if ledger.pending.contains(where: { $0.localID == localID }) { throw error }
        }
    }

    /// The server applies its own daily limit; offline the rule is checked here.
    /// Once a day (Korean days, like the server). Operators may send more on the server, as in fast mode.
    func canSend(now: Date = Date(), fast: Bool) -> Bool {
        BottleRules.canSend(bottles, now: now, fast: fast || (backend.isOnline && OperatorMode.isOn))
    }

    /// Whether someone with this many characters and babies may send one: never the last one.
    static func canPart(friends: Int, babies: Int) -> Bool { friends + babies >= 2 }

    /// Puts one of my characters in a bottle (it leaves my list). The last one stays.
    func send(_ friend: OwnedFriend, wantsNews: Bool, from district: String?, friends: FriendStore, babies: Int,
              fast: Bool, now: Date = Date()) async throws {
        guard friend.canTravel else { throw SCOOError.message("이벤트 모리는 유리병을 탈 수 없어요.") }
        guard Self.canPart(friends: friends.friends.count, babies: babies) else {
            throw SCOOError.message("마지막 한 마리는 보낼 수 없어요.")
        }
        guard canSend(now: now, fast: fast) else { throw SCOOError.message("유리병은 하루에 \(BottleRules.dailySends)번 띄울 수 있어요.") }
        busy = true
        defer { busy = false }
        let traveller = Breed(id: friend.id, parentA: friend.species, parentB: friend.species, born: friend.since, bornAtMoment: 0,
                              origin: friend.origin)
        try await depart(traveller, localID: friend.id, isBaby: false,
                         origin: district.flatMap { Regions.resolve($0)?.title } ?? friend.origin ?? "어딘가",
                         wantsNews: wantsNews, fast: fast, now: now, friends: friends, breeds: .shared)
        askForNotifications()
    }

    private func askForNotifications() {
        // The first bottle is the moment to ask: "tell me when it arrives / when the baby writes".
        let current = bottles, real = backend.isOnline
        Task {
            await LocalNotifier.askIfNeeded()
            await LocalNotifier.reschedule(current, real: real)
        }
    }

    /// Bottles I sent that nobody came for by the next day: the sea brings a new character for each, one of the
    /// 5 of the place the bottle was sent from (else `home`), one the user does not have yet if possible.
    /// So sending a bottle while travelling brings that place's friends. Returns what came.
    @discardableResult
    func settleWaiting(home: Region?, friends: FriendStore, fast: Bool, now: Date = Date()) async -> [Species] {
        var came: [Species] = []
        for bottle in bottles where bottle.direction == .outgoing && bottle.isWaitingAtSea && bottle.settled != true
            && bottle.sentAt.addingTimeInterval(BottleRules.travelTime(fast: fast)) <= now {
            guard let result = try? await backend.settle(bottle, fast: fast, now: now, current: bottles) else { continue }
            bottles = result.1
            guard result.0, !ledger.received.contains(bottle.id) else { continue }
            came.append(giveSeaFriend(for: bottle, home: home, friends: friends, now: now))
        }
        return came
    }

    /// Puts a baby in a bottle.
    func send(_ baby: Breed, wantsNews: Bool, from district: String?, breeds: BreedStore, friends: Int, fast: Bool,
              now: Date = Date()) async throws {
        guard Self.canPart(friends: friends, babies: breeds.breeds.count) else { throw SCOOError.message("마지막 한 마리는 보낼 수 없어요.") }
        guard canSend(now: now, fast: fast) else { throw SCOOError.message("유리병은 하루에 \(BottleRules.dailySends)번 띄울 수 있어요.") }
        busy = true
        defer { busy = false }
        // the bottle leaves from where the user is (that place's friends answer if nobody swaps)
        let origin = district.flatMap { Regions.resolve($0)?.title } ?? baby.origin ?? "어딘가"
        // A baby of bred parents travels as the species it came from, so the other family sees known names.
        let travelling = Breed(id: baby.id, parentA: baby.shapeA ?? baby.parentA, parentB: baby.colorB ?? baby.parentB,
                               born: baby.born, bornAtMoment: baby.bornAtMoment, origin: baby.origin, adopted: baby.adopted)
        try await depart(travelling, localID: baby.id, isBaby: true, origin: origin, wantsNews: wantsNews, fast: fast, now: now,
                         friends: .shared, breeds: breeds)
        askForNotifications()
    }

    /// Opens an arrived bottle: a character joins my friends, a baby joins my babies.
    @discardableResult
    func open(_ bottle: Bottle, breeds: BreedStore, friends: FriendStore, moments: Int, now: Date = Date()) async throws -> BottleGift {
        // Check the stored bottle, not the caller's copy, so a bottle can only be opened once.
        guard let stored = bottles.first(where: { $0.id == bottle.id }),
              stored.direction == .incoming, stored.hasArrived(at: now), !stored.opened else {
            throw SCOOError.message("아직 열 수 없는 유리병이에요.")
        }
        busy = true
        defer { busy = false }
        bottles = try await backend.open(stored, now: now, current: bottles)
        // Opened on the server: it joins here right away. If it cannot be saved here, the bottle stays unreceived
        // and the next load brings it in.
        do {
            return try apply(stored, breeds: breeds, friends: friends, moments: moments, now: now)
        } catch {
            throw SCOOError.message("아기를 저장하지 못했어요. 유리병 화면을 다시 열면 이어서 받아요.")
        }
    }
}

// MARK: - Ledger

/// What this iPhone already did with each bottle, kept in a small file next to the photos:
/// `received` — bottles whose friend or baby was added here (an opened bottle, or the sea's friend for my bottle);
/// `sent` — my bottles whose traveller already left this iPhone (kept apart: a sent bottle can still owe a sea friend);
/// `pending` — sends noted before the server call, finished when the bottle shows up on the server.
struct BottleLedger {
    struct Pending: Codable, Equatable {
        let localID: UUID
        let isBaby: Bool
        let parentA: String
        let parentB: String
        let at: Date
    }
    private struct Saved: Codable {
        var received: [UUID]?
        var sent: [UUID]?
        /// The first version's single set (sorted into the two on the next load).
        var applied: [UUID]?
        var pending: [Pending]
        var started: Bool?
    }

    let url: URL
    var received: Set<UUID> = []
    var sent: Set<UUID> = []
    var legacy: Set<UUID> = []
    var pending: [Pending] = []
    /// False until the first successful load after this ledger came: that load takes what is already opened or
    /// rewarded as applied (installs from before the ledger got those already).
    var started = false

    init(url: URL) {
        self.url = url
        if let data = try? Data(contentsOf: url), let saved = try? JSONDecoder().decode(Saved.self, from: data) {
            received = Set(saved.received ?? [])
            sent = Set(saved.sent ?? [])
            legacy = Set(saved.applied ?? [])
            pending = saved.pending
            started = saved.started ?? false
        }
    }

    func save() {
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let saved = Saved(received: Array(received), sent: Array(sent), applied: legacy.isEmpty ? nil : Array(legacy),
                          pending: pending, started: started)
        try? JSONEncoder().encode(saved).write(to: url, options: .atomic)
    }
}

// MARK: - On the device

/// The simulated sea: bottles.json next to the garden, answered by `LocalOcean`.
struct LocalBottleBackend: BottleBackend {
    let url: URL
    let ocean: BottleOcean
    /// Whether someone on the simulated sea swaps for a given bottle (injectable for tests).
    let luck: (UUID) -> Bool
    var isOnline: Bool { false }

    init(directory: URL, ocean: BottleOcean, luck: @escaping (UUID) -> Bool = LocalBottleBackend.someoneCame) {
        url = directory.appendingPathComponent("bottles.json")
        self.ocean = ocean
        self.luck = luck
    }

    func load() async throws -> [Bottle] {
        guard FileManager.default.fileExists(atPath: url.path) else { return [] }
        return try JSONDecoder().decode([Bottle].self, from: Data(contentsOf: url))
    }

    func send(_ baby: Breed, origin: String, wantsNews: Bool, fast: Bool, now: Date, current: [Bottle]) async throws -> (UUID, [Bottle]) {
        var outgoing = Bottle(id: UUID(), direction: .outgoing, parentA: baby.parentA, parentB: baby.parentB, origin: origin,
                              sentAt: now, arrivesAt: now.addingTimeInterval(BottleRules.travelTime(fast: fast)), wantsNews: wantsNews)
        // About half the time someone on the simulated sea swaps; otherwise the bottle waits and the sea
        // brings a new character the next day.
        var next = current
        if luck(outgoing.id) {
            next.insert(ocean.bottleInReturn(for: outgoing, fast: fast), at: 0)
        } else {
            outgoing.arrivesAt = .distantFuture
        }
        next.insert(outgoing, at: 0)
        try write(next)
        return (outgoing.id, next)
    }

    /// The same bottle always has the same luck.
    static func someoneCame(_ id: UUID) -> Bool {
        var generator = StableGenerator(seed: StableGenerator.seed(id) &+ 7)
        return Double.random(in: 0..<1, using: &generator) < 0.5
    }

    func settle(_ bottle: Bottle, fast: Bool, now: Date, current: [Bottle]) async throws -> (Bool, [Bottle]) {
        var next = current
        guard let index = next.firstIndex(where: { $0.id == bottle.id }), next[index].settled != true,
              next[index].isWaitingAtSea, next[index].sentAt.addingTimeInterval(BottleRules.travelTime(fast: fast)) <= now else {
            return (false, current)
        }
        // someone on the sea adopts it after all (so its letters can come), and it counts as settled
        next[index].settled = true
        next[index].seaReward = true
        next[index].arrivesAt = now
        try write(next)
        return (true, next)
    }

    func open(_ bottle: Bottle, now: Date, current: [Bottle]) async throws -> [Bottle] {
        var next = current
        guard let index = next.firstIndex(where: { $0.id == bottle.id }) else { return current }
        next[index].opened = true
        try write(next)
        return next
    }

    private func write(_ next: [Bottle]) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(next).write(to: url, options: .atomic)
    }
}

// MARK: - On the server

/// Real people, through the SCOO Supabase project (see supabase/migrations).
struct SupabaseBottleBackend: BottleBackend {
    var client: SupabaseClient = .shared
    var isOnline: Bool { true }

    /// A row of `my_bottles()` (the other side's account is never in it).
    private struct Row: Decodable {
        let id: UUID
        let direction: String
        let parent_a: String
        let parent_b: String
        let origin: String
        let wants_news: Bool
        let sent_at: Date
        let arrives_at: Date?
        let opened: Bool
        /// Added with the adoption rework; older servers leave it out.
        let settled: Bool?
        /// Added with the bottle ledger (20261202000000); older servers leave it out.
        let sea_reward: Bool?
    }

    func moments() async throws -> [BottleMoment]? {
        struct Row: Decodable { let bottle_id: UUID; let subject: String; let created_at: Date }
        let rows = try await client.select("bottle_moments?select=bottle_id,subject,created_at&order=created_at.asc", as: [Row].self)
        return rows.map { BottleMoment(bottleID: $0.bottle_id, subject: $0.subject, date: $0.created_at) }
    }

    func load() async throws -> [Bottle] {
        // A function, not the table or a view: the bottles table is not readable from the app (20261220120000).
        let rows = try await client.select("rpc/my_bottles?select=*&order=sent_at.desc", as: [Row].self)
        return rows.map { row in
            // A bottle still waiting at sea for a partner has no arrival time yet.
            Bottle(id: row.id, direction: row.direction == "incoming" ? .incoming : .outgoing,
                   parentA: row.parent_a, parentB: row.parent_b, origin: row.origin, sentAt: row.sent_at,
                   arrivesAt: row.arrives_at ?? .distantFuture, wantsNews: row.wants_news, opened: row.opened, settled: row.settled,
                   seaReward: row.sea_reward)
        }
    }

    func settle(_ bottle: Bottle, fast: Bool, now: Date, current: [Bottle]) async throws -> (Bool, [Bottle]) {
        let settled = try await client.rpc("settle_bottle", ["p_id": bottle.id.uuidString, "p_fast": fast], as: Bool.self)
        // Settled on the server: the reward is due even if the reload fails (the ledger gives it once).
        var fallback = current
        if settled, let index = fallback.firstIndex(where: { $0.id == bottle.id }) {
            fallback[index].settled = true
            fallback[index].seaReward = true
        }
        return (settled, (try? await load()) ?? fallback)
    }

    func send(_ baby: Breed, origin: String, wantsNews: Bool, fast: Bool, now: Date, current: [Bottle]) async throws -> (UUID, [Bottle]) {
        let id = try await client.rpc("send_bottle", ["p_parent_a": baby.parentA, "p_parent_b": baby.parentB, "p_origin": origin,
                                                      "p_wants_news": wantsNews, "p_fast": fast], as: UUID.self)
        // It left: a failed reload must not keep the one who left at home.
        return (id, (try? await load()) ?? current)
    }

    func open(_ bottle: Bottle, now: Date, current: [Bottle]) async throws -> [Bottle] {
        let opened = try await client.rpc("open_bottle", ["p_id": bottle.id.uuidString], as: Bool.self)
        guard opened else { throw SCOOError.message("아직 열 수 없는 유리병이에요.") }
        var fallback = current
        if let index = fallback.firstIndex(where: { $0.id == bottle.id }) { fallback[index].opened = true }
        return (try? await load()) ?? fallback
    }
}

extension Bottle {
    /// Sent, but no one has sent a bottle back yet (server only).
    var isWaitingAtSea: Bool { arrivesAt == .distantFuture }
}
