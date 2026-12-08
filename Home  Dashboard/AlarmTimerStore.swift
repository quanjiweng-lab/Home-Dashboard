import Foundation
import Combine
import SwiftUI

@preconcurrency import UserNotifications

enum DashboardAlertSound {
    static let digitalRingtone = "digital clock digital alarm buzzer.wav"
}

struct DashboardAlarm: Identifiable, Codable, Equatable {
    var id: UUID = UUID()
    var hour: Int
    var minute: Int
    var weekdays: Set<Int> = []
    var enabled: Bool = true
    var name = ""
    var soundName: String
    var announcement: String?
    var usesDefaultAnnouncement: Bool?
    var announcementEnabled: Bool?
    var scheduledDate: Date?

    var isAnnouncementEnabled: Bool { announcementEnabled ?? (announcement != nil) }

    private enum CodingKeys: String, CodingKey {
        case id, hour, minute, weekdays, enabled, name, soundName, announcement, usesDefaultAnnouncement, announcementEnabled, scheduledDate
    }

    init(id: UUID = UUID(), hour: Int, minute: Int, weekdays: Set<Int> = [], enabled: Bool = true, soundName: String = DashboardAlertSound.digitalRingtone) {
        self.id = id
        self.hour = hour
        self.minute = minute
        self.weekdays = weekdays
        self.enabled = enabled
        self.soundName = soundName
    }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        id = try values.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        hour = try values.decode(Int.self, forKey: .hour)
        minute = try values.decode(Int.self, forKey: .minute)
        weekdays = try values.decodeIfPresent(Set<Int>.self, forKey: .weekdays) ?? []
        enabled = try values.decodeIfPresent(Bool.self, forKey: .enabled) ?? true
        name = try values.decodeIfPresent(String.self, forKey: .name) ?? ""
        announcement = try values.decodeIfPresent(String.self, forKey: .announcement)
        usesDefaultAnnouncement = try values.decodeIfPresent(Bool.self, forKey: .usesDefaultAnnouncement)
        announcementEnabled = try values.decodeIfPresent(Bool.self, forKey: .announcementEnabled)
        scheduledDate = try values.decodeIfPresent(Date.self, forKey: .scheduledDate)
        // Older saved alarms used one shared preference. Carry it forward per alarm.
        soundName = try values.decodeIfPresent(String.self, forKey: .soundName)
            ?? UserDefaults.standard.string(forKey: "alarm.sound")
            ?? ""
    }

    var date: Date {
        Calendar.current.date(bySettingHour: hour, minute: minute, second: 0, of: Date()) ?? Date()
    }
}

struct HourlyChimeSettings: Codable, Equatable {
    var enabled = false
    var hours = Set(8...22)
    var ringtoneEnabled = true
    var soundName = DashboardAlertSound.digitalRingtone
    var announcementEnabled = false
}

struct DashboardTimer: Identifiable, Codable, Equatable {
    static let legacyID = UUID(uuid: (0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0))

    var id = UUID()
    var duration: Int = 180
    var soundName = DashboardAlertSound.digitalRingtone
    var end: Date?
    var announcement: String?
    var usesDefaultAnnouncement: Bool?
    var announcementEnabled: Bool?

    var isAnnouncementEnabled: Bool { announcementEnabled ?? (announcement != nil) }

    var notificationID: String { Self.notificationID(for: id) }

    static func notificationID(for id: UUID) -> String {
        id == legacyID ? "dashboard.timer" : "dashboard.timer.\(id.uuidString)"
    }

    func remaining(at now: Date) -> TimeInterval {
        guard let end else { return TimeInterval(duration) }
        return max(0, end.timeIntervalSince(now))
    }
}

/// iOS does not let third-party apps read the alarms or timers of the system Clock app,
/// so this dashboard keeps its own alarms and timers. They are saved on the device and
/// fire as local notifications (also when the app is in the background).
@MainActor
final class AlarmTimerStore: ObservableObject {
    @Published private(set) var alarms: [DashboardAlarm]
    @Published private(set) var timers: [DashboardTimer]

    @Published private(set) var hourlyChime: HourlyChimeSettings
    @Published private(set) var isSavingHourlyChime = false
    @Published private(set) var isPreparingHourlyChimeAnnouncement = false
    @Published private(set) var intervalChime = AlarmTimerStore.storedIntervalChime
    @Published private(set) var isSavingIntervalChime = false
    @Published private(set) var isPreparingIntervalChimeAnnouncement = false

    private static let intervalChimeKey = "intervalChime.settings"

    static var storedIntervalChime: IntervalChimeSettings {
        let defaults = UserDefaults.standard
        guard let data = defaults.data(forKey: intervalChimeKey),
              var settings = try? JSONDecoder().decode(IntervalChimeSettings.self, from: data) else {
            return IntervalChimeSettings()
        }
        var migrated = false
        for index in settings.rules.indices {
            if settings.rules[index].migratePeriodSettings() { migrated = true }
        }
        if migrated, let updated = try? JSONEncoder().encode(settings) {
            defaults.set(updated, forKey: intervalChimeKey)
        }
        return settings
    }

    private struct SavedHourlyChime: Codable {
        var settings = HourlyChimeSettings()
        var audioIDs: [UUID]?
        var cachedAudio: [Int: UUID]?
        var cachedRingtone: String?

        var audioByHour: [Int: UUID] {
            if let cachedAudio { return cachedAudio }
            guard let audioIDs, audioIDs.count == settings.hours.count else { return [:] }
            // Earlier versions saved IDs in ascending order of the selected hours.
            return Dictionary(uniqueKeysWithValues: zip(settings.hours.sorted(), audioIDs))
        }

        var audioRingtone: String {
            cachedRingtone ?? (settings.ringtoneEnabled ? settings.soundName : "")
        }

        var storedAudioIDs: Set<UUID> {
            Set(cachedAudio?.values.map { $0 } ?? audioIDs ?? [])
        }
    }

    private var savedHourlyChime: SavedHourlyChime
    private static let hourlyChimeKey = "hourlyChime.settings"

    private enum Key {
        static let enabled = "alarm.enabled"
        static let hour    = "alarm.hour"
        static let minute  = "alarm.minute"
        static let weekdays = "alarm.weekdays"
        static let alarms = "alarm.items"
        static let usesCustomAlarmOrder = "alarm.usesCustomOrder"
        static let timerEnd = "timer.end"
        static let timers = "timer.items"
        static let alarmSound = "alarm.sound"
        static let timerSound = "timer.sound"
    }
    private let alarmID = "dashboard.alarm"

    init() {
        let d = UserDefaults.standard
        let chime = d.data(forKey: Self.hourlyChimeKey)
            .flatMap { try? JSONDecoder().decode(SavedHourlyChime.self, from: $0) } ?? SavedHourlyChime()
        savedHourlyChime = chime
        hourlyChime = chime.settings
        if let data = d.data(forKey: Key.alarms),
           let savedAlarms = try? JSONDecoder().decode([DashboardAlarm].self, from: data) {
            alarms = savedAlarms
        } else if d.object(forKey: Key.enabled) != nil {
            // Migrate the previous single-alarm setting into the new list.
            alarms = [DashboardAlarm(hour: d.object(forKey: Key.hour) as? Int ?? 7,
                                     minute: d.object(forKey: Key.minute) as? Int ?? 30,
                                     weekdays: Set(d.array(forKey: Key.weekdays) as? [Int] ?? []),
                                     enabled: d.bool(forKey: Key.enabled),
                                     soundName: d.string(forKey: Key.alarmSound) ?? "")]
        } else {
            alarms = []
        }
        let now = Date()
        if let data = d.data(forKey: Key.timers),
           let savedTimers = try? JSONDecoder().decode([DashboardTimer].self, from: data) {
            timers = savedTimers
        } else if let end = d.object(forKey: Key.timerEnd) as? Date, end > now {
            // The old format stored only the deadline, so use its remaining time as the preset.
            timers = [DashboardTimer(id: DashboardTimer.legacyID,
                                     duration: Int(ceil(end.timeIntervalSince(now))),
                                     soundName: d.string(forKey: Key.timerSound) ?? "",
                                     end: end)]
        } else {
            timers = []
        }
        if d.object(forKey: Key.timerEnd) != nil {
            persistTimers()
            d.removeObject(forKey: Key.timerEnd)
        }
        clearExpiredTimers()
        if d.data(forKey: Key.alarms) == nil, d.object(forKey: Key.enabled) != nil {
            persistAlarms()
            UNUserNotificationCenter.current().removePendingNotificationRequests(
                withIdentifiers: [alarmID] + (1...7).map { "\(alarmID).\($0)" })
            for index in alarms.indices where alarms[index].enabled && alarms[index].weekdays.isEmpty {
                let alarm = alarms[index]
                alarms[index].scheduledDate = Calendar.current.nextDate(
                    after: now, matching: DateComponents(hour: alarm.hour, minute: alarm.minute, second: 0),
                    matchingPolicy: .strict
                )
            }
            persistAlarms()
        }
        Task {
            for alarm in alarms where alarm.isAnnouncementEnabled {
                await updateStoredAlarmAnnouncement(alarm)
            }
            for timer in timers where timer.isAnnouncementEnabled {
                await AnnouncementAudio.upgradeMix(for: timer.id, text: timer.announcement, ringtone: timer.soundName)
            }
            let chime = savedHourlyChime
            for (hour, id) in chime.audioByHour {
                await AnnouncementAudio.upgradeMix(
                    for: id, text: "现在时间是\(hour)点整", ringtone: chime.audioRingtone,
                    locale: Locale(identifier: "zh-CN")
                )
            }
            await prepareStoredIntervalAnnouncements()
        }
    }

    // MARK: Alarm

    var displayedAlarms: [DashboardAlarm] {
        if UserDefaults.standard.bool(forKey: Key.usesCustomAlarmOrder) {
            return alarms
        }
        return alarms.sorted {
            ($0.hour, $0.minute) < ($1.hour, $1.minute)
        }
    }

    func moveAlarms(from source: IndexSet, to destination: Int) {
        var reordered = displayedAlarms
        reordered.move(fromOffsets: source, toOffset: destination)
        UserDefaults.standard.set(true, forKey: Key.usesCustomAlarmOrder)
        alarms = reordered
        persistAlarms()
    }

    func saveAlarm(_ alarm: DashboardAlarm) {
        if !alarms.contains(where: { $0.id == alarm.id }), activateMatchingAlarm(for: alarm) {
            AnnouncementAudio.remove(for: alarm.id)
            return
        }
        updateAlarm(alarm, moveToTop: true)
    }

    func matchingAlarm(for alarm: DashboardAlarm) -> DashboardAlarm? {
        displayedAlarms.first {
            $0.id != alarm.id && $0.hour == alarm.hour && $0.minute == alarm.minute && $0.weekdays == alarm.weekdays
        }
    }

    func activateMatchingAlarm(for alarm: DashboardAlarm) -> Bool {
        guard var existing = matchingAlarm(for: alarm) else { return false }
        existing.enabled = true
        updateAlarm(existing, moveToTop: true)
        return true
    }

    private func updateAlarm(_ alarm: DashboardAlarm, moveToTop: Bool) {
        var alarm = alarm
        alarm.name = alarm.name.trimmingCharacters(in: .whitespacesAndNewlines)
        if alarm.enabled && alarm.weekdays.isEmpty {
            alarm.scheduledDate = Calendar.current.nextDate(
                after: Date(), matching: DateComponents(hour: alarm.hour, minute: alarm.minute, second: 0),
                matchingPolicy: .strict
            )
        } else {
            alarm.scheduledDate = nil
        }
        if moveToTop {
            var reordered = displayedAlarms
            reordered.removeAll { $0.id == alarm.id }
            reordered.insert(alarm, at: 0)
            UserDefaults.standard.set(true, forKey: Key.usesCustomAlarmOrder)
            alarms = reordered
        } else if let index = alarms.firstIndex(where: { $0.id == alarm.id }) {
            alarms[index] = alarm
        }
        persistAlarms()
        Task {
            if alarm.enabled {
                _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])
            }
            ReminderConflicts.refresh()
        }
    }

    func setAlarmEnabled(_ enabled: Bool, id: UUID) {
        guard var alarm = alarms.first(where: { $0.id == id }) else { return }
        alarm.enabled = enabled
        updateAlarm(alarm, moveToTop: false)
    }

    func deleteAlarm(id: UUID) {
        alarms.removeAll { $0.id == id }
        AnnouncementAudio.remove(for: id)
        persistAlarms()
        ReminderConflicts.refresh()
    }

    private func updateStoredAlarmAnnouncement(_ alarm: DashboardAlarm) async {
        let name = alarm.name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard alarm.usesDefaultAnnouncement == true, !name.isEmpty,
              alarm.announcement == "It is now \(name) time" else {
            await AnnouncementAudio.upgradeMix(for: alarm.id, text: alarm.announcement, ringtone: alarm.soundName)
            return
        }

        let locale = Locale(identifier: "en")
        let text = namedTimeAnnouncement(name, locale: locale)
        guard let index = alarms.firstIndex(where: { $0.id == alarm.id }),
              alarms[index] == alarm,
              let prepared = try? await AnnouncementAudio.prepare(
                for: alarm.id, text: text, ringtone: alarm.soundName, locale: locale
              ),
              let currentIndex = alarms.firstIndex(where: { $0.id == alarm.id }),
              alarms[currentIndex] == alarm else { return }

        alarms[currentIndex].announcement = prepared
        persistAlarms()
        if alarm.enabled {
            ReminderConflicts.refresh()
        }
    }

    private func persistAlarms() {
        if let data = try? JSONEncoder().encode(alarms) {
            UserDefaults.standard.set(data, forKey: Key.alarms)
        }
    }

    /// Earliest upcoming reminder configured on the Alarm page.
    func nextAlarm(after now: Date) -> Date? {
        let calendar = Calendar.current
        let alarmDates = alarms.filter(\.enabled).flatMap { alarm -> [Date] in
            if alarm.weekdays.isEmpty {
                if let date = alarm.scheduledDate { return date > now ? [date] : [] }
                return [calendar.nextDate(after: now, matching: DateComponents(hour: alarm.hour, minute: alarm.minute), matchingPolicy: .nextTime)].compactMap { $0 }
            }
            return alarm.weekdays.compactMap { day in
                calendar.nextDate(after: now, matching: DateComponents(hour: alarm.hour, minute: alarm.minute, weekday: day), matchingPolicy: .nextTime)
            }
        }
        let hourlyDates = hourlyChime.activeHours.compactMap { hour in
            calendar.nextDate(after: now, matching: DateComponents(hour: hour, minute: 0), matchingPolicy: .nextTime)
        }
        let intervalDates = intervalChime.scheduledSounds.flatMap { sound in
            sound.weekdays.compactMap { weekday in
                let time = DateComponents(hour: sound.minuteOfDay / 60, minute: sound.minuteOfDay % 60, weekday: weekday)
                return calendar.nextDate(after: now, matching: time, matchingPolicy: .nextTime)
            }
        }
        return (alarmDates + hourlyDates + intervalDates).min()
    }

    /// "Today, Wed" / "Tomorrow, Thu" / "Fri, Oct 23"
    func alarmCaption(for date: Date, locale: Locale) -> String {
        let calendar = Calendar.current
        if calendar.isDateInToday(date) {
            let today = String(localized: LocalizedStringResource("Today", locale: locale))
            return "\(today), \(Fmt.weekdayShort.string(from: date))"
        }
        if calendar.isDateInTomorrow(date) {
            let tomorrow = String(localized: LocalizedStringResource("Tomorrow", locale: locale))
            return "\(tomorrow), \(Fmt.weekdayShort.string(from: date))"
        }
        return Fmt.dayMonth.string(from: date)
    }

    // MARK: Hourly chime

    enum HourlyChimeError: Error {
        case notificationsUnavailable
    }

    private static func loadStoredChime() -> SavedHourlyChime {
        UserDefaults.standard.data(forKey: hourlyChimeKey)
            .flatMap { try? JSONDecoder().decode(SavedHourlyChime.self, from: $0) } ?? SavedHourlyChime()
    }

    static var storedChimeSettings: HourlyChimeSettings { loadStoredChime().settings }

    static func storedChimeSound(for hour: Int) -> String {
        let saved = loadStoredChime()
        let ringtone = saved.settings.ringtoneEnabled ? saved.settings.soundName : ""
        guard saved.settings.announcementEnabled, let id = saved.audioByHour[hour] else { return ringtone }
        return AnnouncementAudio.notificationSound(for: id, text: "现在时间是\(hour)点整", fallback: ringtone)
    }

    func saveHourlyChime(_ settings: HourlyChimeSettings) async throws {
        guard !isSavingHourlyChime, settings != hourlyChime else { return }
        isSavingHourlyChime = true
        defer { isSavingHourlyChime = false }

        let center = UNUserNotificationCenter.current()
        let ringtone = settings.ringtoneEnabled ? settings.soundName : ""
        let hours = settings.enabled && (settings.announcementEnabled || !ringtone.isEmpty)
            ? settings.hours.sorted() : []
        var cachedAudio = savedHourlyChime.audioByHour
        var cachedRingtone = savedHourlyChime.audioRingtone
        if !hours.isEmpty, settings.announcementEnabled, ringtone != cachedRingtone {
            cachedAudio.removeAll()
            cachedRingtone = ringtone
        }
        var newAudioIDs: [UUID] = []

        do {
            if !hours.isEmpty {
                _ = try await center.requestAuthorization(options: [.alert, .sound])
                let authorization = await center.notificationSettings()
                guard authorization.authorizationStatus == .authorized, authorization.soundSetting == .enabled else {
                    throw HourlyChimeError.notificationsUnavailable
                }
            }
            if settings.announcementEnabled {
                for hour in hours {
                    let text = "现在时间是\(hour)点整"
                    if let id = cachedAudio[hour],
                       !AnnouncementAudio.notificationSound(for: id, text: text, fallback: "").isEmpty { continue }
                    let id = UUID()
                    if newAudioIDs.isEmpty { isPreparingHourlyChimeAnnouncement = true }
                    newAudioIDs.append(id)
                    try await AnnouncementAudio.prepare(
                        for: id, text: text, ringtone: ringtone, locale: Locale(identifier: "zh-CN")
                    )
                    cachedAudio[hour] = id
                }
            }
            if !newAudioIDs.isEmpty { isPreparingHourlyChimeAnnouncement = false }

            let saved = SavedHourlyChime(settings: settings, cachedAudio: cachedAudio, cachedRingtone: cachedRingtone)
            let data = try JSONEncoder().encode(saved)
            let oldAudioIDs = savedHourlyChime.storedAudioIDs
            UserDefaults.standard.set(data, forKey: Self.hourlyChimeKey)
            savedHourlyChime = saved
            hourlyChime = settings
            await ReminderConflicts.refresh().value
            for id in oldAudioIDs.subtracting(saved.storedAudioIDs) {
                AnnouncementAudio.remove(for: id)
            }
        } catch {
            if isPreparingHourlyChimeAnnouncement { isPreparingHourlyChimeAnnouncement = false }
            newAudioIDs.forEach { AnnouncementAudio.remove(for: $0) }
            throw error
        }
    }

    enum IntervalChimeSaveError: Error {
        case announcementNotPrepared
    }

    func saveIntervalChimeRule(_ rule: IntervalChimeRule) async throws -> Bool {
        guard !isSavingIntervalChime else { return false }
        isSavingIntervalChime = true
        defer { isSavingIntervalChime = false }

        let previous = intervalChime.rules.first { $0.id == rule.id }
        let prepared = try await prepareIntervalChimeRule(rule, previous: previous)
        let originalIDs = Set(previous?.storedAudioIDs ?? [])
        let generatedIDs = Set(prepared.storedAudioIDs).subtracting(originalIDs)
        defer { discardUnusedIntervalAudio(generatedIDs) }

        var settings = intervalChime
        let existingIndex = settings.rules.firstIndex(where: { $0.id == prepared.id })
        if let index = existingIndex {
            settings.rules[index] = prepared
        } else {
            settings.rules.append(prepared)
        }
        settings.removeDuplicateRules()
        if existingIndex == nil, settings.rules.contains(where: { $0.id == prepared.id }) {
            settings.enabled = true
        }
        try await commitIntervalChime(settings)
        return true
    }

    private func prepareIntervalChimeRule(_ rule: IntervalChimeRule, previous: IntervalChimeRule?) async throws -> IntervalChimeRule {
        var prepared = rule
        prepared.updateRingTimes()
        prepared.audio = nil

        let locale = AppLanguage.currentLocale
        let periods = prepared.scheduledPeriodIndices
        var generatedIDs: [UUID] = []
        defer {
            if !generatedIDs.isEmpty { isPreparingIntervalChimeAnnouncement = false }
        }
        do {
            for index in prepared.layers.indices {
                var layer = prepared.layers[index]
                layer.name = layer.name.trimmingCharacters(in: .whitespacesAndNewlines)
                var audio = layer.soundSettings
                audio.audioID = nil
                audio.audioByMinute = nil
                audio.preparedPeriodPhrase = nil
                audio.audioLocale = nil
                if audio.announcementEnabled, periods.contains(index) {
                    let text = layer.announcementText(periodIndex: index, locale: locale)
                    let priorAudio = previous.flatMap { rule in
                        rule.layers.indices.contains(index) ? rule.layers[index].soundSettings : nil
                    }
                    if let priorAudio, priorAudio.ringtone == audio.ringtone,
                       priorAudio.preparedPeriodPhrase == text, priorAudio.audioLocale == locale.identifier,
                       !priorAudio.preparedAnnouncement.isEmpty {
                        audio.audioID = priorAudio.audioID
                    } else {
                        let id = UUID()
                        if generatedIDs.isEmpty { isPreparingIntervalChimeAnnouncement = true }
                        generatedIDs.append(id)
                        try await AnnouncementAudio.prepare(for: id, text: text, ringtone: audio.ringtone, locale: locale)
                        audio.audioID = id
                    }
                    audio.preparedPeriodPhrase = text
                    audio.audioLocale = locale.identifier
                }
                layer.soundSettings = audio
                prepared.layers[index] = layer
            }
        } catch {
            for id in generatedIDs { AnnouncementAudio.remove(for: id) }
            throw error
        }
        return prepared
    }

    private func prepareStoredIntervalAnnouncements() async {
        guard !isSavingIntervalChime else { return }
        let locale = AppLanguage.currentLocale
        var settings = intervalChime
        let pending = settings.rules.indices.filter { index in
            let rule = settings.rules[index]
            return rule.scheduledPeriodIndices.contains { period in
                guard rule.layers.indices.contains(period) else { return false }
                let layer = rule.layers[period]
                let audio = layer.soundSettings
                return audio.announcementEnabled && (audio.preparedPeriodPhrase != layer.announcementText(periodIndex: period, locale: locale)
                    || audio.audioLocale != locale.identifier
                    || audio.preparedAnnouncement.isEmpty)
            }
        }
        guard !pending.isEmpty else { return }

        isSavingIntervalChime = true
        let originalIDs = Set(settings.rules.flatMap(\.storedAudioIDs))
        var generatedIDs: Set<UUID> = []
        defer {
            discardUnusedIntervalAudio(generatedIDs)
            isSavingIntervalChime = false
        }
        for index in pending {
            let rule = settings.rules[index]
            if let prepared = try? await prepareIntervalChimeRule(rule, previous: rule) {
                settings.rules[index] = prepared
                generatedIDs.formUnion(Set(prepared.storedAudioIDs).subtracting(originalIDs))
            }
        }
        if settings != intervalChime {
            try? await commitIntervalChime(settings, requestsNotificationAuthorization: false)
        }
    }

    private func discardUnusedIntervalAudio(_ ids: Set<UUID>) {
        let storedIDs = Set(intervalChime.rules.flatMap(\.storedAudioIDs))
        for id in ids.subtracting(storedIDs) { AnnouncementAudio.remove(for: id) }
    }

    @discardableResult
    func saveIntervalChime(_ proposed: IntervalChimeSettings) async throws -> Bool {
        guard !isSavingIntervalChime else { return false }
        isSavingIntervalChime = true
        defer { isSavingIntervalChime = false }

        var settings = proposed
        settings.removeDuplicateRules()
        try await commitIntervalChime(settings)
        return true
    }

    private func commitIntervalChime(_ settings: IntervalChimeSettings, requestsNotificationAuthorization: Bool = true) async throws {
        let previousRules = Dictionary(intervalChime.rules.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let scheduledChanges = settings.rules.filter { rule in
            guard settings.shouldSchedule(rule) else { return false }
            guard let previous = previousRules[rule.id] else { return true }
            return previous != rule || !intervalChime.shouldSchedule(previous)
        }
        if requestsNotificationAuthorization, !scheduledChanges.isEmpty {
            for rule in scheduledChanges {
                for index in rule.scheduledPeriodIndices where rule.layers.indices.contains(index) {
                    let audio = rule.layers[index].soundSettings
                    guard audio.announcementEnabled else { continue }
                    if audio.preparedAnnouncement.isEmpty {
                        throw IntervalChimeSaveError.announcementNotPrepared
                    }
                }
            }
            let center = UNUserNotificationCenter.current()
            _ = try await center.requestAuthorization(options: [.alert, .sound])
            let authorization = await center.notificationSettings()
            guard authorization.authorizationStatus == .authorized, authorization.soundSetting == .enabled else {
                throw HourlyChimeError.notificationsUnavailable
            }
        }

        let previousAudioIDs = Set(intervalChime.rules.flatMap(\.storedAudioIDs))
        let data = try JSONEncoder().encode(settings)
        UserDefaults.standard.set(data, forKey: Self.intervalChimeKey)
        intervalChime = settings
        await ReminderConflicts.refresh().value
        let savedAudioIDs = Set(settings.rules.flatMap(\.storedAudioIDs))
        for id in previousAudioIDs.subtracting(savedAudioIDs) {
            AnnouncementAudio.remove(for: id)
        }
    }

    // MARK: Timer

    var nextTimerEnd: Date? {
        timers.compactMap(\.end).min()
    }

    func moveTimers(from source: IndexSet, to destination: Int) {
        timers.move(fromOffsets: source, toOffset: destination)
        persistTimers()
    }

    func saveTimer(_ timer: DashboardTimer) {
        guard timer.duration > 0 else { return }
        if let index = timers.firstIndex(where: { $0.id == timer.id }) {
            let previous = timers[index]
            var updated = timer
            updated.end = previous.end.flatMap { end in
                guard end > Date() else { return nil }
                return previous.duration == timer.duration
                    ? end
                    : Date().addingTimeInterval(TimeInterval(timer.duration))
            }
            timers[index] = updated
            persistTimers()
            if updated.end != nil && updated != previous {
                updateTimerNotification(id: timer.id)
            }
        } else {
            timers.append(timer)
            setTimerEnabled(true, id: timer.id)
            return
        }
    }

    func setTimerEnabled(_ enabled: Bool, id: UUID) {
        guard let index = timers.firstIndex(where: { $0.id == id }) else { return }
        timers[index].end = enabled ? Date().addingTimeInterval(TimeInterval(timers[index].duration)) : nil
        persistTimers()
        updateTimerNotification(id: id)
    }

    func deleteTimer(id: UUID) {
        timers.removeAll { $0.id == id }
        AnnouncementAudio.remove(for: id)
        persistTimers()
        updateTimerNotification(id: id)
    }

    func clearExpiredTimers() {
        let now = Date()
        let expired = timers.indices.filter { (timers[$0].end ?? .distantFuture) <= now }
        guard !expired.isEmpty else { return }
        for index in expired {
            // Leave the scheduled notification in place so its sound can still play.
            timers[index].end = nil
        }
        persistTimers()
    }

    func timerRemaining(at now: Date) -> TimeInterval? {
        timers.compactMap { timer in
            guard let end = timer.end, end > now else { return nil }
            return timer.remaining(at: now)
        }.min()
    }

    private func persistTimers() {
        if let data = try? JSONEncoder().encode(timers) {
            UserDefaults.standard.set(data, forKey: Key.timers)
        }
    }

    private func updateTimerNotification(id: UUID) {
        guard timers.contains(where: { $0.id == id && $0.end != nil }) else {
            ReminderConflicts.refresh(canceling: [DashboardTimer.notificationID(for: id)])
            return
        }
        Task {
            _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])
            ReminderConflicts.refresh()
        }
    }
}

final class NotificationDelegate: NSObject, UNUserNotificationCenterDelegate {
    static let shared = NotificationDelegate()

    func userNotificationCenter(_ center: UNUserNotificationCenter,
                                willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        [.banner, .list, .sound]
    }
}
