import SwiftUI
import WidgetKit

private struct DateEntry: TimelineEntry {
    let date: Date
    let language: AppLanguage
}

private struct DateProvider: TimelineProvider {
    func placeholder(in context: Context) -> DateEntry {
        DateEntry(date: .now, language: .calendarWidgetLanguage)
    }

    func getSnapshot(in context: Context, completion: @escaping (DateEntry) -> Void) {
        completion(DateEntry(date: .now, language: .calendarWidgetLanguage))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<DateEntry>) -> Void) {
        let now = Date()
        let calendar = Calendar.current
        let startOfToday = calendar.startOfDay(for: now)
        // Supply the next week of date changes so midnight does not require a reload.
        let upcomingDays = (1...7).compactMap {
            calendar.date(byAdding: .day, value: $0, to: startOfToday)
        }
        let language = AppLanguage.calendarWidgetLanguage
        let entries = ([now] + upcomingDays).map { DateEntry(date: $0, language: language) }
        completion(Timeline(entries: entries, policy: .atEnd))
    }
}

struct DateWidgetView: View {
    @Environment(\.widgetRenderingMode) private var renderingMode
    let date: Date
    let language: AppLanguage
    var dayFontSize: CGFloat = 60
    var dateDetailFont: Font = .caption
    var weekdayFont: Font = .subheadline
    var dayToWeekdaySpacing: CGFloat = 12
    var weekdayToLunarSpacing: CGFloat = 6
    var usesDarkPaper = false

    private var detailStyle: HierarchicalShapeStyle {
        renderingMode == .accented ? .primary : .secondary
    }

    private var lunarDate: String {
        var calendar = Calendar(identifier: .chinese)
        calendar.timeZone = .current
        return LunarDateFormatter.label(for: date, calendar: calendar, includesMonth: true)
    }

    var body: some View {
        VStack(alignment: .center, spacing: 4) {
            Text(date, format: Date.FormatStyle(calendar: Calendar(identifier: .gregorian)).month(.abbreviated).year())
                .font(dateDetailFont.weight(.semibold))
                .foregroundStyle(.primary)
                .opacity(0.8)
                .accessibilityAddTraits(.isHeader)
            Divider().frame(maxWidth: .infinity).padding(.horizontal, 10)
            VStack(alignment: .center, spacing: dayToWeekdaySpacing) {
                GeometryReader { geometry in
                    let paperAspectRatio: CGFloat = 1.5
                    let backPageOffset: CGFloat = 3
                    let paperHeight = min(
                        max(0, geometry.size.height - backPageOffset),
                        geometry.size.width / paperAspectRatio
                    )

                    dayPage
                        .frame(width: paperHeight * paperAspectRatio, height: paperHeight)
                        .padding(.bottom, backPageOffset)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                .padding(.horizontal, 10)
                HStack(alignment: .firstTextBaseline, spacing: weekdayToLunarSpacing) {
                    Text(date, format: .dateTime.weekday(.wide))
                        .font(weekdayFont.weight(.semibold))
                        .frame(maxWidth: .infinity, alignment: language.showsLunarDates ? .leading : .center)
                    if language.showsLunarDates {
                        Text(lunarDate)
                            .font(dateDetailFont)
                            .foregroundStyle(detailStyle)
                    }
                }
            }
            .padding(4)
        }
        .lineLimit(1)
        .minimumScaleFactor(0.7)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
    }

    private var dayPage: some View {
        let paper = RoundedRectangle(cornerRadius: 9)
        let usesDarkFill = usesDarkPaper && renderingMode != .accented
        let edge = usesDarkFill
            ? Color.white.opacity(0.20)
            : Color.black.opacity(renderingMode == .accented ? 0.32 : 0.24)
        let paperColor = Color(uiColor: UIColor.secondarySystemBackground.resolvedColor(
            with: UITraitCollection(userInterfaceStyle: .light)
        ))
        let frontPaper = usesDarkFill ? Color(white: 0.15) : paperColor
        let backPaper = usesDarkFill ? Color(white: 0.09) : paperColor
        let day = Calendar(identifier: .gregorian).component(.day, from: date)

        return Text(day, format: .number.grouping(.never))
            .font(.system(size: dayFontSize, weight: .bold, design: .rounded))
            .foregroundStyle(usesDarkFill ? Color.white : Color.black)
            .opacity(usesDarkPaper ? 0.5 : 1)
            .monospacedDigit()
            .lineLimit(1)
            .minimumScaleFactor(0.5)
            .padding(.horizontal, 6)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background {
                paper
                    .fill(renderingMode == .accented ? Color.clear : backPaper)
                    .overlay { paper.strokeBorder(edge) }
                    .padding(.horizontal, 4)
                    .offset(y: 3)
                paper
                    .fill(renderingMode == .accented ? Color.black.opacity(0.10) : frontPaper)
                paper.strokeBorder(edge)
            }
            .overlay(alignment: .bottomTrailing) {
                Path { path in
                    path.move(to: .zero)
                    path.addLine(to: CGPoint(x: 11, y: 0))
                    path.addLine(to: CGPoint(x: 0, y: 11))
                    path.closeSubpath()
                }
                .fill(edge)
                .frame(width: 11, height: 11)
                .padding(3)
                .accessibilityHidden(true)
            }
    }
}

struct DashboardWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: AppLanguage.calendarWidgetKind, provider: DateProvider()) { entry in
            DateWidgetView(date: entry.date, language: entry.language)
                .containerBackground(.clear, for: .widget)
                .environment(\.locale, entry.language.locale)
        }
        .configurationDisplayName("Dashboard Calendar")
        .description("See today's date, weekday, and Chinese lunar date.")
        .containerBackgroundRemovable(true)
        .supportedFamilies([.systemSmall])
    }
}
