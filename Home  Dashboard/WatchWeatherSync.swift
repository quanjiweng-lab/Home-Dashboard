import Foundation
import OSLog
import WatchConnectivity

@MainActor
final class WatchWeatherSync: NSObject, WCSessionDelegate {
    static let shared = WatchWeatherSync()
    private let logger = Logger(subsystem: "quanjiweng.Home--Dashboard", category: "WatchWeatherSync")

    func activate() {
        guard WCSession.isSupported() else { return }
        let session = WCSession.default
        session.delegate = self
        session.activate()
    }

    func publish() {
        guard WCSession.isSupported() else { return }
        let session = WCSession.default
        guard session.activationState == .activated, session.isPaired, session.isWatchAppInstalled else { return }

        let cache = WeatherWidgetCache.load()
        let conditions = cache.flatMap { cache in
            OutdoorWeather(fromPayloadData: cache.payload).map { weather in
                WatchWeatherSnapshot.Conditions(
                    fetchedAt: weather.fetchedAt,
                    temperature: WeatherWidgetCache.temperatureUnit.label(
                        fromCelsius: weather.temperature, locale: .autoupdatingCurrent
                    ),
                    symbolName: weather.symbolName,
                    attributionURL: cache.attributionURL
                )
            }
        }
        let snapshot = WatchWeatherSnapshot(conditions: conditions,
                                            subscriptionExpiration: WeatherWidgetCache.subscriptionExpiration)
        let key = WatchWeatherSnapshot.storageKey
        guard WatchWeatherSnapshot.decode(session.applicationContext[key] as? Data) != snapshot else { return }
        do {
            try session.updateApplicationContext([key: JSONEncoder().encode(snapshot)])
        } catch {
            logger.error("Could not send watch weather: \(error.localizedDescription)")
        }
    }

    nonisolated func session(_ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState,
                             error: Error?) {
        Task { @MainActor in self.publish() }
    }

    nonisolated func sessionWatchStateDidChange(_ session: WCSession) {
        Task { @MainActor in self.publish() }
    }

    nonisolated func sessionDidBecomeInactive(_ session: WCSession) {}

    nonisolated func sessionDidDeactivate(_ session: WCSession) {
        session.activate()
    }
}
