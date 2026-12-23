import XCTest
import SwiftUI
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

    func testBodyFitFindsTheOutlineAndBrightness() {
        // 10×10, a gray body (128) from x 2…7, y 4…9; transparent elsewhere.
        var pixels = [UInt8](repeating: 0, count: 10 * 10 * 4)
        for y in 4...9 { for x in 2...7 { let i = (y * 10 + x) * 4; pixels[i] = 128; pixels[i + 1] = 128; pixels[i + 2] = 128; pixels[i + 3] = 255 } }
        let fit = BodyFit.measure(rgba: pixels, width: 10, height: 10)
        XCTAssertEqual(fit.body.minX, 0.2, accuracy: 0.001)
        XCTAssertEqual(fit.body.minY, 0.4, accuracy: 0.001)
        XCTAssertEqual(fit.body.width, 0.6, accuracy: 0.001)
        XCTAssertEqual(fit.body.height, 0.6, accuracy: 0.001)
        XCTAssertEqual(fit.meanLuma, 128.0 / 255, accuracy: 0.01)
    }

    func testBodyFitOfEmptyPictureIsWhole() {
        XCTAssertEqual(BodyFit.measure(rgba: [UInt8](repeating: 0, count: 4 * 4 * 4), width: 4, height: 4), .whole)
    }

    func testFullestSquareAvoidsTheEmptyCorner() {
        // 4×4: cloth only on the right half.
        let grid: [[Double]] = (0..<4).map { _ in [0, 0, 1, 1] }
        let spot = OutfitMaker.fullestSquare(grid, width: 2, height: 2)
        XCTAssertEqual(spot?.x, 2)
        XCTAssertEqual(spot?.y, 1, "같이 꽉 차면 가운데에 가까운 쪽")
        XCTAssertNil(OutfitMaker.fullestSquare(grid, width: 5, height: 2))
    }

    func testFullestSquareChecksTheWholeCutArea() {
        // 6 wide, 4 high: cloth in columns 0…3. A 3×2 area must stay inside the cloth, not just its first 2 columns.
        let grid: [[Double]] = (0..<4).map { _ in [1, 1, 1, 1, 0, 0] }
        let spot = OutfitMaker.fullestSquare(grid, width: 3, height: 2)
        XCTAssertNotNil(spot)
        XCTAssertLessThanOrEqual(spot!.x + 3, 4, "자를 넓이 전체가 천 안에 있어야 해요")
    }

    func testFitTransformPutsTheCutAtTheOrigin() {
        // The middle of a 3024×4032 photo, cut to 256×256: its corners must land on (0,0) and (256,256).
        let square = CGRect(x: 756, y: 1260, width: 1512, height: 1512)
        let transform = OutfitMaker.fitTransform(square, width: 256, height: 256)
        let low = CGPoint(x: square.minX, y: square.minY).applying(transform)
        let high = CGPoint(x: square.maxX, y: square.maxY).applying(transform)
        XCTAssertEqual(low.x, 0, accuracy: 0.001)
        XCTAssertEqual(low.y, 0, accuracy: 0.001)
        XCTAssertEqual(high.x, 256, accuracy: 0.001)
        XCTAssertEqual(high.y, 256, accuracy: 0.001)
    }

    /// The picture drawn into a photo: with an outfit it shows the cloth, without one it does not.
    @MainActor func testThePhotoPictureWearsTheOutfit() throws {
        let cloth = UIGraphicsImageRenderer(size: CGSize(width: 32, height: 32)).image { context in
            UIColor.blue.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 32, height: 32))
        }
        func picture(_ view: some View) throws -> Data {
            let renderer = ImageRenderer(content: view.frame(width: 100, height: 100))
            return try XCTUnwrap(renderer.uiImage?.pngData())
        }
        let mori = try XCTUnwrap(Species.find("mori"))
        XCTAssertNotEqual(try picture(SpeciesPortrait(species: mori, large: true, pattern: cloth)),
                          try picture(SpeciesPortrait(species: mori, large: true)))
    }
}
