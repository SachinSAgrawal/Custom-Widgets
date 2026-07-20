//
//  AnalogWidget.swift
//  CustomWidgets
//
//  Created by Sachin Agrawal on 7/16/25.
//

import WidgetKit
import SwiftUI

// MARK: Timeline

struct AnalogProvider: TimelineProvider {
    func placeholder(in context: Context) -> AnalogEntry {
        .placeholder
    }

    func getSnapshot(in context: Context, completion: @escaping (AnalogEntry) -> Void) {
        completion(.placeholder)
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<AnalogEntry>) -> Void) {
        // Emit one entry per minute for the next hour and reload at the end to keep ticking
        let calendar = Calendar.current
        let now = Date()
        let startOfMinute = calendar.date(bySetting: .second, value: 0, of: now) ?? now
        let entries = (0..<60).map { minute -> AnalogEntry in
            let date = calendar.date(byAdding: .minute, value: minute, to: startOfMinute) ?? now
            return AnalogEntry(date: date)
        }
        completion(Timeline(entries: entries, policy: .atEnd))
    }
}

struct AnalogEntry: TimelineEntry {
    var date: Date = .now

    static var placeholder: Self { .init() }
}

// MARK: View

struct AnalogWidgetEntryView: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.widgetRenderingMode) private var renderingMode
    var entry: AnalogProvider.Entry

    // Tint only the top half of the bar so it reads as a hand when rotated about its center
    private func handGradient(_ color: Color) -> LinearGradient {
        LinearGradient(
            gradient: Gradient(stops: [
                .init(color: color, location: 0.5),
                .init(color: .clear, location: 0.5)
            ]),
            startPoint: .top,
            endPoint: .bottom
        )
    }

    // Fade the face to a faint ring in tinted mode so the opaque hands still read against it
    private var isFullColor: Bool { renderingMode == .fullColor }
    private var faceColor: Color { isFullColor ? .white : .white.opacity(0.2) }
    private var handColor: Color { isFullColor ? Color(red: 0.15, green: 0.16, blue: 0.2) : .white }

    // Derive the hand angles from the entry time measured clockwise from 12 o'clock
    private var timeComponents: DateComponents {
        Calendar.current.dateComponents([.hour, .minute], from: entry.date)
    }

    private var hourAngle: Double {
        let hour = Double((timeComponents.hour ?? 0) % 12)
        let minute = Double(timeComponents.minute ?? 0)
        return (hour + minute / 60) / 12 * 360
    }

    private var minuteAngle: Double {
        Double(timeComponents.minute ?? 0) / 60 * 360
    }

    var body: some View {
        ZStack {
            // Dial
            Circle()
                .fill(faceColor)
                .overlay(Circle().stroke(Color.white.opacity(0.6), lineWidth: 2))
                .frame(width: 130, height: 130)

            tickMarks

            // Position the hour hand from the entry time
            RoundedRectangle(cornerRadius: 4)
                .fill(handGradient(handColor))
                .frame(width: 6, height: 74)
                .opacity(0.8)
                .rotationEffect(.degrees(hourAngle), anchor: .center)

            // Position the minute hand from the entry time
            RoundedRectangle(cornerRadius: 4)
                .fill(handGradient(handColor))
                .frame(width: 4, height: 104)
                .opacity(0.8)
                .rotationEffect(.degrees(minuteAngle), anchor: .center)

            // Center knob
            Circle()
                .fill(isFullColor ? Color.orange : handColor)
                .frame(width: 10, height: 10)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .containerBackground(WidgetTheme.background(for: colorScheme, accent: .orange), for: .widget)
    }

    // Draw twelve tick marks with longer bars at the quarters
    private var tickMarks: some View {
        ForEach(0..<12, id: \.self) { tick in
            RoundedRectangle(cornerRadius: 1)
                .fill(handColor.opacity(0.6))
                .frame(width: tick % 3 == 0 ? 3 : 2, height: tick % 3 == 0 ? 10 : 6)
                .offset(y: -59)
                .rotationEffect(.degrees(Double(tick) / 12 * 360))
        }
    }
}

// MARK: Widget

struct AnalogWidget: Widget {
    let kind: String = "AnalogWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: AnalogProvider()) { entry in
            AnalogWidgetEntryView(entry: entry)
        }
        .configurationDisplayName("Clock 1")
        .description("Display an analog clock for the current time.")
        .supportedFamilies([.systemSmall])
    }
}

// MARK: Preview

struct AnalogWidget_Previews: PreviewProvider {
    static var previews: some View {
        Group {
            AnalogWidgetEntryView(entry: .placeholder)
                .previewContext(WidgetPreviewContext(family: .systemSmall))
        }
        .environment(\.colorScheme, .dark)
    }
}
