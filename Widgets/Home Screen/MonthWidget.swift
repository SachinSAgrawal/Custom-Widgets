//
//  MonthWidget.swift
//  CustomWidgets
//
//  Created by Sachin Agrawal on 6/24/24.
//

import WidgetKit
import SwiftUI
import AppIntents

// MARK: Model

// Identify the widget so the arrows can ask for a redraw the moment they are pressed
let monthWidgetKind = "MonthWidget"

// Carry the month each cell belongs to so the view can dim the ones spilling in from either side
struct MonthDay: Identifiable {
    let id: Int
    let date: Date
    let isInMonth: Bool
}

// Remember which month the arrows paged to and the hour they were pressed in
enum MonthStore {
    private static let offsetKey = "monthOffset"
    private static let pagedAtKey = "monthPagedAt"

    // Report the paged month only while the hour it was chosen in is still running
    static var offset: Int {
        guard let pagedAt = SharedStore.defaults.object(forKey: pagedAtKey) as? Date,
              Calendar.current.isDate(pagedAt, equalTo: Date(), toGranularity: .hour) else { return 0 }
        return SharedStore.defaults.integer(forKey: offsetKey)
    }

    // Stamp the press so the next hourly reload knows to send the grid back home
    static func page(to offset: Int) {
        SharedStore.defaults.set(offset, forKey: offsetKey)
        SharedStore.defaults.set(Date(), forKey: pagedAtKey)
    }
}

// MARK: Timeline

// Rebuild the grid on every reload so the highlighted day follows the date
struct MonthProvider: TimelineProvider {
    func placeholder(in context: Context) -> MonthEntry {
        MonthEntry(date: Date(), monthOffset: 0)
    }

    func getSnapshot(in context: Context, completion: @escaping (MonthEntry) -> Void) {
        completion(MonthEntry(date: Date(), monthOffset: MonthStore.offset))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<MonthEntry>) -> Void) {
        let currentDate = Date()
        let entry = MonthEntry(date: currentDate, monthOffset: MonthStore.offset)

        // Come back on the hour so a paged month is dropped and the highlight keeps up with the date
        let nextHour = Calendar.current.nextDate(after: currentDate, matching: DateComponents(minute: 0), matchingPolicy: .nextTime) ?? currentDate.addingTimeInterval(3600)
        completion(Timeline(entries: [entry], policy: .after(nextHour)))
    }
}

// Hold the paged offset rather than the dates so the grid is derived from one number
struct MonthEntry: TimelineEntry {
    let date: Date
    let monthOffset: Int

    // Anchor on the first of the paged month since both the header and the grid start from it
    var displayedMonth: Date {
        let calendar = Calendar.current
        let firstDayOfCurrentMonth = calendar.date(from: calendar.dateComponents([.year, .month], from: date)) ?? date
        return calendar.date(byAdding: .month, value: monthOffset, to: firstDayOfCurrentMonth) ?? firstDayOfCurrentMonth
    }

    // Lay the month out as a flat list the grid can walk in order, spilling into the months on either side
    var monthDays: [MonthDay] {
        let calendar = Calendar.current
        let firstDayOfMonth = displayedMonth

        // Back up to the start of the week the first lands in so the leading cells carry the preceding month
        let weekday = calendar.component(.weekday, from: firstDayOfMonth)
        let leading = (weekday - calendar.firstWeekday + 7) % 7
        guard let gridStart = calendar.date(byAdding: .day, value: -leading, to: firstDayOfMonth) else { return [] }

        // Always draw six weeks so the grid keeps its height as the months are paged through
        return (0..<42).compactMap { index in
            guard let date = calendar.date(byAdding: .day, value: index, to: gridStart) else { return nil }
            return MonthDay(id: index, date: date, isInMonth: calendar.isDate(date, equalTo: firstDayOfMonth, toGranularity: .month))
        }
    }

    // Cut the run of days into weeks so the view can draw each row itself
    var weeks: [[MonthDay]] {
        let days = monthDays
        return stride(from: 0, to: days.count, by: 7).map { Array(days[$0..<min($0 + 7, days.count)]) }
    }
}

// MARK: Intent

// Step the grid one month either way from wherever it is currently sitting
struct MonthPageIntent: AppIntent {
    static var title: LocalizedStringResource = "Page Calendar Month"

    @Parameter(title: "Direction")
    var direction: Int

    init(direction: Int) {
        self.direction = direction
    }

    init() {}

    func perform() async throws -> some IntentResult {
        MonthStore.page(to: MonthStore.offset + direction)
        SharedStore.recordTap()
        WidgetCenter.shared.reloadTimelines(ofKind: monthWidgetKind)
        return .result()
    }
}

// MARK: View

// Wrap one arrow around the intent that pages in its direction
private struct MonthPageButton: View {
    let symbol: String
    let direction: Int
    let tint: Color

    // Reach out into the empty header space on the side the arrow points to, and only up to the neighbour on the other
    private var outerPadding: CGFloat { direction < 0 ? 7 : 2.5 }
    private var innerPadding: CGFloat { direction < 0 ? 2.5 : 7 }
    private let verticalPadding: CGFloat = 8

    var body: some View {
        Button(intent: MonthPageIntent(direction: direction)) {
            Image(systemName: symbol)
                .font(.system(size: 9, weight: .bold))
                .foregroundColor(tint)
                .frame(width: 11, height: 14)

                // Grow the slot well past the symbol so the arrow is not a pinpoint target
                .padding(.leading, outerPadding)
                .padding(.trailing, innerPadding)
                .padding(.vertical, verticalPadding)

                // Keep the whole slot tappable since there is no filled background
                .contentShape(Rectangle())

                // Pull the footprint back to the old size so the header and the grid below stay put
                .padding(.leading, -outerPadding)
                .padding(.trailing, -innerPadding)
                .padding(.vertical, -verticalPadding)
        }
        .buttonStyle(.plain)
    }
}

// Draw the month as a seven column grid with today picked out
struct MonthWidgetEntryView: View {
    var entry: MonthProvider.Entry

    // Rotate the symbols since shortWeekdaySymbols is always Sunday first however the locale starts its week
    private let daysOfWeek: [String] = {
        let calendar = Calendar.current
        let offset = calendar.firstWeekday - 1
        let symbols = calendar.shortWeekdaySymbols
        return Array(symbols[offset...] + symbols[..<offset])
    }()

    @Environment(\.widgetRenderingMode) var renderingMode
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let cellWidth = 14.0
        let calendar = Calendar.current
        let headerColor = WidgetTheme.header(for: colorScheme, accent: .blue)
        let weeks = entry.weeks

        VStack(alignment: .leading, spacing: 1) {
            HStack(spacing: 1) {
                Text(entry.displayedMonth.formatted(.dateTime.year().month(.wide)))
                    .font(.system(size: 13, weight: .bold))
                    .foregroundColor(headerColor)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)

                Spacer(minLength: 2)

                // Hold the arrows apart so the back button clears the month name
                HStack(spacing: 5) {
                    MonthPageButton(symbol: "chevron.left", direction: -1, tint: headerColor)
                    MonthPageButton(symbol: "chevron.right", direction: 1, tint: headerColor)
                }

                // Lift the pair to sit level with the cap height of the month name
                .offset(y: -1)
            }
            .padding(.bottom, 4)
            
            // Tighten the rows rather than the inset so a sixth week fits the same box
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 5) {
                    ForEach(Array(daysOfWeek.enumerated()), id: \.offset) { index, day in

                        // Name the weekday this column stands for so the dimming matches the dates below
                        let weekday = (calendar.firstWeekday - 1 + index) % 7 + 1
                        let isWeekend = weekday == 1 || weekday == 7

                        Text(day.prefix(1))
                            .frame(width: cellWidth)
                            .foregroundColor(.white)
                            .opacity(isWeekend ? 0.6 : 1.0)
                    }
                }

                ForEach(weeks.indices, id: \.self) { index in
                    HStack(spacing: 5) {
                        ForEach(weeks[index]) { day in
                            let weekday = calendar.component(.weekday, from: day.date)
                            let isWeekend = weekday == 1 || weekday == 7

                            // Fade the neighbouring months well past the weekends so the paged month still reads first
                            let opacity = day.isInMonth ? (isWeekend ? 0.6 : 1.0) : 0.3

                            Text("\(calendar.component(.day, from: day.date))")
                                .frame(minWidth: cellWidth, maxWidth: cellWidth, maxHeight: .infinity)
                                .background(calendar.isDate(day.date, inSameDayAs: entry.date) ? renderingMode == .fullColor ? Color.gray : Color.white.opacity(0.4) : Color.clear)
                                .cornerRadius(2)
                                .foregroundColor(Color.white)
                                .opacity(opacity)
                        }
                    }
                }
            }
            .font(.system(size: 10))
        }
        .padding()
        .containerBackground(WidgetTheme.background(for: colorScheme, accent: .blue), for: .widget)
    }
}

struct MonthWidget: Widget {
    let kind: String = monthWidgetKind

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: MonthProvider()) { entry in
            MonthWidgetEntryView(entry: entry)
                // Open the Calendar app
                .widgetURL(URL(string: "monthwidget://calendar"))
        }
        .configurationDisplayName("Calendar")
        .description("Display the current month and page through the ones on either side.")
        .supportedFamilies([.systemSmall])
    }
}

struct MonthWidget_Previews: PreviewProvider {
    static var previews: some View {
        Group {
            MonthWidgetEntryView(entry: MonthEntry(date: .now, monthOffset: 0))
                .previewContext(WidgetPreviewContext(family: .systemSmall))
        }
        .environment(\.colorScheme, .dark)
    }
}
