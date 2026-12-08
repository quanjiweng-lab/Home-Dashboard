import CloudKit
import Combine
import OSLog
import SwiftUI
import UserNotifications

struct CalendarReminder: Identifiable, Codable, Equatable {
    var id = UUID()
    var date: Date
    var title = ""
    var enabled = true
    var spoken = false
    var soundName = DashboardAlertSound.digitalRingtone

    var notificationID: String { Self.notificationID(for: id) }

    static func notificationID(for id: UUID) -> String { "dashboard.calendar.\(id.uuidString)" }

    var notificationRingtone: String {
        soundName.isEmpty || AnnouncementAudio.ringtoneURL(named: soundName) != nil
            ? soundName : DashboardAlertSound.digitalRingtone
    }

    func announcement(locale: Locale) -> String {
        let formatter = DateFormatter()
        formatter.locale = locale
        formatter.dateStyle = .long
        formatter.timeStyle = .short
        let time = formatter.string(from: date)
        return String(localized: LocalizedStringResource("It's \(time). Today's event is \(title).", locale: locale))
    }
}

private enum CalendarReminderChange: Codable {
    case importLocal([CalendarReminder], customOrder: Bool)
    case save(CalendarReminder)
    case delete(UUID)
    case reorder([UUID])
}

private struct CalendarReminderSnapshot: Codable, Equatable {
    var items: [CalendarReminder] = []
    var customOrder = false
    var deletedIDs: Set<UUID> = []
    var appliedSequences: [UUID: Int] = [:]

    var orderedItems: [CalendarReminder] {
        customOrder ? items : items.sorted { $0.date < $1.date }
    }

    mutating func apply(_ change: CalendarReminderChange) {
        switch change {
        case let .importLocal(legacyItems, usesCustomOrder):
            let knownIDs = Set(items.map(\.id)).union(deletedIDs)
            let newItems = legacyItems.filter { !knownIDs.contains($0.id) }
            if items.isEmpty, !newItems.isEmpty { customOrder = usesCustomOrder }
            items.append(contentsOf: newItems)
        case let .save(item):
            guard !deletedIDs.contains(item.id) else { return }
            if let index = items.firstIndex(where: { $0.id == item.id }) {
                items[index] = item
            } else {
                items.append(item)
            }
        case let .delete(id):
            items.removeAll { $0.id == id }
            deletedIDs.insert(id)
        case let .reorder(ids):
            var reordered = orderedItems
            let byID = Dictionary(uniqueKeysWithValues: reordered.map { ($0.id, $0) })
            let selected = Set(ids)
            let indices = reordered.indices.filter { selected.contains(reordered[$0].id) }
            for (index, item) in zip(indices, ids.compactMap { byID[$0] }) {
                reordered[index] = item
            }
            items = reordered
            customOrder = true
        }
    }
}

@MainActor
final class CalendarReminderStore: ObservableObject {
    static let shared = CalendarReminderStore()
    static let subscriptionID = "CalendarReminders-changes-v1"

    private static let recordType = "CalendarReminders"

    private struct LocalState: Codable {
        var clientID = UUID()
        var accountID: String?
        var snapshot = CalendarReminderSnapshot()
        var pending: [CalendarReminderChange] = []
    }

    private enum SyncError: Error {
        case missingPayload
    }

    @Published private(set) var items: [CalendarReminder]
    private let stateKey = "calendar.reminders.cloudState.v1"
    private let container = CKContainer(identifier: "iCloud.com.quanjiweng1.HomeDashboard")
    private let recordID = CKRecord.ID(recordName: "CalendarReminders-v1")
    private let logger = Logger(subsystem: "com.quanjiweng1.HomeDashboard", category: "CalendarSync")
    private var state: LocalState
    private var syncTask: Task<Bool, Never>?
    private var syncRequestedByPush = false
    private var subscriptionVerified = false
    private var nextSubscriptionAttempt = Date.distantPast
    private var updates: [UUID: Task<Void, Never>] = [:]

    private init() {
        let defaults = UserDefaults.standard
        if let data = defaults.data(forKey: stateKey),
           let stored = try? JSONDecoder().decode(LocalState.self, from: data) {
            state = stored
        } else {
            let legacy = defaults.data(forKey: "calendar.reminders")
                .flatMap { try? JSONDecoder().decode([CalendarReminder].self, from: $0) } ?? []
            let customOrder = defaults.bool(forKey: "calendar.reminders.usesCustomOrder")
            var initial = LocalState()
            if !legacy.isEmpty {
                let migration = CalendarReminderChange.importLocal(legacy, customOrder: customOrder)
                initial.snapshot.apply(migration)
                initial.pending.append(migration)
            }
            state = initial
        }
        items = state.snapshot.items
        persist()
        for item in items where item.date > Date() {
            updateNotification(item, prepareAnnouncement: true)
        }
        // Reconcile deletions if the app stopped after saving state but before cancelling alerts.
        let deletedNotificationIDs = state.snapshot.deletedIDs.map { CalendarReminder.notificationID(for: $0) }
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: deletedNotificationIDs)
    }

    func save(_ item: CalendarReminder) {
        apply(.save(item))
        updateNotification(item)
    }

    func delete(_ item: CalendarReminder) {
        apply(.delete(item.id))
        updateNotification(item)
    }

    func displayedItems(for date: Date, granularity: Calendar.Component) -> [CalendarReminder] {
        let calendar = Calendar.current
        return state.snapshot.orderedItems.filter { calendar.isDate($0.date, equalTo: date, toGranularity: granularity) }
    }

    func moveItems(from source: IndexSet, to destination: Int, for date: Date, granularity: Calendar.Component) {
        var visibleItems = displayedItems(for: date, granularity: granularity)
        visibleItems.move(fromOffsets: source, toOffset: destination)
        apply(.reorder(visibleItems.map(\.id)))
    }

    private func apply(_ change: CalendarReminderChange) {
        state.snapshot.apply(change)
        state.pending.append(change)
        publish()
        sync()
    }

    private func persist() {
        if let data = try? JSONEncoder().encode(state) {
            UserDefaults.standard.set(data, forKey: stateKey)
        }
    }

    private func publish() {
        persist()
        // A reorder may change the sort mode even when the stored array is identical.
        items = state.snapshot.items
    }

    @discardableResult
    func sync(afterPush: Bool = false) -> Task<Bool, Never> {
        if let syncTask {
            if afterPush { syncRequestedByPush = true }
            return syncTask
        }
        let task = Task {
            defer { syncTask = nil }
            do {
                let accountID = try await container.userRecordID().recordName
                guard state.accountID == nil || state.accountID == accountID else { return false }
                if state.accountID == nil {
                    state.accountID = accountID
                    persist()
                }
                repeat {
                    syncRequestedByPush = false
                    do {
                        try await syncOnce()
                    } catch let error as CKError where error.code == .serverRecordChanged {
                        // Rebase pending changes on the winning record.
                        try await Task.sleep(for: .seconds(1))
                        try await syncOnce()
                    }
                    if !subscriptionVerified, Date() >= nextSubscriptionAttempt {
                        await verifySubscription()
                    }
                } while !state.pending.isEmpty || syncRequestedByPush
                return true
            } catch {
                logger.error("Calendar sync failed: \(error.localizedDescription, privacy: .private)")
                return false
            }
        }
        syncTask = task
        return task
    }

    private func verifySubscription() async {
        let database = container.privateCloudDatabase
        nextSubscriptionAttempt = Date().addingTimeInterval(60)
        do {
            do {
                _ = try await database.subscription(for: Self.subscriptionID)
            } catch let error as CKError where error.code == .unknownItem {
                let subscription = CKQuerySubscription(
                    recordType: Self.recordType,
                    predicate: NSPredicate(value: true),
                    subscriptionID: Self.subscriptionID,
                    options: [.firesOnRecordCreation, .firesOnRecordUpdate, .firesOnRecordDeletion]
                )
                let info = CKSubscription.NotificationInfo()
                info.shouldSendContentAvailable = true
                subscription.notificationInfo = info
                _ = try await database.save(subscription)
            }
            subscriptionVerified = true
        } catch {
            logger.error("Calendar subscription failed: \(error.localizedDescription, privacy: .private)")
        }
    }

    private func syncOnce() async throws {
        let database = container.privateCloudDatabase
        let existingRecord: CKRecord?
        do {
            existingRecord = try await database.record(for: recordID)
        } catch let error as CKError where error.code == .unknownItem {
            existingRecord = nil
        }

        let record: CKRecord
        var remote: CalendarReminderSnapshot
        if let existingRecord {
            record = existingRecord
            guard let asset = record["payload"] as? CKAsset, let url = asset.fileURL else {
                throw SyncError.missingPayload
            }
            remote = try JSONDecoder().decode(CalendarReminderSnapshot.self, from: Data(contentsOf: url))
        } else {
            guard !state.pending.isEmpty else { return }
            record = CKRecord(recordType: Self.recordType, recordID: recordID)
            remote = CalendarReminderSnapshot()
        }

        let changes = state.pending
        // The watermark prevents replay after an upload succeeds but its response is lost.
        let acknowledged = state.snapshot.appliedSequences[state.clientID, default: 0]
        let alreadyUploaded = remote.appliedSequences[state.clientID, default: 0]
        let remaining = changes.dropFirst(max(0, alreadyUploaded - acknowledged))
        if !remaining.isEmpty {
            for change in remaining { remote.apply(change) }
            remote.appliedSequences[state.clientID] = acknowledged + changes.count
            let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
            defer { try? FileManager.default.removeItem(at: url) }
            try JSONEncoder().encode(remote).write(to: url, options: .atomic)
            record["payload"] = CKAsset(fileURL: url)
            _ = try await database.save(record)
        }

        state.pending.removeFirst(changes.count)
        for change in state.pending { remote.apply(change) }
        guard !changes.isEmpty || remote != state.snapshot else { return }

        let previous = Dictionary(uniqueKeysWithValues: items.map { ($0.id, $0) })
        let currentIDs = Set(remote.items.map(\.id))
        state.snapshot = remote
        publish()

        for item in items where previous[item.id] != item {
            updateNotification(item, prepareAnnouncement: true)
        }
        for item in previous.values where !currentIDs.contains(item.id) {
            updateNotification(item)
        }
        ReminderConflicts.refresh()
    }

    private func updateNotification(_ item: CalendarReminder, prepareAnnouncement: Bool = false) {
        let prior = updates[item.id]
        prior?.cancel()
        updates[item.id] = Task {
            await prior?.value
            guard !Task.isCancelled else { return }
            defer {
                if !Task.isCancelled {
                    updates[item.id] = nil
                    ReminderConflicts.refresh()
                }
            }
            let center = UNUserNotificationCenter.current()
            guard items.contains(where: { $0.id == item.id }) else {
                AnnouncementAudio.remove(for: item.id)
                return
            }
            guard items.contains(item), item.enabled, item.date > Date(),
                  (try? await center.requestAuthorization(options: [.alert, .sound])) == true,
                  !Task.isCancelled, item.date > Date() else { return }
            if item.spoken, prepareAnnouncement {
                let locale = AppLanguage.currentLocale
                do {
                    try await AnnouncementAudio.prepare(
                        for: item.id, text: item.announcement(locale: locale), ringtone: item.notificationRingtone, locale: locale
                    )
                } catch {
                    if !Task.isCancelled, items.contains(item) { AnnouncementAudio.remove(for: item.id) }
                }
            }
        }
    }
}

enum MainlandHoliday {
    static func names(on date: Date) -> [LocalizedStringKey] {
        var solar = Calendar(identifier: .gregorian)
        solar.timeZone = .current
        let parts = solar.dateComponents([.year, .month, .day], from: date)
        guard let year = parts.year, let month = parts.month, let day = parts.day else { return [] }
        var names: [LocalizedStringKey] = []
        switch (month, day) {
        case (1, 1): names.append("New Year's Day")
        case (5, 1...2): names.append("Labour Day")
        case (10, 1...3): names.append("National Day")
        default: break
        }

        // The standard Qingming day calculation for the 21st century.
        if month == 4, (2000...2099).contains(year) {
            let offset = year - 2000
            let qingming = Int(Double(offset) * 0.2422 + 4.81) - offset / 4
            if day == qingming { names.append("Qingming Festival") }
        }

        var lunar = Calendar(identifier: .chinese)
        lunar.timeZone = solar.timeZone
        let components = lunar.dateComponents([.month, .day, .isLeapMonth], from: date)
        if let tomorrow = solar.date(byAdding: .day, value: 1, to: date) {
            let next = lunar.dateComponents([.month, .day, .isLeapMonth], from: tomorrow)
            if next.month == 1, next.day == 1, next.isLeapMonth != true { names.append("Lunar New Year's Eve") }
        }
        guard components.isLeapMonth != true, let lunarMonth = components.month,
              let lunarDay = components.day else { return names }
        switch (lunarMonth, lunarDay) {
        case (1, 1...3): names.append("Spring Festival")
        case (5, 5): names.append("Dragon Boat Festival")
        case (8, 15): names.append("Mid-Autumn Festival")
        default: break
        }
        return names
    }
}

struct CalendarReminderList: View {
    @ObservedObject var store: CalendarReminderStore
    let region: HolidayRegion
    let granularity: Calendar.Component
    @State var date: Date
    @State private var editing: CalendarReminder?
    @Environment(\.dismiss) private var dismiss
    @Environment(\.locale) private var locale

    var body: some View {
        let calendar = Calendar.current
        let displayedItems = store.displayedItems(for: date, granularity: granularity)
        let interval = calendar.dateInterval(of: granularity, for: date)
        let firstDay = interval?.start ?? calendar.startOfDay(for: date)
        let dayCount = interval.flatMap { calendar.dateComponents([.day], from: $0.start, to: $0.end).day } ?? 1
        let holidays = (0..<dayCount).compactMap { offset -> (date: Date, names: [LocalizedStringKey])? in
            guard let value = calendar.date(byAdding: .day, value: offset, to: firstDay) else { return nil }
            let names = region.names(on: value)
            return names.isEmpty ? nil : (value, names)
        }
        NavigationStack {
            List {
                if granularity == .day {
                    LabeledContent("Date") {
                        Text(date, format: .dateTime.year().month().day()).settingsTextColor()
                    }
                } else {
                    DatePicker("Date", selection: $date, displayedComponents: .date)
                }
                ForEach(displayedItems) { item in
                    HStack {
                        Button { editing = item } label: {
                            VStack(alignment: .leading) {
                                HStack(spacing: 6) {
                                    if item.spoken {
                                        Image(systemName: "person.wave.2")
                                            .foregroundStyle(.secondary)
                                            .accessibilityLabel("Voice Announcement")
                                    }
                                    Text(item.title)
                                }
                                Text(item.date, format: .dateTime.day().hour().minute()).settingsTextColor(light: .secondary)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        Toggle("Reminder", isOn: Binding(
                            get: { item.enabled && item.date > Date() },
                            set: { enabled in
                                var updated = item
                                updated.enabled = enabled
                                store.save(updated)
                            }
                        ))
                        .toggleStyle(SettingsSwitchStyle(showsLabel: false))
                        .disabled(item.date <= Date())
                    }
                    .swipeActions {
                        Button("Delete", role: .destructive) { store.delete(item) }
                    }
                }
                .onMove { source, destination in
                    store.moveItems(from: source, to: destination, for: date, granularity: granularity)
                }
                .onDelete { offsets in
                    for index in offsets where displayedItems.indices.contains(index) {
                        store.delete(displayedItems[index])
                    }
                }
                ForEach(holidays, id: \.date) { holiday in
                    ForEach(holiday.names.indices, id: \.self) { index in
                        LabeledContent { Text(holiday.date, format: .dateTime.month().day()) } label: { Text(holiday.names[index]) }
                            .settingsTextColor(light: .red)
                    }
                }
                Button {
                    let selected = calendar.date(bySettingHour: 6, minute: 10, second: 0, of: date) ?? date
                    let names = Set(store.items.map(\.title))
                    let defaultName = (1...(names.count + 1)).lazy.map { number in
                        String(localized: LocalizedStringResource("Event \(number)", locale: locale))
                    }.first { !names.contains($0) } ?? ""
                    editing = CalendarReminder(date: selected, title: defaultName)
                } label: {
                    Label {
                        Text("Add Event").settingsTextColor()
                    } icon: {
                        Image(systemName: "plus")
                            .foregroundStyle(Color.green)
                    }
                }
            }
            .safeAreaInset(edge: .top, spacing: 0) {
                NotificationSoundDurationWarning(
                    message: "Due to system limitations, event reminder sounds can play for a maximum of 30 seconds."
                )
            }
            .navigationTitle("Calendar Events")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    EditButton().settingsTextColor()
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button { dismiss() } label: {
                        Label("Close", systemImage: "chevron.down")
                            .labelStyle(.iconOnly)
                            .settingsTextColor()
                    }
                }
            }
            .sheet(item: $editing) { item in
                CalendarReminderEditor(store: store, item: item)
                    .settingsAppearance()
            }
        }
    }
}

private struct CalendarReminderEditor: View {
    @ObservedObject var store: CalendarReminderStore
    @State var item: CalendarReminder
    @FocusState private var isTitleFocused: Bool
    @State private var requestedInitialTitleFocus = false
    @State private var confirmingConflict = false
    @State private var saving = false
    @State private var showError = false
    @Environment(\.dismiss) private var dismiss
    @Environment(\.locale) private var locale

    private var announcement: String { item.announcement(locale: locale) }
    private var isNewEvent: Bool { !store.items.contains { $0.id == item.id } }
    private var isPreparingAnnouncement: Bool { saving && item.spoken }

    var body: some View {
        NavigationStack {
            Form {
                TextField("Event", text: $item.title)
                    .focused($isTitleFocused)
                    .padding(12)
                    .background(Color.primary.opacity(0.055), in: RoundedRectangle(cornerRadius: 12))
                    .onAppear {
                        guard isNewEvent, !requestedInitialTitleFocus else { return }
                        requestedInitialTitleFocus = true
                        isTitleFocused = true
                    }
                DatePicker("Date and Time", selection: $item.date)
                Toggle("Reminder", isOn: $item.enabled)
                    .toggleStyle(SettingsSwitchStyle())
                Section {
                    SoundPickerControl(title: "Alarm Sound", selection: item.soundName, setSelection: { item.soundName = $0 })
                    Toggle("Announcement", isOn: $item.spoken)
                        .toggleStyle(SettingsSwitchStyle())
                    if item.spoken { Text(announcement).settingsTextColor(light: .secondary) }
                }
                if !isNewEvent {
                    Section {
                        RecordDeleteButton(title: "Delete") {
                            store.delete(item)
                            dismiss()
                        }
                    }
                }
            }
            .disabled(saving)
            .navigationTitle("Calendar Events")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button { dismiss() } label: { Text("Back").settingsTextColor() }.disabled(saving) }
                ToolbarItem(placement: .confirmationAction) {
                    Button {
                        if ReminderConflicts.current.hasConflict(for: item) {
                            confirmingConflict = true
                        } else {
                            save()
                        }
                    } label: {
                        Text("Save")
                    }
                    .saveButtonAppearance()
                    .disabled(saving || item.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
            .reminderConflictAlert($confirmingConflict, onSave: save)
            .alert("Unable to Prepare Announcement", isPresented: $showError) {
                Button("OK", role: .cancel) {}
            }
        }
        .announcementPreparationOverlay(isPresented: isPreparingAnnouncement)
        .interactiveDismissDisabled(saving)
    }

    private func save() {
        guard !saving else { return }
        let text = announcement
        if item.spoken { isTitleFocused = false }
        saving = true
        Task {
            defer { saving = false }
            do {
                if item.spoken {
                    _ = try await AnnouncementAudio.prepare(for: item.id, text: text, ringtone: item.soundName, locale: locale)
                }
                store.save(item)
                dismiss()
            } catch {
                showError = true
            }
        }
    }
}
