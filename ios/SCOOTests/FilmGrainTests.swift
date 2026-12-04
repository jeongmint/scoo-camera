import XCTest
@testable import SCOO

final class FilmGrainTests: XCTestCase {
    func testEachLookHasItsOwnGrain() {
        let grains = FilmLook.allCases.map(\.grain)
        XCTAssertEqual(Set(grains.map(\.amount)).count + Set(grains.map(\.size)).count > 6, true, "필터마다 입자가 달라야 해요")
        XCTAssertEqual(FilmLook.allCases.min { $0.grain.amount < $1.grain.amount }, .toasty, "붓질 같은 Toasty는 입자가 가장 적어요")
        XCTAssertEqual(FilmLook.vibey.grain.zone, .shadows, "Vibey 컬러 노이즈는 어두운 곳에")
        XCTAssertGreaterThan(FilmLook.vibey.grain.color, FilmLook.eternal.grain.color)
        XCTAssertGreaterThan(FilmLook.mellow.grain.size, FilmLook.eternal.grain.size, "Mellow는 크고 부드러운 입자")
    }

    func testGrainKeepsThePictureSize() {
        let image = CIImage(color: CIColor(red: 0.3, green: 0.3, blue: 0.3)).cropped(to: CGRect(x: 0, y: 0, width: 64, height: 48))
        for look in FilmLook.allCases {
            let out = FilmLook.addGrain(look.grain, to: image, pixelScale: 1, extent: image.extent)
            XCTAssertEqual(out.extent, image.extent, look.rawValue)
        }
    }
}
