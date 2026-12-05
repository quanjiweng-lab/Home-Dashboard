import Foundation
import WidgetKit

nonisolated enum TemperatureUnit: String {
    case celsius
    case fahrenheit

    var symbol: String { self == .celsius ? "°C" : "°F" }

    static func systemPreference(locale: Locale = .autoupdatingCurrent) -> Self {
        // At freezing, the system weather format displays either 0 (°C) or 32 (°F).
        let freezingPoint = Measurement(value: 0, unit: UnitTemperature.celsius)
        let formatted = freezingPoint.formatted(.measurement(width: .abbreviated, usage: .weather).locale(locale).attributed)
        let number = formatted.runs
            .filter { $0.measurement == .value }
            .map { String(formatted[$0.range].characters) }
            .joined()
        return number == 32.formatted(.number.locale(locale)) ? .fahrenheit : .celsius
    }

    func label(fromCelsius celsius: Double, locale: Locale) -> String {
        let number = value(fromCelsius: celsius).formatted(.number.precision(.fractionLength(0)).locale(locale))
        return number + symbol
    }

    func value(fromCelsius celsius: Double) -> Double {
        self == .celsius ? celsius : celsius * 9 / 5 + 32
    }
}

nonisolated enum WeatherWidgetKind: String, CaseIterable {
    case today = "DashboardWeatherToday"
    case hourly = "DashboardWeatherHourly"
    case daily = "DashboardWeatherFourDay"
    case combined = "DashboardWeatherCombined"
    case detailed = "DashboardWeatherDetailed"
}

nonisolated struct WeatherLocationKey: Codable, Hashable, Sendable {
    let latitude: Int
    let longitude: Int

    init(latitude: Double, longitude: Double) {
        self.latitude = Int((latitude * 100).rounded())
        self.longitude = Int((longitude * 100).rounded())
    }
}

nonisolated struct WeatherWidgetCache: Codable {
    let payload: Data
    let attributionURL: URL?
    let location: WeatherLocationKey?

    private static let appGroup = "group.quanjiweng.HomeDashboard"
    static let iconStyleKey = "weatherIconStyle"

    private static let subscriptionExpirationKey = "weather.subscriptionExpiration"

    static var subscriptionExpiration: Date? {
        UserDefaults(suiteName: appGroup)?.object(forKey: subscriptionExpirationKey) as? Date
    }

    static func updateSubscriptionExpiration(_ expiration: Date?) {
        guard let defaults = UserDefaults(suiteName: appGroup),
              subscriptionExpiration != expiration else { return }
        defaults.set(expiration, forKey: subscriptionExpirationKey)
        publishWatchWeather()
        reloadWidgets()
    }

    static var iconStyle: WeatherIconStyle {
        let rawValue = UserDefaults(suiteName: appGroup)?.string(forKey: iconStyleKey)
        return rawValue.map(WeatherIconStyle.resolve) ?? .defaultStyle
    }

    static func updateIconStyle(_ style: WeatherIconStyle) {
        guard let defaults = UserDefaults(suiteName: appGroup),
              defaults.string(forKey: iconStyleKey) != style.rawValue else { return }
        defaults.set(style.rawValue, forKey: iconStyleKey)
        reloadWidgets()
    }

    private static let temperatureUnitKey = "temperatureUnit"

    static var temperatureUnit: TemperatureUnit {
        let rawValue = UserDefaults(suiteName: appGroup)?.string(forKey: temperatureUnitKey)
        return rawValue.flatMap(TemperatureUnit.init(rawValue:)) ?? .celsius
    }

    static func updateTemperatureUnit(_ unit: TemperatureUnit) {
        guard let defaults = UserDefaults(suiteName: appGroup),
              defaults.string(forKey: temperatureUnitKey) != unit.rawValue else { return }
        defaults.set(unit.rawValue, forKey: temperatureUnitKey)
        publishWatchWeather()
        WidgetCenter.shared.reloadTimelines(ofKind: WeatherWidgetKind.today.rawValue)
        WidgetCenter.shared.reloadTimelines(ofKind: WeatherWidgetKind.combined.rawValue)
    }

    private static var fileURL: URL? {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroup)?
            .appendingPathComponent("widget-weather.json")
    }

    static func load() -> Self? {
        guard let fileURL, let data = try? Data(contentsOf: fileURL) else { return nil }
        return try? JSONDecoder().decode(Self.self, from: data)
    }

    static func save(_ weather: OutdoorWeather, location: WeatherLocationKey, attributionURL: URL?) {
        guard let fileURL else { return }
        let previous = load()
        if let previous, previous.location == location,
           let cachedWeather = OutdoorWeather(fromPayloadData: previous.payload),
           cachedWeather.fetchedAt > weather.fetchedAt {
            return
        }
        do {
            let payload = try weather.toPayloadData()
            let attributionURL = attributionURL ?? previous?.attributionURL
            if previous?.payload == payload, previous?.attributionURL == attributionURL,
               previous?.location == location { return }
            let cache = Self(payload: payload, attributionURL: attributionURL, location: location)
            try JSONEncoder().encode(cache).write(to: fileURL, options: .atomic)
            reloadWidgets()
            publishWatchWeather()
        } catch {
            print("Weather widget cache write failed: \(error)")
        }
    }

    static func clear() {
        guard let fileURL, FileManager.default.fileExists(atPath: fileURL.path) else { return }
        do {
            try FileManager.default.removeItem(at: fileURL)
            reloadWidgets()
            publishWatchWeather()
        } catch {
            print("Weather widget cache removal failed: \(error)")
        }
    }

    private static func publishWatchWeather() {
#if !WIDGET_EXTENSION
        Task { @MainActor in WatchWeatherSync.shared.publish() }
#endif
    }

    private static func reloadWidgets() {
        for kind in WeatherWidgetKind.allCases {
            WidgetCenter.shared.reloadTimelines(ofKind: kind.rawValue)
        }
    }
}
