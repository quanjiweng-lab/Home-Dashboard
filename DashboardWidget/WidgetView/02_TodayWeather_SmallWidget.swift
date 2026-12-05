import SwiftUI
import WidgetKit

struct SmallWeatherWidget: Widget {
    private let kind = WeatherWidgetKind.today

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind.rawValue, provider: ForecastProvider(kind: kind)) { entry in
            ForecastWidgetView(kind: kind, entry: entry)
        }
        .configurationDisplayName(kind.title)
        .description(kind.summary)
        .supportedFamilies(kind.families)
        .containerBackgroundRemovable(true)
    }
}

extension ForecastWidgetView {
    func today(_ weather: OutdoorWeather) -> some View {
        let unit = WeatherWidgetCache.temperatureUnit
        return HStack(spacing: 6) {
            weatherIcon(weather.symbolName, size: 54)
                .accessibilityHidden(true)
            VStack(alignment: .center, spacing: 3) {
                Text(verbatim: unit.label(fromCelsius: weather.temperature, locale: locale))
                    .monospacedDigit()
                    .font(.system(.title, design: .rounded, weight: .bold))
                Text(LocalizedStringKey(weather.conditionText))
                    .font(.caption.weight(.semibold))
                    .lineLimit(2)
                if let forecast = weather.today {
                    highLow(forecast, unit: unit)
                        .font(.caption)
                }
            }
            .frame(maxWidth: .infinity, alignment: .center)
        }
        .frame(maxHeight: .infinity)
    }
}
