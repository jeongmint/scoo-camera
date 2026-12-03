import XCTest
@testable import SCOO

final class WeatherTests: XCTestCase {
    func testWeatherCodesBecomeSnowRainOrNothing() {
        XCTAssertEqual(WeatherRules.kind(code: 0), .clear)
        XCTAssertEqual(WeatherRules.kind(code: 3), .clear, "흐리기만 하면 효과 없음")
        XCTAssertEqual(WeatherRules.kind(code: 45), .clear, "안개")
        XCTAssertEqual(WeatherRules.kind(code: 53), .rain, "이슬비")
        XCTAssertEqual(WeatherRules.kind(code: 63), .rain)
        XCTAssertEqual(WeatherRules.kind(code: 81), .rain, "소나기")
        XCTAssertEqual(WeatherRules.kind(code: 95), .rain, "뇌우")
        XCTAssertEqual(WeatherRules.kind(code: 73), .snow)
        XCTAssertEqual(WeatherRules.kind(code: 86), .snow, "눈 소나기")
    }

    func testOnlyARoughPositionLeavesThePhone() {
        XCTAssertEqual(WeatherRules.rounded(37.5893), 37.6, accuracy: 0.0001)
        XCTAssertEqual(WeatherRules.rounded(127.0167), 127.0, accuracy: 0.0001)
    }
}
