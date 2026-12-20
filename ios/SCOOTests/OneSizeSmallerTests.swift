import SwiftUI
import XCTest
@testable import SCOO

final class OneSizeSmallerTests: XCTestCase {
    func testOneStepDown() {
        XCTAssertEqual(OneSizeSmaller.smaller(than: .large), .medium)
        XCTAssertEqual(OneSizeSmaller.smaller(than: .accessibility1), .xxxLarge)
    }

    func testSmallestStays() {
        XCTAssertEqual(OneSizeSmaller.smaller(than: .xSmall), .xSmall)
    }
}
