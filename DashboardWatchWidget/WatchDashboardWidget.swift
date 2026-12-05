import SwiftUI
import WidgetKit

private struct DashboardEntry: TimelineEntry {
    let date: Date
    var weather: WatchWeatherSnapshot.Conditions?
}

private struct DashboardProvider: TimelineProvider {
    func placeholder(in context: Context) -> DashboardEntry {
        let date = Date.now
        return DashboardEntry(date: date, weather: .init(
            fetchedAt: date, temperature: "18°C", symbolName: "cloud.sun.fill", attributionURL: nil
        ))
    }

    func getSnapshot(in context: Context, completion: @escaping (DashboardEntry) -> Void) {
        if context.isPreview {
            completion(placeholder(in: context))
        } else {
            let date = Date.now
            completion(DashboardEntry(date: date, weather: snapshot()?.validConditions(at: date)))
        }
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<DashboardEntry>) -> Void) {
        let now = Date.now
        let snapshot = snapshot()
        let calendar = Calendar.current
        let upcomingDays = (1...7).compactMap {
            calendar.date(byAdding: .day, value: $0, to: calendar.startOfDay(for: now))
        }
        let expiryDates = [
            snapshot?.subscriptionExpiration,
            snapshot?.conditions?.expiresAt
        ].compactMap { $0 }
        let horizon = upcomingDays.last ?? now
        let dates = Set(upcomingDays + expiryDates).filter { $0 > now && $0 <= horizon }.sorted()
        let entries = ([now] + dates).map { date in
            DashboardEntry(date: date, weather: snapshot?.validConditions(at: date))
        }
        completion(Timeline(entries: entries, policy: .atEnd))
    }

    private func snapshot() -> WatchWeatherSnapshot? {
        let defaults = UserDefaults(suiteName: WatchWeatherSnapshot.appGroup)
        return WatchWeatherSnapshot.decode(defaults?.data(forKey: WatchWeatherSnapshot.storageKey))
    }
}

private struct DashboardWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: DashboardEntry

    var body: some View {
        Group {
            switch family {
            case .accessoryCircular:
                ZStack {
                    AccessoryWidgetBackground()
                    VStack(spacing: 1) {
                        Image(systemName: entry.weather?.symbolName ?? "calendar")
                            .widgetAccentable()
                        if let weather = entry.weather {
                            Text(weather.temperature)
                        } else {
                            Text(entry.date, format: .dateTime.day())
                        }
                    }
                    .font(.caption2.weight(.semibold))
                    .padding(3)
                }
            case .accessoryInline:
                if let weather = entry.weather {
                    Label {
                        Text(weather.temperature)
                    } icon: {
                        Image(systemName: weather.symbolName)
                    }
                } else {
                    Label {
                        Text(entry.date, format: .dateTime.month(.abbreviated).day())
                    } icon: {
                        Image(systemName: "calendar")
                    }
                }
            default:
                VStack(alignment: .leading, spacing: 3) {
                    Text(entry.date, format: .dateTime.weekday(.abbreviated).month(.abbreviated).day())
                        .font(.headline)
                        .widgetAccentable()
                    if let weather = entry.weather {
                        Label(weather.temperature, systemImage: weather.symbolName)
                            .font(.subheadline)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .lineLimit(1)
        .minimumScaleFactor(0.7)
        .containerBackground(for: .widget) {}
    }
}

@main
struct WatchDashboardWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: WatchWeatherSnapshot.widgetKind, provider: DashboardProvider()) { entry in
            DashboardWidgetView(entry: entry)
        }
        .configurationDisplayName("Sky&Time")
        .description("See the date and weather on your Apple Watch.")
        .supportedFamilies([.accessoryRectangular, .accessoryCircular, .accessoryInline])
    }
}
