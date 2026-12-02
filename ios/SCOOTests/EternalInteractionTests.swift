import XCTest
@testable import SCOO

final class EternalInteractionTests: XCTestCase {
    func testLooksAreOfferedInOrderAndCycle() {
        XCTAssertEqual(FilmLook.allCases, [.eternal, .vibey, .airy, .toasty, .mellow, .plush])
        XCTAssertEqual(FilmLook.eternal.rawValue, "Eternal")
        XCTAssertEqual(FilmLook.eternal.next, .vibey)
        XCTAssertEqual(FilmLook.plush.next, .eternal)
        for look in FilmLook.allCases { XCTAssertFalse(look.note.isEmpty) }
    }

    func testCCDRecipesKeepToneOrderAndTheirCasts() {
        for recipe in [CCDPalette.vibey, CCDPalette.airy, CCDPalette.toasty, CCDPalette.mellow, CCDPalette.plush] {
            XCTAssertEqual(recipe.curve.count, CCDPalette.curveX.count)
            var previous = -1.0
            for i in 0...200 {
                let gray = Double(i) / 200
                let value = CCDPalette.map(.init(r: gray, g: gray, b: gray), recipe)
                let luma = value.r * 0.2126 + value.g * 0.7152 + value.b * 0.0722
                XCTAssertGreaterThanOrEqual(luma, previous - 0.002)
                previous = luma
            }
        }
        let shadow = CCDPalette.RGB(r: 0.15, g: 0.15, b: 0.15)
        // Vibey: warm shadows. Toasty: clean, slightly cool grays. Airy: a faint green cast. Mellow: cool shadows under warm light.
        let vibey = CCDPalette.map(shadow, CCDPalette.vibey)
        XCTAssertGreaterThan(vibey.r, vibey.b)
        let toasty = CCDPalette.map(shadow, CCDPalette.toasty)
        XCTAssertGreaterThan(toasty.b, toasty.r)
        // Toasty: the strongest sky blue.
        let sky = CCDPalette.RGB(r: 0.45, g: 0.62, b: 0.85)
        let toastySky = CCDPalette.map(sky, CCDPalette.toasty), airySky = CCDPalette.map(sky, CCDPalette.airy)
        XCTAssertGreaterThan(toastySky.b - toastySky.r, airySky.b - airySky.r)
        let mellowShadow = CCDPalette.map(shadow, CCDPalette.mellow)
        XCTAssertGreaterThan(mellowShadow.b, mellowShadow.r)
        let mellowLight = CCDPalette.map(.init(r: 0.8, g: 0.8, b: 0.8), CCDPalette.mellow)
        XCTAssertGreaterThan(mellowLight.r, mellowLight.b)
        // Plush: warm, creamy yellow-green grays and whites.
        let plushShadow = CCDPalette.map(shadow, CCDPalette.plush)
        XCTAssertGreaterThan(plushShadow.r, plushShadow.b)
        let plushLight = CCDPalette.map(.init(r: 0.8, g: 0.8, b: 0.8), CCDPalette.plush)
        XCTAssertGreaterThan(plushLight.r, plushLight.b)
        let plushMid = CCDPalette.map(.init(r: 0.5, g: 0.5, b: 0.5), CCDPalette.plush)
        XCTAssertGreaterThan(plushMid.g, plushMid.b)
        let airy = CCDPalette.map(.init(r: 0.5, g: 0.5, b: 0.5), CCDPalette.airy)
        XCTAssertGreaterThan(airy.g, airy.r)
        // Toasty is the most colorful, Mellow the softest.
        let red = CCDPalette.RGB(r: 0.7, g: 0.3, b: 0.25)
        let chroma = { (c: CCDPalette.RGB) in max(c.r, c.g, c.b) - min(c.r, c.g, c.b) }
        XCTAssertGreaterThan(chroma(CCDPalette.map(red, CCDPalette.toasty)), chroma(CCDPalette.map(red, CCDPalette.airy)))
        XCTAssertLessThan(chroma(CCDPalette.map(red, CCDPalette.mellow)), chroma(CCDPalette.map(red, CCDPalette.airy)))
        let black = CCDPalette.map(.init(r: 0, g: 0, b: 0), CCDPalette.mellow)
        XCTAssertGreaterThan(black.g, 0.02)
        XCTAssertEqual(CCDPalette.toastyCube.count, EternalPalette.dimension * EternalPalette.dimension * EternalPalette.dimension * 4 * MemoryLayout<Float>.size)
    }

    func testDateStampReadsLikeAnOldCamera() {
        var parts = DateComponents()
        parts.year = 2026; parts.month = 8; parts.day = 2; parts.hour = 12
        let date = Calendar.current.date(from: parts)!
        XCTAssertEqual(DateStamp.text(date), "2026 . 08 . 02")
    }

    func testNeutralShadowsAreCoolAndBlackStaysBlack() {
        let black = EternalPalette.map(.init(r: 0, g: 0, b: 0))
        XCTAssertEqual(black, .init(r: 0, g: 0, b: 0))
        let gray = EternalPalette.map(.init(r: 0.18, g: 0.18, b: 0.18))
        XCTAssertGreaterThan(gray.b, gray.g)
        XCTAssertGreaterThan(gray.g, gray.r)
        let white = EternalPalette.map(.init(r: 1, g: 1, b: 1))
        XCTAssertGreaterThan(white.r, white.b)
        XCTAssertLessThanOrEqual(white.r, 1)
    }

    func testToneCurveIsMonotonicAndCubeHasRGBAFloatLayout() {
        var previous = 0.0
        for i in 0...1000 {
            let value = EternalPalette.curve(Double(i) / 1000)
            XCTAssertGreaterThanOrEqual(value, previous)
            previous = value
        }
        let n = EternalPalette.dimension
        XCTAssertEqual(EternalPalette.cubeData.count, n * n * n * 4 * MemoryLayout<Float>.size)
        let values = EternalPalette.cubeData.withUnsafeBytes { Array($0.bindMemory(to: Float.self)) }
        XCTAssertEqual(Array(values.prefix(4)), [0, 0, 0, 1])
        let red = EternalPalette.map(.init(r: 1, g: 0, b: 0))
        XCTAssertEqual(values[(n - 1) * 4], Float(red.r), accuracy: 0.00001)
        XCTAssertTrue(values.enumerated().allSatisfy { $0.offset % 4 != 3 || $0.element == 1 })
    }

    func testMoriIsKeptInsideSafeAreaAndOutOfControls() {
        let value = MoriPlacement(x: -10, y: 10).clamped(width: 390, height: 844, top: 139, bottom: 124, radius: 45)
        XCTAssertGreaterThanOrEqual(value.x * 390, 56.999)
        XCTAssertLessThanOrEqual(value.y * 844, 844 - 124 - 45 - 20 + 0.001)
        let offscreen = MoriPlacement(x: .nan, y: .infinity).clamped(width: 390, height: 844, top: 139, bottom: 124, radius: 45)
        XCTAssertTrue(offscreen.x.isFinite && offscreen.y.isFinite)
        XCTAssertEqual(MoriPlacement(x: 1, y: 1).clamped(width: 0, height: 0, top: 0, bottom: 0, radius: 45), .initial)
    }

    func testNormalizedMoriPositionSurvivesViewportChanges() {
        let saved = MoriPlacement(x: 0.75, y: 0.60)
        let first = saved.clamped(width: 390, height: 844, top: 139, bottom: 124, radius: 45)
        let second = saved.clamped(width: 430, height: 932, top: 139, bottom: 124, radius: 45)
        XCTAssertEqual(first, second)
        XCTAssertEqual(first, saved)
    }
}
