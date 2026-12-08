import SwiftUI
import AVFoundation
import Combine
import UIKit
import UniformTypeIdentifiers

// MARK: - Clock card (time comes from the phone's system clock)

struct ClockCard: View {
    @Environment(\.theme) private var theme
    @Environment(\.locale) private var locale
    @Environment(\.scenePhase) private var scenePhase
    @StateObject private var alarms = AlarmTimerStore()
    @State private var showAlarmSheet = false
    @State private var showTimerSheet = false
    @State private var clockTimelineRevision = 0

    let weather: OutdoorWeather?
    let isWide: Bool
    let isPortrait: Bool
    let viewportWidth: CGFloat
    let temperatureUnit: TemperatureUnit
    let manualWeatherIcon: ManualWeatherIcon
    let manualWeatherStyle: WeatherIconStyle
    let subscribeToWeather: (() -> Void)?

    private var isPhonePortrait: Bool {
        isPortrait && UIDevice.current.userInterfaceIdiom == .phone
    }

    private var isPhoneLandscape: Bool {
        !isPortrait && UIDevice.current.userInterfaceIdiom == .phone
    }

    private var weatherIconScale: CGFloat { isPhonePortrait && !isLargePhonePortrait ? 0.80 : 1 }
    private var isWidePortrait: Bool { isWide && isPortrait }
    private var isLargePhonePortrait: Bool { isPhonePortrait && viewportWidth >= 400 }

    var body: some View {
        TimelineView(.everyMinute) { context in
            let now = context.date
            VStack(alignment: .center, spacing: isWide ? 10 : 5) {
                HStack(spacing: 10) {
                    Text(Fmt.numericDate.string(from: now))
                        .lineLimit(isWidePortrait ? 1 : nil)
                        .minimumScaleFactor(isWidePortrait ? 0.6 : 1)
                    if isWide && !isLargePhonePortrait {
                        Text(Fmt.weekday.string(from: now))
                            .font(.system(size: 21, weight: .heavy))
                            .lineLimit(1)
                            .minimumScaleFactor(0.5)
                            .foregroundStyle(theme.cardAccentText)
                            .padding(.horizontal, isWidePortrait ? 8 : 18)
                            .padding(.vertical, 8)
                            .background { weekdayBackground }
                    }
                    Spacer()
                    BatteryIndicator(showsUnavailableLevel: isLargePhonePortrait)
                        .fixedSize(horizontal: true, vertical: false)
                }
                .font((isWide ? Font.title : .title3).weight(.semibold))
                .foregroundStyle(theme.secondary)
                .padding(.horizontal, 10)
                if isWide && !isLargePhonePortrait {
                    HStack(alignment: .center, spacing: 12) {
                        VStack(spacing: 6) {
                            timeText(now, fontSize: isWidePortrait ? 96 : 133)
                                .padding(.vertical, -8)
                            if !isWidePortrait {
                                clockWeatherReadings
                            }
                        }
                        .frame(minWidth: isWidePortrait ? 0 : nil, maxWidth: .infinity)

                        if let subscribeToWeather {
                            Divider()
                                .frame(height: 72)
                                .accessibilityHidden(true)
                            offlineWeatherDisplay(subscribe: subscribeToWeather)
                        } else if let weather {
                            Divider()
                                .frame(height: 72)
                                .accessibilityHidden(true)
                            VStack(spacing: 4) {
                                AdaptiveWeatherView(symbolName: weather.symbolName, theme: theme, height: isWidePortrait ? 56 : 84,
                                                    severity: weather.severity, symbolPointSize: isWidePortrait ? 56 : 84)
                                Text(LocalizedStringKey(weather.currentWeatherLabelConditionKey ?? weather.conditionText))
                                    .font(.headline.weight(.semibold))
                                    .lineLimit(2)
                                    .minimumScaleFactor(0.6)
                                    .multilineTextAlignment(.center)
                            }
                            .frame(minWidth: isWidePortrait ? 0 : 92, idealWidth: isWidePortrait ? 72 : 136, maxWidth: isWidePortrait ? 72 : 136)
                            .foregroundStyle(theme.secondary)
                        }
                    }
                    .padding(.horizontal, 10)
                    if isWidePortrait {
                        clockWeatherReadings
                    }
                } else {
                    HStack(spacing: 10) {
                        timeText(now, fontSize: isLargePhonePortrait ? 90 : 66)
                            .padding(.vertical, -7)
                        if !isPhonePortrait && !isPhoneLandscape, let subscribeToWeather {
                            offlineWeatherDisplay(subscribe: subscribeToWeather)
                        }
                    }
                    .frame(maxWidth: .infinity)
                    clockWeatherReadings
                    HStack(alignment: .center, spacing: 10) {
                        Text(Fmt.weekday.string(from: now))
                            .lineLimit(1)
                            .font(.system(size: 18, weight: .heavy))
                            .foregroundStyle(theme.cardAccentText)
                            .padding(.horizontal, 18)
                            .padding(.vertical, 5)
                            .background { weekdayBackground }
                            .minimumScaleFactor(0.3)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        if let subscribeToWeather, isPhonePortrait || isPhoneLandscape {
                            offlineWeatherDisplay(subscribe: subscribeToWeather)
                        } else if let weather {
                            Label {
                                Text(LocalizedStringKey(weather.currentWeatherLabelConditionKey ?? weather.conditionText))
                                    .lineLimit(1)
                            } icon: {
                                AdaptiveWeatherView(symbolName: weather.symbolName, theme: theme,
                                                    height: 24 * weatherIconScale, severity: weather.severity,
                                                    symbolPointSize: 38 * weatherIconScale, assetScale: isWide ? 1.2 : 1)
                            }
                            .font(.title2.weight(.semibold))
                            .foregroundStyle(theme.secondary)
                            .minimumScaleFactor(0.3)
                            .frame(alignment: .trailing)
                        }
                    }.padding(.horizontal, 10)
                }
                // Alarm, Timer
                HStack(alignment: .center, spacing: isWide && !isPortrait ? 20 : 10) {
                    alarmChip(now)
                    if alarms.nextTimerEnd != nil {
                        TimelineView(.periodic(from: .now, by: 1)) { context in
                            timerChip(remaining: alarms.timerRemaining(at: context.date))
                        }
                    } else {
                        timerChip(remaining: nil)
                    }
                }
                .padding(.top, isWide ? 6 : 0)
            }
            .frame(minWidth: isWidePortrait ? 0 : nil, maxWidth: .infinity,
                   maxHeight: isWide ? .infinity : nil, alignment: .center)
        }
        .id(clockTimelineRevision)
        .padding(.horizontal, isWide ? 20 : 14)
        .padding(.vertical, isWide ? 15 : 10)
        .surface(.panel, radius: 32)
        .sheet(isPresented: $showAlarmSheet) {
            AlarmSheet(store: alarms).settingsAppearance()
        }
        .sheet(isPresented: $showTimerSheet) {
            TimerSheet(store: alarms).settingsAppearance()
        }
        .task(id: alarms.nextTimerEnd) {
            guard let end = alarms.nextTimerEnd else { return }
            while end > Date() {
                do {
                    try await Task.sleep(for: .seconds(end.timeIntervalSinceNow))
                } catch {
                    return
                }
            }
            guard !Task.isCancelled, alarms.nextTimerEnd == end else { return }
            alarms.clearExpiredTimers()
        }
        .onChange(of: scenePhase) { _, phase in
            guard phase == .active else { return }
            clockTimelineRevision &+= 1
            alarms.clearExpiredTimers()
        }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.significantTimeChangeNotification)) { _ in
            clockTimelineRevision &+= 1
            alarms.clearExpiredTimers()
        }
    }

    private func timeText(_ date: Date, fontSize: CGFloat) -> some View {
        Text(Fmt.time.string(from: date))
            .font(.system(size: fontSize, weight: .bold))
            .monospacedDigit()
            .lineLimit(1)
            .minimumScaleFactor(0.3)
            .foregroundStyle(theme.primary.opacity(0.95))
    }

    private var weekdayBackground: some View {
        Capsule()
            .fill(theme.accent)
            .overlay {
                Capsule().strokeBorder(Color.white.opacity(0.18), lineWidth: 1)
            }
    }

    private func offlineWeatherDisplay(subscribe: @escaping () -> Void) -> some View {
        let usesHorizontalLayout = isPhonePortrait || (isPhoneLandscape && !isWide)
        let layout = usesHorizontalLayout ? AnyLayout(HStackLayout(spacing: 6)) : AnyLayout(VStackLayout(spacing: 3))
        return Button(action: subscribe) {
            layout {
                ZStack {
                    manualWeatherIcon.artwork(style: manualWeatherStyle, size: (isWidePortrait ? 64 : (isWide ? 100 : 48)) * weatherIconScale)
                    weatherLockBadge
                        .accessibilityHidden(true)
                }
                Text(manualWeatherIcon.title)
                    .font((isWide ? Font.headline : .caption).weight(.semibold))
                    .lineLimit(usesHorizontalLayout ? 1 : 2)
                    .minimumScaleFactor(0.75)
                    .multilineTextAlignment(.center)
            }
            .frame(width: usesHorizontalLayout ? nil : (isWidePortrait ? 72 : (isWide ? 112 : 84)))
            .foregroundStyle(theme.secondary)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text("Weather Subscription"))
        .accessibilityValue(Text(manualWeatherIcon.title))
    }

    private var weatherLockSize: CGFloat { isWide ? 24 : 16 }

    private var weatherLockBadge: some View {
        HStack(spacing: 4) {
            Image(systemName: "lock.circle.fill")
                .font(.system(size: weatherLockSize))
            Text("Locked")
                .font(.system(size: isWide ? 12 : 10, weight: .semibold))
                .lineLimit(1)
        }
        .padding(2)
        .padding(.trailing, 4)
        .foregroundStyle(.white)
        .background(.black, in: Capsule())
        .fixedSize()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("Locked"))
    }

    @ViewBuilder
    private var clockWeatherReadings: some View {
        if !isPhonePortrait || isLargePhonePortrait {
            availableWeatherReadings
        }
    }

    @ViewBuilder
    private var availableWeatherReadings: some View {
        if subscribeToWeather != nil {
            ZStack(alignment: .center) {
                weatherReadings(nil)
                weatherLockBadge
                    .accessibilitySortPriority(1)
            }
            .foregroundStyle(theme.secondary)
        } else if let weather {
            weatherReadings(weather)
                .foregroundStyle(theme.secondary)
        }
    }

    private func weatherReadings(_ weather: OutdoorWeather?) -> some View {
        let integer = FloatingPointFormatStyle<Double>.number.precision(.fractionLength(0)).locale(locale)
        let temperatureValue = weather.map { temperatureUnit.value(fromCelsius: $0.temperature) } ?? 0
        let temperature = "\(temperatureValue.formatted(integer)) \(temperatureUnit.symbol)"
        let humidity = "\((weather?.humidity ?? 0).formatted(.number.locale(locale)))%"
        let windSpeed = "\((weather?.windSpeed ?? 0).formatted(integer)) km/h"
        let visibilityValue: Double? = weather == nil ? 0 : weather?.visibilityKilometers
        let visibility = visibilityValue.map {
            "\($0.formatted(.number.precision(.fractionLength(0...1)).locale(locale))) km"
        } ?? "-- km"

        return Grid(alignment: .leading, horizontalSpacing: 4, verticalSpacing: 2) {
            GridRow {
                weatherReading("Temperature", value: temperature)
                weatherReading("Humidity", value: humidity)
            }
            GridRow {
                weatherReading("Wind Speed", value: windSpeed)
                weatherReading("Visibility", value: visibility)
            }
        }.padding(.horizontal, 10)
    }

    private func weatherReading(_ title: LocalizedStringKey, value: String) -> some View {
        
        HStack(alignment: .center, spacing: 0) {
            Text(title)
                .font(.caption)
                .frame(width: isWidePortrait ? nil : 60, alignment: .trailing)
            Text(": ")
            Text(value)
                .font(.subheadline.weight(.semibold))
                .monospacedDigit()
        }
        .frame(width: isWidePortrait ? nil : 120, alignment: .leading)
        .frame(minWidth: isWidePortrait ? 0 : nil,
               maxWidth: isWidePortrait ? .infinity : nil, alignment: .leading)
        .lineLimit(1)
        .minimumScaleFactor(0.7)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(title))
        .accessibilityValue(Text(value))
    }

    private func alarmChip(_ now: Date) -> some View {
        let next = alarms.nextAlarm(after: now)
        return InfoChip(icon: .alarm,
                        tint: theme.warn,
                        title: "Next alarm",
                        value: next.map { Fmt.time.string(from: $0) } ?? "Off",
                        caption: next.map { LocalizedStringKey(alarms.alarmCaption(for: $0, locale: locale)) } ?? "Tap to set",
                        verticalPadding: isWide ? 12 : 10,
                        isPortrait: isPortrait,
                        usesCompactWidth: isWidePortrait,
                        action: { showAlarmSheet = true })
    }

    private func timerChip(remaining: TimeInterval?) -> some View {
        InfoChip(icon: .timer,
                 tint: theme.good,
                 title: "Timer",
                 value: remaining.map { Fmt.duration($0) } ?? "--:--",
                 caption: remaining.map { LocalizedStringKey($0 > 0 ? "Remaining · Running" : "Time's up") } ?? "Tap to set",
                 verticalPadding: isWide ? 12 : 10,
                 isPortrait: isPortrait,
                 usesCompactWidth: isWidePortrait,
                 action: { showTimerSheet = true })
    }
}

private struct BatteryIndicator: View {
    @Environment(\.theme) private var theme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let showsUnavailableLevel: Bool
    @State private var level: Float = -1
    @State private var batteryState: UIDevice.BatteryState = .unknown

    var body: some View {
        HStack(spacing: 4) {
            if theme.id == AppTheme.rainbowID && (level >= 0 || showsUnavailableLevel) {
                TimelineView(.animation(minimumInterval: 0.5, paused: reduceMotion)) { context in
                    let phase = Int(context.date.timeIntervalSinceReferenceDate * 2)
                    Circle()
                        .fill(theme.accent)
                        .frame(width: 6, height: 6)
                        .opacity(reduceMotion || phase.isMultiple(of: 2) ? 1 : 0)
                }
                .accessibilityHidden(true)
            }
            if level >= 0 {
                Image(systemName: batterySymbol(for: level))
                if batteryState == .charging || batteryState == .full {
                    Image(systemName: "bolt.fill")
                        .font(.caption2.weight(.bold))
                }
                Text(Double(level), format: .percent.precision(.fractionLength(0)))
                    .monospacedDigit()
            } else if showsUnavailableLevel {
                Image(systemName: "battery.0percent")
                Text(verbatim: "—%")
            }
        }
        .font(.subheadline.weight(.semibold))
        .accessibilityElement(children: .combine)
        .accessibilityLabel(level >= 0 ? Text("Battery \(Int((level * 100).rounded())) percent") : Text("Battery"))
        .accessibilityHidden(level < 0 && !showsUnavailableLevel)
        .onAppear(perform: refresh)
        .onReceive(Publishers.Merge(
            NotificationCenter.default.publisher(for: UIDevice.batteryLevelDidChangeNotification),
            NotificationCenter.default.publisher(for: UIDevice.batteryStateDidChangeNotification)
        )) { _ in
            refresh()
        }
    }

    private func refresh() {
        level = UIDevice.current.batteryLevel
        batteryState = UIDevice.current.batteryState
    }

    private func batterySymbol(for level: Float) -> String {
        switch level {
        case ..<0.125: return "battery.0percent"
        case ..<0.375: return "battery.25percent"
        case ..<0.625: return "battery.50percent"
        case ..<0.875: return "battery.75percent"
        default: return "battery.100percent"
        }
    }
}

enum ClockControlIcon {
    case alarm, timer

    private func assetName(for style: WeatherIconStyle) -> String {
        switch (self, style) {
        case (.alarm, .skeuomorphic4), (.alarm, .skeuomorphic5):
            return "clock-alarm-4"
        case (.timer, .skeuomorphic4), (.timer, .skeuomorphic5):
            return "clock-timer-4"
        case (.alarm, .skeuomorphic6):
            return "clock-alarm-6"
        case (.timer, .skeuomorphic6):
            return "clock-timer-6"
        case (.alarm, .skeuomorphic2):
            return "clock-alarm-2"
        case (.timer, .skeuomorphic2):
            return "clock-timer-2"
        case (.alarm, .skeuomorphic3):
            return "clock-alarm-3"
        case (.timer, .skeuomorphic3):
            return "clock-timer-3"
        case (.alarm, _):
            return "clock-alarm-1"
        case (.timer, .skeuomorphic1):
            return "clock-timer-ice-blue"
        case (.timer, _):
            return "clock-timer-1"
        }
    }

    @ViewBuilder
    func image(
        style: WeatherIconStyle,
        tint: Color,
        assetSize: CGFloat = 32,
        font: Font = .title2
    ) -> some View {
        if style.isSkeuomorphic,
           let asset = UIImage(named: assetName(for: style)) {
            Image(uiImage: asset)
                .resizable()
                .scaledToFit()
                .frame(width: assetSize, height: assetSize)
        } else if style == .emoji {
            Text(verbatim: self == .alarm ? "⏰" : "⏳")
                .font(font)
        } else {
            Image(systemName: self == .alarm ? "bell.fill" : "timer")
                .font(font)
                .foregroundStyle(tint)
        }
    }
}

struct InfoChip: View {
    @Environment(\.theme) private var theme
    @AppStorage("weatherIconStyle") private var styleRawValue = WeatherIconStyle.defaultStyle.rawValue
    @ScaledMetric(relativeTo: .title2) private var iconFontSize: CGFloat = 39.6
    let icon: ClockControlIcon
    let tint: Color
    let title: LocalizedStringKey
    let value: String
    let caption: LocalizedStringKey
    let verticalPadding: CGFloat
    let isPortrait: Bool
    let usesCompactWidth: Bool
    let action: () -> Void

    var body: some View {
        let iconScale: CGFloat = usesCompactWidth ? 0.65 : (isPortrait ? 0.8 : 1)
        Button(action: action) {
            ClockChipLayout(minimumSpacing: isPortrait ? 5.6 : 16, maximumSpacing: isPortrait ? 18 : 32) {
                icon.image(
                    style: WeatherIconStyle.resolve(styleRawValue),
                    tint: tint,
                    assetSize: 57.6 * iconScale,
                    font: .system(size: iconFontSize * iconScale)
                )
                .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 1) {
                    Text(title)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(theme.secondary)
                    Text(LocalizedStringKey(value))
                        .font(.title3.weight(.heavy))
                        .monospacedDigit()
                        .foregroundStyle(theme.cardPrimaryText)
                    Text(caption)
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(theme.dim)
                }
                .lineLimit(1, reservesSpace: true)
                .minimumScaleFactor(0.65)
            }
            .padding(.horizontal, usesCompactWidth ? 6 : 10)
            .padding(.vertical, verticalPadding)
            .frame(minWidth: 0, maxWidth: .infinity, alignment: .center)
            .surface(.tile, radius: 20)
        }
        .buttonStyle(.plain)
        .foregroundStyle(theme.primary)
    }
}

private struct ClockChipLayout: Layout {
    let minimumSpacing: CGFloat
    let maximumSpacing: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width.flatMap { $0.isFinite ? $0 : nil }
            ?? (subviews[0].sizeThatFits(.unspecified).width + minimumSpacing + subviews[1].sizeThatFits(.unspecified).width)
        let (icon, text, _, _) = measurements(in: width, subviews: subviews)
        return CGSize(width: width, height: max(icon.height, text.height))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let (icon, text, textProposal, spacing) = measurements(in: bounds.width, subviews: subviews)
        let start = bounds.midX - (icon.width + spacing + text.width) / 2
        subviews[0].place(at: CGPoint(x: start, y: bounds.midY), anchor: .leading, proposal: .unspecified)
        subviews[1].place(at: CGPoint(x: start + icon.width + spacing, y: bounds.midY), anchor: .leading, proposal: textProposal)
    }

    private func measurements(in width: CGFloat, subviews: Subviews) -> (CGSize, CGSize, ProposedViewSize, CGFloat) {
        let icon = subviews[0].sizeThatFits(.unspecified)
        let textProposal = ProposedViewSize(width: max(0, width - icon.width - minimumSpacing), height: nil)
        let text = subviews[1].sizeThatFits(textProposal)
        let spareWidth = max(0, width - icon.width - minimumSpacing - text.width)
        let spacing = min(maximumSpacing, minimumSpacing + spareWidth / 2)
        return (icon, text, textProposal, spacing)
    }
}

// MARK: - Alarm & timer editors

struct SettingsSwitchStyle: ToggleStyle {
    @Environment(\.colorScheme) private var colorScheme
    var showsLabel = true

    func makeBody(configuration: Configuration) -> some View {
        let inactiveTrack: UIColor = colorScheme == .dark ? .systemGroupedBackground : .systemGray4
        HStack(spacing: 8) {
            if showsLabel {
                configuration.label
                    .accessibilityHidden(true)
                Spacer(minLength: 0)
            }

            Toggle(isOn: configuration.$isOn) { configuration.label }
                .toggleStyle(.switch)
                .labelsHidden()
                .opacity(0.02)
                .overlay {
                    Capsule()
                        .fill(Color(uiColor: configuration.isOn ? .systemGreen : inactiveTrack))
                        .overlay {
                            Capsule().strokeBorder(
                                LinearGradient(colors: [.white, .white.opacity(0.42)],
                                               startPoint: .top, endPoint: .bottom),
                                lineWidth: 1.75
                            )
                        }
                        .overlay(alignment: configuration.isOn ? .trailing : .leading) {
                            Circle()
                                .fill(Color.white)
                                .frame(width: 25, height: 25)
                                .shadow(color: .black.opacity(0.5), radius: 3, x: 0, y: 2)
                                .padding(.horizontal, 3)
                        }
                        .frame(width: 51, height: 31)
                        .transaction { transaction in
                            transaction.animation = nil
                            transaction.disablesAnimations = true
                        }
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
        }
    }
}

private struct SettingsTextColor: ViewModifier {
    @Environment(\.colorScheme) private var colorScheme
    let lightColor: Color?

    func body(content: Content) -> some View {
        if colorScheme == .dark {
            content.foregroundStyle(Color.white)
        } else if let lightColor {
            content.foregroundStyle(lightColor)
        } else {
            content
        }
    }
}

private struct SettingsAppearance: ViewModifier {
    @Environment(\.theme) private var theme

    func body(content: Content) -> some View {
        let settingsTheme = theme.settingsTheme
        content
            .environment(\.theme, settingsTheme)
            .preferredColorScheme(settingsTheme.isDarkColorScheme ? .dark : .light)
    }
}

extension View {
    func settingsAppearance() -> some View {
        modifier(SettingsAppearance())
    }

    func settingsTextColor(light: Color? = nil) -> some View {
        modifier(SettingsTextColor(lightColor: light))
    }

    func saveButtonAppearance() -> some View {
        buttonStyle(.borderedProminent)
            .tint(.blue)
    }
}

struct NotificationSoundDurationWarning: View {
    @Environment(\.colorScheme) private var colorScheme
    let message: LocalizedStringKey

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Image(systemName: "exclamationmark.triangle.fill")
                .accessibilityHidden(true)
            Text(message)
                .fixedSize(horizontal: false, vertical: true)
        }
        .font(.footnote)
        .foregroundStyle(
            (colorScheme == .dark ? Color.yellow : Color(red: 0.45, green: 0.35, blue: 0))
                .opacity(0.85)
        )
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 20)
        .padding(.vertical, 8)
        .background(.background)
    }
}

private struct AlarmSheet: View {
    @ObservedObject var store: AlarmTimerStore
    @Environment(\.dismiss) private var dismiss
    @Environment(\.locale) private var locale
    @AppStorage("alarm.uses24HourTime") private var uses24HourTime = false
    @State private var editingAlarm: DashboardAlarm?
    @State private var showingHourlyChime = false
    @State private var chimeError: Error?
    @State private var intervalChimeError: Error?
    @State private var confirmingChimeEnable = false

    private var isPreparingChimeAnnouncement: Bool {
        store.isPreparingHourlyChimeAnnouncement || store.isPreparingIntervalChimeAnnouncement
    }

    var body: some View {
        let alarmTimeFormatter = DateFormatter()
        var components = Locale.Components(locale: locale)
        components.hourCycle = uses24HourTime ? .zeroToTwentyThree : .oneToTwelve
        alarmTimeFormatter.locale = Locale(components: components)
        alarmTimeFormatter.setLocalizedDateFormatFromTemplate(uses24HourTime ? "HHmm" : "ahmm")

        let displayedAlarms = store.displayedAlarms

        return NavigationStack {
            List {
                Section {
                    HStack(spacing: 12) {
                        Button {
                            showingHourlyChime = true
                        } label: {
                            HStack {
                                if store.hourlyChime.announcementEnabled {
                                    Label("Hourly Chime", systemImage: "person.wave.2")
                                } else {
                                    Text("Hourly Chime")
                                }
                                Spacer()
                                Image(systemName: "chevron.right")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(.secondary)
                            }
                            .settingsTextColor()
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        if store.isSavingHourlyChime {
                            ProgressView()
                        }
                        Toggle("Hourly Chime", isOn: Binding(
                            get: { store.hourlyChime.enabled },
                            set: { enabled in
                                if enabled {
                                    var settings = store.hourlyChime
                                    settings.enabled = true
                                    if ReminderConflicts.current.hasConflict(for: settings) {
                                        confirmingChimeEnable = true
                                        return
                                    }
                                }
                                setChimeEnabled(enabled)
                            }
                        ))
                        .toggleStyle(SettingsSwitchStyle(showsLabel: false))
                    }
                    .disabled(store.isSavingHourlyChime)
                    HStack(spacing: 12) {
                        NavigationLink {
                            IntervalChimeEditor(store: store, onClose: { dismiss() })
                        } label: {
                            Text("Multi-Point Recurring Reminder")
                                .settingsTextColor()
                        }
                        if store.isSavingIntervalChime { ProgressView() }
                        Toggle("Multi-Point Recurring Reminder", isOn: Binding(
                            get: { store.intervalChime.enabled },
                            set: setIntervalChimeEnabled
                        ))
                        .toggleStyle(SettingsSwitchStyle(showsLabel: false))
                    }
                    .disabled(store.isSavingIntervalChime)
                }
                ForEach(displayedAlarms) { alarm in
                    HStack(spacing: 12) {
                        Button { editingAlarm = alarm } label: {
                            VStack(alignment: .leading, spacing: 3) {
                                if !alarm.name.isEmpty {
                                    HStack(spacing: 6) {
                                        if alarm.isAnnouncementEnabled {
                                            Image(systemName: "person.wave.2")
                                                .foregroundStyle(.secondary)
                                                .accessibilityLabel("Voice Announcement")
                                        }
                                        Text(alarm.name)
                                            .font(.subheadline.weight(.semibold))
                                            .lineLimit(1)
                                    }
                                }
                                Text(alarmTimeFormatter.string(from: alarm.date))
                                    .font(.system(size: 30, weight: .medium, design: .rounded))
                                    .monospacedDigit()
                                (alarm.weekdays.isEmpty ? Text("Once") : Text(verbatim: weekdaySummary(alarm.weekdays)))
                                    .font(.caption)
                                    .settingsTextColor(light: .secondary)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        Toggle("Alarm on", isOn: Binding(
                            get: { alarm.enabled },
                            set: { store.setAlarmEnabled($0, id: alarm.id) }
                        ))
                        .toggleStyle(SettingsSwitchStyle(showsLabel: false))
                    }
                    .swipeActions {
                        Button("Delete Alarm", role: .destructive) { store.deleteAlarm(id: alarm.id) }
                    }
                }
                .onMove(perform: store.moveAlarms)
                .onDelete { offsets in
                    for index in offsets where displayedAlarms.indices.contains(index) {
                        store.deleteAlarm(id: displayedAlarms[index].id)
                    }
                }
                Button {
                    editingAlarm = DashboardAlarm(hour: 12, minute: 30)
                } label: {
                    Label {
                        Text("Add Alarm").settingsTextColor()
                    } icon: {
                        Image(systemName: "plus")
                            .foregroundStyle(Color.green)
                    }
                }
            }
            .safeAreaInset(edge: .top, spacing: 0) {
                NotificationSoundDurationWarning(
                    message: "Due to system limitations, alarm sounds can play for a maximum of 30 seconds."
                )
            }
            .navigationTitle("Alarm")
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
            .navigationDestination(isPresented: $showingHourlyChime) {
                HourlyChimeEditor(store: store, settings: store.hourlyChime)
            }
            .hourlyChimeError($chimeError)
            .intervalChimeError($intervalChimeError)
            .reminderConflictAlert($confirmingChimeEnable) { setChimeEnabled(true) }
            .sheet(item: $editingAlarm) { alarm in
                AlarmEditorSheet(
                    alarm: alarm,
                    uses24HourTime: $uses24HourTime,
                    isNew: !store.alarms.contains(where: { $0.id == alarm.id }),
                    store: store
                )
                .settingsAppearance()
            }
        }
        .announcementPreparationOverlay(isPresented: isPreparingChimeAnnouncement)
        .interactiveDismissDisabled(isPreparingChimeAnnouncement)
        .presentationDetents([.large])
    }

    private func setChimeEnabled(_ enabled: Bool) {
        var settings = store.hourlyChime
        settings.enabled = enabled
        Task {
            do {
                try await store.saveHourlyChime(settings)
            } catch {
                chimeError = error
            }
        }
    }

    private func setIntervalChimeEnabled(_ enabled: Bool) {
        var settings = store.intervalChime
        settings.enabled = enabled
        Task {
            do {
                try await store.saveIntervalChime(settings)
            } catch {
                intervalChimeError = error
            }
        }
    }

    private func weekdaySummary(_ days: Set<Int>) -> String {
        let symbols = DateFormatter().veryShortStandaloneWeekdaySymbols ?? []
        let first = Calendar.current.firstWeekday
        return (0..<7).map { (first - 1 + $0) % 7 + 1 }
            .filter(days.contains)
            .map { symbols.indices.contains($0 - 1) ? symbols[$0 - 1] : "\($0)" }
            .joined(separator: " ")
    }
}

private struct HourlyChimeEditor: View {
    @ObservedObject var store: AlarmTimerStore
    @State var settings: HourlyChimeSettings
    @State private var chimeError: Error?
    @Environment(\.dismiss) private var dismiss
    @State private var confirmingConflict = false

    var body: some View {
        List {
            Section {
                Toggle("Ringtone", isOn: $settings.ringtoneEnabled)
                    .toggleStyle(SettingsSwitchStyle())
                if settings.ringtoneEnabled {
                    SoundPickerControl(title: "Ringtone", selection: settings.soundName) {
                        settings.soundName = $0
                    }
                }
                Toggle("Voice Announcement", isOn: $settings.announcementEnabled)
                    .toggleStyle(SettingsSwitchStyle())
            }
            Section {
                ForEach(0..<24) { hour in
                    Toggle(String(format: "%02d:00", hour), isOn: Binding(
                        get: { settings.hours.contains(hour) },
                        set: { selected in
                            if selected {
                                settings.hours.insert(hour)
                            } else {
                                settings.hours.remove(hour)
                            }
                        }
                    ))
                    .toggleStyle(SettingsSwitchStyle())
                }
            } header: {
                Text("Daily Chime Hours")
            }
        }
        .disabled(store.isSavingHourlyChime)
        .navigationTitle("Hourly Chime")
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden(store.isSavingHourlyChime)
        .interactiveDismissDisabled(store.isSavingHourlyChime)
        .toolbar {
            ToolbarItem(placement: .principal) {
                Group {
                    if settings.announcementEnabled {
                        Label("Hourly Chime", systemImage: "person.wave.2")
                    } else {
                        Text("Hourly Chime")
                    }
                }
                .font(.headline)
                .settingsTextColor()
            }
            ToolbarItem(placement: .confirmationAction) {
                if store.isSavingHourlyChime {
                    ProgressView()
                } else {
                    Button {
                        var proposed = settings
                        proposed.enabled = true
                        if ReminderConflicts.current.hasConflict(for: proposed) {
                            confirmingConflict = true
                        } else {
                            save()
                        }
                    } label: {
                        Text("Save")
                    }
                    .saveButtonAppearance()
                }
            }
        }
        .hourlyChimeError($chimeError)
        .reminderConflictAlert($confirmingConflict, onSave: save)
    }

    private func save() {
        Task {
            do {
                try await store.saveHourlyChime(settings)
                dismiss()
            } catch {
                chimeError = error
            }
        }
    }
}

private extension View {
    func hourlyChimeError(_ error: Binding<Error?>) -> some View {
        alert("Unable to Save Hourly Chime", isPresented: Binding(
            get: { error.wrappedValue != nil },
            set: { if !$0 { error.wrappedValue = nil } }
        )) {
            Button("OK", role: .cancel) { error.wrappedValue = nil }
        } message: {
            if error.wrappedValue is AlarmTimerStore.HourlyChimeError {
                Text("Allow notifications and sounds for Home Dashboard in Settings.")
            } else {
                Text("Check the ringtone and try again.")
            }
        }
    }
}

private struct AlarmEditorSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.locale) private var locale
    @State private var confirmingConflict = false
    @State private var conflictMessages: [LocalizedStringKey] = []
    @State private var announcementSave = AnnouncementSaveState()
    @State var alarm: DashboardAlarm
    @Binding var uses24HourTime: Bool
    let isNew: Bool
    let store: AlarmTimerStore

    private func defaultAnnouncement(quoteName: Bool = false) -> String {
        let name = alarm.name.trimmingCharacters(in: .whitespacesAndNewlines)
        if !name.isEmpty {
            return namedTimeAnnouncement(name, locale: locale, quoteName: quoteName)
        }
        return alarmTimeAnnouncement(for: alarm.date, locale: locale, uses24HourTime: uses24HourTime)
    }

    private var orderedWeekdays: [Int] {
        let first = Calendar.current.firstWeekday
        return (0..<7).map { (first - 1 + $0) % 7 + 1 }
    }
    private var weekdaySymbols: [String] {
        let symbols = DateFormatter().veryShortStandaloneWeekdaySymbols ?? DateFormatter().shortWeekdaySymbols ?? []
        return orderedWeekdays.map { symbols.indices.contains($0 - 1) ? symbols[$0 - 1] : "\($0)" }
    }

    private var timePicker: some View {
        let formatter = DateFormatter()
        formatter.locale = locale

        return HStack(spacing: 0) {
            if uses24HourTime {
                Picker("Hour", selection: $alarm.hour) {
                    ForEach(0..<24, id: \.self) { hour in
                        Text(hour, format: .number.precision(.integerLength(2))).tag(hour)
                    }
                }
                .frame(maxWidth: .infinity)
            } else {
                Picker("Hour", selection: Binding(
                    get: { alarm.hour % 12 },
                    set: { alarm.hour = alarm.hour / 12 * 12 + $0 }
                )) {
                    ForEach(1...12, id: \.self) { hour in
                        Text(hour, format: .number).tag(hour % 12)
                    }
                }
                .frame(maxWidth: .infinity)
            }

            Picker("Minute", selection: $alarm.minute) {
                ForEach(0..<60, id: \.self) { minute in
                    Text(minute, format: .number.precision(.integerLength(2))).tag(minute)
                }
            }
            .frame(maxWidth: .infinity)

            if !uses24HourTime {
                Picker("AM or PM", selection: Binding(
                    get: { alarm.hour / 12 },
                    set: { alarm.hour = alarm.hour % 12 + $0 * 12 }
                )) {
                    Text(formatter.amSymbol).tag(0)
                    Text(formatter.pmSymbol).tag(1)
                }
                .frame(maxWidth: .infinity)
            }
        }
        .pickerStyle(.wheel)
        .frame(maxWidth: uses24HourTime ? 136 : 204)
        .frame(maxWidth: .infinity)
    }

    var body: some View {
        NavigationStack {
            Form {
                HStack {
                    Text("Name:")
                        .accessibilityHidden(true)
                    if alarm.isAnnouncementEnabled {
                        Image(systemName: "person.wave.2")
                            .foregroundStyle(.secondary)
                            .accessibilityLabel("Voice Announcement")
                    }
                    TextField("Alarm Name", text: $alarm.name)
                        .padding(12)
                        .background(Color.primary.opacity(0.055), in: RoundedRectangle(cornerRadius: 12))
                }
                Picker("Time Format", selection: $uses24HourTime) {
                    Text("12-hour").tag(false)
                    Text("24-hour").tag(true)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                timePicker
                Section {
                    HStack(spacing: 0) {
                        ForEach(Array(orderedWeekdays.enumerated()), id: \.element) { index, day in
                            let selected = alarm.weekdays.contains(day)
                            Button {
                                if selected { alarm.weekdays.remove(day) } else { alarm.weekdays.insert(day) }
                            } label: {
                                Text(weekdaySymbols[index])
                                    .font(.caption.weight(.semibold))
                                    .frame(maxWidth: .infinity, minHeight: 36)
                                    .foregroundStyle(selected ? .white : .primary)
                                    .background {
                                        if selected {
                                            Circle()
                                                .fill(Color.accentColor)
                                                .scaleEffect(0.95)
                                        }
                                    }
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(DateFormatter().standaloneWeekdaySymbols?[day - 1] ?? weekdaySymbols[index])
                            .accessibilityAddTraits(selected ? .isSelected : [])
                        }
                    }
                } header: {
                    Text("Repeat").settingsTextColor()
                }
                Section {
                    SoundPickerControl(
                        title: "Alarm Sound",
                        selection: alarm.soundName,
                        setSelection: { alarm.soundName = $0 }
                    )
                    AnnouncementField(
                        isEnabled: Binding(
                            get: { alarm.isAnnouncementEnabled },
                            set: { alarm.announcementEnabled = $0 }
                        ),
                        text: Binding(
                            get: { alarm.usesDefaultAnnouncement == true ? nil : alarm.announcement },
                            set: {
                                alarm.announcementEnabled = true
                                alarm.announcement = $0
                                alarm.usesDefaultAnnouncement = $0 == nil
                            }
                        ),
                        defaultText: defaultAnnouncement(quoteName: true)
                    )
                } footer: {
                    Text("When a ringtone is selected, speech starts 3 seconds after it begins.")
                        .settingsTextColor()
                }
                if !isNew {
                    Section {
                        RecordDeleteButton(title: "Delete Alarm") {
                            store.deleteAlarm(id: alarm.id)
                            dismiss()
                        }
                    }
                }
            }
            .disabled(announcementSave.isSaving)
            .alert("Unable to Prepare Announcement", isPresented: $announcementSave.showError) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(announcementSave.error == .tooLong
                     ? "Shorten the announcement so the full alert is under 30 seconds."
                     : "The announcement audio could not be prepared.")
            }
            .navigationTitle(isNew ? "Add Alarm" : "Edit Alarm")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button { dismiss() } label: { Text("Back").settingsTextColor() }.disabled(announcementSave.isSaving)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(action: checkBeforeSaving) {
                        if announcementSave.isSaving {
                            ProgressView().accessibilityLabel("Save")
                        } else {
                            Text("Save")
                        }
                    }
                    .saveButtonAppearance()
                    .disabled(announcementSave.isSaving)
                }
            }
        }
        .saveConflictConfirmation($confirmingConflict, messages: conflictMessages, onSave: save)
        .announcementPreparationOverlay(isPresented: announcementSave.isSaving && alarm.isAnnouncementEnabled)
        .interactiveDismissDisabled(announcementSave.isSaving)
        .presentationDetents([.large])
    }

    private func checkBeforeSaving() {
        var proposed = alarm
        let conflicts = ReminderConflicts.current
        var messages: [LocalizedStringKey] = []
        if isNew, let existing = store.matchingAlarm(for: alarm) {
            proposed = existing
            proposed.enabled = true
            messages.append("This alarm already exists. Saving will move it to the top and turn it on.")
        } else if isNew, conflicts.hasOverlappingAlarm(for: proposed) {
            messages.append("An existing alarm is set for the same time. Save this alarm anyway?")
        }
        proposed.scheduledDate = nil
        if conflicts.hasConflict(for: proposed) {
            messages.append(ReminderConflicts.priorityConflictMessage)
        }
        if messages.isEmpty {
            save()
        } else {
            conflictMessages = messages
            confirmingConflict = true
        }
    }

    private func save() {
        guard !announcementSave.isSaving else { return }
        if isNew, store.activateMatchingAlarm(for: alarm) {
            dismiss()
            return
        }
        var draft = alarm
        let isEnabled = draft.isAnnouncementEnabled
        let customText = draft.usesDefaultAnnouncement == true ? nil : draft.announcement
        let usesDefault = customText?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true
        draft.announcementEnabled = isEnabled
        draft.usesDefaultAnnouncement = usesDefault
        draft.announcement = usesDefault ? (isEnabled ? defaultAnnouncement() : nil) : customText
        announcementSave.isSaving = true
        Task {
            defer { announcementSave.isSaving = false }
            do {
                if isEnabled {
                    draft.announcement = try await AnnouncementAudio.prepare(
                        for: draft.id, text: draft.announcement, ringtone: draft.soundName, locale: locale
                    )
                }
                store.saveAlarm(draft)
                dismiss()
            } catch {
                announcementSave.error = error as? AnnouncementAudio.Failure
                announcementSave.showError = true
            }
        }
    }
}

private struct TimerSheet: View {
    @ObservedObject var store: AlarmTimerStore
    @Environment(\.dismiss) private var dismiss
    @State private var editingTimer: DashboardTimer?

    var body: some View {
        let timers = store.timers

        NavigationStack {
            List {
                ForEach(timers) { timer in
                    HStack(spacing: 12) {
                        Button { editingTimer = timer } label: {
                            VStack(alignment: .leading, spacing: 3) {
                                if timer.end != nil {
                                    TimelineView(.periodic(from: .now, by: 1)) { context in
                                        durationText(timer.remaining(at: context.date), announcementEnabled: timer.isAnnouncementEnabled)
                                    }
                                    Text("Remaining")
                                        .font(.caption)
                                        .settingsTextColor(light: .secondary)
                                } else {
                                    durationText(TimeInterval(timer.duration), announcementEnabled: timer.isAnnouncementEnabled)
                                }
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        Toggle("Timer on", isOn: Binding(
                            get: { timer.end != nil },
                            set: { store.setTimerEnabled($0, id: timer.id) }
                        ))
                        .toggleStyle(SettingsSwitchStyle(showsLabel: false))
                    }
                    .swipeActions {
                        Button("Delete Timer", role: .destructive) { store.deleteTimer(id: timer.id) }
                    }
                }
                .onMove(perform: store.moveTimers)
                .onDelete { offsets in
                    for index in offsets where timers.indices.contains(index) {
                        store.deleteTimer(id: timers[index].id)
                    }
                }

                Button { editingTimer = DashboardTimer() } label: {
                    Label {
                        Text("Add Timer").settingsTextColor()
                    } icon: {
                        Image(systemName: "plus")
                            .foregroundStyle(Color.green)
                    }
                }
            }
            .safeAreaInset(edge: .top, spacing: 0) {
                NotificationSoundDurationWarning(
                    message: "Due to system limitations, timer sounds can play for a maximum of 30 seconds."
                )
            }
            .navigationTitle("Timer")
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
            .sheet(item: $editingTimer) { timer in
                TimerEditorSheet(
                    timer: timer,
                    isNew: !store.timers.contains(where: { $0.id == timer.id }),
                    onSave: store.saveTimer,
                    onDelete: { store.deleteTimer(id: $0.id) }
                )
                .settingsAppearance()
            }
        }
        .presentationDetents([.large])
    }

    private func durationText(_ seconds: TimeInterval, announcementEnabled: Bool) -> some View {
        HStack(spacing: 6) {
            if announcementEnabled {
                Image(systemName: "person.wave.2")
                    .foregroundStyle(.secondary)
                    .accessibilityLabel("Voice Announcement")
            }
            Text(Fmt.duration(seconds))
                .font(.system(size: 30, weight: .medium, design: .rounded))
                .monospacedDigit()
        }
    }
}

private struct TimerEditorSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.locale) private var locale
    @State private var announcementSave = AnnouncementSaveState()
    @State private var timer: DashboardTimer
    @State private var hours: Int
    @State private var minutes: Int
    @State private var seconds: Int

    let isNew: Bool
    let onSave: (DashboardTimer) -> Void
    let onDelete: (DashboardTimer) -> Void

    init(timer: DashboardTimer, isNew: Bool, onSave: @escaping (DashboardTimer) -> Void,
         onDelete: @escaping (DashboardTimer) -> Void) {
        _timer = State(initialValue: timer)
        _hours = State(initialValue: timer.duration / 3600)
        _minutes = State(initialValue: timer.duration / 60 % 60)
        _seconds = State(initialValue: timer.duration % 60)
        self.isNew = isNew
        self.onSave = onSave
        self.onDelete = onDelete
    }

    private var defaultAnnouncement: String {
        let duration = Duration.seconds(hours * 3600 + minutes * 60 + seconds)
        let time = duration.formatted(.units(allowed: [.hours, .minutes, .seconds], width: .wide).locale(locale))
        return String(localized: LocalizedStringResource("Countdown of \(time) complete", locale: locale))
    }

    var body: some View {
        NavigationStack {
            Form {
                HStack {
                    wheel("h", $hours, 0..<24)
                    wheel("min", $minutes, 0..<60)
                    wheel("s", $seconds, 0..<60)
                }
                .frame(maxWidth: 220)
                .frame(maxWidth: .infinity)
                Section {
                    SoundPickerControl(
                        title: "Timer Sound",
                        selection: timer.soundName,
                        setSelection: { timer.soundName = $0 }
                    )
                    AnnouncementField(
                        isEnabled: Binding(
                            get: { timer.isAnnouncementEnabled },
                            set: { timer.announcementEnabled = $0 }
                        ),
                        text: Binding(
                            get: { timer.usesDefaultAnnouncement == true ? nil : timer.announcement },
                            set: {
                                timer.announcementEnabled = true
                                timer.announcement = $0
                                timer.usesDefaultAnnouncement = $0 == nil
                            }
                        ),
                        defaultText: defaultAnnouncement
                    )
                } footer: {
                    Text("When a ringtone is selected, speech starts 3 seconds after it begins.")
                        .settingsTextColor()
                }
                if !isNew {
                    Section {
                        RecordDeleteButton(title: "Delete Timer") {
                            onDelete(timer)
                            dismiss()
                        }
                    }
                }
            }
            .disabled(announcementSave.isSaving)
            .alert("Unable to Prepare Announcement", isPresented: $announcementSave.showError) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(announcementSave.error == .tooLong
                     ? "Shorten the announcement so the full alert is under 30 seconds."
                     : "The announcement audio could not be prepared.")
            }
            .navigationTitle(isNew ? "Add Timer" : "Edit Timer")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button { dismiss() } label: { Text("Back").settingsTextColor() }.disabled(announcementSave.isSaving)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button {
                        var draft = timer
                        draft.duration = hours * 3600 + minutes * 60 + seconds
                        let isEnabled = draft.isAnnouncementEnabled
                        let customText = draft.usesDefaultAnnouncement == true ? nil : draft.announcement
                        let usesDefault = customText?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true
                        draft.announcementEnabled = isEnabled
                        draft.usesDefaultAnnouncement = usesDefault
                        draft.announcement = usesDefault ? (isEnabled ? defaultAnnouncement : nil) : customText
                        announcementSave.isSaving = true
                        Task {
                            defer { announcementSave.isSaving = false }
                            do {
                                if isEnabled {
                                    draft.announcement = try await AnnouncementAudio.prepare(
                                        for: draft.id, text: draft.announcement, ringtone: draft.soundName, locale: locale
                                    )
                                }
                                onSave(draft)
                                dismiss()
                            } catch {
                                announcementSave.error = error as? AnnouncementAudio.Failure
                                announcementSave.showError = true
                            }
                        }
                    } label: {
                        if announcementSave.isSaving {
                            ProgressView().accessibilityLabel("Save")
                        } else {
                            Text("Save")
                        }
                    }
                    .saveButtonAppearance()
                    .disabled(announcementSave.isSaving || hours + minutes + seconds == 0)
                }
            }
        }
        .announcementPreparationOverlay(isPresented: announcementSave.isSaving && timer.isAnnouncementEnabled)
        .interactiveDismissDisabled(announcementSave.isSaving)
    }

    private func wheel(_ label: String, _ selection: Binding<Int>, _ range: Range<Int>) -> some View {
        Picker(label, selection: selection) {
            ForEach(range, id: \.self) { Text("\($0) \(label)").tag($0) }
        }
        .pickerStyle(.wheel)
        .frame(maxWidth: .infinity)
        .clipped()
    }
}

struct RecordDeleteButton: View {
    let title: LocalizedStringKey
    let action: () -> Void

    var body: some View {
        Button(role: .destructive, action: action) {
            Text(title)
                .settingsTextColor(light: .red)
                .padding(.horizontal, 16)
                .frame(minHeight: 44)
                .background(
                    Color(uiColor: .secondarySystemGroupedBackground),
                    in: RoundedRectangle(cornerRadius: 12)
                )
                .contentShape(RoundedRectangle(cornerRadius: 12))
        }
        .buttonStyle(.borderless)
        .fixedSize(horizontal: true, vertical: false)
        .frame(maxWidth: .infinity, alignment: .leading)
        .listRowInsets(EdgeInsets())
        .listRowBackground(Color.clear)
    }
}

private struct AnnouncementSaveState {
    var isSaving = false
    var showError = false
    var error: AnnouncementAudio.Failure?
}

struct AnnouncementField: View {
    @Binding var isEnabled: Bool
    @Binding var text: String?
    let defaultText: String

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Toggle("Announcement", isOn: $isEnabled)
                .toggleStyle(SettingsSwitchStyle())

            TextField("Announcement", text: Binding(
                get: { text ?? defaultText },
                set: { text = $0.isEmpty ? nil : $0 }
            ), axis: .vertical)
            .lineLimit(2...4)
            .settingsTextColor(light: isEnabled ? .primary : .secondary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(12)
            .background(Color.primary.opacity(0.055), in: RoundedRectangle(cornerRadius: 12))
            .padding(.horizontal, 8)
            .disabled(!isEnabled)
        }
        .padding(.vertical, 4)
    }
}

struct SoundPickerControl: View {
    let title: LocalizedStringKey
    let selection: String
    let setSelection: (String) -> Void
    @State private var previewPlayer: AVAudioPlayer?
    @State private var previewingSound: String?
    @State private var isExpanded = false
    @State private var showingImporter = false
    @State private var isImporting = false
    @State private var importError: RingtoneImportError?

    private var bundledSoundFiles: [String] {
        let supportedExtensions: Set<String> = ["caf", "wav", "aiff"]
        return (Bundle.main.urls(forResourcesWithExtension: nil, subdirectory: nil) ?? [])
            .filter { supportedExtensions.contains($0.pathExtension.lowercased()) }
            .map(\.lastPathComponent)
            .sorted()
    }

    var body: some View {
        DisclosureGroup {
            soundRow(name: "")
            ForEach(bundledSoundFiles, id: \.self) { filename in
                soundRow(name: filename)
            }
            ForEach(ImportedRingtones.filenames(), id: \.self) { filename in
                soundRow(name: filename)
            }
            Button {
                stopPreview()
                showingImporter = true
            } label: {
                Label {
                    Text("Cloud / Local Ringtone").settingsTextColor()
                } icon: {
                    Image(systemName: "folder")
                }
            }
            .disabled(isImporting)
            if isImporting {
                ProgressView()
            }
        } label: {
            HStack {
                Text(title)
                Spacer()
                soundLabel(selection)
                    .settingsTextColor(light: .secondary)
                    .lineLimit(1)
            }
        }
        .fileImporter(isPresented: $showingImporter, allowedContentTypes: [.audio]) { result in
            switch result {
            case .success(let url):
                isImporting = true
                Task {
                    defer { isImporting = false }
                    do {
                        let filename = try await Task.detached {
                            try ImportedRingtones.importAudio(from: url)
                        }.value
                        setSelection(filename)
                    } catch {
                        importError = error as? RingtoneImportError ?? .unreadable
                    }
                }
            case .failure:
                importError = .unreadable
            }
        }
        .alert("Unable to Import Ringtone", isPresented: Binding(
            get: { importError != nil },
            set: { if !$0 { importError = nil } }
        )) {
            Button("OK", role: .cancel) { importError = nil }
        } message: {
            if importError == .tooLong {
                Text("Choose an audio file shorter than 30 seconds.")
            } else {
                Text("The audio file could not be imported.")
            }
        }
        .onChange(of: selection) { _, _ in stopPreview() }
        .onDisappear { stopPreview() }
    }
    private func soundLabel(_ filename: String) -> Text {
        switch filename {
        case "": Text("Silent")
        case DashboardAlertSound.digitalRingtone: Text("Digital Ringtone")
        default: Text(verbatim: ImportedRingtones.displayName(for: filename) ?? filename)
        }
    }

    private func soundRow(name: String) -> some View {
        HStack(spacing: 12) {
            Button {
                setSelection(name)
            } label: {
                HStack {
                    soundLabel(name)
                        .foregroundStyle(.primary)
                    Spacer()
                    if selection == name {
                        Image(systemName: "checkmark")
                            .foregroundStyle(.tint)
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if !name.isEmpty {
                Button {
                    if previewingSound == name {
                        stopPreview()
                    } else {
                        playPreview(name)
                    }
                } label: {
                    Image(systemName: previewingSound == name ? "stop.fill" : "play.fill")
                        .frame(width: 32, height: 32)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.borderless)
                .accessibilityLabel(previewingSound == name ? Text("Stop preview") : Text("Preview sound"))
            }
        }
    }

    private func playPreview(_ filename: String) {
        stopPreview()
        guard let url = AnnouncementAudio.ringtoneURL(named: filename),
              let player = try? AVAudioPlayer(contentsOf: url) else { return }
        previewPlayer = player
        previewingSound = filename
        player.play()
    }

    private func stopPreview() {
        previewPlayer?.stop()
        previewPlayer = nil
        previewingSound = nil
    }
}

private enum RingtoneImportError: Error {
    case tooLong
    case unreadable
}

private enum ImportedRingtones {
    nonisolated static var directory: URL { AnnouncementAudio.soundDirectory }

    static func filenames() -> [String] {
        let filenames = (try? FileManager.default.contentsOfDirectory(atPath: directory.path)) ?? []
        return filenames.filter { displayName(for: $0) != nil }.sorted {
            (displayName(for: $0) ?? $0).localizedStandardCompare(displayName(for: $1) ?? $1) == .orderedAscending
        }
    }

    static func displayName(for filename: String) -> String? {
        let parts = filename.split(separator: "_", maxSplits: 1)
        guard parts.count == 2, UUID(uuidString: String(parts[0])) != nil,
              filename.hasSuffix(".caf") else { return nil }
        return String(parts[1].dropLast(4))
    }

    nonisolated static func importAudio(from url: URL) throws -> String {
        let hasAccess = url.startAccessingSecurityScopedResource()
        defer { if hasAccess { url.stopAccessingSecurityScopedResource() } }

        let title = String(url.deletingPathExtension().lastPathComponent.prefix(40))
        let filename = "\(UUID().uuidString)_\(title.isEmpty ? "Audio" : title).caf"
        let destination = directory.appendingPathComponent(filename)
        let temporary = URL.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).caf")
        defer { try? FileManager.default.removeItem(at: temporary) }

        var coordinationError: NSError?
        var conversion: Result<Void, Error>?
        NSFileCoordinator().coordinate(readingItemAt: url, options: [], error: &coordinationError) { readableURL in
            conversion = Result { try convertAudio(from: readableURL, to: temporary) }
        }
        if let coordinationError { throw coordinationError }
        guard let conversion else { throw RingtoneImportError.unreadable }
        try conversion.get()
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try FileManager.default.moveItem(at: temporary, to: destination)
        return filename
    }

    nonisolated private static func convertAudio(from source: URL, to destination: URL) throws {
        let input = try AVAudioFile(forReading: source)
        let format = input.processingFormat
        let totalFrames = input.length
        guard totalFrames > 0, format.sampleRate > 0 else { throw RingtoneImportError.unreadable }
        guard Double(totalFrames) / format.sampleRate < 30 else { throw RingtoneImportError.tooLong }

        let output = try AVAudioFile(forWriting: destination, settings: [
            AVFormatIDKey: kAudioFormatLinearPCM,
            AVSampleRateKey: format.sampleRate,
            AVNumberOfChannelsKey: format.channelCount,
            AVLinearPCMBitDepthKey: 16
        ], commonFormat: format.commonFormat, interleaved: format.isInterleaved)
        guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 4096) else {
            throw RingtoneImportError.unreadable
        }
        while input.framePosition < totalFrames {
            let frames = min(AVAudioFramePosition(buffer.frameCapacity), totalFrames - input.framePosition)
            try input.read(into: buffer, frameCount: AVAudioFrameCount(frames))
            guard buffer.frameLength > 0 else { throw RingtoneImportError.unreadable }
            try output.write(from: buffer)
        }
    }
}
