import Foundation
import WidgetKit

/// Supported languages in the dashboard
enum AppLanguage: String, CaseIterable, Identifiable {
    case system = "system"
    case zhHans = "zh-Hans"
    case zhHant = "zh-Hant"
    case ja = "ja"
    case ko = "ko"
    case enWithoutLunar = "en-no-lunar"
    case en = "en"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .system: return "Follow System"
        case .zhHans: return "简体中文"
        case .zhHant: return "繁體中文"
        case .ja: return "日本語"
        case .ko: return "한국어"
        case .enWithoutLunar: return "English"
        case .en: return "English (with Lunar Dates)"
        }
    }

    var shortCode: String {
        switch self {
        case .system: return "Auto"
        case .zhHans: return "简"
        case .zhHant: return "繁"
        case .ja: return "日"
        case .ko: return "한"
        case .en, .enWithoutLunar: return "EN"
        }
    }

    var showsLunarDates: Bool {
        switch self {
        case .system:
            guard let language = Locale.preferredLanguages.first else { return true }
            return Locale(identifier: language).language.languageCode?.identifier != "en"
        case .enWithoutLunar:
            return false
        default:
            return true
        }
    }

    var locale: Locale {
        switch self {
        case .system:
            return Locale.autoupdatingCurrent
        case .zhHans:
            return Locale(identifier: "zh-Hans")
        case .zhHant:
            return Locale(identifier: "zh-Hant")
        case .ja:
            return Locale(identifier: "ja")
        case .ko:
            return Locale(identifier: "ko")
        case .en, .enWithoutLunar:
            return Locale(identifier: "en")
        }
    }

    static let calendarWidgetKind = "DashboardDate"

    private static var sharedDefaults: UserDefaults? {
        UserDefaults(suiteName: "group.quanjiweng.HomeDashboard")
    }

    static var calendarWidgetLanguage: Self {
        sharedDefaults?.string(forKey: "appLanguage").flatMap(Self.init(rawValue:)) ?? .system
    }

    static func updateCalendarWidgetLanguage(_ code: String) {
        guard let defaults = sharedDefaults, defaults.string(forKey: "appLanguage") != code else { return }
        defaults.set(code, forKey: "appLanguage")
        WidgetCenter.shared.reloadTimelines(ofKind: calendarWidgetKind)
        WidgetCenter.shared.reloadTimelines(ofKind: WeatherWidgetKind.detailed.rawValue)
        WidgetCenter.shared.reloadTimelines(ofKind: WeatherWidgetKind.combined.rawValue)
    }

    static var currentLocale: Locale {
        let code = UserDefaults.standard.string(forKey: "appLanguage") ?? "system"
        return AppLanguage(rawValue: code)?.locale ?? Locale.autoupdatingCurrent
    }
}

