//
//  TimerWidget.swift
//  CustomWidgets
//
//  Created by Sachin Agrawal on 6/24/24.
//

import WidgetKit
import SwiftUI

// Hand WidgetKit the three moments the countdown changes appearance
struct TimerProvider: TimelineProvider {
    func placeholder(in context: Context) -> TimerEntry {
        .placeholder
    }

    func getSnapshot(in context: Context, completion: @escaping (TimerEntry) -> Void) {
        completion(.placeholder)
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<TimerEntry>) -> Void) {
        let currentDate = Date()
        let endDate = currentDate.addingTimeInterval(60)

        let entries = [
            TimerEntry(date: currentDate, displayDate: endDate, countdownState: .counting),
            TimerEntry(date: currentDate.addingTimeInterval(50), displayDate: endDate, countdownState: .nearEnd),
            TimerEntry(date: endDate, displayDate: endDate, countdownState: .end)
        ]

        completion(Timeline(entries: entries, policy: .never))
    }
}

// Carry the deadline alongside which stage of the countdown this entry is
struct TimerEntry: TimelineEntry {
    let date: Date
    var displayDate: Date
    var countdownState: CountdownState
    
    static var placeholder: Self {
        .counting
    }

    // Build each stage from how much of the countdown it has left to run
    private static func stage(_ state: CountdownState, remaining: TimeInterval) -> Self {
        .init(date: .now, displayDate: .now + remaining, countdownState: state)
    }

    static var counting: Self { stage(.counting, remaining: 60) }
    static var nearEnd: Self { stage(.nearEnd, remaining: 10) }
    static var end: Self { stage(.end, remaining: 0) }

    
    // Name the stages so the view can switch on them instead of comparing dates
    enum CountdownState: Codable {
        case counting
        case nearEnd
        case end
    }
}

// Show the countdown and recolor it as the deadline approaches
struct TimerWidgetEntryView: View {
    var entry: TimerProvider.Entry

    @Environment(\.widgetRenderingMode) var renderingMode
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        VStack {
            Text("Timer:")
                .foregroundStyle(WidgetTheme.header(for: colorScheme, accent: .green))
            contentView
        }
        .multilineTextAlignment(.center)
        .font(.system(size: 30))
        .containerBackground(WidgetTheme.background(for: colorScheme, accent: .green), for: .widget)
    }

    @ViewBuilder
    private var contentView: some View {
        timerView
            .foregroundStyle(textColor)

            // Give each stage its own identity so SwiftUI restarts the text instead of animating
            .id(entry.countdownState)
    }

    @ViewBuilder
    private var timerView: some View {
        switch entry.countdownState {
        case .counting, .nearEnd:
            Text(entry.displayDate, style: .timer)
        case .end:
            Text("End")
        }
    }

    // Fade the accent colors outside full color since the tint would flatten them
    private var textColor: Color {
        switch entry.countdownState {
        case .counting:
            .white
        case .nearEnd:
            .red
            .opacity(renderingMode == .fullColor ? 1.0 : 0.4)
        case .end:
            .gray
            .opacity(renderingMode == .fullColor ? 1.0 : 0.6)
        }
    }
}

struct TimerWidget: Widget {
    let kind: String = "TimerWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: TimerProvider()) { entry in
            TimerWidgetEntryView(entry: entry)
        }
        .configurationDisplayName("Timer")
        .description("Displays the time counting down from 1 minute.")
        .supportedFamilies([.systemSmall])
    }
}

struct TimerWidget_Previews: PreviewProvider {
    static var previews: some View {
        Group {
            TimerWidgetEntryView(entry: .counting)
                .previewContext(WidgetPreviewContext(family: .systemSmall))

            TimerWidgetEntryView(entry: .nearEnd)
                .previewContext(WidgetPreviewContext(family: .systemSmall))

            TimerWidgetEntryView(entry: .end)
                .previewContext(WidgetPreviewContext(family: .systemSmall))
        }
        .environment(\.colorScheme, .dark)
    }
}
