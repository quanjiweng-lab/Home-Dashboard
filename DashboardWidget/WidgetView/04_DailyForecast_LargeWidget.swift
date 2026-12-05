import SwiftUI
import WidgetKit

struct LargeWeatherWidget: Widget {
    private let kind = WeatherWidgetKind.daily

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind.rawValue, provider: ForecastProvider(kind: kind)) { entry in
            ForecastWidgetView(kind: kind, entry: entry, dayCount: 7)
        }
        .configurationDisplayName(kind.title)
        .description(kind.summary)
        .supportedFamilies(kind.families)
        .containerBackgroundRemovable(true)
    }
}

extension ForecastWidgetView {
    var daily: some View {
        dailyForecast()
    }

    func dailyForecast() -> some View {
        let days = entry.days.prefix(dayCount)
        let calendar = Calendar.current
        let tomorrow = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: entry.date))
        return GeometryReader { geometry in
            let height = geometry.size.height / CGFloat(max(days.count, 1))
            let spacing: CGFloat = 10
            let chanceWidth: CGFloat = 36
            let temperatureWidth: CGFloat = kind == .daily ? 42 : 38
            let isExtraLargeForecast = kind == .combined || kind == .detailed
            let availableWidth = max(0, geometry.size.width - chanceWidth - 2 * temperatureWidth - 8 - 3 * spacing)
            let weekdayWidth = min(isExtraLargeForecast ? 100 : 108, availableWidth * 0.72)
            let iconSize = min(kind == .detailed ? 28 : 56, max(0, height - 2), availableWidth - weekdayWidth)
            VStack(spacing: 2) {
                ForEach(days) { day in
                    HStack(spacing: spacing) {
                        Group {
                            if kind == .daily, let tomorrow, calendar.isDate(day.date, inSameDayAs: tomorrow) {
                                Text("Tomorrow")
                            } else if isExtraLargeForecast {
                                Text(verbatim: day.date.formatted(.dateTime.weekday(.wide).locale(Locale(identifier: "en"))))
                            } else {
                                Text(day.date, format: .dateTime.weekday(.wide))
                            }
                        }
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                        .frame(width: weekdayWidth, alignment: .leading)
                        HStack(spacing: spacing) {
                            weatherIcon(day.symbolName, size: iconSize)
                                .scaleEffect(isExtraLargeForecast ? 1 : 0.9)
                                .frame(maxWidth: .infinity)
                            precipitationChance(day.precipitationChance)
                                .frame(width: chanceWidth, alignment: .leading)
                        }
                        .frame(maxWidth: .infinity)
                        highLow(day, columnWidth: temperatureWidth)
                    }
                    .font(kind == .detailed ? .subheadline : .body)
                    .frame(maxWidth: .infinity)
                    .frame(height: height)
                    .overlay(alignment: .bottom) {
                        if kind == .daily, day.id != days.last?.id {
                            Divider()
                        }
                    }
                    .accessibilityElement(children: .combine)
                }
                .padding(.horizontal, 10)
            }
        }
    }
}
