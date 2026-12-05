import SwiftUI
import WidgetKit

struct MediumWeatherWidget: Widget {
    private let kind = WeatherWidgetKind.hourly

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
    func hourlyForecast(iconSize: CGFloat, showsPrecipitation: Bool = false) -> some View {
        HStack(spacing: 2) {
            ForEach(entry.hours) { hour in
                VStack(spacing: 2) {
                    Text(hour.date, format: .dateTime.hour())
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    weatherIcon(hour.symbolName, size: iconSize)
                    if showsPrecipitation {
                        precipitationChance(hour.precipitationChance)
                    }
                    temperature(hour.temperature)
                        .font(.subheadline.weight(.semibold))
                }
                .frame(maxWidth: .infinity)
                .accessibilityElement(children: .combine)
            }
        }
        .frame(maxHeight: .infinity)
    }

    var hourly: some View {
        hourlyForecast(iconSize: 38, showsPrecipitation: true)
    }
}
