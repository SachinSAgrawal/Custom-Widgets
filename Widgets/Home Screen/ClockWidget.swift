//
//  ClockWidget.swift
//  CustomWidgets
//
//  Created by Sachin Agrawal on 6/24/24.
//

import WidgetKit
import SwiftUI

// Hand WidgetKit one entry per minute so the clock is redrawn as the minute turns
struct ClockProvider: TimelineProvider {
    func placeholder(in context: Context) -> ClockEntry {
        .placeholder
    }

    func getSnapshot(in context: Context, completion: @escaping (ClockEntry) -> Void) {
        completion(.placeholder)
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<ClockEntry>) -> Void) {
        let currentDate = Date()

        // Align to the top of the minute and back off a second so each entry lands before the turn
        let seconds = Calendar.current.component(.second, from: currentDate)
        let startDate = currentDate.addingTimeInterval(-Double(seconds) - 1)

        let entries = (0 ..< 60).map { ClockEntry(date: startDate.addingTimeInterval(Double($0) * 60)) }
        completion(.init(entries: entries, policy: .atEnd))
    }
}

struct ClockEntry: TimelineEntry {
    var date: Date
    
    static var placeholder: Self {
        .init(date: .now)
    }
}

// Show the same instant three ways to compare the text styles WidgetKit offers
struct ClockWidgetEntryView: View {
    @Environment(\.colorScheme) private var colorScheme
    var entry: ClockProvider.Entry

    private var headerColor: Color { WidgetTheme.header(for: colorScheme, accent: .yellow) }

    // Undo the second the timeline backs off by so both clocks read the minute they were built for
    private var displayDate: Date { entry.date.addingTimeInterval(1) }

    var body: some View {
        VStack(spacing: 2) {
            Text("Time (AM/PM):")
                .foregroundColor(headerColor)
            Text(displayDate, style: .time)

            Text("Time (24hr):")
                .foregroundColor(headerColor)
            Text(Self.dateFormatter.string(from: displayDate))

            Text("Seconds:")
                .foregroundColor(headerColor)

            // Count up from midnight since the timer style ticks without any reload
            Text(Calendar.current.startOfDay(for: .now), style: .timer)
        }
        .font(.system(size: 16))
        .multilineTextAlignment(.center)
        .containerBackground(WidgetTheme.background(for: colorScheme, accent: .yellow), for: .widget)
        .foregroundColor(.white)
    }

    // Force a POSIX locale so the 24 hour format never bends to regional settings
    private static let dateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = .init(identifier: "en_US_POSIX")
        formatter.dateFormat = "HH:mm"
        return formatter
    }()
}

struct ClockWidget: Widget {
    let kind: String = "ClockWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: ClockProvider()) { entry in
            ClockWidgetEntryView(entry: entry)
                // Open the Clock app
                .widgetURL(URL(string: "clockwidget://clock"))
        }
        .configurationDisplayName("Clock 2")
        .description("Display digital clocks shown in various formats.")
        .supportedFamilies([.systemSmall])
    }
}

struct ClockWidget_Previews: PreviewProvider {
    static var previews: some View {
        Group {
            ClockWidgetEntryView(entry: .placeholder)
                .previewContext(WidgetPreviewContext(family: .systemSmall))
        }
        .environment(\.colorScheme, .dark)
    }
}
