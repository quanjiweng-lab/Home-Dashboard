import Foundation

// MARK: - Model

nonisolated struct HourlyForecast: Identifiable, Equatable, Sendable {
    var id: Date { date }
    let date: Date
    let temperature: Double      // °C
    let symbolName: String       // SF Symbol supplied by WeatherKit
    let precipitationChance: Int? // %
    let severity: WeatherAlertSeverity
}

nonisolated struct DailyForecast: Identifiable, Equatable, Sendable {
    var id: Date { date }
    let date: Date
    let high: Double             // °C
    let low: Double              // °C
    let symbolName: String
    let precipitationChance: Int // %
    let severity: WeatherAlertSeverity
    var conditionText: String? = nil
    var precipitationMillimeters: Double? = nil

    var displayConditionText: String? {
        if let conditionText, !conditionText.isEmpty { return conditionText }

        // Older synced forecasts carry only the WeatherKit symbol.
        let symbol = symbolName.lowercased().replacingOccurrences(of: ".fill", with: "")
        switch symbol {
        case "sun.max", "moon.stars": return "Clear"
        case "sun.haze", "moon.haze": return "Haze"
        case "cloud.sun", "cloud.moon": return "Partly Cloudy"
        case "cloud": return "Cloudy"
        case "cloud.fog": return "Fog"
        case "cloud.drizzle": return "Drizzle"
        case "cloud.rain", "cloud.moon.rain": return "Rain"
        case "cloud.sun.rain": return "Sun Showers"
        case "cloud.heavyrain": return "Heavy Rain"
        case "cloud.snow": return "Snow"
        case "cloud.sleet": return "Sleet"
        case "cloud.hail": return "Hail"
        case "cloud.bolt", "cloud.bolt.rain", "cloud.sun.bolt", "cloud.moon.bolt": return "Thunderstorms"
        default: return nil
        }
    }
}

nonisolated struct OutdoorWeather: Equatable, Sendable {
    let fetchedAt: Date
    let observationDate: Date?
    var temperature: Double      // °C
    var feelsLike: Double        // °C
    var humidity: Int            // %
    var windSpeed: Double        // km/h
    var windDirection: Double    // degrees
    var symbolName: String
    var conditionText: String    // localization key for the current condition
    var severity: WeatherAlertSeverity
    var uvIndex: Int
    var visibilityKilometers: Double?
    var pressureHectopascals: Double?
    var hourlyPrecipitationMillimeters: Double?
    var hourlyPrecipitationChance: Double?
    var hourly: [HourlyForecast]
    var today: DailyForecast? = nil
    var daily: [DailyForecast]   // the next days, today excluded

    var currentWeatherLabelConditionKey: String? {
        if symbolName.lowercased().contains("tornado") {
            return "Tornado"
        }
        if severity != .none {
            return conditionText
        }

        switch conditionText {
        case "Fog", "Haze", "Smoke", "Windy", "Blowing Dust", "Blowing Snow",
             "Frigid", "Hot", "Thunderstorms", "Hail", "Freezing Drizzle", "Tornado":
            return conditionText
        default:
            return nil
        }
    }
}


nonisolated enum WeatherAlertSeverity: String, Codable, Equatable, Sendable {
    case none
    case warning
    case danger
}

// MARK: - CloudKit Transfer Payload Structure
/// Codable structure used to safely transfer data inside CloudKit weatherPayload (Bytes)
nonisolated struct WeatherPayloadEnvelope: Codable {
    let temperature: Double
    let feelsLike: Double
    let humidity: Int
    let windSpeed: Double
    let windDirection: Double
    let symbolName: String
    let conditionText: String
    let severity: WeatherAlertSeverity?
    let uvIndex: Int
    let visibilityKilometers: Double?
    let pressureHectopascals: Double?
    let hourlyPrecipitationMillimeters: Double?
    let hourlyPrecipitationChance: Double?
    let hourly: [HourlyPayload]
    let daily: [DailyPayload]
    var today: DailyPayload? = nil
    let fetchedAt: Date
    let observationDate: Date?
}

nonisolated struct HourlyPayload: Codable {
    let date: Date
    let temperature: Double
    let symbolName: String
    let precipitationChance: Int?
    let severity: WeatherAlertSeverity?
}

nonisolated struct DailyPayload: Codable {
    let date: Date
    let high: Double
    let low: Double
    let symbolName: String
    let precipitationChance: Int
    let severity: WeatherAlertSeverity?
    var conditionText: String? = nil
    var precipitationMillimeters: Double? = nil
}

// MARK: - Conversion Extensions
extension OutdoorWeather {
    nonisolated func isCurrentHour(at now: Date = .now) -> Bool {
        guard fetchedAt <= now, let hour = Calendar.current.dateInterval(of: .hour, for: now) else {
            return false
        }
        return fetchedAt >= hour.start
    }

    /// Encodes domain model into Data suitable for CloudKit Bytes storage
    nonisolated func toPayloadData() throws -> Data {
        let envelope = WeatherPayloadEnvelope(
            temperature: temperature,
            feelsLike: feelsLike,
            humidity: humidity,
            windSpeed: windSpeed,
            windDirection: windDirection,
            symbolName: symbolName,
            conditionText: conditionText,
            severity: severity,
            uvIndex: uvIndex,
            visibilityKilometers: visibilityKilometers,
            pressureHectopascals: pressureHectopascals,
            hourlyPrecipitationMillimeters: hourlyPrecipitationMillimeters,
            hourlyPrecipitationChance: hourlyPrecipitationChance,
            hourly: hourly.map {
                HourlyPayload(date: $0.date, temperature: $0.temperature, symbolName: $0.symbolName,
                              precipitationChance: $0.precipitationChance, severity: $0.severity)
            },
            daily: daily.map { DailyPayload(date: $0.date, high: $0.high, low: $0.low, symbolName: $0.symbolName, precipitationChance: $0.precipitationChance, severity: $0.severity,
                                          conditionText: $0.conditionText, precipitationMillimeters: $0.precipitationMillimeters) },
            today: today.map { DailyPayload(date: $0.date, high: $0.high, low: $0.low, symbolName: $0.symbolName, precipitationChance: $0.precipitationChance, severity: $0.severity,
                                          conditionText: $0.conditionText, precipitationMillimeters: $0.precipitationMillimeters) },
            fetchedAt: fetchedAt,
            observationDate: observationDate
        )
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = .sortedKeys
        return try encoder.encode(envelope)
    }

    /// Decodes and restores domain model from CloudKit Bytes (Data)
    nonisolated init?(fromPayloadData data: Data) {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard let envelope = try? decoder.decode(WeatherPayloadEnvelope.self, from: data) else {
            return nil
        }
        self.init(
            fetchedAt: envelope.fetchedAt,
            observationDate: envelope.observationDate,
            temperature: envelope.temperature,
            feelsLike: envelope.feelsLike,
            humidity: envelope.humidity,
            windSpeed: envelope.windSpeed,
            windDirection: envelope.windDirection,
            symbolName: envelope.symbolName,
            conditionText: envelope.conditionText,
            severity: envelope.severity ?? .none,
            uvIndex: envelope.uvIndex,
            visibilityKilometers: envelope.visibilityKilometers,
            pressureHectopascals: envelope.pressureHectopascals,
            hourlyPrecipitationMillimeters: envelope.hourlyPrecipitationMillimeters,
            hourlyPrecipitationChance: envelope.hourlyPrecipitationChance,
            hourly: envelope.hourly.map {
                HourlyForecast(date: $0.date, temperature: $0.temperature, symbolName: $0.symbolName,
                               precipitationChance: $0.precipitationChance, severity: $0.severity ?? .none)
            },
            today: envelope.today.map { DailyForecast(date: $0.date, high: $0.high, low: $0.low, symbolName: $0.symbolName, precipitationChance: $0.precipitationChance, severity: $0.severity ?? .none,
                                          conditionText: $0.conditionText, precipitationMillimeters: $0.precipitationMillimeters) },
            daily: envelope.daily.map { DailyForecast(date: $0.date, high: $0.high, low: $0.low, symbolName: $0.symbolName, precipitationChance: $0.precipitationChance, severity: $0.severity ?? .none,
                                          conditionText: $0.conditionText, precipitationMillimeters: $0.precipitationMillimeters) }
        )
    }
}
