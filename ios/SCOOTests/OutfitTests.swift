import XCTest
@testable import SCOO

final class OutfitTests: XCTestCase {
    func testKindFromLabels() {
        XCTAssertEqual(OutfitKind.from(labels: ["swimwear", "clothing"]), .swim)
        XCTAssertEqual(OutfitKind.from(labels: ["Bikini"]), .swim)
        XCTAssertEqual(OutfitKind.from(labels: ["tutu"]), .ballet)
        XCTAssertEqual(OutfitKind.from(labels: ["sportswear"]), .sport)
        XCTAssertEqual(OutfitKind.from(labels: ["clothing", "textile"]), .clothes, "뭔지 몰라도 그냥 옷으로 입혀요")
        XCTAssertEqual(OutfitKind.from(labels: []), .clothes)
        XCTAssertEqual(OutfitKind.from(labels: ["leotard", "swimwear"]), .ballet, "먼저 나온(더 확실한) 라벨을 따라요")
    }

    func testMiddleSquareIsHalfOfShorterSide() {
        let square = OutfitMaker.middleSquare(of: CGRect(x: 0, y: 0, width: 400, height: 200))
        XCTAssertEqual(square, CGRect(x: 150, y: 50, width: 100, height: 100))
    }
}
