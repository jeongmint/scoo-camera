import XCTest
@testable import SCOO

final class AIConsentTests: XCTestCase {
    func testNothingGoesOutBeforeTheUserAgrees() {
        let name = "AIConsentTests-\(UUID())"
        let defaults = UserDefaults(suiteName: name)!
        defaults.removePersistentDomain(forName: name)

        // AI on, no on-device model, not asked yet: ask, and the server is not used meanwhile.
        XCTAssertTrue(AIConsent.needsAsking(aiOn: true, onDevice: false, defaults: defaults))
        XCTAssertFalse(AIConsent.mayUseServer(aiOn: true, defaults: defaults))
        // On-device AI or AI off: never ask.
        XCTAssertFalse(AIConsent.needsAsking(aiOn: true, onDevice: true, defaults: defaults))
        XCTAssertFalse(AIConsent.needsAsking(aiOn: false, onDevice: false, defaults: defaults))

        let day = Date(timeIntervalSince1970: 1_800_000_000)
        AIConsent.agree(defaults, now: day)
        XCTAssertFalse(AIConsent.needsAsking(aiOn: true, onDevice: false, defaults: defaults))
        XCTAssertTrue(AIConsent.mayUseServer(aiOn: true, defaults: defaults))
        XCTAssertFalse(AIConsent.mayUseServer(aiOn: false, defaults: defaults), "꺼 두면 동의했어도 보내지 않아요")
        XCTAssertEqual(AIConsent.date(defaults), day)

        // Turning it off takes the agreement back: asked again next time.
        AIConsent.withdraw(defaults)
        XCTAssertTrue(AIConsent.needsAsking(aiOn: true, onDevice: false, defaults: defaults))
        XCTAssertNil(AIConsent.date(defaults))
    }
}
