import Foundation

nonisolated struct WatchWeatherSnapshot: Codable, Equatable, Sendable {
    static let storageKey = "watchWeatherSnapshot"
    static let appGroup = "group.quanjiweng.HomeDashboard"
    static let widgetKind = "DashboardWatchSummary"
    static let defaultAttributionURL = URL(string: "https://weatherkit.apple.com/legal-attribution.html")!

    let conditions: Conditions?
    let subscriptionExpiration: Date?

    struct Conditions: Codable, Equatable, Sendable {
        let fetchedAt: Date
        let temperature: String
        let symbolName: String
        let attributionURL: URL?

        var expiresAt: Date { fetchedAt.addingTimeInterval(6 * 3600) }
    }

    static func decode(_ data: Data?) -> Self? {
        guard let data else { return nil }
        return try? JSONDecoder().decode(Self.self, from: data)
    }

    func validConditions(at date: Date) -> Conditions? {
        guard let conditions, let subscriptionExpiration,
              date < subscriptionExpiration, date < conditions.expiresAt,
              Calendar.current.isDate(conditions.fetchedAt, inSameDayAs: date) else { return nil }
        return conditions
    }
}
