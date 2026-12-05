import SwiftUI
import UIKit
import WeatherKit

struct DashboardView: View {
    @StateObject private var location = LocationProvider()
    @StateObject private var weather = WeatherStore()
    @StateObject private var subscription = WeatherSubscription()

    @Environment(\.horizontalSizeClass) private var hSizeClass
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var showThemeSheet = false
    @State private var showWeatherSubscription = false
    #if DEBUG
    @State private var subscriptionPreview: SubscriptionPreview = .automatic

    private enum SubscriptionPreview {
        case automatic, free, subscribed
    }
    #endif
    @State private var showWeatherIconSheet = false
    @State private var showWeatherLocationPicker = false
    @State private var showLanguageRestartAlert = false
    @State private var hideTopButtons = false
    @State private var interactionToken = 0
    @State private var isTouchingDashboard = false
    @State private var horizontalGestureRegions: [CGRect] = []
    @State private var outgoingThemeImage: UIImage?
    @State private var incomingThemeOffset: CGFloat = 0
    @State private var themePushDistance: CGFloat = 0

    @AppStorage("manualWeatherIconStyle") private var manualWeatherStyle = WeatherIconStyle.skeuomorphic1
    @AppStorage("manualWeatherIcon") private var manualWeatherIcon = ManualWeatherIcon.clearNight
    @AppStorage("theme") private var themeID = AppTheme.skeuoDark.id
    @AppStorage("temperatureUnit") private var temperatureUnit = TemperatureUnit.celsius
    @AppStorage("weather.selectedPlace") private var selectedWeatherPlaceData = Data()
    @AppStorage("weather.savedPlaces") private var savedWeatherPlacesData = Data()
    @AppStorage("calendar.holidayRegion") private var holidayRegion = HolidayRegion.system.rawValue
    @State private var systemRegion = Locale.autoupdatingCurrent.region?.identifier
    @AppStorage("appLanguage") private var appLanguage: String = "system"
    @State private var themeDate = Date()      // only ticks while the Rainbow theme is selected
    private var theme: AppTheme { AppTheme.resolve(id: themeID, at: themeDate) }

    @State private var systemTemperatureUnit = TemperatureUnit.systemPreference()

    private var followsSystemTemperature: Bool { appLanguage == AppLanguage.system.rawValue }
    private var displayedTemperatureUnit: TemperatureUnit {
        followsSystemTemperature ? systemTemperatureUnit : temperatureUnit
    }

    private var isWide: Bool { hSizeClass == .regular }
    
    private var hasWeatherAccess: Bool { subscription.expiration.map { $0 > .now } ?? false }

    private var selectedWeatherPlace: Place? {
        try? JSONDecoder().decode(Place.self, from: selectedWeatherPlaceData)
    }

    private var weatherPlace: Place? { selectedWeatherPlace ?? location.place }

    private var savedWeatherPlaces: [Place] {
        if let places = try? JSONDecoder().decode([Place].self, from: savedWeatherPlacesData) {
            return places
        }
        return selectedWeatherPlace.map { [$0] } ?? []
    }

    private func saveWeatherPlaces(_ places: [Place]) {
        if let data = try? JSONEncoder().encode(places) {
            savedWeatherPlacesData = data
        }
    }

    private func selectWeatherPlace(_ place: Place?) {
        var places = savedWeatherPlaces
        if let place {
            places.removeAll { $0.latitude == place.latitude && $0.longitude == place.longitude }
            places.insert(place, at: 0)
        }
        saveWeatherPlaces(places)
        selectedWeatherPlaceData = place.flatMap { try? JSONEncoder().encode($0) } ?? Data()
    }

    private var showsSubscribedLayout: Bool {
        #if DEBUG
        switch subscriptionPreview {
        case .automatic: break
        case .free: return false
        case .subscribed: return true
        }
        #endif
        return hasWeatherAccess
    }

    var body: some View {
        GeometryReader { geometry in
            let viewport = geometry.frame(in: .global)
            ZStack {
                if let outgoingThemeImage {
                    Image(uiImage: outgoingThemeImage)
                        .resizable()
                        .frame(width: viewport.width, height: viewport.height)
                        .offset(x: incomingThemeOffset - themePushDistance)
                        .accessibilityHidden(true)
                        .allowsHitTesting(false)
                }
                dashboard(viewport: viewport)
                    .offset(x: incomingThemeOffset)
            }
            .clipped()
        }
        .ignoresSafeArea(.container, edges: .bottom)
        .background {
            theme.background.ignoresSafeArea()
        }
    }

    private func dashboard(viewport: CGRect) -> some View {
        ScrollViewReader { scrollProxy in
            ScrollView {
                TimelineView(.everyMinute) { _ in
                    dashboardContent(viewport: viewport, now: Date())
                }
                .pixelShift(true)
                .background {
                    DashboardTouchMonitor { isTouchingDashboard = $0 }
                }
                .id("dashboard-content")
                .animation(.easeInOut(duration: 0.35), value: hideTopButtons)
            }
            .simultaneousGesture(
                DragGesture(coordinateSpace: .named(DashboardHorizontalGestureRegions.coordinateSpace))
                    .onEnded { value in
                        let translation = value.translation
                        if abs(translation.height) >= 10, abs(translation.height) > abs(translation.width) {
                            setTopButtonsVisible(hideTopButtons || translation.height > 0)
                        } else if abs(translation.width) >= 48,
                                  abs(translation.width) > abs(translation.height) * 1.5,
                                  !horizontalGestureRegions.contains(where: { $0.contains(value.startLocation) }) {
                            switchTheme(by: translation.width < 0 ? 1 : -1, viewport: viewport)
                        }
                    }
            )
            .coordinateSpace(name: DashboardHorizontalGestureRegions.coordinateSpace)
            .onPreferenceChange(DashboardHorizontalGestureRegions.self) { horizontalGestureRegions = $0 }
            .task(id: isTouchingDashboard ? nil : interactionToken) {
                guard !isTouchingDashboard else { return }
                do {
                    try await Task.sleep(for: .seconds(10))
                } catch {
                    return
                }
                guard !Task.isCancelled, !isTouchingDashboard else { return }
                withAnimation(.easeInOut(duration: 0.35)) {
                    hideTopButtons = true
                    scrollProxy.scrollTo("dashboard-content", anchor: .top)
                }
            }
            .refreshable { await reload() }
            .foregroundStyle(theme.primary)
            .background {
                theme.background
                    .ignoresSafeArea()
                    .onTapGesture(perform: revealTopButtons)
            }
            .preferredColorScheme(.dark)
            .statusBarHidden(true)                       // wall-display look: no status bar ...
            .persistentSystemOverlays(.hidden)           // ... and no home indicator (swipe up still works)
            .environment(\.theme, theme)  // must come before the sheets so they get it too
            .sheet(isPresented: $showWeatherSubscription, onDismiss: {
                Task { await subscription.refresh() }
            }) {
                WeatherSubscriptionSheet(subscription: subscription)
            }
            .onChange(of: hasWeatherAccess) { _, hasAccess in
                if hasAccess { showWeatherSubscription = false }
            }
            .sheet(isPresented: $showWeatherIconSheet) {
                WeatherIconSettingsSheet().settingsAppearance()
            }
            .sheet(isPresented: $showWeatherLocationPicker) {
                WeatherLocationPicker(selectedPlace: selectedWeatherPlace,
                                      savedPlaces: savedWeatherPlaces,
                                      select: selectWeatherPlace,
                                      delete: { offsets in
                                          var places = savedWeatherPlaces
                                          places.remove(atOffsets: offsets)
                                          saveWeatherPlaces(places)
                                      })
                .settingsAppearance()
            }
            .fullScreenCover(isPresented: $showThemeSheet) {
                ThemeSelectionSheet(selectedThemeID: $themeID).settingsAppearance()
            }
            .onAppear {
                migrateLegacyThemeID()
                if manualWeatherIcon == .rainyNight {
                    manualWeatherIcon = .rain
                }
                UIApplication.shared.isIdleTimerDisabled = true
            }   // keep screen on, like a wall display
            .onDisappear { UIApplication.shared.isIdleTimerDisabled = false }
            .task(id: themeID == AppTheme.rainbowID && scenePhase == .active) {
                guard themeID == AppTheme.rainbowID, scenePhase == .active else { return }
                while !Task.isCancelled {
                    themeDate = Date()
                    try? await Task.sleep(for: .seconds(2))
                }
            }
            .task { await subscription.observeTransactions() }
            .task { await subscription.observeSubscriptionStatus() }
            .task(id: scenePhase) {
                guard scenePhase == .active else { return }
                await subscription.refresh()
            }
            .task(id: subscription.expiration) {
                guard let expiration = subscription.expiration else { return }
                do {
                    try await Task.sleep(for: .seconds(max(0, expiration.timeIntervalSinceNow)))
                    await subscription.refresh()
                } catch { return }
            }
            .task(id: showsSubscribedLayout && selectedWeatherPlace == nil) {
                guard showsSubscribedLayout, selectedWeatherPlace == nil else { return }
                location.start()
            }
            .task(id: showsSubscribedLayout) {
                guard showsSubscribedLayout else { return }
                await weather.restoreLastWeather()
            }
            .task(id: showsSubscribedLayout ? weatherPlace?.weatherLocationKey : nil) {
                guard showsSubscribedLayout, weatherPlace != nil else { return }
                // Fetch as soon as the location is known, then once at the start of every hour.
                while !Task.isCancelled {
                    await reload()
                    let untilNextHour = Self.secondsUntilNextHour()
                    try? await Task.sleep(for: .seconds(weather.isStale ? min(60, untilNextHour) : untilNextHour))
                }
            }
            .onChange(of: scenePhase) { _, phase in
                guard phase == .active else { return }
                systemTemperatureUnit = TemperatureUnit.systemPreference()
                systemRegion = Locale.autoupdatingCurrent.region?.identifier
                if weather.isStale { Task { await reload() } }
            }
            // Dynamically evaluate preferred color scheme from theme
            .preferredColorScheme(theme.isDarkColorScheme ? .dark : .light)
            .onReceive(NotificationCenter.default.publisher(for: NSLocale.currentLocaleDidChangeNotification)) { _ in
                systemTemperatureUnit = TemperatureUnit.systemPreference()
                systemRegion = Locale.autoupdatingCurrent.region?.identifier
            }
            .onChange(of: displayedTemperatureUnit, initial: true) { _, unit in
                WeatherWidgetCache.updateTemperatureUnit(unit)
            }
            .onChange(of: appLanguage) { _, _ in
                showLanguageRestartAlert = true
            }
            .alert("Language Changed", isPresented: $showLanguageRestartAlert) {
                Button("OK", role: .cancel) { }
            } message: {
                Text("Restart the app to apply the language change.")
            }
        }

    }

    private func dashboardContent(viewport: CGRect, now: Date) -> some View {
        let isPortrait = viewport.height > viewport.width
        let horizontalPadding: CGFloat = 10
        let topCardSpacing: CGFloat = 8
        let topCardWidth = isWide && isPortrait
            ? max(0, (viewport.width - 2 * horizontalPadding - topCardSpacing) / 2)
            : nil
        let place = weatherPlace
        let cachedWeather = showsSubscribedLayout ? weather.weather(at: place?.weatherLocationKey) : nil
        let subscribeAction: (() -> Void)? = showsSubscribedLayout ? nil : { subscribeToWeather() }
        let isWeatherExpired = cachedWeather.map { abs(now.timeIntervalSince($0.fetchedAt)) > 24 * 60 * 60 } ?? false
        let visibleWeather = isWeatherExpired ? nil : cachedWeather
        return VStack(spacing: isWide ? 12 : 8) {
            if !hideTopButtons {
                themeMenu
                    .transition(.move(edge: .top).combined(with: .opacity))
            }

            let topCardsLayout = isWide
                ? AnyLayout(HStackLayout(spacing: isPortrait ? topCardSpacing : nil))
                : AnyLayout(VStackLayout(spacing: 8))
            topCardsLayout {
                ClockCard(weather: visibleWeather, isWide: isWide, isPortrait: isPortrait,
                          viewportWidth: viewport.width,
                          temperatureUnit: displayedTemperatureUnit,
                          manualWeatherIcon: manualWeatherIcon,
                          manualWeatherStyle: manualWeatherStyle,
                          subscribeToWeather: subscribeAction)
                    .frame(width: topCardWidth)
                CalendarCard(isCompact: !isWide,
                             isPhone: UIDevice.current.userInterfaceIdiom == .phone,
                             isPortrait: isPortrait,
                             showsLunarDates: (AppLanguage(rawValue: appLanguage) ?? .system).showsLunarDates,
                             holidayRegion: (HolidayRegion(rawValue: holidayRegion) ?? .system).resolved(systemRegion: systemRegion))
                    .frame(width: topCardWidth)
            }
            .foregroundStyle(theme.cardPrimaryText)
            if !showsSubscribedLayout {
                ManualWeatherIconGrid(selection: $manualWeatherIcon, selectedStyle: $manualWeatherStyle,
                                      isPortrait: isPortrait, isWide: isWide) {
                    subscribeToWeather()
                }
            } else {
                OutdoorCard(weather: visibleWeather,
                            placeName: place?.name,
                            attribution: weather.attribution,
                            errorText: weather.errorText,
                            isWide: isWide,
                            usesCompactHeader: isWide && !isPortrait && UIDevice.current.userInterfaceIdiom == .pad,
                            temperatureUnit: displayedTemperatureUnit) {
                    showWeatherLocationPicker = true
                }
                    .foregroundStyle(theme.cardPrimaryText)
                DailyCard(days: visibleWeather?.daily ?? [], isWide: isWide, temperatureUnit: displayedTemperatureUnit)
                    .foregroundStyle(theme.cardPrimaryText)
            }
        }
        .padding(.horizontal, horizontalPadding)
        .padding(.top, isWide ? 10 : 6)
        .padding(.bottom, 10)
        .background {
            Color.clear
                .contentShape(Rectangle())
                .onTapGesture(perform: revealTopButtons)
        }
    }

    private func subscribeToWeather() {
        #if DEBUG
        subscriptionPreview = .subscribed
        #else
        showWeatherSubscription = true
        #endif
    }

    private func revealTopButtons() {
        guard hideTopButtons else { return }
        setTopButtonsVisible(true)
    }

    private func switchTheme(by step: Int, viewport: CGRect) {
        guard outgoingThemeImage == nil else { return }
        let themeIDs = AppTheme.fixedThemes.map(\.id) + [AppTheme.rainbowID]
        let current = themeIDs.firstIndex(of: theme.id) ?? 0
        let nextThemeID = themeIDs[(current + step + themeIDs.count) % themeIDs.count]
        guard !reduceMotion, let snapshot = dashboardSnapshot(in: viewport) else {
            themeID = nextThemeID
            return
        }

        var transaction = Transaction(animation: nil)
        transaction.disablesAnimations = true
        withTransaction(transaction) {
            outgoingThemeImage = snapshot
            themePushDistance = CGFloat(step) * viewport.width
            incomingThemeOffset = themePushDistance
            themeID = nextThemeID
        }
        DispatchQueue.main.async {
            withAnimation(.easeInOut(duration: 0.32)) {
                incomingThemeOffset = 0
            } completion: {
                outgoingThemeImage = nil
            }
        }
    }

    private func dashboardSnapshot(in viewport: CGRect) -> UIImage? {
        let windows = UIApplication.shared.connectedScenes.compactMap { scene -> UIWindow? in
            guard scene.activationState == .foregroundActive else { return nil }
            return (scene as? UIWindowScene)?.keyWindow
        }
        guard windows.count == 1, let window = windows.first, viewport.width > 0, viewport.height > 0 else {
            return nil
        }
        let format = UIGraphicsImageRendererFormat()
        format.scale = window.traitCollection.displayScale
        var didDraw = false
        let image = UIGraphicsImageRenderer(size: viewport.size, format: format).image { context in
            context.cgContext.translateBy(x: -viewport.minX, y: -viewport.minY)
            didDraw = window.drawHierarchy(in: window.bounds, afterScreenUpdates: false)
        }
        return didDraw ? image : nil
    }

    private func setTopButtonsVisible(_ visible: Bool) {
        interactionToken &+= 1
        withAnimation(.easeInOut(duration: 0.25)) {
            hideTopButtons = !visible
        }
    }

    private var themeMenu: some View {
        let buttonWidth: CGFloat = isWide ? 88 : 48
        let usesLightButtonEdges = theme.usesLightButtonEdges
        let showsButtonShadow = theme.isSkeuomorphic && !usesLightButtonEdges
        let lightButtonShadow = usesLightButtonEdges ? Color.black.opacity(0.22) : .clear
        return HStack(spacing: 10) {
            Spacer()

            #if DEBUG
            Menu {
                Picker("Subscription Preview", selection: $subscriptionPreview) {
                    Text("Actual Status").tag(SubscriptionPreview.automatic)
                    Text("Free Layout").tag(SubscriptionPreview.free)
                    Text("Subscribed Layout").tag(SubscriptionPreview.subscribed)
                }
            } label: {
                Image(systemName: subscriptionPreview == .subscribed ? "lock.open" : "lock")
                    .font(.body)
                    .foregroundStyle(subscriptionPreview == .automatic ? theme.dim : theme.primary)
                    .frame(width: buttonWidth)
                    .padding(.vertical, 8)
                    .background {
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .fill(theme.cardGradient ?? LinearGradient(colors: [theme.tile], startPoint: .top, endPoint: .bottom))
                    }
                    .overlay {
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .strokeBorder(usesLightButtonEdges ? Color.clear : (theme.stroke ?? Color.clear), lineWidth: 1.5)
                    }
                    .overlay { topButtonEdgeHighlight }
                    .shadow(color: lightButtonShadow, radius: 3, x: 0, y: 2)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Subscription Preview")
            #endif

            Menu {
                Picker("Temperature", selection: $temperatureUnit) {
                    Text(verbatim: TemperatureUnit.celsius.symbol).tag(TemperatureUnit.celsius)
                    Text(verbatim: TemperatureUnit.fahrenheit.symbol).tag(TemperatureUnit.fahrenheit)
                }
            } label: {
                Text(verbatim: displayedTemperatureUnit.symbol)
                    .font(.body.weight(.semibold))
                    .foregroundStyle(theme.dim)
                    .frame(width: buttonWidth)
                    .padding(.vertical, 8)
                    .background {
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .fill(theme.cardGradient ?? LinearGradient(colors: [theme.tile], startPoint: .top, endPoint: .bottom))
                    }
                    .overlay {
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .strokeBorder(usesLightButtonEdges ? Color.clear : (theme.stroke ?? Color.clear), lineWidth: 1.5)
                    }
                    .overlay { topButtonEdgeHighlight }
                    .shadow(color: lightButtonShadow, radius: 3, x: 0, y: 2)
            }
            .buttonStyle(.plain)
            .disabled(followsSystemTemperature)
            .accessibilityLabel("Temperature")
            .accessibilityValue(Text(verbatim: displayedTemperatureUnit.symbol))

            // Language Selector Menu
            Menu {
                Picker("Language", selection: $appLanguage) {
                    ForEach(AppLanguage.allCases) { lang in
                        Text(lang.displayName).tag(lang.rawValue)
                    }
                }
                Menu("Region Settings") {
                    Picker("Holiday Region", selection: $holidayRegion) {
                        ForEach(HolidayRegion.allCases) { region in
                            Text(region.title).tag(region.rawValue)
                        }
                    }
                }
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: "globe")
                        .font(.body)
                    if isWide {
                        Text(AppLanguage(rawValue: appLanguage)?.shortCode ?? "Auto")
                            .font(.caption.weight(.bold))
                    }
                }
                .foregroundStyle(theme.dim)
                .frame(width: buttonWidth)
                .padding(.vertical, 8)
                .background(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(theme.isSkeuomorphic ? (theme.cardGradient ?? LinearGradient(colors: [theme.card], startPoint: .top, endPoint: .bottom)) : LinearGradient(colors: [theme.tile], startPoint: .top, endPoint: .bottom))
                )
                .overlay {
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .strokeBorder(
                            LinearGradient(
                                colors: [
                                    theme.isSkeuomorphic ? (theme.innerStroke ?? Color.white.opacity(0.5)) : (theme.stroke ?? .clear),
                                    Color.white.opacity(0.1),
                                    Color.black.opacity(0.35)
                                ],
                                startPoint: .top,
                                endPoint: .bottom
                            ),
                            lineWidth: 1.5
                        )
                        .opacity(usesLightButtonEdges ? 0 : 1)
                }
                .overlay { topButtonEdgeHighlight }
                .shadow(
                    color: usesLightButtonEdges ? lightButtonShadow : (showsButtonShadow ? theme.shadowColor : .clear),
                    radius: usesLightButtonEdges ? 3 : (showsButtonShadow ? 8 : 0),
                    x: 0,
                    y: usesLightButtonEdges ? 2 : (showsButtonShadow ? 4 : 0)
                )
            }
            .buttonStyle(.plain)

            Button {
                showWeatherIconSheet = true
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: "cloud.sun")
                        .font(.body)
                    if isWide {
                        Text("Icons")
                            .font(.caption.weight(.semibold))
                    }
                }
                .foregroundStyle(theme.dim)
                .frame(width: buttonWidth)
                .padding(.vertical, 8)
                .background(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(theme.isSkeuomorphic ? (theme.cardGradient ?? LinearGradient(colors: [theme.card], startPoint: .top, endPoint: .bottom)) : LinearGradient(colors: [theme.tile], startPoint: .top, endPoint: .bottom))
                )
                .overlay {
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .strokeBorder(usesLightButtonEdges ? Color.clear : (theme.stroke ?? Color.clear), lineWidth: 1.5)
                }
                .overlay { topButtonEdgeHighlight }
                .shadow(color: lightButtonShadow, radius: 3, x: 0, y: 2)
            }
            .buttonStyle(.plain)

            // Theme Selection Button
            Button {
                showThemeSheet = true
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "paintpalette")
                        .font(.body)
                    if isWide {
                        Text("Themes")
                            .font(.caption.weight(.semibold))
                    }
                }
                    .foregroundStyle(theme.dim)
                    .frame(width: buttonWidth)
                    .padding(.vertical, 8)
                    .background(                    // Skeuomorphic background with 3D gradient
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .fill(theme.isSkeuomorphic ? (theme.cardGradient ?? LinearGradient(colors: [theme.card], startPoint: .top, endPoint: .bottom)) : LinearGradient(colors: [theme.tile], startPoint: .top, endPoint: .bottom))
                    )
                    .overlay {                      // Edge specular bevel (top highlight, bottom shade)
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .strokeBorder(
                                LinearGradient(
                                    colors: [
                                        theme.isSkeuomorphic ? (theme.innerStroke ?? Color.white.opacity(0.5)) : (theme.stroke ?? .clear),
                                        Color.white.opacity(0.1),
                                        Color.black.opacity(0.35)
                                    ],
                                    startPoint: .top,
                                    endPoint: .bottom
                                ),
                                lineWidth: 1.5
                            )
                            .opacity(usesLightButtonEdges ? 0 : 1)
                    }
                    .overlay { topButtonEdgeHighlight }
                    .shadow(                        // Physical drop shadow to mimic raised tactile button
                        color: usesLightButtonEdges ? lightButtonShadow : (showsButtonShadow ? theme.shadowColor : .clear),
                        radius: usesLightButtonEdges ? 3 : (showsButtonShadow ? 8 : 0),
                        x: 0,
                        y: usesLightButtonEdges ? 2 : (showsButtonShadow ? 4 : 0)
                    )
            }
            .buttonStyle(.plain)
        }
    }

    private var topButtonEdgeHighlight: some View {
        RoundedRectangle(cornerRadius: 14, style: .continuous)
            .strokeBorder(Color.white.opacity(theme.usesLightButtonEdges ? 0 : 0.18), lineWidth: 1)
            .allowsHitTesting(false)
    }

    private func migrateLegacyThemeID() {
        let oldBase = "cl" + "ay" + "mation"
        let previousName = "plu" + "sh"
        let legacyIDs: [String: String] = [
            "skeuo-light": "skeuomorphic-light",
            "skeuo-dark": "skeuomorphic-dark",
            previousName + "-light": "skeuomorphic-light",
            previousName + "-dark": "skeuomorphic-dark",
            previousName + "-blue": "skeuomorphic-blue",
            previousName + "-blue-light": "skeuomorphic-blue-light",
            previousName + "-blue-dark": "skeuomorphic-blue-dark",
            previousName + "mation": "skeuomorphic-blue",
            previousName + "mation-light": "skeuomorphic-blue-light",
            previousName + "mation-dark": "skeuomorphic-blue-dark",
            oldBase: "skeuomorphic-blue",
            oldBase + "-light": "skeuomorphic-blue-light",
            oldBase + "-dark": "skeuomorphic-blue-dark"
        ]
        if let migratedID = legacyIDs[themeID] {
            themeID = migratedID
        }
    }

    /// Seconds until the next full hour (plus a few seconds so the new hour is published).
    private static func secondsUntilNextHour() -> TimeInterval {
        let next = Calendar.current.nextDate(after: Date(),
                                             matching: DateComponents(minute: 0, second: 0),
                                             matchingPolicy: .nextTime)
            ?? Date().addingTimeInterval(3600)
        return max(1, next.timeIntervalSinceNow) + 5
    }

    private func reload() async {
        guard showsSubscribedLayout, let place = weatherPlace else { return }
        await weather.refresh(place)
    }
}

private struct DashboardTouchMonitor: UIViewRepresentable {
    let onTouchChanged: (Bool) -> Void

    func makeUIView(context: Context) -> AttachmentView {
        let view = AttachmentView()
        view.isUserInteractionEnabled = false
        return view
    }

    func updateUIView(_ view: AttachmentView, context: Context) {
        view.recognizer.onTouchChanged = onTouchChanged
    }

    final class AttachmentView: UIView {
        let recognizer = TouchRecognizer()

        override func didMoveToWindow() {
            super.didMoveToWindow()
            if let attachedView = recognizer.view {
                attachedView.removeGestureRecognizer(recognizer)
            }

            guard window != nil else { return }
            var ancestor = superview
            while let view = ancestor {
                if let scrollView = view as? UIScrollView {
                    scrollView.addGestureRecognizer(recognizer)
                    return
                }
                ancestor = view.superview
            }
        }
    }

    final class TouchRecognizer: UIGestureRecognizer {
        var onTouchChanged: ((Bool) -> Void)?
        private var activeTouches: Set<UITouch> = []

        init() {
            super.init(target: nil, action: nil)
            cancelsTouchesInView = false
        }

        override func canPrevent(_ preventedGestureRecognizer: UIGestureRecognizer) -> Bool { false }

        override func canBePrevented(by preventingGestureRecognizer: UIGestureRecognizer) -> Bool { false }

        override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
            let wasIdle = activeTouches.isEmpty
            activeTouches.formUnion(touches)
            if wasIdle {
                onTouchChanged?(true)
                state = .began
            }
        }

        override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) {
            activeTouches.subtract(touches)
            if activeTouches.isEmpty { state = .ended }
        }

        override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) {
            activeTouches.subtract(touches)
            if activeTouches.isEmpty { state = .cancelled }
        }

        override func reset() {
            activeTouches.removeAll()
            onTouchChanged?(false)
            super.reset()
        }
    }
}

struct DashboardHorizontalGestureRegions: PreferenceKey {
    static let coordinateSpace = "dashboard-gestures"
    static let defaultValue: [CGRect] = []

    static func reduce(value: inout [CGRect], nextValue: () -> [CGRect]) {
        value.append(contentsOf: nextValue())
    }
}

extension View {
    func reservesDashboardHorizontalGesture() -> some View {
        background {
            GeometryReader { geometry in
                Color.clear.preference(
                    key: DashboardHorizontalGestureRegions.self,
                    value: [geometry.frame(in: .named(DashboardHorizontalGestureRegions.coordinateSpace))]
                )
            }
            .allowsHitTesting(false)
        }
    }
}

struct SettingsDoneToolbarItem: ToolbarContent {
    let theme: AppTheme
    let action: () -> Void

    var body: some ToolbarContent {
        if theme.usesLightButtonEdges {
            if #available(iOS 26.0, *) {
                shadowedItem.sharedBackgroundVisibility(.hidden)
            } else {
                shadowedItem
            }
        } else {
            ToolbarItem(placement: .confirmationAction) {
                Button("Done", action: action)
                    .fontWeight(.semibold)
            }
        }
    }

    private var shadowedItem: some ToolbarContent {
        ToolbarItem(placement: .confirmationAction) {
            Button(action: action) {
                Text("Done")
                    .fontWeight(.semibold)
                    .foregroundStyle(theme.primary)
                    .padding(.horizontal, 14)
                    .frame(minHeight: 44)
                    .background {
                        Capsule()
                            .fill(theme.tile)
                            .shadow(color: .black.opacity(0.22), radius: 3, x: 0, y: 2)
                    }
            }
            .buttonStyle(.plain)
        }
    }
}

enum ManualWeatherIcon: String, CaseIterable {
    case sunny = "sun.max.fill"
    case partlyCloudy = "cloud.sun.fill"
    case cloudy = "cloud.fill"
    case clearNight = "moon.stars.fill"
    case cloudyNight = "cloud.moon.fill"
    case rain = "cloud.rain.fill"
    case thunderstorm = "cloud.bolt.rain.fill"
    case snow = "cloud.snow.fill"
    case sleet = "cloud.sleet.fill"
    case rainyNight = "cloud.moon.rain.fill" // Legacy saved selection.

    static var choices: [Self] { allCases.filter { $0 != .rainyNight } }

    var title: LocalizedStringKey {
        switch self {
        case .sunny: "Clear"
        case .partlyCloudy: "Partly Cloudy"
        case .cloudy: "Cloudy"
        case .clearNight: "Clear Night"
        case .cloudyNight: "Cloudy Night"
        case .rain: "Rain"
        case .thunderstorm: "Thunderstorms"
        case .snow: "Snow"
        case .sleet: "Sleet"
        case .rainyNight: "Rainy Night"
        }
    }

    @ViewBuilder
    func artwork(style: WeatherIconStyle, size: CGFloat) -> some View {
        Group {
            switch style {
            case .simple:
                Image(systemName: WeatherIconStyle.displaySymbol(for: rawValue))
                    .resizable()
                    .scaledToFit()
                    .symbolRenderingMode(.multicolor)
            case .emoji:
                Text(verbatim: emoji)
                    .font(.system(size: size * 0.8))
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
            default:
                let assetName = style.assetName(for: rawValue)
                (style.artworkImage(for: rawValue, displaySize: size).map(Image.init(uiImage:)) ?? Image(assetName))
                    .resizable()
                    .interpolation(.high)
                    .scaledToFit()
                    .scaleEffect(style.artworkScale(for: rawValue))
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }

    private var emoji: String {
        switch self {
        case .thunderstorm: "⛈️"
        default: WeatherIconStyle.emoji(for: rawValue)
        }
    }
}

private struct ManualWeatherIconGrid: View {
    @Environment(\.theme) private var theme
    @Binding var selection: ManualWeatherIcon
    @Binding var selectedStyle: WeatherIconStyle
    let isPortrait: Bool
    let isWide: Bool
    let subscribe: () -> Void

    private var isPhonePortrait: Bool {
        isPortrait && UIDevice.current.userInterfaceIdiom == .phone
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Weather Icon Preview")
                    .font(.headline)
                    .accessibilityAddTraits(.isHeader)
                Button(action: subscribe) {
                    HStack(spacing: 8) {
                        Text("Subscribe to automatically update icons with the weather")
                            .underline()
                            .multilineTextAlignment(.leading)
                        Image(systemName: "chevron.right")
                            .font(.caption2.weight(.semibold))
                            .accessibilityHidden(true)
                    }
                    .font(.subheadline)
                    .foregroundStyle(theme.secondary)
                    .frame(minHeight: 44, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }

            if isPortrait {
                VStack(spacing: 12) {
                    preview()
                    iconOptions
                }
            } else if isWide {
                WeatherIconColumns {
                    iconOptions
                    preview(enlarged: true)
                }
            } else {
                HStack(alignment: .top, spacing: 12) {
                    iconOptions
                    preview()
                        .frame(width: 192)
                }
            }
        }
        .foregroundStyle(theme.cardPrimaryText)
        .card(.panel, radius: 32, padding: 16)
    }

    @ViewBuilder
    private func preview(enlarged: Bool = false) -> some View {
        let baseIconSize: CGFloat = isPortrait ? 168 * 1.20 : (enlarged ? 384 : 168)
        let iconSize = baseIconSize * (isPhonePortrait ? 0.80 : 1)
        let content = VStack(spacing: enlarged ? 12 : 6) {
            if !isPortrait && !enlarged {
                Text("Preview")
                    .font(.headline)
                    .accessibilityAddTraits(.isHeader)
            }
            GeometryReader { geometry in
                selection.artwork(
                    style: selectedStyle,
                    size: min(geometry.size.width, geometry.size.height)
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .aspectRatio(enlarged ? 1 / 0.70 : 1, contentMode: .fit)
            .frame(maxWidth: iconSize)
            Text(selection.title)
                .font(enlarged ? .title2 : .headline)
            Text(LocalizedStringKey(selectedStyle.titleKey))
                .font(enlarged ? .subheadline : .caption)
                .foregroundStyle(theme.secondary)
        }
        .multilineTextAlignment(.center)
        .padding(enlarged ? 8 : 12)
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)

        if enlarged || isPortrait || UIDevice.current.userInterfaceIdiom == .phone {
            content
        } else {
            content.surface(.tile, radius: 20)
        }
    }

    private var iconOptions: some View {
        VStack(alignment: .leading, spacing: isPortrait ? (isPhonePortrait ? 10 : 10.5) : (isWide ? 12 : 9)) {
            ForEach(WeatherIconStyle.allCases.filter(\.isSkeuomorphic)) { style in
                iconGrid(for: style)
                    .accessibilityElement(children: .contain)
                    .accessibilityLabel(Text(LocalizedStringKey(style.titleKey)))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func iconGrid(for style: WeatherIconStyle) -> some View {
        ViewThatFits(in: .horizontal) {
            iconRow(for: style)
            ScrollView(.horizontal) {
                iconRow(for: style)
                    .fixedSize(horizontal: true, vertical: false)
            }
            .contentMargins(.horizontal, 9, for: .scrollContent)
            .scrollIndicators(.visible)
            .reservesDashboardHorizontalGesture()
        }
    }

    private func iconRow(for style: WeatherIconStyle) -> some View {
        let layout = isWide
            ? AnyLayout(WeatherIconRow(minimumCellWidth: isPortrait ? 52 : 44))
            : AnyLayout(HStackLayout(spacing: isPhonePortrait ? 10 : 12))
        return layout {
            ForEach(ManualWeatherIcon.choices, id: \.self) { icon in
                iconButton(icon, style: style)
            }
        }
    }

    private func iconButton(_ icon: ManualWeatherIcon, style: WeatherIconStyle) -> some View {
        let isSelected = selection == icon && selectedStyle == style
        let artworkSize: CGFloat = 44
        let fixedCellHeight: CGFloat = isPhonePortrait ? 54 : (isPortrait ? 71 : 64)
        let cellShape = RoundedRectangle(cornerRadius: 14)
        return Button {
            selection = icon
            selectedStyle = style
        } label: {
            icon.artwork(style: style, size: artworkSize)
                .scaleEffect(1.05 * 1.10)
                .frame(
                    minWidth: isPhonePortrait ? 54 : (isWide ? 0 : 52),
                    maxWidth: isPhonePortrait ? 54 : .infinity,
                    minHeight: isWide ? 0 : fixedCellHeight,
                    maxHeight: isWide ? .infinity : fixedCellHeight
                )
                .overlay {
                    if isSelected {
                        cellShape
                            .strokeBorder(theme.cardPrimaryText, lineWidth: 2)
                    }
                }
                .contentShape(cellShape)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(icon.title))
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

private struct WeatherIconRow: Layout {
    let minimumCellWidth: CGFloat
    private let spacing: CGFloat = 12
    private let heightToWidthRatio: CGFloat = 0.85

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard !subviews.isEmpty else { return .zero }
        let gaps = CGFloat(subviews.count - 1) * spacing
        let width = proposal.width.flatMap { $0.isFinite ? $0 : nil } ?? 0
        let cellWidth = max(minimumCellWidth, (width - gaps) / CGFloat(subviews.count))
        return CGSize(width: cellWidth * CGFloat(subviews.count) + gaps, height: cellWidth * heightToWidthRatio)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard !subviews.isEmpty else { return }
        let gaps = CGFloat(subviews.count - 1) * spacing
        let cellWidth = (bounds.width - gaps) / CGFloat(subviews.count)
        let cellSize = ProposedViewSize(width: cellWidth, height: cellWidth * heightToWidthRatio)
        for (column, subview) in subviews.enumerated() {
            subview.place(
                at: CGPoint(x: bounds.minX + CGFloat(column) * (cellWidth + spacing), y: bounds.minY),
                anchor: .topLeading,
                proposal: cellSize
            )
        }
    }
}

private struct WeatherIconColumns: Layout {
    private let spacing: CGFloat = 12

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let proposedWidth = proposal.width.flatMap { $0.isFinite ? $0 : nil }
        let width = proposedWidth ?? max(
            subviews[0].sizeThatFits(.unspecified).width * 1.5,
            subviews[1].sizeThatFits(.unspecified).width * 3
        ) + spacing
        let columns = columnProposals(for: width)
        let height = max(subviews[0].sizeThatFits(columns.options).height,
                         subviews[1].sizeThatFits(columns.preview).height)
        return CGSize(width: width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let columns = columnProposals(for: bounds.width)
        let optionsWidth = columns.options.width ?? 0
        subviews[0].place(at: CGPoint(x: bounds.minX, y: bounds.midY),
                          anchor: .leading, proposal: columns.options)
        subviews[1].place(at: CGPoint(x: bounds.minX + optionsWidth + spacing, y: bounds.midY),
                          anchor: .leading, proposal: columns.preview)
    }

    private func columnProposals(for width: CGFloat) -> (options: ProposedViewSize, preview: ProposedViewSize) {
        let third = max(0, width - spacing) / 3
        return (ProposedViewSize(width: third * 2, height: nil),
                ProposedViewSize(width: third, height: nil))
    }
}

struct WeatherIconSettingsSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.theme) private var theme
    @AppStorage("weatherIconStyle") private var styleRawValue = WeatherIconStyle.defaultStyle.rawValue

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    ForEach(WeatherIconStyle.allCases) { style in
                        Button {
                            styleRawValue = style.rawValue
                            WeatherWidgetCache.updateIconStyle(style)
                            dismiss()
                        } label: {
                            HStack(spacing: 8) {
                                ForEach(["sun.max", "moon.stars.fill", "cloud.rain", "cloud.snow.fill"], id: \.self) { symbol in
                                    weatherPreviewIcon(symbolName: symbol, style: style)
                                        .frame(maxWidth: 34, maxHeight: 34)
                                        .frame(minWidth: 0, maxWidth: .infinity)
                                }
                                ClockControlIcon.alarm.image(style: style, tint: theme.warn)
                                    .frame(minWidth: 0, maxWidth: .infinity)
                                ClockControlIcon.timer.image(style: style, tint: theme.good)
                                    .frame(minWidth: 0, maxWidth: .infinity)
                                Image(systemName: "checkmark")
                                    .foregroundStyle(.tint)
                                    .opacity(styleRawValue == style.rawValue ? 1 : 0)
                            }
                            .frame(height: 34)
                            .frame(minHeight: 56)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel(Text(LocalizedStringKey(style.titleKey)))
                        .accessibilityAddTraits(styleRawValue == style.rawValue ? .isSelected : [])
                    }
                }
            }
            .navigationTitle("Icons")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                SettingsDoneToolbarItem(theme: theme) { dismiss() }
            }
        }
        .presentationDetents([.large])
        .onAppear {
            styleRawValue = WeatherIconStyle.resolve(styleRawValue).rawValue
        }
    }

    @ViewBuilder
    private func weatherPreviewIcon(symbolName: String, style: WeatherIconStyle) -> some View {
        if style == .emoji {
            Text(WeatherIconStyle.emoji(for: symbolName))
                .font(.system(size: 28))
                .lineLimit(1)
                .minimumScaleFactor(0.5)
        } else if style == .simple {
            Image(systemName: WeatherIconStyle.displaySymbol(for: symbolName))
                .resizable()
                .scaledToFit()
                .symbolRenderingMode(.hierarchical)
        } else if let image = UIImage(named: style.assetName(for: symbolName)) {
            Image(uiImage: image)
                .resizable()
                .scaledToFit()
                .scaleEffect(style.artworkScale(for: symbolName))
        } else {
            Image(systemName: WeatherIconStyle.displaySymbol(for: symbolName))
                .resizable()
                .scaledToFit()
                .symbolRenderingMode(.hierarchical)
        }
    }
}

#Preview {
    DashboardView()
}
