import CloudKit
import SwiftUI
import UIKit
import UserNotifications

@main
struct DashboardApp: App {
    @UIApplicationDelegateAdaptor(CalendarPushDelegate.self) private var pushDelegate
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage("appLanguage") private var appLanguage: String = "system"

    init() {
        // Lets alarm / timer notifications show while the app is in the foreground.
        UNUserNotificationCenter.current().delegate = NotificationDelegate.shared
        UIDevice.current.isBatteryMonitoringEnabled = true
        WatchWeatherSync.shared.activate()
        if let rawValue = UserDefaults.standard.string(forKey: WeatherWidgetCache.iconStyleKey) {
            WeatherWidgetCache.updateIconStyle(WeatherIconStyle.resolve(rawValue))
        }
    }

    private var currentLocale: Locale {
        AppLanguage(rawValue: appLanguage)?.locale ?? Locale.autoupdatingCurrent
    }

    var body: some Scene {
        WindowGroup {
            DashboardView()
                .environment(\.locale, currentLocale)
                .task(id: scenePhase) {
                    guard scenePhase == .active else { return }
                    while !Task.isCancelled {
                        CalendarReminderStore.shared.sync()
                        do {
                            try await Task.sleep(for: .seconds(10))
                        } catch {
                            return
                        }
                    }
                }
                .onChange(of: scenePhase, initial: true) { _, phase in
                    if phase == .active {
                        ReminderConflicts.refresh()
                        WatchWeatherSync.shared.publish()
                    }
                }
                .onReceive(NotificationCenter.default.publisher(for: UIApplication.significantTimeChangeNotification)) { _ in
                    if scenePhase == .active { ReminderConflicts.refresh() }
                }
                .onChange(of: appLanguage, initial: true) { _, code in
                    AppLanguage.updateCalendarWidgetLanguage(code)
                }
        }
    }
}

@MainActor
final class CalendarPushDelegate: NSObject, UIApplicationDelegate {
    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil
    ) -> Bool {
        application.registerForRemoteNotifications()
        return true
    }

    func application(
        _ application: UIApplication,
        didReceiveRemoteNotification userInfo: [AnyHashable: Any]
    ) async -> UIBackgroundFetchResult {
        guard let notification = CKNotification(fromRemoteNotificationDictionary: userInfo),
              notification.subscriptionID == CalendarReminderStore.subscriptionID else { return .noData }
        let store = CalendarReminderStore.shared
        let previous = store.items
        guard await store.sync(afterPush: true).value else { return .failed }
        return store.items == previous ? .noData : .newData
    }
}
