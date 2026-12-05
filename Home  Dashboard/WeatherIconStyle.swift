nonisolated enum WeatherIconStyle: String, CaseIterable, Identifiable {
    case simple
    case emoji
    // Keep stored values for existing styles so selections retain their artwork.
    case skeuomorphic1 = "style9"
    case skeuomorphic2 = "style8"
    case skeuomorphic3 = "style1"
    case skeuomorphic4 = "style6"
    case skeuomorphic5 = "style10"
    case skeuomorphic6 = "style7"

    static let defaultStyle = Self.skeuomorphic1

    var id: String { rawValue }

    static func resolve(_ rawValue: String) -> WeatherIconStyle {
        switch rawValue {
        case "skeuomorphic", "skeuomorphicLight", "skeuomorphicDark",
             "style2", "style3", "style4", "style5":
            return .skeuomorphic2
        default:
            return WeatherIconStyle(rawValue: rawValue) ?? .simple
        }
    }

    var titleKey: String {
        switch self {
        case .simple: return "Simple"
        case .emoji: return "Emoji"
        case .skeuomorphic1: return "Skeuomorphic · 1"
        case .skeuomorphic2: return "Skeuomorphic · 2"
        case .skeuomorphic3: return "Skeuomorphic · 3"
        case .skeuomorphic4: return "Skeuomorphic · 4"
        case .skeuomorphic5: return "Skeuomorphic · 5"
        case .skeuomorphic6: return "Skeuomorphic · 6"
        }
    }

    var isSkeuomorphic: Bool {
        self != .simple && self != .emoji
    }

    static func displaySymbol(for systemSymbol: String) -> String {
        let symbol = systemSymbol.lowercased()
        let isNight = symbol.contains("moon") || symbol.contains("night")
        let isRain = symbol.contains("rain") || symbol.contains("drizzle") || symbol.contains("shower")
        let isWintry = symbol.contains("snow") || symbol.contains("sleet") || symbol.contains("flurr")
        let isThunderstorm = symbol.contains("bolt") || symbol.contains("thunder") || symbol.contains("storm")
        return isNight && isRain && !isWintry && !isThunderstorm ? "cloud.rain.fill" : systemSymbol
    }

    static func emoji(for systemSymbol: String) -> String {
        let symbol = displaySymbol(for: systemSymbol).lowercased()
        if symbol.contains("tornado") || symbol.contains("hurricane") { return "🌪️" }
        if symbol.contains("thunder") || symbol.contains("storm") { return "⛈️" }
        if symbol.contains("sleet") { return "🌨️" }
        if symbol.contains("snow") || symbol.contains("flurr") { return "❄️" }
        if symbol.contains("rain") || symbol.contains("drizzle") || symbol.contains("shower") {
            return symbol.contains("sun") ? "🌦️" : "🌧️"
        }
        if symbol.contains("fog") || symbol.contains("haze") || symbol.contains("smoke") { return "🌫️" }
        if symbol.contains("wind") { return "💨" }
        if symbol.contains("cloud") && symbol.contains("moon") { return "☁️" }
        if symbol.contains("cloud") && symbol.contains("sun") { return "🌤️" }
        if symbol.contains("moon") || symbol.contains("night") { return "🌙" }
        if symbol.contains("sun") || symbol.contains("clear") { return "☀️" }
        return "☁️"
    }

    func artworkScale(for systemSymbol: String) -> Double {
        // This moon artwork fills more of its canvas than the surrounding icons.
        self == .skeuomorphic5 && assetName(for: systemSymbol) == "5-night" ? 0.86 : 1
    }

    func assetName(for systemSymbol: String) -> String {
        let displaySymbol = Self.displaySymbol(for: systemSymbol)
        let lower = displaySymbol.lowercased()
        let prefix: String
        switch self {
        case .skeuomorphic1: prefix = "1"
        case .skeuomorphic2: prefix = "2"
        case .skeuomorphic3: prefix = "3"
        case .skeuomorphic4: prefix = "4"
        case .skeuomorphic5: prefix = "5"
        case .skeuomorphic6: prefix = "6"
        case .simple, .emoji: return displaySymbol
        }

        let isCloudyNight = lower.contains("cloud") && lower.contains("moon")
        let isRain = lower.contains("rain") || lower.contains("drizzle") || lower.contains("shower")

        if lower.contains("sleet") || (lower.contains("rain") && lower.contains("snow")) { return "\(prefix)-rain-snow" }
        if lower.contains("bolt") || lower.contains("thunder") || lower.contains("storm") { return "\(prefix)-thunderstorm" }
        if self == .skeuomorphic4 && lower.contains("flurr") { return "\(prefix)-rain-snow" }
        if lower.contains("snow") || lower.contains("flurr") { return "\(prefix)-snow" }
        if self != .skeuomorphic2 && isCloudyNight { return "\(prefix)-cloud-moon" }
        if self == .skeuomorphic2 && isRain { return "\(prefix)-rain" }
        if isCloudyNight { return "\(prefix)-cloud-moon" }
        if lower.contains("sun") && lower.contains("cloud") { return "\(prefix)-sun-cloud" }
        if lower.contains("moon") || lower.contains("night") { return "\(prefix)-night" }
        if lower.contains("sun") || lower.contains("clear") { return "\(prefix)-sun" }
        if isRain { return "\(prefix)-rain" }
        return "\(prefix)-cloud"
    }
}
