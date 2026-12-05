import Foundation

enum LunarDateFormatter {
    private static let lunarMonths = ["正月", "二月", "三月", "四月", "五月", "六月",
                                      "七月", "八月", "九月", "十月", "冬月", "腊月"]
    private static let lunarDays = [
        "初一", "初二", "初三", "初四", "初五", "初六", "初七", "初八", "初九", "初十",
        "十一", "十二", "十三", "十四", "十五", "十六", "十七", "十八", "十九", "二十",
        "廿一", "廿二", "廿三", "廿四", "廿五", "廿六", "廿七", "廿八", "廿九", "三十"
    ]

    static func label(for date: Date, calendar: Calendar, includesMonth: Bool = false) -> String {
        let lunar = calendar.dateComponents([.month, .day, .isLeapMonth], from: date)
        guard let day = lunar.day, (1...lunarDays.count).contains(day) else { return "" }
        let dayLabel = lunarDays[day - 1]
        if includesMonth || day == 1,
           let month = lunar.month, (1...lunarMonths.count).contains(month) {
            let monthLabel = (lunar.isLeapMonth == true ? "闰" : "") + lunarMonths[month - 1]
            return includesMonth ? monthLabel + dayLabel : monthLabel
        }
        return dayLabel
    }
}
