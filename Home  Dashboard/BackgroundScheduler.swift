//
//  BackgroundScheduler.swift
//  Home Dashboard
//
//  Created by Jiweng Quan on 10/31/26.
//

import Foundation
import BackgroundTasks
import UIKit
import WeatherKit

enum BackgroundScheduler {
    static let taskIdentifier = "com.quanjiweng1.HomeDashboard.weatherRefresh"
    static let weatherCache = WeatherCacheCoordinator()

    /// Register background task at AppDelegate or App entry point
    static func registerBackgroundTasks() {
        BGTaskScheduler.shared.register(forTaskWithIdentifier: taskIdentifier, using: nil) { task in
            handleAppRefresh(task: task as! BGAppRefreshTask)
        }
    }

    /// Schedule the next background refresh
    static func scheduleAppRefresh() {
        let request = BGAppRefreshTaskRequest(identifier: taskIdentifier)
        // Recommended to trigger a few minutes past the hour
        request.earliestBeginDate = Date(timeIntervalSinceNow: 15 * 60) // Try after 15 minutes
        do {
            try BGTaskScheduler.shared.submit(request)
            print("✅ Background weather sync task scheduled successfully")
        } catch {
            print("❌ Failed to schedule background weather sync task: \(error)")
        }
    }

    private static func handleAppRefresh(task: BGAppRefreshTask) {
        // Schedule the next run
        scheduleAppRefresh()

        Task {
            let expiration = await WeatherSubscription.currentExpiration()
            WeatherWidgetCache.updateSubscriptionExpiration(expiration)
            guard expiration != nil else {
                task.setTaskCompleted(success: true)
                return
            }
            if await weatherCache.lastSnapshot()?.weather.isCurrentHour() == true {
                task.setTaskCompleted(success: true)
                return
            }
            guard let coordinates = await weatherCache.lastCoordinates() else {
                task.setTaskCompleted(success: true)
                return
            }
            let result = await WeatherSyncManager.shared.syncWeather(
                latitude: coordinates.latitude, longitude: coordinates.longitude
            )
            if let result {
                let attributionURL = try? await WeatherService.shared.attribution.legalPageURL
                await weatherCache.save(result.weather, at: WeatherLocationKey(
                    latitude: coordinates.latitude, longitude: coordinates.longitude
                ), attributionURL: attributionURL)
                await result.cloudWrite?.value
            }
            task.setTaskCompleted(success: result != nil)
        }
    }
}

/// Serializes the app's shared cache file access away from the main actor.
actor WeatherCacheCoordinator {
    private let locationKey = "weather.backgroundLocation"

    func lastCoordinates() -> (latitude: Double, longitude: Double)? {
        guard let coordinates = UserDefaults.standard.array(forKey: locationKey) as? [Double],
              coordinates.count == 2 else { return nil }
        return (coordinates[0], coordinates[1])
    }

    func lastSnapshot() -> (location: WeatherLocationKey, weather: OutdoorWeather)? {
        guard let location = lastLocationKey(), let cache = WeatherWidgetCache.load(),
              (cache.location ?? location) == location,
              let weather = OutdoorWeather(fromPayloadData: cache.payload) else { return nil }
        return (location, weather)
    }

    func selectLocation(latitude: Double, longitude: Double) -> OutdoorWeather? {
        let location = WeatherLocationKey(latitude: latitude, longitude: longitude)
        let previousLocation = lastLocationKey()
        let cache = WeatherWidgetCache.load()
        let cacheMatches = (cache?.location ?? previousLocation) == location
        if !cacheMatches {
            WeatherWidgetCache.clear()
        }
        if previousLocation != location {
            UserDefaults.standard.set([latitude, longitude], forKey: locationKey)
        }
        guard cacheMatches, let cache else { return nil }
        return OutdoorWeather(fromPayloadData: cache.payload)
    }

    func save(_ weather: OutdoorWeather, at location: WeatherLocationKey, attributionURL: URL?) {
        guard location == lastLocationKey() else { return }
        WeatherWidgetCache.save(weather, location: location, attributionURL: attributionURL)
    }

    private func lastLocationKey() -> WeatherLocationKey? {
        guard let coordinates = lastCoordinates() else { return nil }
        return WeatherLocationKey(latitude: coordinates.latitude, longitude: coordinates.longitude)
    }
}
