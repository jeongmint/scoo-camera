import XCTest
import ImageIO
import UniformTypeIdentifiers
@testable import SCOO

final class PlaceTests: XCTestCase {
    func testOldRecordsWithoutLocationStillLoad() throws {
        let old = """
        {"id":"7E0E9CE0-0000-4000-8000-000000000001","date":0,"filename":"a.jpg","filter":"Eternal","isFood":false,
         "mode":"auto","experience":12,"bonus":0,"classificationNote":"일상"}
        """
        let record = try JSONDecoder().decode(PhotoRecord.self, from: Data(old.utf8))
        XCTAssertNil(record.location)
        XCTAssertFalse(record.isVideo, "예전 기록은 사진이에요")
    }

    func testLocationRoundTrips() throws {
        let record = PhotoRecord(id: UUID(), date: Date(timeIntervalSince1970: 0), filename: "a.jpg", filter: "Eternal", isFood: true,
                                 mode: .food, experience: 20, bonus: 3, classificationNote: "음식",
                                 location: PhotoLocation(latitude: 37.5446, longitude: 127.0559))
        let back = try JSONDecoder().decode(PhotoRecord.self, from: JSONEncoder().encode(record))
        XCTAssertEqual(back.location, record.location)
    }

    /// A tiny JPEG carrying GPS for a spot south and west of the equator / meridian.
    private func jpeg(latitude: Double, latitudeRef: String, longitude: Double, longitudeRef: String) throws -> Data {
        let context = try XCTUnwrap(CGContext(data: nil, width: 4, height: 4, bitsPerComponent: 8, bytesPerRow: 16,
                                              space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
        let image = try XCTUnwrap(context.makeImage())
        let data = NSMutableData()
        let destination = try XCTUnwrap(CGImageDestinationCreateWithData(data, UTType.jpeg.identifier as CFString, 1, nil))
        let gps: [CFString: Any] = [kCGImagePropertyGPSLatitude: latitude, kCGImagePropertyGPSLatitudeRef: latitudeRef,
                                    kCGImagePropertyGPSLongitude: longitude, kCGImagePropertyGPSLongitudeRef: longitudeRef]
        CGImageDestinationAddImage(destination, image, [kCGImagePropertyGPSDictionary: gps] as CFDictionary)
        XCTAssertTrue(CGImageDestinationFinalize(destination))
        return data as Data
    }

    func testImportedPhotoGPSIsRead() throws {
        let seoul = try XCTUnwrap(PhotoLocation.fromImageData(jpeg(latitude: 37.5446, latitudeRef: "N", longitude: 127.0559, longitudeRef: "E")))
        XCTAssertEqual(seoul.latitude, 37.5446, accuracy: 0.0001)
        XCTAssertEqual(seoul.longitude, 127.0559, accuracy: 0.0001)
        let south = try XCTUnwrap(PhotoLocation.fromImageData(jpeg(latitude: 33.86, latitudeRef: "S", longitude: 70.5, longitudeRef: "W")))
        XCTAssertEqual(south.latitude, -33.86, accuracy: 0.0001)
        XCTAssertEqual(south.longitude, -70.5, accuracy: 0.0001)
    }

    func testPhotoWithoutGPSHasNoPlace() {
        XCTAssertNil(PhotoLocation.fromImageData(Data("not an image".utf8)))
    }
}

final class GuestbookSyncTests: XCTestCase {
    private let seongsu = PhotoLocation(latitude: 37.5446, longitude: 127.0559)
    private let hannam = PhotoLocation(latitude: 37.5340, longitude: 127.0026)

    func testOnlyTheLastPlaceIsLeftToSend() {
        let id = UUID()
        var ledger = GuestbookLedger()
        ledger.moves[id] = seongsu
        ledger.moves[id] = hannam
        ledger.moved(id, to: seongsu)
        XCTAssertEqual(ledger.moves[id], hannam, "먼저 보낸 자리가 닿아도 마지막 자리는 남아 있어요")
        ledger.moved(id, to: hannam)
        XCTAssertFalse(ledger.isWaiting)
    }

    func testLedgerSurvivesARestartAndTakesOverTheOldList() throws {
        let suite = "guestbook-ledger-test-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let old = UUID(), new = UUID()
        defaults.set([old.uuidString], forKey: "guestbookPendingUnshares")
        let file = GuestbookLedgerFile(defaults: defaults)
        XCTAssertEqual(file.value.removals, [old])
        file.change { $0.removals.insert(new); $0.moves[new] = seongsu; $0.shareTried.insert(new) }
        let again = GuestbookLedgerFile(defaults: defaults).value
        XCTAssertEqual(again, file.value)
        XCTAssertEqual(again.removals, [old, new])
        XCTAssertEqual(again.moves[new], seongsu)
    }

    private actor Log {
        var lines: [String] = []
        func add(_ line: String) { lines.append(line) }
    }

    func testATakeDownWaitsForTheSlowUploadOfThatPhoto() async throws {
        let turns = PhotoTurns(), log = Log(), id = UUID()
        let upload = Task {
            try await turns.run(id) {
                await log.add("upload starts")
                try await Task.sleep(nanoseconds: 80_000_000)
                await log.add("upload ends")
            }
        }
        while await log.lines.isEmpty { await Task.yield() }
        let other = Task { try await turns.run(UUID()) { await log.add("other photo") } }
        try await other.value
        try await turns.run(id) { await log.add("take down") }
        try await upload.value
        let lines = await log.lines
        XCTAssertEqual(lines, ["upload starts", "other photo", "upload ends", "take down"])
    }

    func testAFailedTurnDoesNotStopTheNext() async throws {
        let turns = PhotoTurns(), id = UUID()
        do {
            try await turns.run(id) { throw CancellationError() }
            XCTFail("실패는 그대로 전해져요")
        } catch {}
        let answer = try await turns.run(id) { 7 }
        XCTAssertEqual(answer, 7)
    }

    // MARK: Reactions

    private func heart(_ count: Int, mine: Bool) -> Guestbook.Reaction { .init(emoji: "💚", count: count, mine: mine) }

    func testAFailedReactionGoesBack() {
        for (before, during) in [([heart(2, mine: false)], [heart(3, mine: true)]),
                                 ([heart(3, mine: true)], [heart(2, mine: false)]),
                                 ([], [heart(1, mine: true)]),
                                 ([heart(1, mine: true)], [])] {
            var board = ReactionBoard()
            board.refresh(before)
            board.tap("💚")
            XCTAssertEqual(board.shown, during)
            board.failed(board.next!)
            XCTAssertEqual(board.shown, before)
            XCTAssertNil(board.next)
        }
    }

    func testTheLastOfQuickTapsWins() {
        var board = ReactionBoard()
        board.refresh([heart(2, mine: false)])
        board.tap("💚")
        let first = board.next!          // on its way
        board.tap("💚")                  // changed their mind
        board.sent(first)
        XCTAssertEqual(board.shown, [heart(2, mine: false)])
        XCTAssertEqual(board.next, .init(emoji: "💚", on: false))
        board.refresh([heart(3, mine: true)])
        XCTAssertEqual(board.shown, [heart(2, mine: false)], "서버 목록이 와도 마지막 선택이 남아요")
        board.sent(board.next!)
        XCTAssertNil(board.next)
        XCTAssertEqual(board.shown, [heart(2, mine: false)])
    }

    func testAListAskedForBeforeATapDoesNotUndoIt() {
        var board = ReactionBoard()
        let asked = board.revision
        board.tap("💚")
        board.sent(board.next!)
        board.refresh([], asked: asked)
        XCTAssertEqual(board.shown, [heart(1, mine: true)])
    }
}
