import SwiftUI

// MARK: - Next days

struct DailyCard: View {
    @Environment(\.theme) private var theme
    @Environment(\.locale) private var locale
    @State private var selectedDay: DailyForecast?
    let days: [DailyForecast]
    let isWide: Bool
    let temperatureUnit: TemperatureUnit

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("NEXT DAYS")
               .font(.caption.weight(.bold))
               .tracking(1)
               .foregroundStyle(theme.secondary)
               .padding(.horizontal, 20)
            if days.isEmpty {
                Text("--")
                    .foregroundStyle(theme.dim)
                    .frame(height: 60)
            } else if isWide {
                HStack(spacing: 10) {
                    ForEach(days) { day in forecastButton(day) }
                }
            } else {
                VStack(spacing: 10) {
                    ForEach(days) { day in forecastButton(day) }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card(.panel, radius: 32, padding: 10)
        .sheet(item: $selectedDay) { day in
            forecastDetails(day)
        }
    }

    private func forecastButton(_ day: DailyForecast) -> some View {
        Button {
            selectedDay = day
        } label: {
            Group {
                if isWide {
                    column(day)
                } else {
                    row(day)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .overlay {
            if day.severity != .none {
                RoundedRectangle(cornerRadius: isWide ? 24 : 20)
                    .strokeBorder(day.severity == .danger ? Color.red : Color.yellow, lineWidth: 2)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
        }
    }

    private func forecastDetails(_ day: DailyForecast) -> some View {
        NavigationStack {
            List {
                AdaptiveWeatherView(
                    symbolName: day.symbolName,
                    theme: theme,
                    height: 56,
                    severity: day.severity,
                    symbolPointSize: day.severity == .none ? 44 : 50
                )
                .frame(maxWidth: .infinity)
                LabeledContent("Weather Condition") {
                    if let condition = day.displayConditionText {
                        Text(LocalizedStringKey(condition))
                    } else {
                        Text("—")
                    }
                }
                if day.severity != .none {
                    LabeledContent("Forecast Severity") {
                        Text(LocalizedStringKey(day.severity == .danger ? "Danger" : "Warning"))
                    }
                }
                LabeledContent("Precipitation Chance") {
                    Text((Double(day.precipitationChance) / 100).formatted(.percent.locale(locale)))
                }
                LabeledContent("Precipitation Amount") {
                    if let amount = day.precipitationMillimeters {
                        Text("\(amount.formatted(.number.precision(.fractionLength(0...2)).locale(locale))) mm")
                    } else {
                        Text("—")
                    }
                }
                LabeledContent("High Temperature") {
                    Text("\(Int(temperatureUnit.value(fromCelsius: day.high).rounded()))°")
                }
                LabeledContent("Low Temperature") {
                    Text("\(Int(temperatureUnit.value(fromCelsius: day.low).rounded()))°")
                }
            }
            .navigationTitle(day.date.formatted(.dateTime.weekday(.wide).month().day().locale(locale)))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { selectedDay = nil }
                }
            }
        }
    }

    private func title(_ date: Date) -> String {
        Calendar.current.isDateInTomorrow(date) ? "Tomorrow" : Fmt.weekdayShort.string(from: date)
    }

    private func rain(_ day: DailyForecast) -> String? {
        day.precipitationChance >= 10 ? "\(day.precipitationChance)%" : nil
    }

    // iPad / landscape: one tile per day
    private func column(_ day: DailyForecast) -> some View {
        VStack(spacing: 8) {
            Text(LocalizedStringKey(title(day.date)))
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(theme.secondary)
            AdaptiveWeatherView(
                symbolName: day.symbolName,
                theme: theme,
                height: 34,
                severity: day.severity,
                symbolPointSize: day.severity == .none ? 30 : 38
            )
            .frame(height: 55)
            Text(rain(day) ?? " ")
                .font(.caption.weight(.semibold))
                .foregroundStyle(theme.secondary)
            Text("\(Int(temperatureUnit.value(fromCelsius: day.high).rounded()))°")
                .font(.title3.weight(.heavy))
                .monospacedDigit()
            Text("\(Int(temperatureUnit.value(fromCelsius: day.low).rounded()))°")
                .font(.subheadline.weight(.semibold))
                .monospacedDigit()
                .foregroundStyle(theme.dim)
        }
        .lineLimit(1)
        .minimumScaleFactor(0.7)
        .frame(maxWidth: .infinity)
        .padding(.vertical, 10)
        .surface(.tile, radius: 24)
    }

    // iPhone: one row per day
    private func row(_ day: DailyForecast) -> some View {
        HStack(spacing: 10) {
            Text(LocalizedStringKey(title(day.date)))
                .font(.body.weight(.semibold))
                .frame(minWidth: 0, idealWidth: 92, maxWidth: 92, alignment: .leading)
            AdaptiveWeatherView(
                symbolName: day.symbolName,
                theme: theme,
                height: 32,
                severity: day.severity,
                symbolPointSize: day.severity == .none ? 32 : 36,
                assetScale: 1.2
            )
            .frame(width: 32, height: 32)
            Text(rain(day) ?? " ")
                .font(.caption.weight(.semibold))
                .foregroundStyle(theme.secondary)
                .frame(width: 38, alignment: .trailing)
            //Spacer(minLength: 0)
            Text("\(Int(temperatureUnit.value(fromCelsius: day.low).rounded()))°")
                .font(.body.weight(.semibold))
                .monospacedDigit()
                .foregroundStyle(theme.dim)
                .frame(width: 38, alignment: .trailing)
            Text("\(Int(temperatureUnit.value(fromCelsius: day.high).rounded()))°")
                .font(.body.weight(.heavy))
                .monospacedDigit()
                .frame(width: 38, alignment: .trailing)
        }
        .lineLimit(1)
        .minimumScaleFactor(0.7)
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .surface(.tile, radius: 20)
    }
}
