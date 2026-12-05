import CloudKit
import Foundation
import UIKit

@MainActor
final class WeatherSyncManager {
    static let shared = WeatherSyncManager()

    struct Result {
        let weather: OutdoorWeather
        let source: String
        var cloudWrite: Task<Void, Never>? = nil
    }

    private let privateDB = CKContainer(identifier: "iCloud.com.quanjiweng1.HomeDashboard").privateCloudDatabase
    private let deviceID = UIDevice.current.identifierForVendor?.uuidString ?? UUID().uuidString
    private var inFlight: [String: Task<Result?, Never>] = [:]

    private init() {}

    private static func hourKey(at date: Date) -> String {
        String(Int(floor(date.timeIntervalSince1970 / 3600)))
    }

    func syncWeather(latitude: Double, longitude: Double) async -> Result? {
        // Match the location provider's approximate accuracy and reuse the record each hour.
        let location = WeatherLocationKey(latitude: latitude, longitude: longitude)
        let recordID = CKRecord.ID(recordName: "WeatherCache-v2-\(location.latitude)-\(location.longitude)")
        let hour = Self.hourKey(at: Date())
        let requestKey = "\(recordID.recordName)/\(hour)"
        if let task = inFlight[requestKey] {
            return await task.value
        }
        let task = Task {
            await loadWeather(recordID: recordID, hour: hour, latitude: latitude, longitude: longitude)
        }
        inFlight[requestKey] = task
        defer { inFlight[requestKey] = nil }
        return await task.value
    }

    private func loadWeather(recordID: CKRecord.ID, hour: String, latitude: Double, longitude: Double) async -> Result? {
        do {
            let record: CKRecord
            do {
                record = try await privateDB.record(for: recordID)
            } catch let error as CKError where error.code == .unknownItem {
                record = CKRecord(recordType: "WeatherCache", recordID: recordID)
            }

            if let weather = cachedWeather(in: record, hour: hour) {
                return Result(weather: weather, source: "CloudKit Cache (Shared)")
            }

            let lockTime = record["lockTimestamp"] as? Date ?? .distantPast
            let locked = (record["targetHour"] as? String) == hour
                && (record["lockStatus"] as? NSNumber)?.intValue == 1
                && Date().timeIntervalSince(lockTime) < 180
            if !locked {
                record["targetHour"] = hour as NSString
                record["weatherPayload"] = nil
                record["lockStatus"] = 1 as NSNumber
                record["lockHolder"] = deviceID as NSString
                record["lockTimestamp"] = Date() as NSDate

                let savedRecord: CKRecord?
                do {
                    savedRecord = try await privateDB.save(record)
                } catch let error as CKError where error.code == .serverRecordChanged {
                    savedRecord = nil
                }
                if let savedRecord {
                    let weather: OutdoorWeather
                    do {
                        weather = try await WeatherFetcher.fetch(latitude: latitude, longitude: longitude)
                    } catch {
                        await releaseLock(savedRecord, weather: nil)
                        throw error
                    }
                    let cloudWrite = Task { await releaseLock(savedRecord, weather: weather) }
                    return Result(weather: weather, source: "WeatherKit", cloudWrite: cloudWrite)
                }
            }

            try await Task.sleep(for: .seconds(1.5))
            let updatedRecord = try await privateDB.record(for: recordID)
            if let weather = cachedWeather(in: updatedRecord, hour: hour) {
                return Result(weather: weather, source: "CloudKit Cache (Shared)")
            }
        } catch {
            print("Weather sync failed: \(error)")
        }

        do {
            let weather = try await WeatherFetcher.fetch(latitude: latitude, longitude: longitude)
            return Result(weather: weather, source: "Local Fallback API")
        } catch {
            print("WeatherKit fetch failed: \(error)")
            return nil
        }
    }

    private func cachedWeather(in record: CKRecord, hour: String) -> OutdoorWeather? {
        guard (record["targetHour"] as? String) == hour,
              let data = record["weatherPayload"] as? Data,
              let weather = OutdoorWeather(fromPayloadData: data),
              weather.observationDate != nil,
              Self.hourKey(at: weather.fetchedAt) == hour,
              Self.hourKey(at: Date()) == hour else { return nil }
        return weather
    }

    private func releaseLock(_ record: CKRecord, weather: OutdoorWeather?) async {
        record["weatherPayload"] = weather.flatMap { try? $0.toPayloadData() } as NSData?
        record["lockStatus"] = 0 as NSNumber
        record["lockHolder"] = "" as NSString
        _ = try? await privateDB.save(record)
    }
}
