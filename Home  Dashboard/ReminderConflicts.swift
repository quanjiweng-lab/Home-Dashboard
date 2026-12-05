import SwiftUI
@preconcurrency import UserNotifications

@MainActor
enum ReminderConflicts {
    static let priorityConflictMessage: LocalizedStringKey = "Reminders in the same minute play in this order: timers, calendar events, alarms, then multi-period reminders. An overlapping hourly reminder is skipped."

    struct Snapshot {
        var alarms: [DashboardAlarm]
        var timers: [DashboardTimer]
        var items: [CalendarReminder]
        var chime: HourlyChimeSettings
        var interval: IntervalChimeSettings

        func hasOverlappingAlarm(for alarm: DashboardAlarm, now: Date = Date(), calendar: Calendar = .current) -> Bool {
            alarms.contains { alarm.overlapsSchedule(with: $0, now: now, calendar: calendar) }
        }

        func hasConflict(for alarm: DashboardAlarm) -> Bool {
            guard alarm.enabled else { return false }
            let now = Date()
            let calendar = Calendar.current
            return (items.filter(\.enabled).map(\.date) + timers.compactMap(\.end)).contains { $0 > now && alarm.matches($0, now: now) }
                || (alarm.minute == 0 && chime.activeHours.contains(alarm.hour))
                || interval.scheduledSounds.contains { sound in
                    guard sound.minuteOfDay == alarm.hour * 60 + alarm.minute else { return false }
                    if !alarm.weekdays.isEmpty { return !sound.weekdays.isDisjoint(with: alarm.weekdays) }
                    guard let date = alarm.nextOnceDate(after: now, calendar: calendar), date > now else { return false }
                    return sound.weekdays.contains(calendar.component(.weekday, from: date))
                }
        }

        func hasConflict(for item: CalendarReminder) -> Bool {
            guard item.enabled, item.date > Date() else { return false }
            let calendar = Calendar.current
            let slot = WeeklySlot(date: item.date, calendar: calendar)
            return alarms.contains { $0.enabled && $0.matches(item.date) }
                || timers.contains { $0.end.map { calendar.isDate($0, equalTo: item.date, toGranularity: .minute) } == true }
                || (slot.minuteOfDay % 60 == 0 && chime.activeHours.contains(slot.minuteOfDay / 60))
                || interval.scheduledSounds.contains { $0.minuteOfDay == slot.minuteOfDay && $0.weekdays.contains(slot.weekday) }

        }

        func hasConflict(for chime: HourlyChimeSettings) -> Bool {
            let hours = chime.activeHours
            return alarms.contains {
                $0.enabled && $0.minute == 0 && hours.contains($0.hour)
                    && ($0.scheduledDate.map { $0 > Date() } ?? true)
            }
                || (items.filter(\.enabled).map(\.date) + timers.compactMap(\.end)).contains {
                    let parts = Calendar.current.dateComponents([.hour, .minute], from: $0)
                    return $0 > Date() && parts.minute == 0 && parts.hour.map(hours.contains) == true
                }
                || interval.scheduledSounds.contains { $0.minuteOfDay % 60 == 0 && hours.contains($0.minuteOfDay / 60) }
        }
    }

    static var current: Snapshot {
        let defaults = UserDefaults.standard
        return Snapshot(
            alarms: load([DashboardAlarm].self, key: "alarm.items", defaults: defaults) ?? [],
            timers: load([DashboardTimer].self, key: "timer.items", defaults: defaults) ?? [],
            items: CalendarReminderStore.shared.items,
            chime: AlarmTimerStore.storedChimeSettings,
            interval: AlarmTimerStore.storedIntervalChime
        )
    }

    private static func load<T: Decodable>(_ type: T.Type, key: String, defaults: UserDefaults) -> T? {
        defaults.data(forKey: key).flatMap { try? JSONDecoder().decode(type, from: $0) }
    }

    private static var refreshTask: Task<Void, Never>?

    @discardableResult
    static func refresh(canceling identifiers: [String] = []) -> Task<Void, Never> {
        let previous = refreshTask
        let task = Task {
            await previous?.value
            if !identifiers.isEmpty {
                UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: identifiers)
            }
            await reconcile()
        }
        refreshTask = task
        return task
    }

    private enum Kind: Int, Hashable {
        case timer, item, alarm, interval, hourly
    }

    private struct Signal: Hashable {
        let id: String
        let kind: Kind
        let title: String
        let sound: String
    }

    private struct Occurrence {
        let signal: Signal
        let nominalDate: Date
        let identifier: String
    }

    private struct WeeklySlot: Hashable {
        let weekday: Int
        let minuteOfDay: Int

        init(weekday: Int, minuteOfDay: Int) {
            self.weekday = weekday
            self.minuteOfDay = minuteOfDay
        }

        init(date: Date, calendar: Calendar) {
            let parts = calendar.dateComponents([.weekday, .hour, .minute], from: date)
            weekday = parts.weekday ?? 1
            minuteOfDay = (parts.hour ?? 0) * 60 + (parts.minute ?? 0)
        }

        var components: DateComponents {
            DateComponents(hour: minuteOfDay / 60, minute: minuteOfDay % 60, second: 0, weekday: weekday)
        }
    }

    private struct RepeatingSignal: Hashable {
        let signal: Signal
        let secondOfDay: Int
    }

    private struct Delivery {
        let date: Date
        let kind: Kind
        let request: UNNotificationRequest
    }

    private enum QueueMetadata {
        static let source = "dashboard.queue.source"
        static let kind = "dashboard.queue.kind"
        static let nominal = "dashboard.queue.nominal"
        static let startsAt = "dashboard.queue.startsAt"
        static let endsAt = "dashboard.queue.endsAt"
    }

    private static func reconcile() async {
        let center = UNUserNotificationCenter.current()
        let authorization = await center.notificationSettings().authorizationStatus
        guard authorization == .authorized || authorization == .provisional else { return }
        let pending = await center.pendingNotificationRequests()
        let managed = pending.filter { isManaged($0.identifier) }
        let pendingByID = Dictionary(managed.map { ($0.identifier, $0) }, uniquingKeysWith: { first, _ in first })
        let snapshot = current
        let calendar = Calendar.current
        let now = Date()
        let planningEnd = calendar.date(byAdding: .day, value: 28, to: now) ?? now
        let locale = AppLanguage.currentLocale
        var durations: [String: TimeInterval] = [:]
        var dated: [Date: [Occurrence]] = [:]
        var weekly: [WeeklySlot: [Signal]] = [:]
        var datedSources: [String: Date] = [:]
        var finishedTimerIDs: Set<String> = []

        func duration(of sound: String) -> TimeInterval {
            if let cached = durations[sound] { return cached }
            let length = AnnouncementAudio.notificationPlaybackDuration(for: sound)
            durations[sound] = length
            return length
        }

        func addDated(_ signal: Signal, at date: Date) {
            datedSources[signal.id] = date
            guard date > now else { return }
            let minute = minuteStart(of: date, calendar: calendar)
            dated[minute, default: []].append(Occurrence(signal: signal, nominalDate: date, identifier: signal.id))
        }

        func request(_ signal: Signal, id: String, components: DateComponents, repeats: Bool,
                     metadata: [String: Any] = [:]) -> UNNotificationRequest {
            let content = UNMutableNotificationContent()
            content.title = signal.title
            if !signal.sound.isEmpty { content.sound = UNNotificationSound(named: .init(rawValue: signal.sound)) }
            content.userInfo = metadata
            return UNNotificationRequest(identifier: id, content: content,
                trigger: UNCalendarNotificationTrigger(dateMatching: components, repeats: repeats))
        }

        let timerTitle = "Timer finished"
        for timer in snapshot.timers {
            guard let end = timer.end else {
                finishedTimerIDs.insert(timer.notificationID)
                continue
            }
            let sound = AnnouncementAudio.notificationSound(
                for: timer.id, text: timer.isAnnouncementEnabled ? timer.announcement : nil, fallback: timer.soundName
            )
            addDated(Signal(id: timer.notificationID, kind: .timer, title: timerTitle, sound: sound), at: end)
        }

        for item in snapshot.items where item.enabled {
            let sound = AnnouncementAudio.notificationSound(
                for: item.id, text: item.spoken ? item.title : nil, fallback: item.notificationRingtone
            )
            addDated(Signal(id: item.notificationID, kind: .item, title: item.title, sound: sound), at: item.date)
        }

        let alarmTitle = String(localized: LocalizedStringResource("Alarm", locale: locale))
        for alarm in snapshot.alarms where alarm.enabled {
            let sound = AnnouncementAudio.notificationSound(
                for: alarm.id, text: alarm.isAnnouncementEnabled ? alarm.announcement : nil, fallback: alarm.soundName
            )
            let signal = Signal(id: alarm.notificationPrefix, kind: .alarm,
                                title: alarm.name.isEmpty ? alarmTitle : alarm.name, sound: sound)
            if alarm.weekdays.isEmpty {
                let prior = pendingByID[signal.id]
                if let date = alarm.scheduledDate ?? prior.flatMap({ Self.date(in: $0, key: QueueMetadata.nominal) }) ?? prior?.triggerNextDate {
                    addDated(signal, at: date)
                }
            } else {
                for weekday in alarm.weekdays {
                    weekly[WeeklySlot(weekday: weekday, minuteOfDay: alarm.hour * 60 + alarm.minute), default: []].append(signal)
                }
            }
        }

        for sound in snapshot.interval.scheduledSounds {
            let signal = Signal(id: "dashboard.intervalChime.\(sound.ruleID).\(sound.minuteOfDay)",
                                kind: .interval,
                                title: sound.layer.displayName(periodIndex: sound.periodIndex, locale: locale), sound: sound.name)
            for weekday in sound.weekdays {
                weekly[WeeklySlot(weekday: weekday, minuteOfDay: sound.minuteOfDay), default: []].append(signal)
            }
        }

        let hourlyTitle = String(localized: LocalizedStringResource("Hourly Chime", locale: locale))
        for hour in snapshot.chime.activeHours {
            let sound = AlarmTimerStore.storedChimeSound(for: hour)
            guard !sound.isEmpty else { continue }
            let signal = Signal(id: "dashboard.hourlyChime.\(hour)", kind: .hourly, title: hourlyTitle, sound: sound)
            for weekday in 1...7 {
                weekly[WeeklySlot(weekday: weekday, minuteOfDay: hour * 60), default: []].append(signal)
            }
        }

        // Keep the remaining deliveries of a queue that has already started.
        var started: [Delivery] = []
        var startedUntil: [Date: Date] = [:]
        for prior in managed {
            guard let source = prior.content.userInfo[QueueMetadata.source] as? String,
                  let rawKind = prior.content.userInfo[QueueMetadata.kind] as? Int,
                  let kind = Kind(rawValue: rawKind),
                  let nominal = date(in: prior, key: QueueMetadata.nominal),
                  let start = date(in: prior, key: QueueMetadata.startsAt), start <= now,
                  let fire = prior.triggerNextDate, fire > now else { continue }
            let slot = WeeklySlot(date: nominal, calendar: calendar)
            let stillScheduled = datedSources[source].map { abs($0.timeIntervalSince(nominal)) < 0.001 } == true
                || finishedTimerIDs.contains(source)
                || weekly[slot, default: []].contains { $0.id == source }
            guard stillScheduled else { continue }
            started.append(Delivery(date: fire, kind: kind, request: prior))
            let minute = minuteStart(of: nominal, calendar: calendar)
            let end = date(in: prior, key: QueueMetadata.endsAt) ?? fire
            startedUntil[minute] = max(startedUntil[minute] ?? fire, end)
        }
        let startedIDs = Set(started.map { $0.request.identifier })
        let exceptionDates = dated.keys.filter { $0 <= planningEnd } + Array(startedUntil.keys)
        let exceptionSlots = Set(exceptionDates.map { WeeklySlot(date: $0, calendar: calendar) })

        var repeating: [RepeatingSignal: Set<Int>] = [:]
        let dayStart = Date(timeIntervalSinceReferenceDate: 0)
        for (slot, signals) in weekly {
            if exceptionSlots.contains(slot) {
                // A repeating calendar trigger cannot exclude a date. Expand only affected weekday/time slots.
                var cursor = now
                while let date = calendar.nextDate(after: cursor, matching: slot.components, matchingPolicy: .strict),
                      date <= planningEnd {
                    for signal in signals {
                        let id = "\(signal.id).at.\(Int(date.timeIntervalSince1970))"
                        dated[date, default: []].append(Occurrence(signal: signal, nominalDate: date, identifier: id))
                    }
                    cursor = date
                }
            } else {
                let time = dayStart.addingTimeInterval(Double(slot.minuteOfDay * 60))
                let occurrences = signals.map { Occurrence(signal: $0, nominalDate: time, identifier: $0.id) }
                let ordered = orderedQueue(occurrences)
                var cursor = time
                for occurrence in ordered {
                    let seconds = Int(cursor.timeIntervalSince(dayStart))
                    let key = RepeatingSignal(signal: occurrence.signal, secondOfDay: seconds)
                    repeating[key, default: []].insert(slot.weekday)
                    cursor = nextAvailableTime(after: cursor, duration: duration(of: occurrence.signal.sound))
                }
            }
        }

        var deliveries: [Delivery] = []
        for (entry, weekdays) in repeating {
            let localSecond = entry.secondOfDay % (24 * 60 * 60)
            let dayOffset = entry.secondOfDay / (24 * 60 * 60)
            var components = DateComponents(hour: localSecond / 3600, minute: (localSecond / 60) % 60, second: localSecond % 60)
            for weekday in weekdays.count == 7 ? [nil] : weekdays.sorted().map(Optional.some) {
                components.weekday = weekday.map { ($0 - 1 + dayOffset) % 7 + 1 }
                let id = weekday.map { "\(entry.signal.id).\($0)" } ?? entry.signal.id
                let alert = request(entry.signal, id: id, components: components, repeats: true)
                deliveries.append(Delivery(date: alert.triggerNextDate ?? .distantFuture, kind: entry.signal.kind, request: alert))
            }
        }

        var nextStart = max(now, startedUntil.values.max() ?? now)
        for minute in dated.keys.sorted() {
            let pending = dated[minute, default: []].filter { !startedIDs.contains($0.identifier) }
            let queue = orderedQueue(pending)
            var cursor = max(nextStart, startedUntil[minute] ?? minute)
            var start: Date?
            for occurrence in queue {
                let fire = roundedUp(max(cursor, occurrence.nominalDate))
                if start == nil { start = fire }
                cursor = nextAvailableTime(after: fire, duration: duration(of: occurrence.signal.sound))
                let components = calendar.dateComponents([.year, .month, .day, .hour, .minute, .second], from: fire)
                let alert = request(occurrence.signal, id: occurrence.identifier, components: components, repeats: false,
                                    metadata: [
                                        QueueMetadata.source: occurrence.signal.id,
                                        QueueMetadata.kind: occurrence.signal.kind.rawValue,
                                        QueueMetadata.nominal: occurrence.nominalDate.timeIntervalSince1970,
                                        QueueMetadata.startsAt: (start ?? fire).timeIntervalSince1970,
                                        QueueMetadata.endsAt: cursor.timeIntervalSince1970
                                    ])
                deliveries.append(Delivery(date: fire, kind: occurrence.signal.kind, request: alert))
            }
            nextStart = cursor
        }

        let available = max(0, 64 - (pending.count - managed.count))
        let ordered = deliveries.sorted {
            ($0.kind.rawValue, $0.date, $0.request.identifier) < ($1.kind.rawValue, $1.date, $1.request.identifier)
        }
        let planned = (started + ordered).prefix(available).map(\.request)
        let identifiers = Set(planned.map(\.identifier))
        center.removePendingNotificationRequests(withIdentifiers: managed.map(\.identifier).filter { !identifiers.contains($0) })
        for request in planned {
            if let prior = pendingByID[request.identifier],
               prior.trigger == request.trigger,
               prior.content.title == request.content.title,
               prior.content.sound == request.content.sound,
               NSDictionary(dictionary: prior.content.userInfo).isEqual(to: request.content.userInfo) {
                continue
            }
            try? await center.add(request)
        }
    }

    private static func orderedQueue(_ occurrences: [Occurrence]) -> [Occurrence] {
        let skipHourly = occurrences.contains { $0.signal.kind != .hourly }
        return occurrences.filter { !skipHourly || $0.signal.kind != .hourly }.sorted {
            ($0.signal.kind.rawValue, $0.nominalDate, $0.identifier) < ($1.signal.kind.rawValue, $1.nominalDate, $1.identifier)
        }
    }

    private static func minuteStart(of date: Date, calendar: Calendar) -> Date {
        calendar.dateInterval(of: .minute, for: date)?.start ?? date
    }

    private static func roundedUp(_ date: Date) -> Date {
        Date(timeIntervalSince1970: ceil(date.timeIntervalSince1970))
    }

    private static func nextAvailableTime(after date: Date, duration: TimeInterval) -> Date {
        date.addingTimeInterval(ceil(duration) + 1)
    }

    private static func date(in request: UNNotificationRequest, key: String) -> Date? {
        (request.content.userInfo[key] as? Double).map { Date(timeIntervalSince1970: $0) }
    }

    private static func isManaged(_ identifier: String) -> Bool {
        identifier == "dashboard.alarm" || identifier.hasPrefix("dashboard.alarm.")
            || identifier == "dashboard.timer" || identifier.hasPrefix("dashboard.timer.")
            || identifier.hasPrefix("dashboard.calendar.") || identifier.hasPrefix("dashboard.hourlyChime.")
            || identifier.hasPrefix("dashboard.intervalChime.")
    }

}

extension DashboardAlarm {
    var notificationPrefix: String { "dashboard.alarm.\(id.uuidString)" }

    func overlapsSchedule(with other: Self, now: Date, calendar: Calendar) -> Bool {
        guard id != other.id, hour == other.hour, minute == other.minute else { return false }
        if !weekdays.isEmpty && !other.weekdays.isEmpty {
            return !weekdays.isDisjoint(with: other.weekdays)
        }

        let once = weekdays.isEmpty ? self : other
        let remaining = weekdays.isEmpty ? other : self
        guard let date = once.nextOnceDate(after: now, calendar: calendar), date >= now else { return false }
        return remaining.matches(date, now: now, calendar: calendar)
    }

    fileprivate func nextOnceDate(after now: Date, calendar: Calendar) -> Date? {
        scheduledDate ?? calendar.nextDate(
            after: now, matching: DateComponents(hour: hour, minute: minute, second: 0), matchingPolicy: .strict
        )
    }

    func matches(_ date: Date, now: Date = Date(), calendar: Calendar = .current) -> Bool {
        if weekdays.isEmpty {
            return nextOnceDate(after: now, calendar: calendar)
                .map { $0 >= now && calendar.isDate($0, equalTo: date, toGranularity: .minute) } ?? false
        }
        let parts = calendar.dateComponents([.hour, .minute, .weekday], from: date)
        return parts.hour == hour && parts.minute == minute && parts.weekday.map(weekdays.contains) == true
    }
}

extension HourlyChimeSettings {
    var activeHours: Set<Int> {
        enabled && (announcementEnabled || (ringtoneEnabled && !soundName.isEmpty)) ? hours : []
    }
}

private extension UNNotificationRequest {
    var triggerNextDate: Date? {
        if let calendar = trigger as? UNCalendarNotificationTrigger { return calendar.nextTriggerDate() }
        return (trigger as? UNTimeIntervalNotificationTrigger)?.nextTriggerDate()
    }
}

extension View {
    func reminderConflictAlert(_ presented: Binding<Bool>, onSave: @escaping () -> Void) -> some View {
        saveConflictConfirmation(
            presented,
            messages: [ReminderConflicts.priorityConflictMessage],
            onSave: onSave
        )
    }

    func saveConflictConfirmation(
        _ presented: Binding<Bool>,
        messages: [LocalizedStringKey],
        onSave: @escaping () -> Void
    ) -> some View {
        modifier(SaveConflictConfirmation(isPresented: presented, messages: messages, onSave: onSave))
    }
}

private struct SaveConflictConfirmation: ViewModifier {
    @Binding var isPresented: Bool
    let messages: [LocalizedStringKey]
    let onSave: () -> Void
    @State private var confirmed = false

    func body(content: Content) -> some View {
        content.sheet(isPresented: $isPresented, onDismiss: finish) {
            NavigationStack {
                ScrollView {
                    VStack(alignment: .leading, spacing: 12) {
                        ForEach(messages.indices, id: \.self) { index in
                            Text(messages[index])
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding()
                }
                .navigationTitle("Reminder Time Conflict")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Cancel", role: .cancel) { isPresented = false }
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Save") {
                            confirmed = true
                            isPresented = false
                        }
                        .saveButtonAppearance()
                        .keyboardShortcut(.defaultAction)
                    }
                }
            }
            .presentationDetents([.medium, .large])
        }
    }

    private func finish() {
        guard confirmed else { return }
        confirmed = false
        onSave()
    }
}
