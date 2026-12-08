import SwiftUI
import UIKit

extension Color {
    static let cardWhiteText = Color.white.opacity(0.95)

    init(hex: UInt32) {
        self.init(.sRGB,
                  red: Double((hex >> 16) & 0xFF) / 255,
                  green: Double((hex >> 8) & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255,
                  opacity: 1)
    }
}

extension WeatherIconStyle {
    func artworkImage(for symbolName: String, displaySize: CGFloat) -> UIImage? {
        let name = assetName(for: symbolName)
        if displaySize >= 80, let preview = UIImage(named: "preview-\(name)") {
            return preview
        }
        return UIImage(named: name)
    }
}

/// Weather icon style is selected independently from the app theme.
struct AdaptiveWeatherView: View {
    let symbolName: String
    let theme: AppTheme
    var height: CGFloat = 34
    var severity: WeatherAlertSeverity = .none
    var symbolPointSize: CGFloat? = nil
    var assetScale: CGFloat = 1
    var reservesScaledAssetWidth = false
    @AppStorage("weatherIconStyle") private var styleRawValue = WeatherIconStyle.defaultStyle.rawValue

    private var selectedStyle: WeatherIconStyle {
        WeatherIconStyle.resolve(styleRawValue)
    }

    private var useSkeuomorphicIcons: Bool {
        selectedStyle.isSkeuomorphic
    }

    private var imageStyle: WeatherIconStyle {
        return selectedStyle
    }

    var body: some View {
        if severity != .none && (selectedStyle.isSkeuomorphic || selectedStyle == .emoji) {
            let alertColor: Color = severity == .danger ? .red : .yellow
            let iconSize = symbolPointSize ?? 42
            Image(systemName: WeatherIconStyle.displaySymbol(for: symbolName))
                .symbolRenderingMode(.monochrome)
                .foregroundStyle(alertColor)
                .font(.system(size: iconSize))
                .frame(height: height * 1.5)
                .overlay(alignment: .center) {
                    Image(systemName: "exclamationmark")
                        .font(.system(size: iconSize * 0.26, weight: .bold))
                        .foregroundStyle(alertColor)
                        .frame(width: iconSize * 0.4, height: iconSize * 0.4)
                        .background(.black.opacity(0.85), in: Circle())
                        .accessibilityHidden(true)
                }
        } else if selectedStyle == .emoji {
            let emoji = Text(WeatherIconStyle.emoji(for: symbolName))
                .font(.system(size: symbolPointSize ?? 42))
            if symbolPointSize != nil {
                emoji
                    .lineLimit(1)
                    .minimumScaleFactor(0.4)
                    .frame(height: height * 1.5)
            } else {
                emoji.frame(height: height * 1.5)
            }
        } else if useSkeuomorphicIcons,
           let asset = imageStyle.artworkImage(for: symbolName, displaySize: height * 1.6 * assetScale) {
            let assetHeight = height * 1.6
            let layoutScale = reservesScaledAssetWidth ? assetScale : 1
            Image(uiImage: asset)
                .resizable()
                .scaledToFit()
                .frame(height: assetHeight * layoutScale)
                .scaleEffect(assetScale / layoutScale * CGFloat(imageStyle.artworkScale(for: symbolName)))
                .frame(height: assetHeight)
        } else {
            Image(systemName: WeatherIconStyle.displaySymbol(for: symbolName))
                .symbolRenderingMode(theme.colorIcons ? .multicolor : .monochrome)
                .font(.system(size: symbolPointSize ?? 42))
                .frame(height: height * 1.5)
        }
    }
}

// MARK: - Themes

/// A complete colour set. Pick one from the palette button at the top right of the dashboard.
struct AppTheme: Identifiable {
    let id: String
    let name: String
    let background: Color
    let card: Color
    let tile: Color
    let stroke: Color?          // hairline outline; lets near-black cards stay readable on an OLED
    let accent: Color
    let onAccent: Color
    let primary: Color          // main text
    let secondary: Color
    let dim: Color
    let good: Color
    let warn: Color
    let colorIcons: Bool        // multicolour weather symbols (off for single-hue themes)
    let isOLED: Bool            // identifies true-black OLED themes

    var cardPrimaryText: Color {
        let usesOffWhite = id == Self.skeuoDark.id || id == Self.skeuoDarkGray.id || id == Self.oledBlack.id
        return primary == .white || usesOffWhite ? primary.opacity(0.95) : primary
    }

    var cardAccentText: Color {
        guard isSkeuomorphic else { return .black }
        switch id {
        case Self.skeuomorphicBlue.id, Self.skeuomorphicBlueLight.id, Self.skeuomorphicBlueDark.id:
            return .black
        default:
            return .cardWhiteText
        }
    }

    var calendarWeekendColor: Color {
        switch id {
        case "oled-red":
            return .green
        default:
            if let rainbowHue, rainbowHue >= 0.87 || rainbowHue <= 0.10 {
                return .green
            }
            return .red
        }
    }

    var rainbowHue: Double? = nil
    
    // Skeuomorphic theme properties
    var isSkeuomorphic: Bool = false
    var isDarkColorScheme: Bool = true
    var settingsTheme: AppTheme {
        id == Self.skeuomorphicBlueLight.id ? .skeuoLight : self
    }
    var usesLightButtonEdges: Bool {
        !isDarkColorScheme || id == Self.skeuomorphicBlueLight.id
    }
    var backgroundGradient: LinearGradient? = nil
    var cardGradient: LinearGradient? = nil
    var innerStroke: Color? = nil
    var shadowColor: Color = .clear
    var shadowRadius: CGFloat = 0
    var shadowY: CGFloat = 0
    
    // MARK: OLED text-colour themes
    //
    // Same black background, cards and hairlines as OLED Black; only the text colour changes.
    // Secondary and dim text are the same colour at lower strength.
    
    private static func oledText(id: String, name: String, color: Color) -> AppTheme {
        AppTheme(
            id: id, name: name,
            background: oledBlack.background, card: oledBlack.card, tile: oledBlack.tile,
            stroke: oledBlack.stroke,
            accent: color, onAccent: .black,
            primary: color, secondary: color.opacity(0.65), dim: color.opacity(0.45),
            good: color, warn: color,
            colorIcons: false, isOLED: true)
    }
    
    // 👉 1. Skeuomorphic - Light (Light appearance theme)
    static let skeuoLight = AppTheme(
        id: "skeuomorphic-light", name: "Skeuomorphic Light",
        background: Color(hex: 0xE0E5EC), card: Color(hex: 0xEAF0F8), tile: Color(hex: 0xF3F7FC),
        stroke: Color.white.opacity(0.8),
        accent: Color(hex: 0x007AFF), onAccent: .white,
        primary: Color(hex: 0x2D3748), secondary: Color(hex: 0x4A5568), dim: Color(hex: 0xA0AEC0),
        good: Color(hex: 0x38A169), warn: Color(hex: 0xDD6B20),
        colorIcons: true, isOLED: false,
        
        isSkeuomorphic: true,
        isDarkColorScheme: false, // Set to light system appearance
        backgroundGradient: LinearGradient(
            colors: [Color(hex: 0xEEF2F7), Color(hex: 0xD5DCE6)],
            startPoint: .top, endPoint: .bottom
        ),
        cardGradient: LinearGradient(
            colors: [Color(hex: 0xFFFFFF), Color(hex: 0xE2E8F0)],
            startPoint: .topLeading, endPoint: .bottomTrailing
        ),
        innerStroke: Color.white, // Strong top specular highlight line
        shadowColor: Color(hex: 0xA3B1C6).opacity(0.6), // Soft light shadow
        shadowRadius: 10,
        shadowY: 5
    )
    
    // 👉 2. Skeuomorphic - Dark (Dark appearance theme)
    static let skeuoDark = AppTheme(
        id: "skeuomorphic-dark", name: "Skeuomorphic Dark",
        background: Color(hex: 0x18191C), card: Color(hex: 0x24262B), tile: Color(hex: 0x2C2F36),
        stroke: Color(hex: 0x3A3D45),
        accent: Color(hex: 0x0A84FF), onAccent: .white,
        primary: Color(hex: 0xF0F2F5), secondary: Color(hex: 0x9A9FA9), dim: Color(hex: 0x5F646D),
        good: Color(hex: 0x34C759), warn: Color(hex: 0xFF9F0A),
        colorIcons: true, isOLED: false,
        
        isSkeuomorphic: true,
        isDarkColorScheme: true, // Set to dark system appearance
        backgroundGradient: LinearGradient(
            colors: [Color(hex: 0x202226), Color(hex: 0x121315)],
            startPoint: .top, endPoint: .bottom
        ),
        cardGradient: LinearGradient(
            colors: [Color(hex: 0x2E3138), Color(hex: 0x1B1C20)],
            startPoint: .topLeading, endPoint: .bottomTrailing
        ),
        innerStroke: Color.white.opacity(0.25), // Soft highlight under dark mode
        shadowColor: Color.black.opacity(0.7), // Dark drop shadow
        shadowRadius: 12,
        shadowY: 6
    )
    
    // Neutral gray skeuomorphic themes
    static let skeuoGray = AppTheme(
        id: "skeuomorphic-gray", name: "Skeuomorphic Gray",
        background: Color(hex: 0xAEB4BE), card: Color(hex: 0xC7CCD4), tile: Color(hex: 0xD8DCE2),
        stroke: Color.white.opacity(0.75),
        accent: Color(hex: 0x007AFF), onAccent: .white,
        primary: Color(hex: 0x20252C), secondary: Color(hex: 0x414A56), dim: Color(hex: 0x697482),
        good: Color(hex: 0x287A50), warn: Color(hex: 0xA85B20),
        colorIcons: true, isOLED: false,
        isSkeuomorphic: true, isDarkColorScheme: false,
        backgroundGradient: LinearGradient(colors: [Color(hex: 0xC4C9D1), Color(hex: 0x969DA8)], startPoint: .top, endPoint: .bottom),
        cardGradient: LinearGradient(colors: [Color(hex: 0xE1E4E9), Color(hex: 0xB9BFC8)], startPoint: .topLeading, endPoint: .bottomTrailing),
        innerStroke: Color.white, shadowColor: Color(hex: 0x68717D).opacity(0.55), shadowRadius: 10, shadowY: 5
    )

    static let skeuoDarkGray = AppTheme(
        id: "skeuomorphic-dark-gray", name: "Skeuomorphic Dark Gray",
        background: Color(hex: 0x303238), card: Color(hex: 0x41444B), tile: Color(hex: 0x50545D),
        stroke: Color(hex: 0x686C75).opacity(0.65),
        accent: Color(hex: 0x0A84FF), onAccent: .white,
        primary: Color(hex: 0xF1F2F4), secondary: Color(hex: 0xC0C3C9), dim: Color(hex: 0x888D96),
        good: Color(hex: 0x62CC8D), warn: Color(hex: 0xF2A65A),
        colorIcons: true, isOLED: false,
        isSkeuomorphic: true, isDarkColorScheme: true,
        backgroundGradient: LinearGradient(colors: [Color(hex: 0x41444B), Color(hex: 0x24262B)], startPoint: .top, endPoint: .bottom),
        cardGradient: LinearGradient(colors: [Color(hex: 0x555961), Color(hex: 0x373A40)], startPoint: .topLeading, endPoint: .bottomTrailing),
        innerStroke: Color.white.opacity(0.24), shadowColor: Color.black.opacity(0.65), shadowRadius: 12, shadowY: 6
    )

    // Blue skeuomorphic theme
    static let skeuomorphicBlue = AppTheme(
        id: "skeuomorphic-blue",
        name: "Skeuomorphic Blue",
        background: Color(hex: 0x2A52BE),
        card: Color(hex: 0x3A6CE3),
        tile: Color(hex: 0x487BEF),
        stroke: Color(hex: 0x6FA3FF).opacity(0.4),
        accent: Color(hex: 0xFFD15C),
        onAccent: Color(hex: 0x332200),
        primary: .white,
        secondary: Color(hex: 0xD0E1FF),
        dim: Color(hex: 0x9CB8FF),
        good: Color(hex: 0x51E593),
        warn: Color(hex: 0xFFB03A),
        colorIcons: true,
        isOLED: false,
        
        // Skeuomorphic physical parameters
        isSkeuomorphic: true,
        backgroundGradient: LinearGradient(
            colors: [Color(hex: 0x3E74ED), Color(hex: 0x1B398C)],
            startPoint: .top,
            endPoint: .bottom
        ),
        cardGradient: LinearGradient(
            colors: [Color(hex: 0x4A82FF), Color(hex: 0x2E5BCF)],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        ),
        innerStroke: Color.white.opacity(0.4), // Top incident highlight line
        shadowColor: Color.black.opacity(0.4),  // Deep bottom drop shadow
        shadowRadius: 14,
        shadowY: 7
    )
    
    // 👉 1. Blue background - Light Skeuomorphic theme
    static let skeuomorphicBlueLight = AppTheme(
        id: "skeuomorphic-blue-light", name: "Skeuomorphic Blue Light",
        background: Color(hex: 0x4A89DC), card: Color(hex: 0x5D9CEC), tile: Color(hex: 0x6EAFE5),
        stroke: Color(hex: 0xA5C9F9).opacity(0.6),
        accent: Color(hex: 0xFFCE54), onAccent: Color(hex: 0x403100),
        primary: Color(hex: 0x1F2D3D), secondary: Color(hex: 0x3E526B), dim: Color(hex: 0x5A708C),
        good: Color(hex: 0x2ECC71), warn: Color(hex: 0xE67E22),
        colorIcons: true, isOLED: false,
        
        isSkeuomorphic: true,
        backgroundGradient: LinearGradient(
            colors: [Color(hex: 0x60A3F5), Color(hex: 0x3B74C4)],
            startPoint: .top, endPoint: .bottom
        ),
        cardGradient: LinearGradient(
            colors: [Color(hex: 0x72ADF7), Color(hex: 0x4D88D6)],
            startPoint: .topLeading, endPoint: .bottomTrailing
        ),
        innerStroke: Color.white.opacity(0.6), // Strong top highlight under light background
        shadowColor: Color(hex: 0x1A3A6B).opacity(0.35),
        shadowRadius: 14,
        shadowY: 7
    )
    
    // 👉 2. Blue background - Dark Skeuomorphic theme
    static let skeuomorphicBlueDark = AppTheme(
        id: "skeuomorphic-blue-dark", name: "Skeuomorphic Blue Dark",
        background: Color(hex: 0x102A43), card: Color(hex: 0x1E3A5F), tile: Color(hex: 0x244775),
        stroke: Color(hex: 0x486581).opacity(0.4),
        accent: Color(hex: 0xFFD166), onAccent: Color(hex: 0x332200),
        primary: .white, secondary: Color(hex: 0x9FB3C8), dim: Color(hex: 0x627D98),
        good: Color(hex: 0x30BCC9), warn: Color(hex: 0xF2994A),
        colorIcons: true, isOLED: false,
        
        isSkeuomorphic: true,
        backgroundGradient: LinearGradient(
            colors: [Color(hex: 0x1A3B5C), Color(hex: 0x0A1C2E)],
            startPoint: .top, endPoint: .bottom
        ),
        cardGradient: LinearGradient(
            colors: [Color(hex: 0x284B75), Color(hex: 0x153154)],
            startPoint: .topLeading, endPoint: .bottomTrailing
        ),
        innerStroke: Color.white.opacity(0.3), // Top highlight under dark background
        shadowColor: Color.black.opacity(0.5),
        shadowRadius: 16,
        shadowY: 8
    )
    
    /// The original navy look.
    static let midnight = AppTheme(
        id: "midnight", name: "Midnight",
        background: Color(hex: 0x0C1626), card: Color(hex: 0x14213A), tile: Color(hex: 0x1D3254),
        stroke: nil,
        accent: Color(hex: 0x4DA3FF), onAccent: Color(hex: 0x0B1A33),
        primary: .white, secondary: Color(hex: 0xA9B6D3), dim: Color(hex: 0x7A8CAE),
        good: Color(hex: 0x6EE7A0), warn: Color(hex: 0xFFB454),
        colorIcons: true, isOLED: false)
    
    /// True #000000 background (OLED pixels switched off), near-black cards separated by hairlines,
    /// and text a little below pure white to cut glare and burn-in.
    static let oledBlack = AppTheme(
        id: "oled-black", name: "Black",
        background: Color(hex: 0x000000), card: Color(hex: 0x070708), tile: Color(hex: 0x111114),
        stroke: Color(hex: 0x24242B),
        accent: Color(hex: 0x3D8BFF), onAccent: Color(hex: 0x02112B),
        primary: Color(hex: 0xE4E4E8), secondary: Color(hex: 0x9797A2), dim: Color(hex: 0x5C5C66),
        good: Color(hex: 0x4CD789), warn: Color(hex: 0xE8A33D),
        colorIcons: true, isOLED: true)
    
    
    /// Fixed OLED text colours.
    static let oledColorThemes: [AppTheme] = [
        oledText(id: "oled-pink",   name: "Pink",   color: Color(hex: 0xFF7AB8)),
        oledText(id: "oled-red",    name: "Red",    color: Color(hex: 0xFF5C5C)),
        oledText(id: "oled-orange", name: "Orange", color: Color(hex: 0xFF8A3D)),
        oledText(id: "oled-yellow", name: "Yellow", color: Color(hex: 0xFFD84D)),
        oledText(id: "oled-green",  name: "Green",  color: Color(hex: 0x4CE08A)),
        oledText(id: "oled-cyan",   name: "Cyan",   color: Color(hex: 0x3DD9E8)),
        oledText(id: "oled-blue",   name: "Blue",   color: Color(hex: 0x5C9DFF)),
        oledText(id: "oled-purple", name: "Purple", color: Color(hex: 0xB07CFF)),
    ]
    
    /// Auto-cycling "iridescent" mode: the text colour drifts through the whole spectrum.
    static let rainbowID = "oled-rainbow"
    static let rainbowPeriod: TimeInterval = 120      // seconds for one full cycle
    
    static func rainbow(at date: Date) -> AppTheme {
        let hue = date.timeIntervalSinceReferenceDate
            .truncatingRemainder(dividingBy: rainbowPeriod) / rainbowPeriod
        var theme = oledText(id: rainbowID, name: "Rainbow (auto)",
                             color: Color(hue: hue, saturation: 0.75, brightness: 1.0))
        theme.rainbowHue = hue
        return theme
    }
    
    static let fixedThemes: [AppTheme] = [.skeuomorphicBlue, .skeuoGray, .skeuoDarkGray, .skeuoLight, .skeuoDark, .skeuomorphicBlueLight, .skeuomorphicBlueDark, .midnight, .oledBlack] + oledColorThemes

    static func resolve(id: String, at date: Date) -> AppTheme {
        if id == rainbowID { return rainbow(at: date) }
        let currentID = id == "oled-amber" ? "oled-pink" : id
        return fixedThemes.first { $0.id == currentID } ?? .midnight
    }
}

private struct ThemeKey: EnvironmentKey {
    static let defaultValue = AppTheme.midnight
}

extension EnvironmentValues {
    var theme: AppTheme {
        get { self[ThemeKey.self] }
        set { self[ThemeKey.self] = newValue }
    }
}

// MARK: - Surfaces

enum SurfaceLevel { case panel, tile }

// Draws card surfaces with gradients and depth shadows.
private struct Surface: ViewModifier {
    @Environment(\.theme) private var theme
    let level: SurfaceLevel
    let radius: CGFloat
    let showsShadow: Bool

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        
        if theme.isSkeuomorphic {
            content
                // 1. Rich multi-layer gradient background (simulating curved 3D lighting)
                .background(
                    LinearGradient(
                        colors: [
                            theme.card.opacity(0.9),
                            theme.card,
                            theme.card.opacity(0.85)
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    in: shape
                )
                .shadow(color: showsShadow && level == .panel ? Color.black.opacity(0.4) : .clear, radius: 12, x: 0, y: 6)
                .shadow(color: showsShadow ? Color.black.opacity(level == .panel ? 0.2 : 0.12) : .clear, radius: 2, x: 0, y: 1)
        } else {
            // Modern minimal style remains unchanged
            content
                .background(level == .panel ? theme.card : theme.tile, in: shape)
                .overlay {
                    if let stroke = theme.stroke {
                        shape.strokeBorder(stroke, lineWidth: 1)
                    }
                }
        }
    }
}

// extension View
extension View {
    /// Adaptive weather icon rendering using the selected weather-icon style.
    @ViewBuilder
    func adaptiveWeatherIcon(symbolName: String, theme: AppTheme) -> some View {
        AdaptiveWeatherView(symbolName: symbolName, theme: theme, height: 34)
    }
}
extension View {
    /// Gives icons or widgets tactile 3D relief and specular lighting
    func skeuomorphicIconStyle(theme: AppTheme) -> some View {
        self
            .shadow(color: theme.isSkeuomorphic ? Color.black.opacity(0.3) : .clear, radius: 4, x: 0, y: 3)
            .shadow(color: theme.isSkeuomorphic ? Color.white.opacity(0.5) : .clear, radius: 1, x: 0, y: -1) // Top specular reflection
    }
}

extension View {
    /// Rounded filled background (with the theme's hairline, if it has one).
    func surface(_ level: SurfaceLevel, radius: CGFloat, showsShadow: Bool = true) -> some View {
        modifier(Surface(level: level, radius: radius, showsShadow: showsShadow))
    }

    /// Padded surface used for every card and tile.
    func card(_ level: SurfaceLevel = .panel, radius: CGFloat = 28, padding: CGFloat = 20, showsShadow: Bool = true) -> some View {
        self.padding(padding).surface(level, radius: radius, showsShadow: showsShadow)
    }

    /// OLED burn-in protection: shifts vertically to preserve equal horizontal margins.
    func pixelShift(_ enabled: Bool) -> some View {
        modifier(PixelShift(enabled: enabled))
    }
}

private struct PixelShift: ViewModifier {
    let enabled: Bool
    private static let verticalOffsets: [CGFloat] = [0, 1, 2, 3, 0, -1, -2, -3]

    @ViewBuilder
    func body(content: Content) -> some View {
        if enabled {
            TimelineView(.periodic(from: .now, by: 60)) { context in
                let step = Int(context.date.timeIntervalSince1970 / 60) % Self.verticalOffsets.count
                content
                    .offset(y: Self.verticalOffsets[step])
                    .animation(.easeInOut(duration: 2), value: step)
            }
        } else {
            content
        }
    }
}

// MARK: - Formatters

/// Locale-aware and standard date formatters.
enum Fmt {
    private static var formatters: [String: DateFormatter] = [:]

    private static func make(_ format: String, localized: Bool = false) -> DateFormatter {
        let selectedLocale = localized ? AppLanguage.currentLocale : Locale(identifier: "en_US_POSIX")
        let locale = selectedLocale == .autoupdatingCurrent ? Locale.current : selectedLocale
        let timeZone = TimeZone.current
        if let cached = formatters[format], cached.locale == locale, cached.timeZone == timeZone {
            return cached
        }
        let f = DateFormatter()
        f.locale = locale
        f.timeZone = timeZone
        f.dateFormat = format
        formatters[format] = f
        return f
    }
    static var time: DateFormatter         { make("HH:mm") }
    static var numericDate: DateFormatter  { make("yyyy-MM-dd") }
    static var weekday: DateFormatter      { make("EEEE", localized: true) }
    static var weekdayShort: DateFormatter { make("EEE", localized: true) }
    static var monthYear: DateFormatter    { make("MMMM yyyy", localized: true) }
    static var dayMonth: DateFormatter     { make("EEE, MMM d", localized: true) }

    static func duration(_ seconds: TimeInterval) -> String {
        let total = max(0, Int(seconds.rounded(.up)))
        let h = total / 3600, m = (total % 3600) / 60, s = total % 60
        return h > 0
            ? String(format: "%d:%02d:%02d", h, m, s)
            : String(format: "%02d:%02d", m, s)
    }
}
