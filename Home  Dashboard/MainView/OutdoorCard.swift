import SwiftUI
import UIKit
import WeatherKit
import MapKit

// MARK: - Outdoor card (data from the network)

struct OutdoorCard: View {
    @Environment(\.theme) private var theme
    @Environment(\.locale) private var locale
    let weather: OutdoorWeather?
    let placeName: String?
    let attribution: WeatherAttribution?
    let errorText: String?
    let isWide: Bool
    let usesCompactHeader: Bool
    let temperatureUnit: TemperatureUnit
    let selectLocation: () -> Void

    @Environment(\.colorScheme) private var colorScheme
    @State private var forecastTimelineStart = Date()
    @ScaledMetric(relativeTo: .subheadline) private var minimumMetricTileWidth: CGFloat = 112

    private var metricColumnSpacing: CGFloat { isWide ? 9 : 15 }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            header
            hourlyStrip
            ViewThatFits(in: .horizontal) {
                metricGrid(columns: 8)
                    .frame(minWidth: minimumMetricGridWidth(columns: 8))
                metricGrid(columns: 4)
                    .frame(minWidth: minimumMetricGridWidth(columns: 4))
                metricGrid(columns: 2)
            }
        }
        .card(.panel, radius: 32, padding: 10)
    }

    private func minimumMetricGridWidth(columns: Int) -> CGFloat {
        CGFloat(columns) * minimumMetricTileWidth
            + CGFloat(columns - 1) * metricColumnSpacing
    }

    private func metricGrid(columns: Int) -> some View {
        LazyVGrid(
            columns: Array(repeating: GridItem(.flexible(), spacing: metricColumnSpacing), count: columns),
            spacing: 15
        ) {
            temperatureTile
            humidityTile
            uvTile
            windTile
            visibilityTile
            pressureTile
            precipitationAmountTile
            precipitationChanceTile
        }
    }

    private var header: some View {
        let iconHeight: CGFloat = isWide && !usesCompactHeader ? 26 : 20
        return HStack(spacing: 10) {
            let locationLayout = isWide ? AnyLayout(HStackLayout(spacing: 10))
                : AnyLayout(VStackLayout(alignment: .leading, spacing: 2))
            locationLayout {
                locationButton
                dataAttribution.opacity(isWide ? 0.3 : 0.5)
            }
            if let weather {
                HStack(spacing: 8) {
                    AdaptiveWeatherView(
                        symbolName: weather.symbolName,
                        theme: theme,
                        height: iconHeight,
                        severity: weather.severity,
                        symbolPointSize: usesCompactHeader ? 28 : 34,
                        assetScale: isWide ? 1 : 1.3,
                        reservesScaledAssetWidth: true
                    )
                    Text(LocalizedStringKey(weather.currentWeatherLabelConditionKey ?? weather.conditionText))
                        .lineLimit(1)
                }
                .font(.headline.weight(.semibold))
                .foregroundStyle(theme.secondary)
                .minimumScaleFactor(0.3)
                .frame(maxWidth: .infinity, alignment: .trailing)
            }
        }.padding(.horizontal, 10)
    }

    private var locationButton: some View {
        VStack(alignment: .leading, spacing: 2) {
            Button(action: selectLocation) {
                HStack(spacing: 5) {
                    Text(placeName ?? String(localized: "Weather Location"))
                        .font(.title2.weight(isWide ? .regular : .bold))
                        .lineLimit(1)
                    Image(systemName: "chevron.down")
                        .font(.caption.weight(.semibold))
                        .accessibilityHidden(true)
                }
                .padding(.vertical, usesCompactHeader ? 3 : 6)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHint("Choose a weather location")

            if let errorText {
                Text(weather == nil ? "Weather unavailable: \(errorText)" : "Update failed, showing last data")
                    .font(.headline)
                    .foregroundStyle(theme.warn)
                    .lineLimit(3)
            }
        }
    }

    // Hourly forecast
    private var hourlyStrip: some View {
        VStack(alignment: .leading, spacing: 4) {
            if let weather {
                let forecastDates = weather.hourly.map(\.date).filter { $0 > forecastTimelineStart }.sorted()
                TimelineView(.explicit([forecastTimelineStart] + forecastDates)) { context in
                    let now = max(context.date, Date())
                    ScrollView(.horizontal, showsIndicators: false) {
                        LazyHStack(spacing: 4) {
                            ForEach(weather.hourly.filter { $0.date > now }.prefix(24)) { hour in
                                hourlyColumn(LocalizedStringKey(Fmt.time.string(from: hour.date)),
                                             temperature: hour.temperature, symbolName: hour.symbolName,
                                             severity: hour.severity,
                                             precipitationChance: hour.precipitationChance.map { Double($0) / 100 })
                            }
                        }
                        .padding(.vertical, 4)
                    }
                    .reservesDashboardHorizontalGesture()
                }
            } else {
                Text("--")
                    .foregroundStyle(theme.dim)
                    .frame(height: 100)
                    .padding(.vertical, 4)
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.significantTimeChangeNotification)) { _ in
            forecastTimelineStart = Date()
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .surface(.tile, radius: 24)
    }

    private func hourlyColumn(
        _ title: LocalizedStringKey,
        temperature: Double,
        symbolName: String,
        severity: WeatherAlertSeverity,
        precipitationChance: Double?
    ) -> some View {
        let chanceText = precipitationChance?.formatted(.percent.precision(.fractionLength(0)).locale(locale)) ?? "—"
        return VStack(spacing: 10) {
            Text(title)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(theme.secondary)
            VStack(spacing: 3) {
                AdaptiveWeatherView(symbolName: symbolName, theme: theme, height: 34, severity: severity)
                Text(verbatim: chanceText)
                    .font(.caption.weight(.semibold))
                    .monospacedDigit()
                    .foregroundStyle(theme.secondary)
            }
            Text("\(Int(temperatureUnit.value(fromCelsius: temperature).rounded()))°")
                .font(.title3.weight(.heavy))
                .monospacedDigit()
        }
        .frame(width: 64)
    }

    // Tiles
    private var temperatureTile: some View {
        StatTile(title: "Temperature",
                 value: weather.map { "\(Int(temperatureUnit.value(fromCelsius: $0.temperature).rounded()))" } ?? "--",
                 unit: temperatureUnit.symbol,
                 caption: weather.map { LocalizedStringKey("Feels like \(Int(temperatureUnit.value(fromCelsius: $0.feelsLike).rounded()))°") } ?? " ")
    }

    private var humidityTile: some View {
        StatTile(title: "Humidity",
                 value: weather.map { "\($0.humidity)" } ?? "--",
                 unit: "%",
                 caption: weather.map { LocalizedStringKey(WeatherText.humidity($0.humidity)) } ?? " ")
    }

    private var uvTile: some View {
        let index = weather?.uvIndex
        let label = index.map { WeatherText.uv($0) }
        return StatTile(title: "UV Index",
                        value: index.map { "\($0)" } ?? "--",
                        unit: "UV",
                        caption: label.map { LocalizedStringKey($0.text) } ?? " ",
                        captionColor: (label?.good ?? false) ? theme.good : theme.warn)
    }

    // Required by Apple's WeatherKit terms: Weather mark + link to the legal page.
    private var dataAttribution: some View {
        HStack(spacing: 10) {
            if let attribution {
                AsyncImage(url: colorScheme == .dark ? attribution.combinedMarkDarkURL
                                                     : attribution.combinedMarkLightURL) { image in
                    image.resizable().scaledToFit()
                } placeholder: {
                    Text(attribution.serviceName)
                }
                .frame(height: 14)
            } else {
                Text(" Weather")
            }
            Spacer(minLength: 0)
        }
        .font(.caption)
        .foregroundStyle(theme.dim)
    }

    private var windTile: some View {
        StatTile(title: "Wind Speed",
                 value: weather.map { "\(Int($0.windSpeed.rounded()))" } ?? "--",
                 unit: "km/h",
                 caption: weather.map {
                     let wind = WeatherText.wind(speedKmh: $0.windSpeed, degrees: $0.windDirection)
                     return LocalizedStringKey("\(wind.direction) wind, Level \(wind.level)")
                 } ?? " ")
    }

    private var visibilityTile: some View {
        StatTile(title: "Visibility",
                 value: weather?.visibilityKilometers?.formatted(.number.precision(.fractionLength(0...1)).locale(locale)) ?? "--",
                 unit: "km",
                 caption: visibilityCaption)
    }

    private var visibilityCaption: LocalizedStringKey {
        guard let distance = weather?.visibilityKilometers, distance.isFinite, distance >= 0 else {
            return "Equiv. haze:\n—"
        }
        switch distance {
        case 10...: return "Equiv. haze:\nNone"
        case 5..<10: return "Equiv. haze:\nLight"
        case 2..<5: return "Equiv. haze:\nMed."
        default: return "Equiv. haze:\nHeavy"
        }
    }

    private var pressureTile: some View {
        StatTile(title: "Pressure",
                 value: weather?.pressureHectopascals?.formatted(.number.grouping(.never).precision(.fractionLength(0)).locale(locale)) ?? "--",
                 unit: "hPa",
                 caption: pressureAltitudeCaption)
    }

    private var pressureAltitudeCaption: LocalizedStringKey {
        guard let pressure = weather?.pressureHectopascals, pressure.isFinite, pressure > 0 else {
            return "Equiv. alt.:\n—"
        }
        // Standard-atmosphere equivalent of the reported sea-level pressure.
        let altitude = 44_330.77 * (1 - pow(pressure / 1_013.25, 1 / 5.25588))
        let roundedAltitude = altitude.rounded()
        let meters = (roundedAltitude == 0 ? 0 : roundedAltitude)
            .formatted(.number.precision(.fractionLength(0)).locale(locale))
        return "Equiv. alt.:\n\(meters) m"
    }

    private var precipitationAmountTile: some View {
        StatTile(title: "Precipitation Amount",
                 value: weather?.hourlyPrecipitationMillimeters?.formatted(.number.precision(.fractionLength(0...2)).locale(locale)) ?? "--",
                 unit: "mm",
                 caption: "This Hour")
    }

    private var precipitationChanceTile: some View {
        StatTile(title: "Precipitation Chance",
                 value: weather?.hourlyPrecipitationChance.map { ($0 * 100).formatted(.number.precision(.fractionLength(0)).locale(locale)) } ?? "--",
                 unit: "%",
                 caption: "This Hour")
    }
}

struct StatTile: View {
    @Environment(\.theme) private var theme
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    let title: LocalizedStringKey
    let value: String
    let unit: String
    let caption: LocalizedStringKey
    var captionColor: Color? = nil
    private var isWide: Bool { horizontalSizeClass == .regular }
    private var valueFont: Font { .system(size: isWide ? 30 : 36, weight: .heavy) }

    var body: some View {
        VStack(spacing: 6) {
            Text(title)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(theme.secondary)
                .lineLimit(isWide ? 2 : 1, reservesSpace: true)
                .minimumScaleFactor(0.7)
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(value)
                    .font(valueFont)
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                Text(unit)
                    .font(.footnote.weight(.bold))
                    .foregroundStyle(theme.dim)
                    .fixedSize()
            }
            .frame(height: isWide ? 36 : 44)
            Text(verbatim: "0")
                .font(.subheadline.weight(.semibold))
                .lineLimit(2, reservesSpace: true)
                .hidden()
                .accessibilityHidden(true)
                .frame(maxWidth: .infinity)
                .overlay(alignment: .bottom) {
                    Text(caption)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(captionColor ?? theme.secondary)
                        .lineLimit(2)
                        .minimumScaleFactor(0.8)
                }
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity)
        .card(.tile, radius: 24, padding: isWide ? 10 : 16, showsShadow: false)
    }
}


struct WeatherLocationPicker: View {
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @State private var searchState = SearchState.idle

    let selectedPlace: Place?
    let savedPlaces: [Place]
    let select: (Place?) -> Void
    let delete: (IndexSet) -> Void

    private struct SearchResult: Identifiable {
        let id = UUID()
        let place: Place

        init(item: MKMapItem) {
            let coordinate: CLLocationCoordinate2D
            let address: String?
            if #available(iOS 26, *) {
                coordinate = item.location.coordinate
                address = item.addressRepresentations?.fullAddress(includingRegion: true, singleLine: true)
            } else {
                coordinate = item.placemark.coordinate
                address = [item.placemark.locality, item.placemark.administrativeArea, item.placemark.country]
                    .compactMap { $0 }
                    .joined(separator: ", ")
            }
            place = Place(latitude: coordinate.latitude, longitude: coordinate.longitude,
                          name: item.name ?? address, address: address)
        }
    }

    private enum SearchState {
        case idle
        case loading
        case results([SearchResult])
        case failed
    }

    var body: some View {
        NavigationStack {
            List {
                Button {
                    choose(nil)
                } label: {
                    HStack {
                        Label("Use Current Location", systemImage: "location")
                        if selectedPlace == nil {
                            Spacer()
                            Image(systemName: "checkmark")
                                .accessibilityLabel("Selected")
                        }
                    }
                }

                switch searchState {
                case .idle:
                    if !savedPlaces.isEmpty {
                        Section("Saved Locations") {
                            ForEach(savedPlaces, id: \.self) { place in
                                locationRow(place)
                            }
                            .onDelete(perform: delete)
                        }
                    }
                case .loading:
                    ProgressView("Searching…")
                case .results(let results) where results.isEmpty:
                    Text("No locations found").foregroundStyle(.secondary)
                case .results(let results):
                    ForEach(results) { result in
                        locationRow(result.place)
                    }
                case .failed:
                    Text("Location search failed. Try again.").foregroundStyle(.secondary)
                }
            }
            .navigationTitle("Weather Location")
            .navigationBarTitleDisplayMode(.inline)
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Search city or address")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") { dismiss() }
                }
                if case .idle = searchState, !savedPlaces.isEmpty {
                    ToolbarItem(placement: .primaryAction) {
                        EditButton()
                    }
                }
            }
            .task(id: query) {
                await search(query.trimmingCharacters(in: .whitespacesAndNewlines))
            }
        }
    }

    private func locationRow(_ place: Place) -> some View {
        Button {
            choose(place)
        } label: {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text(place.name ?? String(localized: "Weather Location"))
                        .foregroundStyle(.primary)
                    if let address = place.address, !address.isEmpty, address != place.name {
                        Text(address).font(.subheadline).foregroundStyle(.secondary)
                    }
                }
                if selectedPlace == place {
                    Spacer()
                    Image(systemName: "checkmark")
                        .accessibilityLabel("Selected")
                }
            }
        }
    }

    private func choose(_ place: Place?) {
        select(place)
        dismiss()
    }

    private func search(_ query: String) async {
        guard !query.isEmpty else {
            searchState = .idle
            return
        }
        searchState = .loading
        do {
            try await Task.sleep(for: .milliseconds(350))
            let request = MKLocalSearch.Request()
            request.naturalLanguageQuery = query
            let search = MKLocalSearch(request: request)
            let response = try await search.start()
            try Task.checkCancellation()
            searchState = .results(response.mapItems.map(SearchResult.init))
        } catch {
            guard !Task.isCancelled else { return }
            if (error as? MKError)?.code == .placemarkNotFound {
                searchState = .results([])
            } else {
                searchState = .failed
            }
        }
    }
}
