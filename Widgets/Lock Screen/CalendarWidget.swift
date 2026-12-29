//
//  CalendarWidget.swift
//  CustomWidgets
//
//  Created by Sachin Agrawal on 12/28/26.
//

import WidgetKit
import SwiftUI

// MARK: Timeline

// Line up a week of midnights so the highlight moves on time without waiting for a reload
struct CalendarProvider: TimelineProvider {
    func placeholder(in context: Context) -> CalendarEntry {
        CalendarEntry(date: .now)
    }

    func getSnapshot(in context: Context, completion: @escaping (CalendarEntry) -> Void) {
        completion(CalendarEntry(date: .now))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<CalendarEntry>) -> Void) {
        let calendar = Calendar.current
        let now = Date()
        let today = calendar.startOfDay(for: now)

        let midnights = (1..<7).compactMap { calendar.date(byAdding: .day, value: $0, to: today) }
        completion(Timeline(entries: ([now] + midnights).map { CalendarEntry(date: $0) }, policy: .atEnd))
    }
}

// Derive the grid from the date alone so every entry carries its own three weeks
struct CalendarEntry: TimelineEntry {
    let date: Date

    // Start a week back from the current one so today always lands in the middle row
    var weeks: [[MonthDay]] {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: date)
        let daysIntoWeek = (calendar.component(.weekday, from: today) - calendar.firstWeekday + 7) % 7

        return (0..<3).map { week in
            (0..<7).compactMap { column in
                let index = week * 7 + column
                guard let day = calendar.date(byAdding: .day, value: index - 7 - daysIntoWeek, to: today) else { return nil }
                return MonthDay(id: index, date: day, isInMonth: calendar.isDate(day, equalTo: today, toGranularity: .month))
            }
        }
    }
}

// MARK: View

// Draw the weekday letters over last week, this week, and next week
struct CalendarWidgetEntryView: View {
    var entry: CalendarProvider.Entry

    // Rotate the symbols since the list is always Sunday first however the locale starts its week
    private var daysOfWeek: [String] {
        let calendar = Calendar.current
        let offset = calendar.firstWeekday - 1
        let symbols = calendar.veryShortStandaloneWeekdaySymbols
        return Array(symbols[offset...] + symbols[..<offset])
    }

    var body: some View {
        let calendar = Calendar.current

        VStack(spacing: 0) {
            HStack(spacing: 0) {
                ForEach(Array(daysOfWeek.enumerated()), id: \.offset) { _, day in
                    Text(day)
                        .font(.system(size: 11, weight: .bold))
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }

            ForEach(Array(entry.weeks.enumerated()), id: \.offset) { _, week in
                HStack(spacing: 0) {
                    ForEach(week) { day in
                        let isToday = calendar.isDate(day.date, inSameDayAs: entry.date)

                        Text("\(calendar.component(.day, from: day.date))")
                            .font(.system(size: 12, weight: isToday ? .bold : .medium))
                            .monospacedDigit()
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .background {
                                // Mark today with a translucent fill since the lock screen drops any color
                                if isToday {
                                    RoundedRectangle(cornerRadius: 4)
                                        .fill(.white.opacity(0.35))
                                        .frame(width: 20)
                                }
                            }

                            // Dim the days that spill over from the months on either side
                            .opacity(day.isInMonth ? 1 : 0.45)
                    }
                }
            }
        }
        .foregroundColor(.white)
        .containerBackground(.clear, for: .widget)
    }
}

// Show the weeks around today in the rectangular lock screen family
struct CalendarWidget: Widget {
    let kind: String = "CalendarWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: CalendarProvider()) { entry in
            CalendarWidgetEntryView(entry: entry)
                // Open the Calendar app
                .widgetURL(URL(string: "calendarwidget://calendar"))
        }
        .configurationDisplayName("Calendar")
        .description("Shows this week between the last one and the next.")
        .supportedFamilies([.accessoryRectangular])
    }
}

struct CalendarWidget_Previews: PreviewProvider {
    static var previews: some View {
        CalendarWidgetEntryView(entry: CalendarEntry(date: .now))
            .previewContext(WidgetPreviewContext(family: .accessoryRectangular))
    }
}
