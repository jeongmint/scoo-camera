import XCTest
@testable import SCOO

/// A server that does its part and then loses the answer (or fails the reload), to check that the iPhone
/// still ends with exactly one of each.
private final class FlakyBackend: BottleBackend {
    var server: [Bottle] = []
    var loseAnswer = false
    var failReload = false
    var isOnline: Bool { true }

    func load() async throws -> [Bottle] {
        if failReload { throw SCOOError.message("reload failed") }
        return server
    }

    func send(_ baby: Breed, origin: String, wantsNews: Bool, fast: Bool, now: Date, current: [Bottle]) async throws -> (UUID, [Bottle]) {
        let bottle = Bottle(id: UUID(), direction: .outgoing, parentA: baby.parentA, parentB: baby.parentB, origin: origin,
                            sentAt: now, arrivesAt: .distantFuture, wantsNews: wantsNews)
        server.insert(bottle, at: 0)
        if loseAnswer { throw SCOOError.message("connection lost") }
        return (bottle.id, server)
    }

    func open(_ bottle: Bottle, now: Date, current: [Bottle]) async throws -> [Bottle] {
        guard let index = server.firstIndex(where: { $0.id == bottle.id }) else { return current }
        server[index].opened = true
        if loseAnswer { throw SCOOError.message("connection lost") }
        return server
    }

    func settle(_ bottle: Bottle, fast: Bool, now: Date, current: [Bottle]) async throws -> (Bool, [Bottle]) {
        guard let index = server.firstIndex(where: { $0.id == bottle.id }), server[index].settled != true else { return (false, server) }
        server[index].settled = true
        server[index].seaReward = true
        if loseAnswer { throw SCOOError.message("connection lost") }
        return (true, server)
    }
}

@MainActor
final class BottleLedgerTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    private func setUp(_ backend: FlakyBackend) throws -> (BottleStore, FriendStore, BreedStore) {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let store = BottleStore(backend: backend, ledgerURL: folder.appendingPathComponent("ledger.json"))
        let friends = FriendStore(defaults: try XCTUnwrap(UserDefaults(suiteName: "ledger-\(UUID().uuidString)")))
        friends.setStarter(Species.find("mori")!, origin: nil)
        friends.add(Species.find("kuru")!, how: .adopted, origin: nil)
        return (store, friends, BreedStore(directory: folder))
    }

    func testAnOpenWhoseAnswerWasLostArrivesOnceOnTheNextLoad() async throws {
        let backend = FlakyBackend()
        let gift = Bottle(id: UUID(), direction: .incoming, parentA: "luna", parentB: "luna", origin: "서울 마포구",
                          sentAt: now, arrivesAt: now)
        backend.server = [gift]
        let (store, friends, breeds) = try setUp(backend)
        await store.load(friends: friends, breeds: breeds, now: now)   // the ledger's first look

        backend.loseAnswer = true
        do {
            try await store.open(gift, breeds: breeds, friends: friends, moments: 0, now: now)
            XCTFail("the answer was lost")
        } catch { }
        XCTAssertFalse(friends.owns("luna"))

        backend.loseAnswer = false
        await store.load(friends: friends, breeds: breeds, now: now)
        XCTAssertEqual(friends.friends.filter { $0.species == "luna" }.count, 1, "다음에 열면 한 마리 들어와요")
        await store.load(friends: friends, breeds: breeds, now: now)
        XCTAssertEqual(friends.friends.filter { $0.species == "luna" }.count, 1, "여러 번 불러와도 한 마리")
    }

    func testAnOpenAddsTheFriendOnceEvenWhenLoadedAgain() async throws {
        let backend = FlakyBackend()
        let gift = Bottle(id: UUID(), direction: .incoming, parentA: "luna", parentB: "luna", origin: "서울 마포구",
                          sentAt: now, arrivesAt: now)
        backend.server = [gift]
        let (store, friends, breeds) = try setUp(backend)
        await store.load(friends: friends, breeds: breeds, now: now)
        try await store.open(gift, breeds: breeds, friends: friends, moments: 0, now: now)
        XCTAssertEqual(friends.friends.filter { $0.species == "luna" }.count, 1)
        await store.load(friends: friends, breeds: breeds, now: now)
        XCTAssertEqual(friends.friends.filter { $0.species == "luna" }.count, 1)
    }

    func testASendWhoseAnswerWasLostStillLeavesHome() async throws {
        let backend = FlakyBackend()
        let (store, friends, breeds) = try setUp(backend)
        await store.load(friends: friends, breeds: breeds, now: now)
        backend.loseAnswer = true
        let kuru = try XCTUnwrap(friends.friends.first { $0.species == "kuru" })
        try await store.send(kuru, wantsNews: false, from: nil, friends: friends, babies: 0, fast: false, now: now)
        XCTAssertFalse(friends.owns("kuru"), "서버가 받았으면 떠나요")
        XCTAssertEqual(backend.server.count, 1)
    }

    func testASendThatNeverReachedTheServerStaysHome() async throws {
        let backend = FlakyBackend()
        let (store, friends, breeds) = try setUp(backend)
        _ = store
        final class Refusing: BottleBackend {
            var isOnline: Bool { true }
            func load() async throws -> [Bottle] { [] }
            func send(_ baby: Breed, origin: String, wantsNews: Bool, fast: Bool, now: Date, current: [Bottle]) async throws -> (UUID, [Bottle]) {
                throw SCOOError.message("offline")
            }
            func open(_ bottle: Bottle, now: Date, current: [Bottle]) async throws -> [Bottle] { current }
            func settle(_ bottle: Bottle, fast: Bool, now: Date, current: [Bottle]) async throws -> (Bool, [Bottle]) { (false, current) }
        }
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let offline = BottleStore(backend: Refusing(), ledgerURL: folder.appendingPathComponent("ledger.json"))
        await offline.load(friends: friends, breeds: breeds, now: now)
        let kuru = try XCTUnwrap(friends.friends.first { $0.species == "kuru" })
        do {
            try await offline.send(kuru, wantsNews: false, from: nil, friends: friends, babies: 0, fast: false, now: now)
            XCTFail("offline")
        } catch { }
        XCTAssertTrue(friends.owns("kuru"), "못 떠났으면 그대로")
        await offline.load(friends: friends, breeds: breeds, now: now.addingTimeInterval(700))
        XCTAssertTrue(friends.owns("kuru"), "10분이 지나도 서버에 없으면 집에 남아요")
    }

    func testASeaRewardWhoseAnswerWasLostComesOnce() async throws {
        let backend = FlakyBackend()
        let waiting = Bottle(id: UUID(), direction: .outgoing, parentA: "kuru", parentB: "kuru", origin: "서울 마포구",
                             sentAt: now.addingTimeInterval(-90_000), arrivesAt: .distantFuture)
        backend.server = [waiting]
        let (store, friends, breeds) = try setUp(backend)
        await store.load(friends: friends, breeds: breeds, now: now)
        let before = friends.friends.count
        backend.loseAnswer = true
        let came = await store.settleWaiting(home: nil, friends: friends, fast: false, now: now)
        XCTAssertTrue(came.isEmpty, "the answer was lost")
        backend.loseAnswer = false
        await store.load(friends: friends, breeds: breeds, now: now)
        XCTAssertEqual(friends.friends.count, before + 1, "다음에 열면 바다 친구가 한 마리")
        await store.load(friends: friends, breeds: breeds, now: now)
        XCTAssertEqual(friends.friends.count, before + 1)
    }

    func testOlderInstallsDoNotGetOldBottlesAgain() async throws {
        let backend = FlakyBackend()
        var opened = Bottle(id: UUID(), direction: .incoming, parentA: "luna", parentB: "luna", origin: "서울 마포구",
                            sentAt: now, arrivesAt: now)
        opened.opened = true
        backend.server = [opened]
        let (store, friends, breeds) = try setUp(backend)
        await store.load(friends: friends, breeds: breeds, now: now)
        XCTAssertFalse(friends.owns("luna"), "장부가 생기기 전에 연 병은 이미 받은 걸로 봐요")
    }
}
