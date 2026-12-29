//
//  StorageWidget.swift
//  CustomWidgets
//
//  Created by Sachin Agrawal on 12/28/26.
//

import WidgetKit
import SwiftUI

// MARK: Model

// Hold both sizes in bytes and leave them to the view to put into words
struct StorageData {
    let free: Int64
    let total: Int64

    var freeFraction: Double {
        total > 0 ? min(max(Double(free) / Double(total), 0), 1) : 0
    }

    // Count a gig as a billion bytes since that is how the Settings app does it
    var freeGigabytes: Double { Double(free) / 1_000_000_000 }

    static var placeholder: StorageData {
        StorageData(free: 96_400_000_000, total: 256_000_000_000)
    }

    // Ask the volume the widget lives on, which on a phone is the only one there is
    static func current() -> StorageData? {
        let keys: Set<URLResourceKey> = [
            .volumeTotalCapacityKey,
            .volumeAvailableCapacityKey,
            .volumeAvailableCapacityForImportantUsageKey
        ]

        guard let values = try? URL(fileURLWithPath: NSHomeDirectory()).resourceValues(forKeys: keys),
              let total = values.volumeTotalCapacity, total > 0 else { return nil }

        // Prefer the figure that counts space iOS would clear on demand, and use the plain one if it comes back empty
        let reclaimable = values.volumeAvailableCapacityForImportantUsage ?? 0
        let free = reclaimable > 0 ? reclaimable : Int64(values.volumeAvailableCapacity ?? 0)
        return StorageData(free: free, total: Int64(total))
    }
}

// MARK: Timeline

// Measure the disk on every reload since free space moves slowly
struct StorageProvider: TimelineProvider {
    func placeholder(in context: Context) -> StorageEntry {
        StorageEntry(date: .now, data: .placeholder)
    }

    func getSnapshot(in context: Context, completion: @escaping (StorageEntry) -> Void) {
        completion(StorageEntry(date: .now, data: .current()))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<StorageEntry>) -> Void) {
        let entry = StorageEntry(date: .now, data: .current())
        completion(Timeline(entries: [entry], policy: .after(Date().addingTimeInterval(1800))))
    }
}

// Leave the data out when the disk could not be read so the view can say so
struct StorageEntry: TimelineEntry {
    let date: Date
    let data: StorageData?
}

// MARK: View

// Wrap the free space in a ring that empties as the phone fills up
struct StorageWidgetEntryView: View {
    var entry: StorageProvider.Entry

    private let lineWidth: CGFloat = 5

    private var freeText: String {
        entry.data.map { String(format: "F: %.1fG", $0.freeGigabytes) } ?? "F: ?G"
    }

    var body: some View {
        ZStack {
            AccessoryWidgetBackground()

            // Draw the ring by hand since the stock circular style leaves no room for three lines inside
            Circle()
                .stroke(.white.opacity(0.25), lineWidth: lineWidth)
                .padding(lineWidth / 2)

            Circle()
                .trim(from: 0, to: entry.data?.freeFraction ?? 0)
                .stroke(.white, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .padding(lineWidth / 2)

            VStack(spacing: 0) {
                Image(systemName: "internaldrive")
                    .font(.system(size: 11, weight: .semibold))

                Text("Storage")
                    .font(.system(size: 10, weight: .semibold))

                Text(freeText)
                    .font(.system(size: 7, weight: .medium))

                    // Pull the characters in since the system font spaces them out at small sizes
                    .tracking(-0.25)
            }
            .lineLimit(1)
            .minimumScaleFactor(0.6)

            // Hold the widest line clear of the ring on either side
            .padding(.horizontal, lineWidth + 6)

            // Lift the stack a touch since the symbol weighs less than the text below it
            .padding(.bottom, 3)
        }
        .foregroundColor(.white)
        .containerBackground(.clear, for: .widget)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Storage")
        .accessibilityValue(entry.data.map { String(format: "%.1f gigabytes free", $0.freeGigabytes) } ?? "Unknown")
    }
}

// Show how much space is left on the phone in a circular lock screen widget
struct StorageWidget: Widget {
    let kind: String = "StorageWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: StorageProvider()) { entry in
            StorageWidgetEntryView(entry: entry)
        }
        .configurationDisplayName("Storage")
        .description("Shows how much storage is free on your phone.")
        .supportedFamilies([.accessoryCircular])
    }
}

struct StorageWidget_Previews: PreviewProvider {
    static var previews: some View {
        StorageWidgetEntryView(entry: StorageEntry(date: .now, data: .placeholder))
            .previewContext(WidgetPreviewContext(family: .accessoryCircular))
    }
}
