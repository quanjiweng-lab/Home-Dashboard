import SwiftUI
import UIKit

// MARK: - Calendar card

struct CalendarCard: View {
    @Environment(\.theme) private var theme
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var now = Date()
    @ObservedObject private var reminders = CalendarReminderStore.shared
    @State private var eventSelection: EventSelection?

    private struct EventSelection: Identifiable {
        let id = UUID()
        let date: Date
        let granularity: Calendar.Component
    }
    @State private var monthOffset = 0
    @State private var advancingMonth = true
    @State private var monthGrid = MonthGrid()
    let isCompact: Bool
    let isPhone: Bool
    let isPortrait: Bool
    let showsLunarDates: Bool
    let holidayRegion: HolidayRegion
    private struct Day: Identifiable {
        let id: Date
        let number: Int
        let lunarLabel: String?
        let inMonth: Bool
        let isHoliday: Bool
    }

    private static let weekCount = 6
    private static let gridVerticalClearance: CGFloat = 3
    private static let weekdays = ["Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun"]
    private let columns = Array(repeating: GridItem(.flexible(), spacing: 0), count: 7)

    var body: some View {
        let autoReturnOffset = scenePhase == .active && eventSelection == nil ? monthOffset : 0
        calendarContent
        .surface(.panel, radius: 32)
        .task(id: autoReturnOffset) {
            guard autoReturnOffset != 0 else { return }
            do {
                try await Task.sleep(for: .seconds(10))
            } catch {
                return
            }
            guard !Task.isCancelled, monthOffset == autoReturnOffset,
                  eventSelection == nil, scenePhase == .active else { return }
            advancingMonth = monthOffset < 0
            withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.28)) {
                now = Date()
                monthOffset = 0
            }
        }
        .sheet(item: $eventSelection) { selection in
            CalendarReminderList(store: reminders, region: holidayRegion,
                                 granularity: selection.granularity, date: selection.date)
                .settingsAppearance()
        }
        .onReceive(NotificationCenter.default.publisher(for: .NSCalendarDayChanged)) { _ in
            now = Date()
        }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.significantTimeChangeNotification)) { _ in
            now = Date()
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { now = Date() }
        }
    }

    private var calendarContent: some View {
        let displayedMonth = Calendar.current.date(byAdding: .month, value: monthOffset, to: now) ?? now
        let visibleDays = monthGrid.days(for: displayedMonth, showsLunarDates: showsLunarDates, region: holidayRegion)
        return VStack(alignment: .leading, spacing: isCompact ? 5 : 4) {
            HStack {
                Button { monthOffset -= 1 } label: {
                    Image(systemName: "chevron.left")
                        .font(.footnote.weight(.semibold))
                        .frame(width: 28, height: 28)
                        .background(theme.cardPrimaryText.opacity(0.12), in: Circle())
                }
                    .accessibilityLabel("Previous Month")
                Spacer(minLength: 4)
                Text(Fmt.monthYear.string(from: displayedMonth))
                    .font((isCompact ? Font.title3 : .subheadline).weight(.heavy))
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                Spacer(minLength: 4)
                Button {
                    now = Date()
                    monthOffset = 0
                } label: {
                    Text("Today")
                        .font(.footnote.weight(.semibold))
                        .fixedSize()
                        .padding(.horizontal, 9)
                        .frame(minHeight: 28)
                        .background(theme.cardPrimaryText.opacity(0.12), in: Capsule())
                }
                Button { monthOffset += 1 } label: {
                    Image(systemName: "chevron.right")
                        .font(.footnote.weight(.semibold))
                        .frame(width: 28, height: 28)
                        .background(theme.cardPrimaryText.opacity(0.12), in: Circle())
                }
                    .accessibilityLabel("Next Month")
            }
            .buttonStyle(.plain)

            let rowHeight: CGFloat = isCompact ? 28 : 41
            let extraRowHeight: CGFloat = isPhone ? (isPortrait ? 4 : 8) : 0
            VStack(spacing: weekRowSpacing - Self.gridVerticalClearance) {
                weekdayHeader
                slidingCalendarGrid(days: visibleDays, rowHeight: rowHeight + extraRowHeight)
            }
            .padding(.top, Self.gridVerticalClearance)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .padding(20)
    }

    private var weekRowSpacing: CGFloat { isCompact ? 3 : 6 }

    private var weekdayHeader: some View {
        let currentWeekday = (Calendar.current.component(.weekday, from: now) + 5) % 7
        return LazyVGrid(columns: columns) {
            ForEach(Array(Self.weekdays.enumerated()), id: \.offset) { index, name in
                let isCurrentWeekday = monthOffset == 0 && index == currentWeekday
                Text(LocalizedStringKey(name))
                    .font(.footnote.weight(.semibold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.65)
                    .padding(.horizontal, 2)
                    .padding(.vertical, isCompact ? 3 : 5)
                    .background {
                        if isCurrentWeekday {
                            GeometryReader { geometry in
                                let height = geometry.size.height * 1.13256
                                Capsule()
                                    .fill(theme.accent)
                                    .overlay {
                                        Capsule().strokeBorder(Color.white.opacity(0.18), lineWidth: 1)
                                    }
                                    .frame(
                                        width: 36,
                                        height: height
                                    )
                                    .scaleEffect(x: 1, y: 0.8)
                                    .position(x: geometry.size.width / 2, y: geometry.size.height / 2)
                            }
                        }
                    }
                    .foregroundStyle(isCurrentWeekday ? theme.cardAccentText : theme.cardPrimaryText)
                    .frame(minHeight: isCompact ? 24 : 30)
            }
        }
    }

    private func calendarGrid(days: [Day], rowHeight: CGFloat) -> some View {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: now)
        let markedDates = Set(reminders.items.map { calendar.startOfDay(for: $0.date) })
        let usesMinimalTodayStyle = !theme.isSkeuomorphic
        let eventOutlineWidth: CGFloat = 1
        let daySize: CGFloat = isCompact ? 28 : 36
        let dayCircleScale: CGFloat = 1.21 * 1.3 * 0.8 * (isCompact ? 1 : 0.9025) * 0.95
        return LazyVGrid(columns: columns, spacing: weekRowSpacing) {
            ForEach(days) { day in
                let isToday = day.inMonth && day.id == today
                let outlineWidthScale: CGFloat = isToday ? 1.3 : 1
                let circleScale = dayCircleScale * (isToday && !usesMinimalTodayStyle ? 0.9 : 1)
                let weekday = calendar.component(.weekday, from: day.id)
                let isWeekendOrHoliday = weekday == 1 || weekday == 7 || day.isHoliday
                let dateHighlight: Color? = isWeekendOrHoliday && !isToday
                    ? theme.calendarWeekendColor : nil
                let todayText: Color? = if isToday && theme.isSkeuomorphic {
                    theme.cardAccentText
                } else if isToday {
                    .black
                } else {
                    nil
                }
                let dateOpacity = day.inMonth || isToday ? 1.0 : (dateHighlight == nil ? 0.28 : 0.35)
                let hasEvents = markedDates.contains(day.id)
                let showDayEvents = {
                    eventSelection = EventSelection(date: day.id, granularity: .day)
                }
                Group {
                    VStack(spacing: 0) {
                        Text("\(day.number)")
                            .font(.system(size: isCompact ? 13 : 16, weight: .semibold))
                            .monospacedDigit()
                            .foregroundStyle(dateHighlight ?? todayText ?? theme.cardPrimaryText)
                        if let lunarLabel = day.lunarLabel {
                            Text(lunarLabel)
                                .font(.system(size: isCompact ? 9 : 10, weight: .medium))
                                .foregroundStyle(dateHighlight ?? todayText ?? theme.secondary)
                                .lineLimit(1)
                                .minimumScaleFactor(0.75)
                        }
                    }
                    .opacity(dateOpacity)
                    .frame(width: daySize, height: daySize)
                    .background {
                        if isToday {
                            let backgroundCircle = Circle().inset(by: eventOutlineWidth)
                            backgroundCircle
                                .fill(theme.accent)
                                .overlay {
                                    if !usesMinimalTodayStyle {
                                        backgroundCircle.strokeBorder(Color.white.opacity(0.35), lineWidth: outlineWidthScale)
                                    }
                                }
                                .scaleEffect(dayCircleScale)
                        }
                    }
                    .overlay {
                        if hasEvents {
                            Circle()
                                .strokeBorder(usesMinimalTodayStyle ? Color.white : theme.cardPrimaryText, lineWidth: eventOutlineWidth)
                                .opacity(dateOpacity)
                                .scaleEffect(circleScale)
                        }
                    }
                    .frame(maxWidth: .infinity, minHeight: rowHeight)
                    .contentShape(Rectangle())
                }
                .onTapGesture(perform: showDayEvents)
                .accessibilityElement(children: .combine)
                .accessibilityAddTraits(.isButton)
                .accessibilityAction(.default, showDayEvents)
            }
        }
    }

    private func slidingCalendarGrid(days: [Day], rowHeight: CGFloat) -> some View {
        let transition = AnyTransition.asymmetric(
            insertion: .move(edge: advancingMonth ? .trailing : .leading),
            removal: .move(edge: advancingMonth ? .leading : .trailing)
        )
        return ZStack {
            calendarGrid(days: days, rowHeight: rowHeight)
                .id(monthOffset)
                .transition(reduceMotion ? .identity : transition)
        }
        .padding(.vertical, Self.gridVerticalClearance)
        .clipped()
        .contentShape(Rectangle())
        .reservesDashboardHorizontalGesture()
        .simultaneousGesture(
            DragGesture(minimumDistance: 28)
                .onEnded { drag in
                    let offset = drag.translation
                    guard abs(offset.width) >= 36, abs(offset.width) > abs(offset.height) * 1.5 else { return }
                    advancingMonth = offset.width < 0
                    withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.28)) {
                        monthOffset += advancingMonth ? 1 : -1
                    }
                }
        )
    }

    private final class MonthGrid {
        private struct Key: Equatable {
            let month: DateInterval
            let timeZone: TimeZone
            let showsLunarDates: Bool
            let region: HolidayRegion
        }

        private var key: Key?
        private var cachedDays: [Day] = []

        /// Whole weeks (Monday first), including the neighbouring months' visible days.
        func days(for date: Date, showsLunarDates: Bool, region: HolidayRegion) -> [Day] {
            var calendar = Calendar(identifier: .gregorian)
            calendar.firstWeekday = 2
            calendar.timeZone = .current
            guard let month = calendar.dateInterval(of: .month, for: date) else { return [] }
            let newKey = Key(month: month, timeZone: calendar.timeZone, showsLunarDates: showsLunarDates, region: region)
            guard key != newKey else { return cachedDays }
            guard let firstWeek = calendar.dateInterval(of: .weekOfMonth, for: month.start) else { return [] }

            var lunarCalendar = Calendar(identifier: .chinese)
            lunarCalendar.timeZone = calendar.timeZone
            var result: [Day] = []
            var day = firstWeek.start
            for _ in 0..<(CalendarCard.weekCount * 7) {
                result.append(Day(id: day,
                                  number: calendar.component(.day, from: day),
                                  lunarLabel: showsLunarDates ? LunarDateFormatter.label(for: day, calendar: lunarCalendar) : nil,
                                  inMonth: day >= month.start && day < month.end,
                                  isHoliday: !region.names(on: day).isEmpty))
                guard let next = calendar.dateInterval(of: .day, for: day)?.end, next > day else { break }
                day = next
            }
            key = newKey
            cachedDays = result
            return result
        }
    }
}
