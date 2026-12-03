import Foundation
import Combine

/// What the camera shows on top of the picture: snow falling, rain beading on the lens, or nothing.
enum WeatherKind: String, CaseIterable, Identifiable {
    case clear, rain, snow
    var id: String { rawValue }
}

enum WeatherRules {
    /// WMO weather codes (as Open-Meteo reports them) → what to show.
    /// Rain: drizzle 51–57, rain 61–67, showers 80–82, thunderstorms 95–99. Snow: 71–77 and snow showers 85–86.
    static func kind(code: Int) -> WeatherKind {
        switch code {
        case 71...77, 85, 86: return .snow
        case 51...67, 80...82, 95...99: return .rain
        default: return .clear
        }
    }

    /// The position sent for the weather, rounded to 0.1° (about 10 km): enough for the sky, not for a street.
    static func rounded(_ value: Double) -> Double { (value * 10).rounded() / 10 }

    /// How long one answer is used before asking again.
    static let freshFor: TimeInterval = 30 * 60
}

/// Today's weather where the user is, from Open-Meteo (free, no account). Only asked while 날씨 효과 is on.
@MainActor
final class WeatherNow: ObservableObject {
    static let shared = WeatherNow()
    @Published private(set) var kind: WeatherKind = .clear
    private var fetchedAt: Date?

    /// Asks again when the last answer is older than half an hour (or there is none).
    func refresh(at place: PhotoLocation, now: Date = Date()) async {
        if let fetchedAt, now.timeIntervalSince(fetchedAt) < WeatherRules.freshFor { return }
        let lat = WeatherRules.rounded(place.latitude), lon = WeatherRules.rounded(place.longitude)
        guard let url = URL(string: "https://api.open-meteo.com/v1/forecast?latitude=\(lat)&longitude=\(lon)&current=weather_code") else { return }
        struct Answer: Decodable {
            struct Current: Decodable { let weather_code: Int }
            let current: Current
        }
        do {
            let (data, _) = try await URLSession.shared.data(from: url)
            let answer = try JSONDecoder().decode(Answer.self, from: data)
            kind = WeatherRules.kind(code: answer.current.weather_code)
            fetchedAt = now
        } catch {
            // No weather is fine: the camera just shows no effect.
        }
    }
}
