import Foundation

struct IntervalChimeRule: Identifiable, Codable, Equatable {
    struct Layer: Codable, Equatable {
        var minutes: Int
        var enabled: Bool
        var name = ""
        var audio: IntervalChimeAudio?

        private enum CodingKeys: String, CodingKey {
            case minutes, enabled, name, audio
        }

        init(minutes: Int, enabled: Bool = true) {
            self.minutes = minutes
            self.enabled = enabled
        }

        init(from decoder: Decoder) throws {
            let values = try decoder.container(keyedBy: CodingKeys.self)
            minutes = try values.decode(Int.self, forKey: .minutes)
            enabled = try values.decodeIfPresent(Bool.self, forKey: .enabled) ?? true
            name = try values.decodeIfPresent(String.self, forKey: .name) ?? ""
            audio = try values.decodeIfPresent(IntervalChimeAudio.self, forKey: .audio)
        }

        var activeMinutes: Int { enabled ? minutes : 0 }

        var soundSettings: IntervalChimeAudio {
            get { audio ?? IntervalChimeAudio() }
            set { audio = newValue }
        }

        func customName(periodIndex: Int) -> String {
            let custom = name.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !custom.isEmpty, (0...1).contains(periodIndex) else { return custom }

            // Older plans stored the translated default as the name.
            let defaultLocales = ["en", "zh-Hans", "zh-Hant", "ko", "ja"]
            let isSavedDefault = defaultLocales.contains {
                custom == Self.defaultName(periodIndex: periodIndex, locale: Locale(identifier: $0))
            }
            return isSavedDefault ? "" : custom
        }

        func displayName(periodIndex: Int, locale: Locale) -> String {
            let custom = customName(periodIndex: periodIndex)
            return custom.isEmpty ? Self.defaultName(periodIndex: periodIndex, locale: locale) : custom
        }

        static func defaultName(periodIndex: Int, locale: Locale) -> String {
            switch periodIndex {
            case 0: return String(localized: LocalizedStringResource("Focus", locale: locale))
            case 1: return String(localized: LocalizedStringResource("Break", locale: locale))
            case 2: return String(localized: LocalizedStringResource("Third Period", locale: locale))
            default: return String(localized: LocalizedStringResource("Period \(periodIndex + 1)", locale: locale))
            }
        }

        func announcementText(periodIndex: Int, locale: Locale, quoteName: Bool = false) -> String {
            if let custom = soundSettings.customPeriodAnnouncement?.trimmingCharacters(in: .whitespacesAndNewlines),
               !custom.isEmpty { return custom }
            let title = displayName(periodIndex: periodIndex, locale: locale)
            return namedTimeAnnouncement(title, locale: locale, quoteName: quoteName)
        }
    }

    static let minutesPerDay = 24 * 60
    static let morningStartHour = 8

    struct RingTime: Codable, Equatable {
        let minuteOfDay: Int
        let dayOffset: Int
        let layerIndex: Int?
    }

    var id = UUID()
    var layers = [Layer(minutes: 40), Layer(minutes: 10), Layer(minutes: 0, enabled: false)]
    var start = Self.morningStartHour * 60
    var end = 12 * 60
    var enabled = true
    var audio: IntervalChimeAudio?
    var repeatLimit: Int?
    var weekdays: Set<Int>?
    var ringTimes: [RingTime]?
    var schedulesPeriodStarts: Bool?

    var activeWeekdays: Set<Int> { weekdays ?? IntervalChimeSettings.everyDay }
    var cycleMinutes: Int { layers.reduce(0) { $0 + $1.activeMinutes } }
    var scheduledPeriodIndices: Set<Int> { Set((ringTimes ?? []).compactMap(\.layerIndex)) }
    var storedAudioIDs: [UUID] {
        layers.flatMap { $0.soundSettings.storedAudioIDs } + (audio?.storedAudioIDs ?? [])
    }

    func layer(for time: RingTime) -> Layer? {
        guard let index = time.layerIndex, layers.indices.contains(index) else { return nil }
        return layers[index]
    }

    private var windowMinutes: Int {
        (end - start + Self.minutesPerDay) % Self.minutesPerDay
    }

    func overlapsTimeWindow(with other: Self) -> Bool {
        guard windowMinutes > 0, other.windowMinutes > 0 else { return false }
        let otherStartFromHere = (other.start - start + Self.minutesPerDay) % Self.minutesPerDay
        let startFromOther = (start - other.start + Self.minutesPerDay) % Self.minutesPerDay
        return otherStartFromHere <= windowMinutes || startFromOther <= other.windowMinutes
    }

    var completedCycles: Int {
        guard windowMinutes > 0, cycleMinutes > 0 else { return 0 }
        let available = windowMinutes / cycleMinutes
        return min(available, repeatLimit ?? available)
    }

    var calculatedRingTimes: [RingTime] {
        let duration = cycleMinutes
        guard windowMinutes > 0, duration > 0 else { return [] }
        let window = repeatLimit.map { min(windowMinutes, $0 * duration) } ?? windowMinutes
        var times: [RingTime] = []
        for cycle in stride(from: 0, to: window, by: duration) {
            var elapsed = cycle
            for (index, layer) in layers.enumerated() where layer.activeMinutes > 0 {
                if elapsed >= window { return times }
                let minute = start + elapsed
                times.append(RingTime(minuteOfDay: minute % Self.minutesPerDay,
                                      dayOffset: minute / Self.minutesPerDay, layerIndex: index))
                elapsed += layer.activeMinutes
            }
        }
        return times
    }

    mutating func updateRingTimes() {
        ringTimes = calculatedRingTimes
        schedulesPeriodStarts = true
    }

    mutating func migratePeriodSettings() -> Bool {
        let needsRingTimes = schedulesPeriodStarts != true || ringTimes == nil
            || ringTimes?.contains(where: { $0.layerIndex == nil }) == true
        if needsRingTimes { updateRingTimes() }
        guard let legacyAudio = audio else { return needsRingTimes }

        var periodAudio = legacyAudio
        for index in layers.indices where layers[index].audio == nil {
            layers[index].soundSettings = periodAudio
            periodAudio.audioID = nil
            periodAudio.audioByMinute = nil
        }
        audio = nil
        return true
    }
}

struct IntervalChimeAudio: Codable, Equatable {
    var ringtoneEnabled = true
    var soundName = DashboardAlertSound.digitalRingtone
    var announcementEnabled = false
    var customPeriodAnnouncement: String?
    var audioID: UUID?
    var audioByMinute: [Int: UUID]?
    var audioLocale: String?
    var preparedPeriodPhrase: String?

    var ringtone: String { ringtoneEnabled ? soundName : "" }

    var storedAudioIDs: [UUID] {
        (audioID.map { [$0] } ?? []) + (audioByMinute?.values.map { $0 } ?? [])
    }

    var preparedAnnouncement: String {
        guard announcementEnabled, preparedPeriodPhrase != nil, let id = audioID else { return "" }
        return AnnouncementAudio.notificationSound(for: id, text: "", fallback: "")
    }

    var sound: String {
        let speech = preparedAnnouncement
        return speech.isEmpty ? ringtone : speech
    }
}

func namedTimeAnnouncement(_ title: String, locale: Locale, quoteName: Bool = false) -> String {
    let name = quoteName ? "“\(title)”" : title
    return String(localized: LocalizedStringResource("It is \(name) time", locale: locale))
}

func alarmTimeAnnouncement(for date: Date, locale: Locale, uses24HourTime: Bool, timeZone: TimeZone = .current) -> String {
    let time = alarmTimeLabel(for: date, locale: locale, uses24HourTime: uses24HourTime, timeZone: timeZone)
    return String(localized: LocalizedStringResource("The time is \(time)", locale: locale))
}

private func alarmTimeLabel(for date: Date, locale: Locale, uses24HourTime: Bool, timeZone: TimeZone) -> String {
    let formatter = DateFormatter()
    formatter.locale = locale
    formatter.timeZone = timeZone
    formatter.setLocalizedDateFormatFromTemplate(uses24HourTime ? "HHmm" : "ahmm")
    return formatter.string(from: date)
}

func intervalChimeDate(_ minute: Int) -> Date {
    // A fixed UTC date keeps the time picker independent of daylight saving.
    Date(timeIntervalSinceReferenceDate: TimeInterval(minute * 60))
}

struct IntervalChimeSettings: Codable, Equatable {
    static let everyDay = Set(1...7)

    var rules: [IntervalChimeRule] = []
    var enabled = false

    private enum CodingKeys: String, CodingKey {
        case rules, enabled
    }

    private enum LegacyCodingKeys: String, CodingKey {
        case weekdays
    }

    init() {}

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        rules = try values.decode([IntervalChimeRule].self, forKey: .rules)
        let legacyValues = try decoder.container(keyedBy: LegacyCodingKeys.self)
        let legacyWeekdays = try legacyValues.decodeIfPresent(Set<Int>.self, forKey: .weekdays)
        enabled = try values.decodeIfPresent(Bool.self, forKey: .enabled) ?? !rules.isEmpty
        let legacyAudio = (try? IntervalChimeAudio(from: decoder)) ?? IntervalChimeAudio()
        for index in rules.indices {
            if rules[index].audio == nil, rules[index].layers.contains(where: { $0.audio == nil }) {
                rules[index].audio = legacyAudio
            }
            rules[index].weekdays = rules[index].weekdays ?? legacyWeekdays
        }
    }

    func shouldSchedule(_ rule: IntervalChimeRule) -> Bool {
        guard enabled, rule.enabled, !rule.activeWeekdays.isEmpty else { return false }
        return (rule.ringTimes ?? []).contains { time in
            guard let audio = rule.layer(for: time)?.soundSettings else { return false }
            return !audio.ringtone.isEmpty || audio.announcementEnabled
        }
    }

    mutating func removeDuplicateRules() {
        let comparisonID = UUID()
        var configurations: [IntervalChimeRule] = []
        rules = rules.filter { rule in
            var configuration = rule
            configuration.id = comparisonID
            configuration.weekdays = rule.activeWeekdays
            configuration.ringTimes = nil
            configuration.schedulesPeriodStarts = nil
            configuration.audio = nil
            for index in configuration.layers.indices {
                let audio = configuration.layers[index].soundSettings
                configuration.layers[index].soundSettings = IntervalChimeAudio(
                    ringtoneEnabled: audio.ringtoneEnabled,
                    soundName: audio.soundName,
                    announcementEnabled: audio.announcementEnabled,
                    customPeriodAnnouncement: audio.customPeriodAnnouncement
                )
            }
            guard !configurations.contains(configuration) else { return false }
            configurations.append(configuration)
            return true
        }
    }

    struct ScheduledSound {
        let ruleID: UUID
        let minuteOfDay: Int
        let weekdays: Set<Int>
        let name: String
        let layer: IntervalChimeRule.Layer
        let periodIndex: Int
    }

    var scheduledSounds: [ScheduledSound] {
        guard enabled else { return [] }
        var result: [ScheduledSound] = []
        for rule in rules where rule.enabled {
            let weekdays = rule.activeWeekdays
            guard !weekdays.isEmpty else { continue }
            for time in rule.ringTimes ?? [] {
                guard let index = time.layerIndex, let layer = rule.layer(for: time) else { continue }
                let minute = time.minuteOfDay
                let sound = layer.soundSettings.sound
                guard !sound.isEmpty else { continue }
                let shiftedDays = Set(weekdays.map { ($0 - 1 + time.dayOffset) % 7 + 1 })
                result.append(ScheduledSound(ruleID: rule.id, minuteOfDay: minute, weekdays: shiftedDays,
                                             name: sound, layer: layer, periodIndex: index))
            }
        }
        return result
    }
}
