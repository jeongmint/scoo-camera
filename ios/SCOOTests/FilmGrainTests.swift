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

    /// On a dark gray (where grain shows most), no look moves a pixel more than a couple of levels out of 255.
    func testGrainStaysVeryFine() {
        let srgb = CGColorSpace(name: CGColorSpace.sRGB)!
        let context = CIContext()
        let extent = CGRect(x: 0, y: 0, width: 64, height: 64)
        // 0.2 as seen (sRGB), about 0.033 in linear light.
        let image = CIImage(color: CIColor(red: 0.2, green: 0.2, blue: 0.2, colorSpace: srgb)!).cropped(to: extent)
        for look in FilmLook.allCases {
            let out = FilmLook.addGrain(look.grain, to: image, pixelScale: 1, extent: extent)
            var pixels = [UInt8](repeating: 0, count: 64 * 64 * 4)
            context.render(out, toBitmap: &pixels, rowBytes: 64 * 4, bounds: extent, format: .RGBA8, colorSpace: srgb)
            let base = 51.0
            let worst = stride(from: 0, to: pixels.count, by: 4).map { abs(Double(pixels[$0 + 1]) - base) }.max() ?? 0
            XCTAssertLessThanOrEqual(worst, 4, "\(look.rawValue): 입자는 아주 미세해야 해요")
        }
    }
}
