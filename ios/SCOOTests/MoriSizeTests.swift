import XCTest
@testable import SCOO

final class MoriSizeTests: XCTestCase {
    func testPickedSizeAndGrowthMultiply() {
        let small = MoriSize.side(xp: 0, scale: 1, screenWidth: 390)
        XCTAssertEqual(small, 93.6, accuracy: 0.01)
        XCTAssertGreaterThan(MoriSize.side(xp: 900, scale: 1, screenWidth: 390), small, "자라면 커져요")
        XCTAssertEqual(MoriSize.side(xp: 0, scale: 2, screenWidth: 390), small * 2, accuracy: 0.01)
    }

    func testNeverTakesOverTheScreen() {
        for xp in [0, 100, 10_000, 1_000_000] {
            for scale in [0, 0.8, 1, 2.1, 50, .infinity, .nan] as [Double] {
                let side = MoriSize.side(xp: xp, scale: scale, screenWidth: 375)
                XCTAssertTrue(side >= 70 && side <= 375 * MoriSize.widest + 0.001, "\(xp) \(scale) \(side)")
            }
        }
    }

    func testPinch() {
        XCTAssertEqual(MoriSize.pinched(from: 1, by: 1.5), 1.5, accuracy: 1e-9)
        XCTAssertEqual(MoriSize.pinched(from: 2, by: 0.51), 1, "기본 크기에 살짝 붙어요")
        XCTAssertEqual(MoriSize.pinched(from: 1, by: 10), MoriSize.range.upperBound)
        XCTAssertEqual(MoriSize.pinched(from: 1, by: 0.1), MoriSize.range.lowerBound)
        XCTAssertTrue(MoriSize.isPinched(distance: 60, side: 94))
        XCTAssertFalse(MoriSize.isPinched(distance: 200, side: 94))
    }
}
