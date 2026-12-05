import CoreLocation
import Foundation
import MapKit
import Combine

struct Place: Codable, Hashable {
    var latitude: Double
    var longitude: Double
    var name: String?
    var address: String? = nil

    var weatherLocationKey: WeatherLocationKey {
        WeatherLocationKey(latitude: latitude, longitude: longitude)
    }

    static let seoul = Place(latitude: 37.5665, longitude: 126.9780, name: "Seoul")
}

/// Gets the phone's approximate location (for the weather request).
/// Falls back to Seoul if permission is denied or location fails.
final class LocationProvider: NSObject, ObservableObject, CLLocationManagerDelegate {
    @Published private(set) var place: Place?

    private let manager = CLLocationManager()

    override init() {
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyKilometer
    }

    func start() {
        switch manager.authorizationStatus {
        case .notDetermined:
            manager.requestWhenInUseAuthorization()
        case .authorizedWhenInUse, .authorizedAlways:
            manager.requestLocation()
        default:
            useFallback()
        }

        // Never wait forever for a permission answer or a location fix:
        // show weather for Seoul meanwhile; the real location replaces it when it arrives.
        DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [weak self] in
            self?.useFallback()
        }
    }

    // MARK: CLLocationManagerDelegate

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        switch manager.authorizationStatus {
        case .authorizedWhenInUse, .authorizedAlways:
            manager.requestLocation()
        case .denied, .restricted:
            useFallback()
        default:
            break
        }
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let location = locations.last else { return }
        Task { @MainActor [weak self] in
            guard let self else { return }
            let place = Place(latitude: location.coordinate.latitude, longitude: location.coordinate.longitude)
            let key = place.weatherLocationKey
            if self.place?.weatherLocationKey != key { self.place = place }
            guard self.place?.name == nil, let name = await Self.cityName(for: location),
                  self.place?.weatherLocationKey == key else { return }
            self.place?.name = name
        }
    }

    /// City name for the subtitle. CLGeocoder is deprecated in iOS 26, so this uses MapKit
    /// there; on older systems the name is simply left out (the weather still works).
    private static func cityName(for location: CLLocation) async -> String? {
        guard #available(iOS 26, *) else { return nil }
        guard let request = MKReverseGeocodingRequest(location: location) else { return nil }
        request.preferredLocale = Locale(identifier: "en_US")
        let items = try? await request.mapItems
        return items?.first?.addressRepresentations?.cityName
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        if place == nil { useFallback() }
    }

    private func useFallback() {
        DispatchQueue.main.async {
            if self.place == nil { self.place = .seoul }
        }
    }
}
