import SwiftUI

struct IntervalChimeEditor: View {
    @ObservedObject var store: AlarmTimerStore
    let onClose: () -> Void
    @State private var editingRule: IntervalChimeRule?
    @State private var error: Error?
    @Environment(\.dismiss) private var dismiss
    @Environment(\.locale) private var locale

    var body: some View {
        let rules = store.intervalChime.rules
        List {
            Section {
                Button {
                    editingRule = IntervalChimeRule()
                } label: {
                    Label("Add Plan", systemImage: "plus")
                }
            }
            Section {
                ForEach(rules) { rule in
                    HStack {
                        Button {
                            editingRule = rule
                        } label: {
                            VStack(alignment: .leading, spacing: 4) {
                                HStack(spacing: 6) {
                                    if rule.layers.contains(where: { $0.activeMinutes > 0 && $0.soundSettings.announcementEnabled }) {
                                        Image(systemName: "person.wave.2")
                                            .foregroundStyle(.secondary)
                                            .accessibilityLabel("Voice Announcement")
                                    }
                                    Text(verbatim: "\(intervalChimeClockLabel(rule.start)) --> \(intervalChimeClockLabel(rule.end))")
                                        .font(.title3.weight(.semibold))
                                        .monospacedDigit()
                                }
                                Text(verbatim: rule.layers.map { intervalChimeClockLabel($0.minutes) }.joined(separator: " -> "))
                                    .monospacedDigit()
                                weekdaySummary(rule.activeWeekdays)
                            }
                            .font(.subheadline)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        Toggle("Multi-Point Recurring Reminder", isOn: enabledBinding(for: rule.id))
                            .toggleStyle(SettingsSwitchStyle(showsLabel: false))
                    }
                }
                .onDelete { offsets in
                    let ids = Set(offsets.compactMap { rules.indices.contains($0) ? rules[$0].id : nil })
                    updateSettings { settings in
                        settings.rules.removeAll { ids.contains($0.id) }
                    }
                }
            } header: {
                Text("Multi-Period Recurring Plans")
            } footer: {
                Text("iOS limits pending notifications. If the limit is reached, some recurring reminders are skipped.")
            }
        }
        .navigationTitle("Multi-Point Recurring Reminder")
        .navigationBarTitleDisplayMode(.inline)
        .disabled(store.isSavingIntervalChime)
        .navigationBarBackButtonHidden()
        .interactiveDismissDisabled(store.isSavingIntervalChime)
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                Button {
                    dismiss()
                } label: {
                    Label("Back", systemImage: "chevron.left")
                        .settingsTextColor()
                }
                .disabled(store.isSavingIntervalChime)
            }
            ToolbarItem(placement: .topBarTrailing) {
                if store.isSavingIntervalChime {
                    ProgressView()
                } else {
                    Button(action: onClose) {
                        Label("Close", systemImage: "chevron.down")
                            .labelStyle(.iconOnly)
                            .settingsTextColor()
                    }
                }
            }
        }
        .sheet(item: $editingRule) { rule in
            IntervalChimeRuleEditor(store: store, rule: rule)
                .settingsAppearance()
        }
        .intervalChimeError($error)
    }

    private func enabledBinding(for id: IntervalChimeRule.ID) -> Binding<Bool> {
        Binding(
            get: { store.intervalChime.rules.first { $0.id == id }?.enabled ?? false },
            set: { enabled in
                updateSettings { settings in
                    guard let index = settings.rules.firstIndex(where: { $0.id == id }) else { return }
                    settings.rules[index].enabled = enabled
                }
            }
        )
    }

    private func weekdaySummary(_ weekdays: Set<Int>) -> some View {
        let labels = intervalChimeWeekdays(locale: locale)
            .filter { weekdays.contains($0.day) }
            .map(\.label)
        return Group {
            if labels.isEmpty {
                Text("No Active Weekdays")
            } else {
                Text(verbatim: labels.joined(separator: " · "))
            }
        }
        .font(.caption)
        .foregroundStyle(.secondary)
    }

    private func updateSettings(_ update: @escaping (inout IntervalChimeSettings) -> Void) {
        Task {
            let current = store.intervalChime
            var settings = current
            update(&settings)
            guard settings != current else { return }
            do {
                try await store.saveIntervalChime(settings)
            } catch {
                self.error = error
            }
        }
    }
}

private struct IntervalChimeWeekday {
    let day: Int
    let label: String
}

private func intervalChimeWeekdays(locale: Locale) -> [IntervalChimeWeekday] {
    let formatter = DateFormatter()
    formatter.locale = locale
    let symbols = formatter.shortStandaloneWeekdaySymbols ?? []
    var calendar = Calendar.current
    calendar.locale = locale
    return (0..<7).map { offset in
        let index = (calendar.firstWeekday - 1 + offset) % 7
        return IntervalChimeWeekday(day: index + 1, label: symbols.indices.contains(index) ? symbols[index] : "\(index + 1)")
    }
}

private func intervalChimeClockLabel(_ minutes: Int) -> String {
    String(format: "%02d:%02d", minutes / 60, minutes % 60)
}

private func intervalChimeTimeLabel(_ minute: Int, locale: Locale) -> String {
    let formatter = DateFormatter()
    formatter.locale = locale
    formatter.timeZone = .gmt
    formatter.timeStyle = .short
    return formatter.string(from: intervalChimeDate(minute))
}

private struct IntervalChimeRuleEditor: View {
    private enum TimeWindowPreset: Hashable {
        case morning
        case afternoon

        var defaultHours: ClosedRange<Int> {
            switch self {
            case .morning: IntervalChimeRule.morningStartHour...12
            case .afternoon: 13...19
            }
        }
    }

    private let periodTitles: [LocalizedStringKey] = ["First Period", "Second Period", "Third Period"]
    let store: AlarmTimerStore
    @State private var rule: IntervalChimeRule
    @State private var timeWindowPreset: TimeWindowPreset
    @State private var timeWindowDrafts: [TimeWindowPreset: (start: Int, end: Int)] = [:]
    @State private var showInvalidTimeWindow = false
    @State private var showTimeConflict = false
    @State private var isSaving = false
    @State private var error: Error?
    @Environment(\.dismiss) private var dismiss
    @Environment(\.locale) private var locale

    init(store: AlarmTimerStore, rule: IntervalChimeRule) {
        self.store = store
        _rule = State(initialValue: rule)
        _timeWindowPreset = State(initialValue: rule.start < 12 * 60 ? .morning : .afternoon)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Active Weekdays") {
                    weekdays
                }
                Section {
                    ForEach(rule.layers.indices, id: \.self) { index in
                        periodRow(index)
                    }
                    Stepper(value: Binding(
                        get: { rule.repeatLimit ?? 0 },
                        set: { rule.repeatLimit = $0 == 0 ? nil : $0 }
                    ), in: 0...(IntervalChimeRule.minutesPerDay - 1)) {
                        if let limit = rule.repeatLimit {
                            Text("Repeat count: \(limit)")
                        } else {
                            Text("Repeat count: Unlimited")
                        }
                    }
                } header: {
                    Text("Periods")
                } footer: {
                    Text("Time per cycle: \(rule.cycleMinutes) min")
                    Text("Alarms are scheduled at the start of each enabled period, beginning at the plan start. Periods set to zero are skipped.")
                    Text("Chimes stop when the repeat count is reached or the end time arrives, whichever comes first.")
                }
                Section {
                    Picker("Time Window", selection: Binding(
                        get: { timeWindowPreset },
                        set: selectTimeWindow
                    )) {
                        Text("Morning Time Window").tag(TimeWindowPreset.morning)
                        Text("Afternoon Time Window").tag(TimeWindowPreset.afternoon)
                    }
                    .pickerStyle(.segmented)
                    timeRow("Start Time", minute: $rule.start)
                    timeRow("End Time", minute: $rule.end)
                } header: {
                    Text("Time Window")
                } footer: {
                    Text("Complete cycles: \(rule.completedCycles)")
                    Text("An end time earlier than the start time is on the following day.")
                }
            }
            .navigationTitle(Text(verbatim: "\(intervalChimeClockLabel(rule.start)) --> \(intervalChimeClockLabel(rule.end))"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Back") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save", action: checkBeforeSaving)
                        .saveButtonAppearance()
                }
            }
            .alert("Start and end times must be different.", isPresented: $showInvalidTimeWindow) {
                Button("OK", role: .cancel) {}
            }
            .saveConflictConfirmation(
                $showTimeConflict,
                messages: ["This plan’s time range overlaps or shares an endpoint with an existing plan. Save anyway?"],
                onSave: save
            )
        }
        .disabled(isSaving)
        .interactiveDismissDisabled(isSaving)
        .announcementPreparationOverlay(isPresented: isSaving && rule.layers.contains {
            $0.activeMinutes > 0 && $0.soundSettings.announcementEnabled
        })
        .intervalChimeError($error)
    }

    private func periodRow(_ index: Int) -> some View {
        let title = periodTitles[index]
        let period = rule.layers[index]
        return HStack {
            NavigationLink {
                IntervalChimePeriodEditor(title: title, periodIndex: index, period: $rule.layers[index])
            } label: {
                LabeledContent {
                    Text(Duration.seconds(period.minutes * 60).formatted(
                        .units(allowed: [.hours, .minutes], width: .abbreviated, zeroValueUnits: .show(length: 1))
                            .locale(locale)
                    ))
                } label: {
                    HStack(spacing: 6) {
                        if period.soundSettings.announcementEnabled {
                            Image(systemName: "person.wave.2")
                                .foregroundStyle(.secondary)
                                .accessibilityLabel("Voice Announcement")
                        }
                        if index > 1 && period.name.isEmpty {
                            Text(title)
                        } else {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(verbatim: period.displayName(periodIndex: index, locale: locale)).lineLimit(1)
                                Text(title).font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            }
            Toggle(title, isOn: $rule.layers[index].enabled)
                .toggleStyle(SettingsSwitchStyle(showsLabel: false))
        }
    }

    private var weekdays: some View {
        let symbols = intervalChimeWeekdays(locale: locale)
        return HStack {
            ForEach(symbols, id: \.day) { weekday in
                let day = weekday.day
                let selected = rule.activeWeekdays.contains(day)
                Button {
                    var weekdays = rule.activeWeekdays
                    if selected { weekdays.remove(day) }
                    else { weekdays.insert(day) }
                    rule.weekdays = weekdays
                } label: {
                    Text(weekday.label)
                        .font(.caption)
                        .frame(maxWidth: .infinity, minHeight: 32)
                        .background(selected ? Color.accentColor.opacity(0.22) : Color.clear, in: RoundedRectangle(cornerRadius: 8))
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
    }

    private func selectTimeWindow(_ preset: TimeWindowPreset) {
        guard preset != timeWindowPreset else { return }
        timeWindowDrafts[timeWindowPreset] = (rule.start, rule.end)
        let hours = preset.defaultHours
        let window = timeWindowDrafts[preset] ?? (start: hours.lowerBound * 60, end: hours.upperBound * 60)
        rule.start = window.start
        rule.end = window.end
        timeWindowPreset = preset
    }

    private func checkBeforeSaving() {
        guard rule.start != rule.end else {
            showInvalidTimeWindow = true
            return
        }
        if store.intervalChime.rules.contains(where: { $0.id != rule.id && rule.overlapsTimeWindow(with: $0) }) {
            showTimeConflict = true
        } else {
            save()
        }
    }

    private func save() {
        guard !isSaving else { return }
        isSaving = true
        Task {
            defer { isSaving = false }
            do {
                guard try await store.saveIntervalChimeRule(rule) else { return }
                dismiss()
            } catch {
                self.error = error
            }
        }
    }

    private func timeRow(_ title: LocalizedStringKey, minute: Binding<Int>) -> some View {
        NavigationLink {
            IntervalChimeTimeEditor(minutes: minute) { draft in
                DatePicker(title, selection: time(draft), displayedComponents: .hourAndMinute)
                    .datePickerStyle(.wheel)
                    .labelsHidden()
                    .environment(\.timeZone, .gmt)
                    .frame(maxWidth: 220)
                    .frame(maxWidth: .infinity)
            }
            .navigationTitle(title)
        } label: {
            LabeledContent {
                Text(intervalChimeTimeLabel(minute.wrappedValue, locale: locale))
            } label: {
                Text(title)
            }
        }
    }

    private func time(_ minute: Binding<Int>) -> Binding<Date> {
        Binding {
            intervalChimeDate(minute.wrappedValue)
        } set: { date in
            var calendar = Calendar.current
            calendar.timeZone = .gmt
            let components = calendar.dateComponents([.hour, .minute], from: date)
            minute.wrappedValue = (components.hour ?? 0) * 60 + (components.minute ?? 0)
        }
    }
}

private struct IntervalChimePeriodEditor: View {
    let title: LocalizedStringKey
    let periodIndex: Int
    @Binding private var period: IntervalChimeRule.Layer
    @State private var draft: IntervalChimeRule.Layer
    @Environment(\.dismiss) private var dismiss
    @Environment(\.locale) private var locale

    init(
        title: LocalizedStringKey,
        periodIndex: Int,
        period: Binding<IntervalChimeRule.Layer>
    ) {
        self.title = title
        self.periodIndex = periodIndex
        _period = period
        var draft = period.wrappedValue
        draft.name = draft.customName(periodIndex: periodIndex)
        _draft = State(initialValue: draft)
    }

    var body: some View {
        Form {
            Section {
                HStack {
                    Text("Name:")
                        .accessibilityHidden(true)
                    TextField("Period Name", text: $draft.name, prompt: Text(verbatim:
                        IntervalChimeRule.Layer.defaultName(periodIndex: periodIndex, locale: locale)
                    ))
                        .padding(12)
                        .background(Color.primary.opacity(0.055), in: RoundedRectangle(cornerRadius: 12))
                }
                IntervalChimeDurationPicker(minutes: $draft.minutes)
            }
            Section {
                Toggle("Ringtone", isOn: $draft.soundSettings.ringtoneEnabled)
                    .toggleStyle(SettingsSwitchStyle())
                if draft.soundSettings.ringtoneEnabled {
                    SoundPickerControl(title: "Ringtone", selection: draft.soundSettings.soundName) {
                        draft.soundSettings.soundName = $0
                    }
                }
                Toggle("Announcement", isOn: $draft.soundSettings.announcementEnabled)
                    .toggleStyle(SettingsSwitchStyle())
                if draft.soundSettings.announcementEnabled {
                    TextField("Announcement", text: Binding(
                        get: { draft.soundSettings.customPeriodAnnouncement ?? "" },
                        set: { draft.soundSettings.customPeriodAnnouncement = $0.isEmpty ? nil : $0 }
                    ), prompt: Text(verbatim: draft.announcementText(periodIndex: periodIndex, locale: locale, quoteName: true)),
                    axis: .vertical)
                    .padding(12)
                    .background(Color.primary.opacity(0.055), in: RoundedRectangle(cornerRadius: 12))
                }
            } footer: {
                Text("When a ringtone is selected, speech starts 3 seconds after it begins.")
                    .settingsTextColor()
            }
        }
        .navigationTitle(Text(title))
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("Save") {
                    draft.name = draft.name.trimmingCharacters(in: .whitespacesAndNewlines)
                    period = draft
                    dismiss()
                }
                .saveButtonAppearance()
            }
        }
    }
}

private struct IntervalChimeTimeEditor<Content: View>: View {
    @Binding private var minutes: Int
    @State private var draftMinutes: Int
    @Environment(\.dismiss) private var dismiss
    private let content: (Binding<Int>) -> Content

    init(minutes: Binding<Int>, @ViewBuilder content: @escaping (Binding<Int>) -> Content) {
        _minutes = minutes
        _draftMinutes = State(initialValue: minutes.wrappedValue)
        self.content = content
    }

    var body: some View {
        content($draftMinutes)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        minutes = draftMinutes
                        dismiss()
                    }
                    .saveButtonAppearance()
                }
            }
    }
}

extension View {
    func intervalChimeError(_ error: Binding<Error?>) -> some View {
        alert("Unable to Save Multi-Point Recurring Reminder", isPresented: Binding(
            get: { error.wrappedValue != nil },
            set: { if !$0 { error.wrappedValue = nil } }
        )) {
            Button("OK", role: .cancel) { error.wrappedValue = nil }
        } message: {
            if error.wrappedValue is AlarmTimerStore.HourlyChimeError {
                Text("Allow notifications and sounds for Home Dashboard in Settings.")
            } else if error.wrappedValue is AlarmTimerStore.IntervalChimeSaveError {
                Text("Open the plan and tap Save to prepare its announcement.")
            } else if let failure = error.wrappedValue as? AnnouncementAudio.Failure {
                Text(failure == .tooLong
                     ? "Shorten the announcement so the full alert is under 30 seconds."
                     : "The announcement audio could not be prepared.")
            } else {
                Text("Check the ringtone and try again.")
            }
        }
    }
}

private struct IntervalChimeDurationPicker: View {
    @Binding var minutes: Int

    var body: some View {
        HStack {
            VStack {
                Text("Hours")
                Picker("Hours", selection: Binding(
                    get: { minutes / 60 },
                    set: { minutes = $0 * 60 + minutes % 60 }
                )) {
                    ForEach(0..<24) { hour in
                        Text(hour, format: .number).tag(hour)
                    }
                }
            }
            VStack {
                Text("Minutes")
                Picker("Minutes", selection: Binding(
                    get: { minutes % 60 },
                    set: { minutes = minutes / 60 * 60 + $0 }
                )) {
                    ForEach(0..<60) { minute in
                        Text(minute, format: .number).tag(minute)
                    }
                }
            }
        }
        .pickerStyle(.wheel)
        .labelsHidden()
        .frame(maxWidth: 136)
        .frame(maxWidth: .infinity)
        .padding()
    }
}
