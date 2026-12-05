import SwiftUI

enum HolidayRegion: String, CaseIterable, Identifiable {
    case system
    case mainland = "CN"
    case hongKong = "HK"
    case taiwan = "TW"
    case japan = "JP"
    case southKorea = "KR"
    case unitedStates = "US"

    var id: String { rawValue }

    var title: LocalizedStringKey {
        switch self {
        case .system: "Follow System"
        case .mainland: "Mainland China"
        case .hongKong: "Hong Kong"
        case .taiwan: "Taiwan"
        case .japan: "Japan"
        case .southKorea: "South Korea"
        case .unitedStates: "United States"
        }
    }

    func resolved(systemRegion: String?) -> Self {
        self == .system ? (systemRegion.flatMap(Self.init(rawValue:)) ?? .system) : self
    }

    func names(on date: Date) -> [LocalizedStringKey] {
        switch self {
        case .system: return []
        case .mainland: return MainlandHoliday.names(on: date)
        default: break
        }

        var solar = Calendar(identifier: .gregorian)
        solar.timeZone = .current
        let parts = solar.dateComponents([.year, .month, .day, .weekday], from: date)
        guard let year = parts.year, let month = parts.month, let day = parts.day,
              let weekday = parts.weekday else { return [] }
        if self == .unitedStates {
            // Federal employees observe fixed Saturday holidays on Friday and Sunday holidays on Monday.
            let offset = weekday == 6 ? 1 : weekday == 2 ? -1 : 0
            let adjacent = solar.date(byAdding: .day, value: offset, to: date) ?? date
            let nearby = solar.dateComponents([.year, .month, .day], from: adjacent)
            let fixed = Self.usFixed(nearby.month ?? month, nearby.day ?? day, nearby.year ?? year)
            if offset != 0, let fixed { return [fixed] }
            if weekday != 1, weekday != 7, let fixed = Self.usFixed(month, day, year) { return [fixed] }
            switch (month, day, weekday) {
            case (1, 15...21, 2): return ["Martin Luther King Jr. Day"]
            case (2, 15...21, 2): return ["Washington’s Birthday"]
            case (5, 25...31, 2): return ["Memorial Day"]
            case (9, 1...7, 2): return ["US Labor Day"]
            case (10, 8...14, 2): return ["Columbus Day"]
            case (11, 22...28, 5): return ["Thanksgiving"]
            default: return []
            }
        }

        if self == .japan {
            if let name = Self.japanHoliday(month, day, weekday, year) { return [name] }
            // Substitute a Sunday holiday on the first following day without a national holiday.
            for offset in 1...6 {
                guard let prior = solar.date(byAdding: .day, value: -offset, to: date) else { break }
                let p = solar.dateComponents([.month, .day, .weekday, .year], from: prior)
                guard let m = p.month, let d = p.day, let w = p.weekday, let y = p.year,
                      Self.japanHoliday(m, d, w, y) != nil else { break }
                if w == 1 { return ["Substitute Holiday"] }
            }
            return []
        }

        var names: [LocalizedStringKey] = []
        var lunar = Calendar(identifier: .chinese)
        lunar.timeZone = solar.timeZone
        let lunarParts = lunar.dateComponents([.month, .day, .isLeapMonth], from: date)
        let lunarMonth = lunarParts.isLeapMonth == true ? 0 : lunarParts.month ?? 0
        let lunarDay = lunarParts.day ?? 0
        let tomorrow = lunar.dateComponents([.month, .day, .isLeapMonth], from: solar.date(byAdding: .day, value: 1, to: date) ?? date)
        let dayAfterTomorrow = lunar.dateComponents([.month, .day, .isLeapMonth], from: solar.date(byAdding: .day, value: 2, to: date) ?? date)
        let newYearsEve = tomorrow.month == 1 && tomorrow.day == 1 && tomorrow.isLeapMonth != true

        if month == 1, day == 1 { names.append("New Year's Day") }
        switch self {
        case .southKorea:
            switch (month, day) {
            case (3, 1): names.append("Independence Movement Day")
            case (5, 1) where year >= 2026: names.append("Labour Day")
            case (5, 5): names.append("Children’s Day")
            case (6, 6): names.append("Korean Memorial Day")
            case (7, 17) where year >= 2026: names.append("Constitution Day")
            case (8, 15): names.append("Liberation Day")
            case (10, 3): names.append("National Foundation Day")
            case (10, 9): names.append("Hangul Day")
            case (12, 25): names.append("Christmas Day")
            default: break
            }
            if newYearsEve || (lunarMonth == 1 && (1...2).contains(lunarDay)) { names.append("Seollal") }
            if lunarMonth == 4, lunarDay == 8 { names.append("Buddha’s Birthday") }
            if lunarMonth == 8, (14...16).contains(lunarDay) { names.append("Chuseok") }
        case .taiwan, .hongKong:
            let common = MainlandHoliday.names(on: date)
            if common.contains("Qingming Festival") { names.append("Qingming Festival") }
            if (month, day) == (5, 1) { names.append("Labour Day") }
            if lunarMonth == 1, (1...3).contains(lunarDay) { names.append("Spring Festival") }
            if lunarMonth == 5, lunarDay == 5 { names.append("Dragon Boat Festival") }
            if self == .taiwan {
                switch (month, day) {
                case (2, 28): names.append("Peace Memorial Day")
                case (4, 4): names.append("Children’s Day")
                case (9, 28) where year >= 2025: names.append("Teachers’ Day")
                case (10, 10): names.append("National Day")
                case (10, 25) where year >= 2025: names.append("Taiwan Retrocession Day")
                case (12, 25) where year >= 2025: names.append("Constitution Day")
                default: break
                }
                if newYearsEve { names.append("Lunar New Year's Eve") }
                if year >= 2026, dayAfterTomorrow.month == 1, dayAfterTomorrow.day == 1,
                   dayAfterTomorrow.isLeapMonth != true { names.append("Day Before Lunar New Year’s Eve") }
                if lunarMonth == 8, lunarDay == 15 { names.append("Mid-Autumn Festival") }
            } else {
                switch (month, day) {
                case (7, 1): names.append("Hong Kong SAR Establishment Day")
                case (10, 1): names.append("National Day")
                case (12, 25): names.append("Christmas Day")
                default: break
                }
                if month == 12, (day == 26 && weekday != 1) || (day == 27 && weekday == 2) {
                    names.append("First Weekday After Christmas")
                }
                if lunarMonth == 4, lunarDay == 8 { names.append("Buddha’s Birthday") }
                if lunarMonth == 8, lunarDay == 16 { names.append("Day After Mid-Autumn Festival") }
                if lunarMonth == 9, lunarDay == 9 { names.append("Chung Yeung Festival") }
                let easterOffset = solar.dateComponents([.day], from: Self.easter(in: year, calendar: solar), to: solar.startOfDay(for: date)).day
                switch easterOffset {
                case -2: names.append("Good Friday")
                case -1: names.append("Day After Good Friday")
                case 1: names.append("Easter Monday")
                default: break
                }
            }
        default: break
        }
        return names
    }

    private static func usFixed(_ month: Int, _ day: Int, _ year: Int) -> LocalizedStringKey? {
        switch (month, day) {
        case (1, 1): "New Year's Day"
        case (6, 19) where year >= 2021: "Juneteenth"
        case (7, 4): "Independence Day"
        case (11, 11): "Veterans Day"
        case (12, 25): "Christmas Day"
        default: nil
        }
    }

    private static func japanHoliday(_ month: Int, _ day: Int, _ weekday: Int, _ year: Int) -> LocalizedStringKey? {
        let offset = year - 1980
        let spring = Int(20.8431 + 0.242194 * Double(offset) - Double(offset / 4))
        let autumn = Int(23.2488 + 0.242194 * Double(offset) - Double(offset / 4))
        switch (month, day, weekday) {
        case (1, 1, _): return "New Year's Day"
        case (1, 8...14, 2): return "Coming of Age Day"
        case (2, 11, _): return "National Foundation Day"
        case (2, 23, _) where year >= 2020: return "Emperor’s Birthday"
        case (3, spring, _) where (1980...2099).contains(year): return "Vernal Equinox Day"
        case (4, 29, _): return "Shōwa Day"
        case (5, 3, _): return "Constitution Memorial Day"
        case (5, 4, _): return "Greenery Day"
        case (5, 5, _): return "Children’s Day"
        case (7, 15...21, 2): return "Marine Day"
        case (8, 11, _): return "Mountain Day"
        case (9, 15...21, 2): return "Respect for the Aged Day"
        case (9, autumn, _) where (1980...2099).contains(year): return "Autumnal Equinox Day"
        case (10, 8...14, 2): return "Sports Day"
        case (11, 3, _): return "Culture Day"
        case (11, 23, _): return "Labour Thanksgiving Day"
        default: return nil
        }
    }

    private static func easter(in year: Int, calendar: Calendar) -> Date {
        // Gregorian computus (Meeus/Jones/Butcher).
        let a = year % 19
        let century = year / 100
        let y = year % 100
        let h = (19 * a + century - century / 4 - (century - (century + 8) / 25 + 1) / 3 + 15) % 30
        let l = (32 + 2 * (century % 4) + 2 * (y / 4) - h - y % 4) % 7
        let value = h + l - 7 * ((a + 11 * h + 22 * l) / 451) + 114
        return calendar.date(from: DateComponents(year: year, month: value / 31, day: value % 31 + 1)) ?? .distantPast
    }
}
