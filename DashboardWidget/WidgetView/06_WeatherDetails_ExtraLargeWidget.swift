import SwiftUI
import WidgetKit

struct DetailedWeatherWidget: Widget {
    private let kind = WeatherWidgetKind.detailed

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
    func detailedWithCalendar<Weather: View>(weather: Weather, size: CGSize) -> some View {
        let language = AppLanguage.calendarWidgetLanguage
        let timeFormat = Date.FormatStyle.dateTime.hour().minute()

        let calendarColumnWidth = size.width * 0.37
        let secondsFontSize: CGFloat = 56
        let secondsBackgroundWidth: CGFloat = 96
        let secondsBackgroundHeight: CGFloat = 68
        var reservedHeight: CGFloat = 220
        if #available(iOS 18.0, *) {
            reservedHeight = 164 + secondsBackgroundHeight
        }
        let clockFontSize = min(100, max(44, (size.height - reservedHeight) / 1.2))

        return HStack(alignment: .center, spacing: 0) {
            VStack(alignment: .center, spacing: 2) {
                VStack(spacing: -2) {
                    if #available(iOS 18.0, *) {
                        Text(.currentDate, format: Date.VerbatimFormatStyle(format: "\(second: .twoDigits)", timeZone: .current, calendar: .current))
                            .font(.system(size: secondsFontSize, weight: .semibold, design: .rounded))
                            .monospacedDigit()
                            .contentTransition(.identity)
                            .opacity(0.5)
                            .multilineTextAlignment(.center)
                            .lineLimit(1)
                            .fixedSize(horizontal: false, vertical: true)
                            .frame(width: secondsBackgroundWidth, height: secondsBackgroundHeight)
                            .background {
                                let tile = RoundedRectangle(cornerRadius: 16)
                                tile.fill(
                                    Color.primary.opacity(0.06)
                                        .shadow(.inner(color: .black.opacity(0.20), radius: 5, x: 0, y: 3))
                                        .shadow(.inner(color: .white.opacity(0.22), radius: 2, x: 0, y: -2))
                                )
                                tile.strokeBorder(.primary.opacity(0.12))
                            }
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
                }

                DateWidgetView(
                    date: entry.date,
                    language: language,
                    dayFontSize: 72,
                    dateDetailFont: .system(size: 20),
                    weekdayFont: .system(size: 22),
                    dayToWeekdaySpacing: 10,
                    weekdayToLunarSpacing: 12
                )
                .environment(\.locale, language.locale)
                .frame(maxWidth: 172)
                .frame(height: 164)
            }
            .frame(maxWidth: 224)
            .padding(.horizontal, 12)
            .frame(width: calendarColumnWidth)
            .frame(maxHeight: .infinity, alignment: .center)

            Divider()
                .padding(.vertical, 16)
                .accessibilityHidden(true)

            weather
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    var detailed: some View {
        VStack(spacing: 4) {
            if let weather = entry.today {
                currentConditions(weather)
                if !entry.hours.isEmpty || !entry.days.isEmpty {
                    Divider()
                }
            }

            if !entry.hours.isEmpty {
                detailedHours
                if !entry.days.isEmpty {
                    Divider()
                }
            }

            if !entry.days.isEmpty {
                dailyForecast()
            }
        }
    }

    private func currentConditions(_ weather: OutdoorWeather) -> some View {
        HStack(spacing: 12) {
            weatherIcon(weather.symbolName, size: 52)
                .accessibilityHidden(true)
            Text(LocalizedStringKey(weather.conditionText))
                .font(.headline)
                .lineLimit(2)
                .frame(maxWidth: .infinity, alignment: .leading)
            temperature(weather.temperature)
                .font(.system(.largeTitle, design: .rounded, weight: .semibold))
                .padding(.horizontal, 10)
                .padding(.vertical, 3)
                .background {
                    Capsule()
                        .fill(
                            LinearGradient(
                                colors: [.primary.opacity(0.14), .primary.opacity(0.06)],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        )
                }
                .overlay {
                    Capsule()
                        .strokeBorder(.primary.opacity(0.12), lineWidth: 1)
                }
            if let day = weather.today {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 0) {
                        Text("High:")
                            .accessibilityHidden(true)
                            .frame(width: 34)
                        highTemperature(day)
                    }
                    HStack(spacing: 0) {
                        Text("Low:")
                            .accessibilityHidden(true)
                            .frame(width: 34)
                        lowTemperature(day)
                    }
                }
                .font(.subheadline)
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private var detailedHours: some View {
        HStack(spacing: 2) {
            ForEach(entry.hours) { hour in
                VStack(spacing: 2) {
                    Text(hour.date, format: .dateTime.hour())
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    weatherIcon(hour.symbolName, size: 32)
                    precipitationChance(hour.precipitationChance)
                    temperature(hour.temperature)
                        .font(.subheadline.weight(.semibold))
                }
                .frame(maxWidth: .infinity)
                .accessibilityElement(children: .combine)
            }
        }
    }

    private func highTemperature(_ day: DailyForecast) -> some View {
        temperature(day.high)
            .fontWeight(.semibold)
            .accessibilityLabel(Text("High \(Int(day.high.rounded())) degrees"))
    }

    private func lowTemperature(_ day: DailyForecast) -> some View {
        temperature(day.low)
            .foregroundStyle(.secondary)
            .accessibilityLabel(Text("Low \(Int(day.low.rounded())) degrees"))
    }
}
