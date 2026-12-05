import SwiftUI
import WidgetKit

struct ExtraLargeWeatherWidget: Widget {
    private let kind = WeatherWidgetKind.combined

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind.rawValue, provider: ForecastProvider(kind: kind)) { entry in
            ForecastWidgetView(kind: kind, entry: entry, dayCount: 7)
        }
        .configurationDisplayName(kind.title)
        .description(kind.summary)
        .supportedFamilies(kind.families)
        .contentMarginsDisabled()
        .containerBackgroundRemovable(true)
    }
}

extension ForecastWidgetView {
    func combinedWithCalendar<Weather: View>(weather: Weather, size: CGSize) -> some View {
        let language = AppLanguage.calendarWidgetLanguage
        let unit = WeatherWidgetCache.temperatureUnit
        let timeFormat = Date.FormatStyle.dateTime.hour().minute()

        let calendarColumnWidth = size.width * 0.37
        let verticalInset: CGFloat = 16
        let clockFontSize = min(100, size.height * 0.26)
        let weatherIconSize = min(168, max(44, size.height - 2 * verticalInset - clockFontSize * 1.2 - 122), max(44, calendarColumnWidth - 84))
        var lunarCalendar = Calendar(identifier: .chinese)
        lunarCalendar.timeZone = .current
        let lunarDate = LunarDateFormatter.label(for: entry.date, calendar: lunarCalendar, includesMonth: true)

        return HStack(alignment: .center, spacing: 0) {
            VStack(alignment: .center, spacing: 8) {
                if let currentWeather = entry.today {
                    VStack(spacing: 4) {
                        HStack(alignment: .firstTextBaseline, spacing: 10) {
                            Text(LocalizedStringKey(currentWeather.conditionText))
                                .font(.headline)
                                .lineLimit(1)
                                .minimumScaleFactor(0.75)
                            Text(verbatim: unit.label(fromCelsius: currentWeather.temperature, locale: locale))
                                .monospacedDigit()
                                .fixedSize(horizontal: true, vertical: false)
                                .font(.title2.weight(.semibold))
                        }
                        .opacity(0.5)

                        weatherIcon(currentWeather.symbolName, size: weatherIconSize)
                            .offset(y: 6)
                            .accessibilityHidden(true)
                    }
                    .accessibilityElement(children: .combine)
                }
                Group {
                    if #available(iOS 18.0, *) {
                        Text(.currentDate, format: timeFormat)
                    } else {
                        Text(entry.date, format: timeFormat)
                    }
                }
                .font(.system(size: clockFontSize, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .multilineTextAlignment(.center)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .frame(maxWidth: .infinity, alignment: .center)

                VStack(spacing: 4) {
                
                    Text(entry.date, format: .dateTime.weekday(.wide))
                        .font(.system(size: 22, weight: .semibold))
                    Text(verbatim: lunarDate)
                        .font(.system(size: 20))
                        .foregroundStyle(.secondary)
                        .opacity(language.showsLunarDates ? 1 : 0)
                        .accessibilityHidden(!language.showsLunarDates)
                    Text(entry.date, format: Date.FormatStyle(calendar: Calendar(identifier: .gregorian)).year().month().day())
                        .font(.system(size: 20, weight: .semibold))
                    
                }
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .multilineTextAlignment(.center)
                .environment(\.locale, language.locale)
            }
            .frame(maxWidth: 224)
            .padding(.horizontal, 12)
            .frame(width: calendarColumnWidth)
            .padding(.vertical, verticalInset)
            .frame(maxHeight: .infinity, alignment: .center)

            Divider()
                .padding(.vertical, verticalInset)
                .accessibilityHidden(true)

            weather
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    var combined: some View {
        VStack(alignment: .leading, spacing: 4) {
            hourlySection
                .fixedSize(horizontal: false, vertical: true)
            Divider()
            dailySection
        }
    }

    private var hourlySection: some View {
        Group {
            if entry.hours.isEmpty {
                Text("Weather unavailable")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                hourlyForecast(iconSize: 38, showsPrecipitation: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var dailySection: some View {
        Group {
            if entry.days.isEmpty {
                unavailable
            } else {
                dailyForecast()
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}
