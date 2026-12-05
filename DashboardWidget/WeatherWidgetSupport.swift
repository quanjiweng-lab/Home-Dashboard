import SwiftUI
import UIKit
import WidgetKit

extension WeatherWidgetKind {
    var families: [WidgetFamily] {
        switch self {
        case .today: return [.systemSmall]
        case .hourly: return [.systemMedium]
        case .daily: return [.systemLarge]
        case .combined, .detailed:
            if #available(iOS 27.0, *) {
                return [.systemExtraLarge, .systemExtraLargePortrait]
            }
            return [.systemExtraLarge]
        }
    }

    var title: LocalizedStringKey {
        switch self {
        case .today: "Today's Weather"
        case .hourly: "Hourly Weather"
        case .daily: "Daily Forecast"
        case .combined: "Weather Overview"
        case .detailed: "Weather Details"
        }
    }

    var summary: LocalizedStringKey {
        switch self {
        case .today: "See current conditions and today's high and low."
        case .hourly: "See the forecast for the next six hours."
        case .daily: "See the forecast for one to seven days."
        case .combined: "See the next six hours and seven days of weather."
        case .detailed: "See current conditions, six hourly forecasts, and seven days of weather."
        }
    }
}

struct ForecastEntry: TimelineEntry {
    let date: Date
    var weather: OutdoorWeather?
    var attributionURL: URL?
    var requiresSubscription = false

    var today: OutdoorWeather? {
        guard let weather,
              Calendar.current.isDate(weather.fetchedAt, inSameDayAs: date),
              date.timeIntervalSince(weather.fetchedAt) < 6 * 3600 else { return nil }
        return weather
    }

    var hours: [HourlyForecast] {
        Array((weather?.hourly ?? []).filter { $0.date > date }.prefix(6))
    }

    var days: [DailyForecast] {
        let calendar = Calendar.current
        let startOfToday = calendar.startOfDay(for: date)
        return Array((weather?.daily ?? []).filter {
            $0.date >= startOfToday && !calendar.isDate($0.date, inSameDayAs: date)
        })
    }

    static func sample(at date: Date) -> Self {
        let calendar = Calendar.current
        let symbols = ["cloud.sun.fill", "sun.max.fill", "cloud.fill", "cloud.rain.fill"]
        let days = (0...7).compactMap { offset -> DailyForecast? in
            guard let day = calendar.date(byAdding: .day, value: offset, to: calendar.startOfDay(for: date)) else {
                return nil
            }
            return DailyForecast(date: day, high: 22 - Double(offset), low: 13 - Double(offset),
                                 symbolName: symbols[offset % symbols.count],
                                 precipitationChance: offset % 4 == 3 ? 70 : 0, severity: .none)
        }
        let hours = (1...6).map { offset in
            HourlyForecast(date: date.addingTimeInterval(Double(offset) * 3600),
                           temperature: 17 + Double(offset), symbolName: symbols[offset % symbols.count],
                           precipitationChance: offset % 4 == 3 ? 60 : 0, severity: .none)
        }
        let weather = OutdoorWeather(
            fetchedAt: date, observationDate: date, temperature: 18, feelsLike: 17,
            humidity: 55, windSpeed: 12, windDirection: 0, symbolName: symbols[0],
            conditionText: "Partly Cloudy", severity: .none, uvIndex: 2, hourly: hours,
            today: days.first, daily: Array(days.dropFirst())
        )
        return Self(date: date, weather: weather)
    }
}

struct ForecastProvider: TimelineProvider {
    let kind: WeatherWidgetKind

    func placeholder(in context: Context) -> ForecastEntry {
        .sample(at: .now)
    }

    func getSnapshot(in context: Context, completion: @escaping (ForecastEntry) -> Void) {
        completion(snapshot(in: context))
    }

    func snapshot(in context: Context) -> ForecastEntry {
        let entry = cachedEntry(at: .now)
        return context.isPreview && entry.weather == nil ? placeholder(in: context) : entry
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<ForecastEntry>) -> Void) {
        completion(timeline())
    }

    func timeline() -> Timeline<ForecastEntry> {
        let now = Date()
        let entry = cachedEntry(at: now)
        let calendar = Calendar.current
        let dayBoundaries = (1...7).compactMap {
            calendar.date(byAdding: .day, value: $0, to: calendar.startOfDay(for: now))
        }
        let hourBoundaries = entry.weather?.hourly.map(\.date) ?? []
        let dates: [Date]
        switch kind {
        case .today:
            let midnight = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: now))
            let expiration = entry.weather?.fetchedAt.addingTimeInterval(6 * 3600)
            dates = [midnight, expiration].compactMap { $0 }.filter { $0 > now }.sorted()
        case .hourly:
            dates = hourBoundaries
        case .daily:
            dates = dayBoundaries
        case .combined, .detailed:
            let expiration = entry.weather.map { $0.fetchedAt.addingTimeInterval(6 * 3600) }
            var clockUpdates: [Date] = []
            if #unavailable(iOS 18.0), let currentMinute = calendar.dateInterval(of: .minute, for: now) {
                // Older systems need timeline entries to advance the clock.
                clockUpdates = (0..<60).map { currentMinute.end.addingTimeInterval(Double($0) * 60) }
            }
            dates = Set(dayBoundaries + hourBoundaries + [expiration].compactMap { $0 } + clockUpdates).sorted()
        }
        let subscriptionExpiration = WeatherWidgetCache.subscriptionExpiration
        let upcoming = Set(dates + [subscriptionExpiration].compactMap { $0 }).filter { $0 > now }.sorted()
        let entries = [entry] + upcoming.map { date in
            guard let subscriptionExpiration, date < subscriptionExpiration else {
                return ForecastEntry(date: date, requiresSubscription: true)
            }
            return ForecastEntry(date: date, weather: entry.weather, attributionURL: entry.attributionURL)
        }
        return Timeline(entries: entries, policy: .after(now.addingTimeInterval(3600)))
    }

    private func cachedEntry(at date: Date) -> ForecastEntry {
        guard let expiration = WeatherWidgetCache.subscriptionExpiration, expiration > date else {
            return ForecastEntry(date: date, requiresSubscription: true)
        }
        guard let cache = WeatherWidgetCache.load() else { return ForecastEntry(date: date) }
        return ForecastEntry(date: date, weather: OutdoorWeather(fromPayloadData: cache.payload),
                             attributionURL: cache.attributionURL)
    }
}

struct ForecastWidgetView: View {
    @Environment(\.locale) var locale
    let kind: WeatherWidgetKind
    let entry: ForecastEntry
    var dayCount = 5
    private let iconStyle = WeatherWidgetCache.iconStyle
    private var usesExtraLargeLayout: Bool { kind == .combined || kind == .detailed }

    var body: some View {
        Group {
            if usesExtraLargeLayout {
                GeometryReader { geometry in
                    if geometry.size.width >= 1.5 * geometry.size.height {
                        if kind == .combined {
                            combinedWithCalendar(weather: forecastContent, size: geometry.size)
                        } else {
                            detailedWithCalendar(weather: forecastContent, size: geometry.size)
                        }
                    } else {
                        forecastContent
                    }
                }
            } else {
                forecastContent
            }
        }
        .containerBackground(.clear, for: .widget)
        .widgetURL(entry.weather == nil ? nil : entry.attributionURL ?? URL(string: "https://weatherkit.apple.com/legal-attribution.html"))
    }

    private var forecastContent: some View {
        VStack(alignment: .leading, spacing: 6) {
            if kind == .today {
                Text(kind.title)
                    .font(.headline)
                    .frame(maxWidth: .infinity, alignment: .center)
                    .accessibilityAddTraits(.isHeader)
            }
            switch kind {
            case .today:
                if let weather = entry.today {
                    today(weather)
                    attribution
                } else {
                    unavailable
                }
            case .hourly:
                if entry.hours.isEmpty {
                    unavailable
                } else {
                    hourly
                    attribution
                }
            case .daily:
                if entry.days.isEmpty {
                    unavailable
                } else {
                    daily
                    attribution
                }
            case .combined:
                if entry.hours.isEmpty && entry.days.isEmpty {
                    unavailable
                } else {
                    combined
                    attribution
                }
            case .detailed:
                if entry.today == nil && entry.hours.isEmpty && entry.days.isEmpty {
                    unavailable
                } else {
                    detailed
                    attribution
                }
            }
        }
        .lineLimit(1)
        .minimumScaleFactor(0.75)
        .frame(maxWidth: usesExtraLargeLayout ? 420 : .infinity)
        .padding(usesExtraLargeLayout ? 16 : 0)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: usesExtraLargeLayout ? .center : .topLeading)
    }

    private var unavailableMessage: LocalizedStringKey {
        entry.weather == nil ? "Open Home Dashboard to load weather." : "Weather unavailable"
    }

    var unavailable: some View {
        VStack(spacing: 6) {
            Image(systemName: entry.requiresSubscription ? "cloud.bolt.rain.fill" : "cloud")
                .font(.title2)
                .foregroundStyle(entry.requiresSubscription ? Color.gray : Color.secondary)
                .accessibilityHidden(true)
            Text(entry.requiresSubscription ? "Weather Subscription" : unavailableMessage)
                .font(.caption)
                .lineLimit(3)
                .multilineTextAlignment(.center)
        }
        .foregroundStyle(.secondary)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    func highLow(_ day: DailyForecast, unit: TemperatureUnit = .celsius, columnWidth: CGFloat? = nil) -> some View {
        let high = unit.value(fromCelsius: day.high)
        let low = unit.value(fromCelsius: day.low)
        return HStack(spacing: 8) {
            temperature(high)
                .fontWeight(.semibold)
                .accessibilityLabel(Text("High \(Int(high.rounded())) degrees"))
                .frame(width: columnWidth, alignment: .trailing)
            temperature(low)
                .foregroundStyle(.secondary)
                .accessibilityLabel(Text("Low \(Int(low.rounded())) degrees"))
                .frame(width: columnWidth, alignment: .trailing)
        }
    }

    func temperature(_ value: Double) -> some View {
        Text("\(Int(value.rounded()))°")
            .monospacedDigit()
    }

    func precipitationChance(_ percent: Int?) -> some View {
        Group {
            if let percent {
                Text(Double(percent) / 100, format: .percent.precision(.fractionLength(0)))
                    .opacity(percent == 0 ? 0 : 1)
                    .accessibilityHidden(percent == 0)
            } else {
                Text(verbatim: "—")
            }
        }
            .font(.caption2.weight(.semibold))
            .monospacedDigit()
            .foregroundStyle(.secondary)
    }

    @ViewBuilder
    func weatherIcon(_ symbol: String, size: CGFloat) -> some View {
        Group {
            if iconStyle == .emoji {
                Text(WeatherIconStyle.emoji(for: symbol))
                    .font(.system(size: size * 0.78))
            } else if iconStyle.isSkeuomorphic,
                      let asset = UIImage(named: iconStyle.assetName(for: symbol)) {
                let image = Image(uiImage: asset).renderingMode(.original)
                if #available(iOS 18.0, *) {
                    image.resizable()
                        .widgetAccentedRenderingMode(.fullColor)
                        .scaledToFit()
                        .scaleEffect(iconStyle.artworkScale(for: symbol))
                } else {
                    image.resizable()
                        .scaledToFit()
                        .scaleEffect(iconStyle.artworkScale(for: symbol))
                }
            } else {
                Image(systemName: WeatherIconStyle.displaySymbol(for: symbol))
                    .font(.system(size: size * 0.85))
            }
        }
        .frame(width: size, height: size)
    }

    private var attribution: some View {
        Label {
            Text(verbatim: "Weather")
        } icon: {
            Image(systemName: "apple.logo")
        }
        .font(.caption2)
        .foregroundStyle(.secondary)
        .accessibilityLabel(Text(verbatim: "Apple Weather"))
    }
}
