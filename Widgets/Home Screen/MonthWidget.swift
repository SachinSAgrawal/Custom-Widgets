//
//  MonthWidget.swift
//  CustomWidgets
//
//  Created by Sachin Agrawal on 6/24/24.
//

import WidgetKit
import SwiftUI

// Rebuild the grid on every reload so the highlighted day follows the date
struct MonthProvider: TimelineProvider {
    func placeholder(in context: Context) -> MonthEntry {
        MonthEntry(date: Date(), monthDates: generateMonthDates())
    }

    func getSnapshot(in context: Context, completion: @escaping (MonthEntry) -> Void) {
        let entry = MonthEntry(date: Date(), monthDates: generateMonthDates())
        completion(entry)
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<MonthEntry>) -> Void) {
        let currentDate = Date()
        let entry = MonthEntry(date: currentDate, monthDates: generateMonthDates())
        let timeline = Timeline(entries: [entry], policy: .atEnd)
        completion(timeline)
    }

    // Lay the month out as a flat list the grid can walk in order where nil is a leading blank
    func generateMonthDates() -> [Date?] {
        let calendar = Calendar.current
        let currentDate = Date()
        guard let firstDayOfMonth = calendar.date(from: calendar.dateComponents([.year, .month], from: currentDate)),
              let range = calendar.range(of: .day, in: .month, for: firstDayOfMonth) else {
            return []
        }

        let monthDates = range.compactMap { calendar.date(byAdding: .day, value: $0 - 1, to: firstDayOfMonth) }

        // Pad the front so the first day lands under its weekday whenever the locale starts the week late
        let weekday = calendar.component(.weekday, from: firstDayOfMonth)
        let leading = (weekday - calendar.firstWeekday + 7) % 7
        return Array(repeating: nil, count: leading) + monthDates
    }
}

struct MonthEntry: TimelineEntry {
    let date: Date
    let monthDates: [Date?]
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

        VStack(alignment: .leading, spacing: 1) {
            Text(entry.date.formatted(.dateTime.year().month(.wide)))
                .font(.system(size: 13, weight: .bold))
                .foregroundColor(WidgetTheme.header(for: colorScheme, accent: .blue))
                .padding(.bottom, 4)
            
            LazyVGrid(columns: Array(repeating: GridItem(.fixed(cellWidth), spacing: 5), count: 7), spacing: 5) {
                ForEach(Array(daysOfWeek.enumerated()), id: \.offset) { index, day in

                    // Name the weekday this column stands for so the dimming matches the dates below
                    let weekday = (calendar.firstWeekday - 1 + index) % 7 + 1
                    let isWeekend = weekday == 1 || weekday == 7

                    Text(day.prefix(1))
                        .foregroundColor(.white)
                        .opacity(isWeekend ? 0.6 : 1.0)
                        .padding(.bottom, -1)
                }
                
                ForEach(Array(entry.monthDates.enumerated()), id: \.offset) { _, date in
                    if let date {
                        let weekday = calendar.component(.weekday, from: date)
                        let isWeekend = weekday == 1 || weekday == 7

                        Text("\(calendar.component(.day, from: date))")
                            .frame(maxWidth: cellWidth, maxHeight: .infinity)
                            .background(calendar.isDate(date, inSameDayAs: entry.date) ? renderingMode == .fullColor ? Color.gray : Color.white.opacity(0.4) : Color.clear)
                            .cornerRadius(2)
                            .foregroundColor(Color.white)
                            .opacity(isWeekend ? 0.6 : 1.0)
                    } else {
                        Text("")
                            .frame(maxWidth: cellWidth, maxHeight: .infinity)
                    }
                }
            }
            .font(.system(size: 10))
            .padding(0)
        }
        .padding()
        .containerBackground(WidgetTheme.background(for: colorScheme, accent: .blue), for: .widget)
    }
}

struct MonthWidget: Widget {
    let kind: String = "MonthWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: MonthProvider()) { entry in
            MonthWidgetEntryView(entry: entry)
        }
        .configurationDisplayName("Calendar")
        .description("Display the current month with dates.")
        .supportedFamilies([.systemSmall])
    }
}

struct MonthWidget_Previews: PreviewProvider {
    static var previews: some View {
        Group {
            MonthWidgetEntryView(entry: MonthEntry(date: .now, monthDates: MonthProvider().generateMonthDates()))
                .previewContext(WidgetPreviewContext(family: .systemSmall))
        }
        .environment(\.colorScheme, .dark)
    }
}
