//
//  ProgressWidget.swift
//  CustomWidgets
//
//  Created by Sachin Agrawal on 7/17/25.
//

import WidgetKit
import SwiftUI

struct ProgressProvider: TimelineProvider {
    func placeholder(in context: Context) -> ProgressEntry {
        ProgressEntry(date: Date())
    }

    func getSnapshot(in context: Context, completion: @escaping (ProgressEntry) -> Void) {
        completion(ProgressEntry(date: Date()))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<ProgressEntry>) -> Void) {
        // Refresh every 15 minutes so the "Today" bar keeps creeping forward
        var entries: [ProgressEntry] = []
        let currentDate = Date()
        for minuteOffset in stride(from: 0, to: 60, by: 15) {
            let entryDate = Calendar.current.date(byAdding: .minute, value: minuteOffset, to: currentDate)!
            entries.append(ProgressEntry(date: entryDate))
        }
        let timeline = Timeline(entries: entries, policy: .atEnd)
        completion(timeline)
    }
}

struct ProgressEntry: TimelineEntry {
    let date: Date

    // Fraction (0...1) elapsed through the calendar component containing this entry's date
    func fraction(through component: Calendar.Component) -> Double {
        let calendar = Calendar.current
        guard let interval = calendar.dateInterval(of: component, for: date) else { return 0 }
        let total = interval.end.timeIntervalSince(interval.start)
        guard total > 0 else { return 0 }
        let elapsed = date.timeIntervalSince(interval.start)
        return max(0, min(1, elapsed / total))
    }
}

private struct ProgressRow: View {
    let label: String
    let fraction: Double

    var body: some View {
        HStack(spacing: 8) {
            Text(label)
                .font(.system(size: 14))
                .frame(width: 80, alignment: .leading)

            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(Color.white.opacity(0.25))
                    Capsule()
                        .fill(Color.white)
                        .frame(width: geo.size.width * fraction)
                }
            }
            .frame(height: 9)

            Text("\(Int((fraction * 100).rounded()))%")
                .font(.system(size: 15))
                .frame(width: 44, alignment: .trailing)
                .fixedSize(horizontal: true, vertical: false)
        }
    }
}

struct ProgressWidgetEntryView: View {
    @Environment(\.colorScheme) private var colorScheme
    var entry: ProgressProvider.Entry

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Progress:")
                .font(.system(size: 24))
                .foregroundColor(WidgetTheme.header(for: colorScheme, accent: .indigo))

            VStack(spacing: 6) {
                ProgressRow(label: "Today", fraction: entry.fraction(through: .day))
                ProgressRow(label: "This Week", fraction: entry.fraction(through: .weekOfYear))
                ProgressRow(label: "This Month", fraction: entry.fraction(through: .month))
                ProgressRow(label: "This Year", fraction: entry.fraction(through: .year))
            }
        }
        .padding(.vertical, 16)
        .padding(.horizontal, 4)
        .foregroundColor(.white)
        .containerBackground(WidgetTheme.background(for: colorScheme, accent: .indigo), for: .widget)
    }
}

struct ProgressWidget: Widget {
    let kind: String = "ProgressWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: ProgressProvider()) { entry in
            ProgressWidgetEntryView(entry: entry)
        }
        .configurationDisplayName("Progress")
        .description("Shows how far you are through the day, week, month, and year.")
        .supportedFamilies([.systemMedium])
    }
}

struct ProgressWidget_Previews: PreviewProvider {
    static var previews: some View {
        Group {
            ProgressWidgetEntryView(entry: ProgressEntry(date: .now))
                .previewContext(WidgetPreviewContext(family: .systemMedium))
        }
        .environment(\.colorScheme, .dark)
    }
}
