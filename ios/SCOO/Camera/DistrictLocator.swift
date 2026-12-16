import Foundation
import CoreLocation

/// Works out which 시군구 the user is in (anywhere in Korea), and where a photo was taken.
/// Positions are requested one at a time (no tracking). For the district the coordinate goes to Apple's geocoder;
/// photo positions are kept only in the app's local garden file for the map guestbook.
@MainActor
final class DistrictLocator: NSObject, ObservableObject, CLLocationManagerDelegate {
    enum Failure: Error, Equatable {
        case denied        // permission refused or restricted
        case unavailable   // no position or no address in time
        case outside       // an address was found but no 시군구 in it (outside Korea)

        var reason: String {
            switch self {
            case .denied: "위치 권한이 꺼져 있어요. 위치를 허용하면 동네 모리가 와요."
            case .unavailable: "위치를 확인하지 못했어요."
            case .outside: "국내 시군구를 찾지 못했어요."
            }
        }
    }

    private let manager = CLLocationManager()
    private var authorization: CheckedContinuation<Void, Never>?
    /// Everyone waiting for the current fix (a second request joins the first instead of replacing it).
    private var waiters: [CheckedContinuation<CLLocation?, Never>] = []
    /// The best position seen during the current request, used if no good one comes in time.
    private var best: CLLocation?
    private var positionTimeout: Task<Void, Never>?

    override init() {
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyHundredMeters   // enough for a district and a map pin
    }

    /// The 시군구 the user is in. Waits for a real position (GPS can take a while indoors), asks Apple's geocoder a few
    /// times, and if it still names no 시군구, uses the nearest one to the position.
    func currentRegion(timeout: Double = 25) async -> Result<Region, Failure> {
        if manager.authorizationStatus == .notDetermined {
            await withCheckedContinuation { continuation in
                authorization = continuation
                manager.requestWhenInUseAuthorization()
            }
        }
        switch manager.authorizationStatus {
        case .authorizedWhenInUse, .authorizedAlways: break
        default: return .failure(.denied)
        }
        guard let location = await locate(timeout: timeout) else { return .failure(.unavailable) }
        var texts: [String] = []
        for attempt in 0..<3 {
            if let marks = try? await CLGeocoder().reverseGeocodeLocation(location, preferredLocale: Locale(identifier: "ko_KR")) {
                texts = marks.flatMap { mark in
                    [mark.subLocality, mark.locality, mark.subAdministrativeArea, mark.administrativeArea, mark.name, mark.thoroughfare]
                }.compactMap { $0 }
                break
            }
            if attempt < 2 { try? await Task.sleep(for: .seconds(1.5)) }
        }
        if let region = Regions.place(texts: texts, latitude: location.coordinate.latitude, longitude: location.coordinate.longitude) {
            return .success(region)
        }
        return .failure(texts.isEmpty ? .unavailable : .outside)
    }

    /// The 시군구 a photo was taken in (nil outside Korea or when the geocoder cannot tell).
    func region(at place: PhotoLocation) async -> Region? {
        let location = CLLocation(latitude: place.latitude, longitude: place.longitude)
        let marks = (try? await CLGeocoder().reverseGeocodeLocation(location, preferredLocale: Locale(identifier: "ko_KR"))) ?? []
        let texts = marks.flatMap { mark in
            [mark.subLocality, mark.locality, mark.subAdministrativeArea, mark.administrativeArea, mark.name, mark.thoroughfare]
        }.compactMap { $0 }
        // Without an answer (offline, too many requests) the nearest 시군구 to the photo still counts.
        return Regions.place(texts: texts, latitude: place.latitude, longitude: place.longitude)
    }

    /// Where the user is right now, for the map guestbook: a recent fix if there is one, otherwise a quick new one.
    /// Never asks for permission (the first launch already did) and gives up after a few seconds.
    func quickLocation() async -> PhotoLocation? {
        switch manager.authorizationStatus {
        case .authorizedWhenInUse, .authorizedAlways: break
        default: return nil
        }
        if let last = manager.location, -last.timestamp.timeIntervalSinceNow < 120, last.horizontalAccuracy < 1_000 {
            return PhotoLocation(latitude: last.coordinate.latitude, longitude: last.coordinate.longitude)
        }
        guard waiters.isEmpty, let fix = await locate(timeout: 4) else { return nil }
        return PhotoLocation(latitude: fix.coordinate.latitude, longitude: fix.coordinate.longitude)
    }

    /// One position fix: the first one good enough for a district, or the best one seen when `timeout` runs out,
    /// or a recent one the system already had. "Not known yet" errors are part of waiting, not the end of it.
    private func locate(timeout: Double = 10) async -> CLLocation? {
        await withCheckedContinuation { continuation in
            waiters.append(continuation)
            guard waiters.count == 1 else { return }   // already looking
            best = nil
            manager.startUpdatingLocation()
            positionTimeout?.cancel()
            positionTimeout = Task { [weak self] in
                try? await Task.sleep(for: .seconds(timeout))
                guard !Task.isCancelled, let self else { return }
                let recent = self.manager.location.flatMap { -$0.timestamp.timeIntervalSinceNow < 600 ? $0 : nil }
                self.finishLocate(self.best ?? recent)
            }
        }
    }

    private func finishLocate(_ location: CLLocation?) {
        guard !waiters.isEmpty else { return }
        manager.stopUpdatingLocation()
        positionTimeout?.cancel()
        positionTimeout = nil
        best = nil
        let waiting = waiters
        waiters = []
        waiting.forEach { $0.resume(returning: location) }
    }

    private func received(_ location: CLLocation) {
        guard !waiters.isEmpty, location.horizontalAccuracy >= 0 else { return }
        if best.map({ location.horizontalAccuracy < $0.horizontalAccuracy }) ?? true { best = location }
        // Good enough for a 시군구 (and a map pin): stop here.
        if location.horizontalAccuracy <= 1_000, -location.timestamp.timeIntervalSinceNow < 60 { finishLocate(location) }
    }

    private func finishAuthorization() {
        guard manager.authorizationStatus != .notDetermined, let continuation = authorization else { return }
        authorization = nil
        continuation.resume()
    }

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        Task { @MainActor in self.finishAuthorization() }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        Task { @MainActor in locations.forEach(self.received) }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        // "Not known yet" comes often right after starting, indoors or just after permission: keep waiting.
        if (error as? CLError)?.code == .locationUnknown { return }
        Task { @MainActor in self.finishLocate(nil) }
    }
}
