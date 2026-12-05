import CoreLocation
import Foundation
import WeatherKit
import Combine

// MARK: - Apple WeatherKit
//
// Needs: Apple Developer Program membership + the "WeatherKit" capability
// (Signing & Capabilities in Xcode, and enabled for the App ID in the developer portal).

enum WeatherFetcher {
    static func fetch(latitude: Double, longitude: Double) async throws -> OutdoorWeather {
        let location = CLLocation(latitude: latitude, longitude: longitude)
        let (current, hourly, daily) = try await WeatherService.shared.weather(
            for: location, including: .current, .hourly, .daily)
        let now = Date()
        let currentHour = hourly.forecast.last {
            let elapsed = now.timeIntervalSince($0.date)
            return elapsed >= 0 && elapsed < 3600
        }
        // Keep one extra forecast for the hour rollover while the next refresh loads.
        let hours = hourly.forecast.filter { $0.date > now }.prefix(25)

        // Next 7 days, not counting today.
        let cal = Calendar.current
        let today = daily.forecast.first { cal.isDate($0.date, inSameDayAs: now) }
        let days = daily.forecast
            .filter { $0.date >= cal.startOfDay(for: now) && !cal.isDate($0.date, inSameDayAs: now) }
            .prefix(7)
            .map(dailyForecast)

        return OutdoorWeather(
            fetchedAt: now,
            observationDate: current.date,
            temperature: current.temperature.converted(to: .celsius).value,
            feelsLike: current.apparentTemperature.converted(to: .celsius).value,
            humidity: Int((current.humidity * 100).rounded()),
            windSpeed: current.wind.speed.converted(to: .kilometersPerHour).value,
            windDirection: current.wind.direction.converted(to: .degrees).value,
            symbolName: current.symbolName,
            conditionText: conditionLocalizationKey(for: current.condition),
            severity: severity(for: current.condition),
            uvIndex: current.uvIndex.value,
            visibilityKilometers: current.visibility.converted(to: .kilometers).value,
            pressureHectopascals: current.pressure.converted(to: .hectopascals).value,
            hourlyPrecipitationMillimeters: currentHour?.precipitationAmount.converted(to: .millimeters).value,
            hourlyPrecipitationChance: currentHour?.precipitationChance,
            hourly: hours.map {
                HourlyForecast(date: $0.date,
                               temperature: $0.temperature.converted(to: .celsius).value,
                               symbolName: $0.symbolName,
                               precipitationChance: Int(($0.precipitationChance * 100).rounded()),
                               severity: severity(for: $0.condition))
            },
            today: today.map(dailyForecast),
            daily: Array(days)
        )
    }

    private static func dailyForecast(_ day: DayWeather) -> DailyForecast {
        let precipitationMillimeters: Double?
        if #available(iOS 18.0, macOS 15.0, watchOS 11.0, *) {
            precipitationMillimeters = day.precipitationAmountByType.precipitation.converted(to: .millimeters).value
        } else {
            precipitationMillimeters = nil
        }

        return DailyForecast(date: day.date,
                      high: day.highTemperature.converted(to: .celsius).value,
                      low: day.lowTemperature.converted(to: .celsius).value,
                      symbolName: day.symbolName,
                      precipitationChance: Int((day.precipitationChance * 100).rounded()),
                      severity: severity(for: day.condition),
                      conditionText: conditionLocalizationKey(for: day.condition),
                      precipitationMillimeters: precipitationMillimeters)
    }

    private static func severity(for condition: WeatherCondition) -> WeatherAlertSeverity {
        switch condition {
        case .strongStorms, .blizzard, .hurricane, .tropicalStorm:
            return .danger
        case .heavyRain, .heavySnow, .freezingRain, .isolatedThunderstorms, .scatteredThunderstorms:
            return .warning
        default:
            return .none
        }
    }

    /// Store a stable localization key instead of WeatherKit's system-localized text,
    /// so the condition follows the language selected inside the app.
    private static func conditionLocalizationKey(for condition: WeatherCondition) -> String {
        switch condition {
        case .clear: return "Clear"
        case .mostlyClear: return "Mostly Clear"
        case .partlyCloudy: return "Partly Cloudy"
        case .mostlyCloudy: return "Mostly Cloudy"
        case .cloudy: return "Cloudy"
        case .foggy: return "Fog"
        case .haze: return "Haze"
        case .drizzle: return "Drizzle"
        case .rain: return "Rain"
        case .heavyRain: return "Heavy Rain"
        case .sunShowers: return "Sun Showers"
        case .snow: return "Snow"
        case .heavySnow: return "Heavy Snow"
        case .flurries: return "Snow Flurries"
        case .sunFlurries: return "Sun Flurries"
        case .sleet: return "Sleet"
        case .wintryMix: return "Wintry Mix"
        case .freezingRain: return "Freezing Rain"
        case .freezingDrizzle: return "Freezing Drizzle"
        case .hail: return "Hail"
        case .isolatedThunderstorms: return "Isolated Thunderstorms"
        case .scatteredThunderstorms: return "Scattered Thunderstorms"
        case .thunderstorms: return "Thunderstorms"
        case .strongStorms: return "Strong Storms"
        case .windy: return "Windy"
        case .breezy: return "Breezy"
        case .blowingDust: return "Blowing Dust"
        case .smoky: return "Smoke"
        case .blizzard: return "Blizzard"
        case .blowingSnow: return "Blowing Snow"
        case .frigid: return "Frigid"
        case .hot: return "Hot"
        case .hurricane: return "Hurricane"
        case .tropicalStorm: return "Tropical Storm"
        @unknown default: return "Unknown Weather"
        }
    }
}

// MARK: - Store used by the UI (Adapted for iCloud distributed cache)

@MainActor
final class WeatherStore: ObservableObject {
    @Published private(set) var weather: OutdoorWeather?
    @Published private(set) var attribution: WeatherAttribution?
    @Published private(set) var isLoading = false
    @Published private(set) var errorText: String?

    // Sync source status to track whether data came from API fetch or iCloud share
    @Published var syncSourceText: String = "Idle"

    private var requestID = UUID()
    private var requestedLocation: WeatherLocationKey?
    private var displayedLocation: WeatherLocationKey?
    private var refreshTask: Task<Void, Never>?
    private var attributionTask: Task<Void, Never>?

    var isStale: Bool {
        weather?.isCurrentHour() != true
    }

    func weather(at location: WeatherLocationKey?) -> OutdoorWeather? {
        guard let location, displayedLocation == location else { return nil }
        return weather
    }

    func restoreLastWeather() async {
        guard let snapshot = await BackgroundScheduler.weatherCache.lastSnapshot(),
              requestedLocation == nil, !Task.isCancelled else { return }
        weather = snapshot.weather
        displayedLocation = snapshot.location
        syncSourceText = "Local Cache"
        await loadAttribution()
    }

    func refresh(_ place: Place) async {
        let location = place.weatherLocationKey
        let isNewLocation = requestedLocation != location
        if !isNewLocation {
            if let refreshTask { return await refreshTask.value }
            if !isStale { return }
        } else {
            refreshTask?.cancel()
            requestedLocation = location
            if displayedLocation != location {
                weather = nil
                displayedLocation = nil
            }
        }

        let id = UUID()
        requestID = id
        let task = Task {
            await refresh(place, id: id, isNewLocation: isNewLocation)
        }
        refreshTask = task
        await task.value
    }

    private func refresh(_ place: Place, id: UUID, isNewLocation: Bool) async {
        let location = place.weatherLocationKey
        defer {
            if requestID == id {
                refreshTask = nil
                if isLoading { isLoading = false }
            }
        }
        guard !Task.isCancelled else { return }
        if errorText != nil { errorText = nil }
        if isNewLocation {
            let cached = await BackgroundScheduler.weatherCache.selectLocation(
                latitude: place.latitude, longitude: place.longitude
            )
            guard requestID == id, !Task.isCancelled else { return }
            if let cached, cached.fetchedAt > (weather?.fetchedAt ?? .distantPast) {
                weather = cached
                displayedLocation = location
                syncSourceText = "Local Cache"
            }
        }
        if !isStale {
            await loadAttribution()
            return
        }

        if !isLoading { isLoading = true }
        let result = await WeatherSyncManager.shared.syncWeather(latitude: place.latitude, longitude: place.longitude)
        guard requestID == id, !Task.isCancelled else { return }

        if let result {
            weather = result.weather
            displayedLocation = location
            syncSourceText = result.source
            await BackgroundScheduler.weatherCache.save(
                result.weather, at: location, attributionURL: attribution?.legalPageURL
            )
        } else {
            errorText = "Unable to fetch or sync weather data."
        }

        let hadAttribution = attribution != nil
        await loadAttribution()
        if !hadAttribution, let url = attribution?.legalPageURL,
           requestID == id, !Task.isCancelled, let result {
            await BackgroundScheduler.weatherCache.save(result.weather, at: location, attributionURL: url)
        }
    }

    private func loadAttribution() async {
        // Apple requires displaying WeatherKit attribution and legal link
        guard attribution == nil else { return }
        if let attributionTask { return await attributionTask.value }
        let task = Task {
            if let metadata = try? await WeatherService.shared.attribution { attribution = metadata }
            attributionTask = nil
        }
        attributionTask = task
        await task.value
    }
}

// MARK: - Display helpers

enum WeatherText {
    static func humidity(_ percent: Int) -> String {
        switch percent {
        case ..<30: return "Dry"
        case 30...70: return "Moderate"
        default: return "Humid"
        }
    }

    /// WHO UV index categories
    static func uv(_ index: Int) -> (text: String, good: Bool) {
        switch index {
        case ...2:  return ("Low", true)
        case ...5:  return ("Moderate", true)
        case ...7:  return ("High", false)
        case ...10: return ("Very high", false)
        default:    return ("Extreme", false)
        }
    }

    /// e.g. "NW wind, Level 3" (Beaufort scale from km/h)
    static func wind(speedKmh: Double, degrees: Double) -> (direction: String, level: Int) {
        let names = ["N", "NE", "E", "SE", "S", "SW", "W", "NW"]
        let dir = names[Int((degrees / 45).rounded()) % 8]
        let limits: [Double] = [1, 5, 11, 19, 28, 38, 49, 61, 74, 88, 102, 117]
        let level = limits.firstIndex(where: { speedKmh <= $0 }) ?? 12
        return (dir, level)
    }
}
