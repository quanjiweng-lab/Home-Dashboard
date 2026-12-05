import SwiftUI
import WatchConnectivity
import WatchKit
import WidgetKit

@main
struct WatchDashboardApp: App {
    @WKApplicationDelegateAdaptor private var connectivity: WatchWeatherReceiver

    var body: some Scene {
        WindowGroup {
            NavigationStack {
                WatchDashboardView()
            }
        }
    }
}

private struct WatchDashboardView: View {
    @AppStorage(WatchWeatherSnapshot.storageKey, store: UserDefaults(suiteName: WatchWeatherSnapshot.appGroup))
    private var weatherData = Data()

    var body: some View {
        TimelineView(.everyMinute) { context in
            ScrollView {
                VStack(alignment: .leading, spacing: 8) {
                    Text(context.date, format: .dateTime.weekday(.wide).month(.abbreviated).day())
                        .font(.headline)
                    if let weather = WatchWeatherSnapshot.decode(weatherData)?.validConditions(at: context.date) {
                        Label(weather.temperature, systemImage: weather.symbolName)
                            .font(.title2)
                        Link("Weather Data", destination: weather.attributionURL ?? WatchWeatherSnapshot.defaultAttributionURL)
                            .font(.footnote)
                    } else {
                        Text("Open Sky&Time on your iPhone to update weather.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .navigationTitle("Sky&Time")
        }
    }
}

@MainActor
final class WatchWeatherReceiver: NSObject, WKApplicationDelegate, WCSessionDelegate {
    private var tasks: [WKWatchConnectivityRefreshBackgroundTask] = []
    private var pendingObservation: NSKeyValueObservation?
    private let defaults = UserDefaults(suiteName: WatchWeatherSnapshot.appGroup)

    func applicationDidFinishLaunching() {
        let session = WCSession.default
        session.delegate = self
        pendingObservation = session.observe(\.hasContentPending) { [weak self] _, _ in
            Task { @MainActor in self?.completeBackgroundTasks() }
        }
        session.activate()
    }

    func handle(_ backgroundTasks: Set<WKRefreshBackgroundTask>) {
        for task in backgroundTasks {
            if let connectivityTask = task as? WKWatchConnectivityRefreshBackgroundTask {
                tasks.append(connectivityTask)
            } else {
                task.setTaskCompletedWithSnapshot(false)
            }
        }
        completeBackgroundTasks()
    }

    nonisolated func session(_ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState,
                             error: Error?) {
        Task { @MainActor in self.completeBackgroundTasks() }
    }

    nonisolated func session(_ session: WCSession, didReceiveApplicationContext applicationContext: [String: Any]) {
        Task { @MainActor in self.completeBackgroundTasks() }
    }

    private func completeBackgroundTasks() {
        let session = WCSession.default
        if session.activationState == .activated {
            let key = WatchWeatherSnapshot.storageKey
            if let data = session.receivedApplicationContext[key] as? Data,
               let snapshot = WatchWeatherSnapshot.decode(data),
               let defaults, snapshot != WatchWeatherSnapshot.decode(defaults.data(forKey: key)) {
                defaults.set(data, forKey: key)
                WidgetCenter.shared.reloadTimelines(ofKind: WatchWeatherSnapshot.widgetKind)
            }
            guard !session.hasContentPending else { return }
        }

        for task in tasks {
            task.setTaskCompletedWithSnapshot(false)
        }
        tasks.removeAll()
    }
}
