//
//  StepsWidget.swift
//  CustomWidgets
//
//  Created by Sachin Agrawal on 8/31/26.
//

import WidgetKit
import SwiftUI
import CoreMotion

// Convert the meters CoreMotion reports into the unit the widget actually shows
private let metersPerMile = 1609.344

// MARK: Model

// Hold today's totals in the units CoreMotion hands them over in
struct StepData: Codable {
    var steps: Int
    var meters: Double
    var floors: Int

    // Flag a refused query so the provider knows to fall back to the cache
    var failed: Bool

    // Tell a denied permission apart from a device with no motion chip to ask
    var denied: Bool

    var miles: Double { meters / metersPerMile }

    static var placeholder: StepData {
        StepData(steps: 8432, meters: 6231, floors: 6, failed: false, denied: false)
    }

    static func failure(denied: Bool) -> StepData {
        StepData(steps: 0, meters: 0, floors: 0, failed: true, denied: denied)
    }
}

// MARK: Motion

// Read the step counter the device keeps on its own so nothing has to be fetched or tracked
enum PedometerService {
    // Keep one instance around since a deallocated pedometer never calls its handler back
    private static let pedometer = CMPedometer()

    // Report whether the hardware can answer at all before any permission is involved
    static var isAvailable: Bool { CMPedometer.isStepCountingAvailable() }

    // Treat anything other than an outright refusal as worth trying since a fresh install is undetermined
    static var isDenied: Bool {
        let status = CMPedometer.authorizationStatus()
        return status == .denied || status == .restricted
    }

    // Total everything the device has counted since local midnight
    static func fetchToday() async -> StepData {
        guard isAvailable else { return .failure(denied: false) }
        guard !isDenied else { return .failure(denied: true) }

        let start = Calendar.current.startOfDay(for: Date())

        return await withCheckedContinuation { continuation in
            pedometer.queryPedometerData(from: start, to: Date()) { data, _ in
                guard let data = data else {
                    // Re-read the status since a first query is what provokes the prompt in the first place
                    continuation.resume(returning: .failure(denied: isDenied))
                    return
                }

                // Distance and floors are missing on devices that cannot measure them, so treat those as zero
                continuation.resume(returning: StepData(
                    steps: data.numberOfSteps.intValue,
                    meters: data.distance?.doubleValue ?? 0,
                    floors: data.floorsAscended?.intValue ?? 0,
                    failed: false,
                    denied: false
                ))
            }
        }
    }

    // Name the permission state in words so the debug page never has to import CoreMotion itself
    static var authorizationDescription: String {
        switch CMPedometer.authorizationStatus() {
        case .notDetermined: return "Not Determined"
        case .restricted: return "Restricted"
        case .denied: return "Denied"
        case .authorized: return "Authorized"
        @unknown default: return "Unknown"
        }
    }

    // Provoke the motion prompt from the app since the widget has no way to present one
    static func requestAccess() {
        guard isAvailable, CMPedometer.authorizationStatus() == .notDetermined else { return }
        Task { _ = await fetchToday() }
    }
}

// MARK: Cache

// Keep the last good reading so a refused query still shows the steps it already knew about
let pedometerCache = TimedCache<StepData>(key: "lastSuccessfulStepsEntry", maximumAge: 6 * 3600)

// MARK: Timeline

// Query on every reload and fall back to a reading saved earlier today
struct StepsProvider: TimelineProvider {
    func placeholder(in context: Context) -> StepsEntry {
        StepsEntry(date: .now, data: .placeholder)
    }

    func getSnapshot(in context: Context, completion: @escaping (StepsEntry) -> Void) {
        completion(StepsEntry(date: .now, data: .placeholder))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<StepsEntry>) -> Void) {
        Task {
            SharedStore.pedometerLastAttempt = Date()

            var data = await PedometerService.fetchToday()

            // Remember the query's own verdict since a cache hit would otherwise report it as a success
            let queryFailed = data.failed

            // Note when the fallback was saved so the widget can caption how old the count is
            var cachedAt: Date?

            if queryFailed {
                // Only reuse a reading from today since the counters start over at midnight
                if let cached = pedometerCache.load(), let savedAt = pedometerCache.stored()?.savedAt,
                   SharedStore.localDayNumber(for: savedAt) == SharedStore.localDayNumber(for: Date()) {
                    data = cached
                    cachedAt = savedAt
                }
            } else {
                pedometerCache.save(data)
                SharedStore.pedometerLastSuccess = Date()
            }

            SharedStore.pedometerLastFetchFailed = queryFailed

            // Refresh every 15 minutes, or at midnight when that comes first so the day starts back at zero
            let entry = StepsEntry(date: .now, data: data, cachedAt: cachedAt)
            let nextUpdate = min(Date().addingTimeInterval(900), nextMidnight())
            SharedStore.pedometerNextScheduled = nextUpdate
            completion(Timeline(entries: [entry], policy: .after(nextUpdate)))
        }
    }

    // Find the start of tomorrow and fall back to an hour out if the calendar cannot name it
    private func nextMidnight() -> Date {
        let calendar = Calendar.current
        let tomorrow = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: Date()))
        return tomorrow ?? Date().addingTimeInterval(3600)
    }
}

// Carry the totals along with whether they came from a failed query
struct StepsEntry: TimelineEntry {
    let date: Date
    let data: StepData

    // Stamp when a cached count was saved so the caption can own up to being out of date
    var cachedAt: Date?
}

// MARK: View

// Use a walking green since the stock greens are already spoken for by the timer and birthday widgets
private let stepsAccent = Color(red: 0.13, green: 0.72, blue: 0.45)

// Give each metric its own row with the symbol and name on the left and the number on the right
private struct StepsRow: View {
    let symbol: String
    let label: String
    let value: String

    var body: some View {
        HStack(spacing: 7) {
            // Pin the glyph column so the labels line up however wide each symbol draws
            Image(systemName: symbol)
                .font(.system(size: 13, weight: .semibold))
                .frame(width: 17)

            Text(label)
                .font(.system(size: 14))
                .foregroundColor(.white.opacity(0.75))

            Spacer(minLength: 4)

            Text(value)
                .font(.system(size: 19, weight: .semibold))
                .lineLimit(1)
                .minimumScaleFactor(0.5)
        }
    }
}

// Give the three totals a row each so they read straight down the widget
struct StepsWidgetEntryView: View {
    @Environment(\.colorScheme) private var colorScheme
    var entry: StepsProvider.Entry

    // Show question marks rather than zeros when there is nothing behind the numbers
    private var hasReading: Bool { !entry.data.failed }

    private var stepsText: String {
        hasReading ? entry.data.steps.formatted(.number.grouping(.automatic)) : "?"
    }

    private var milesText: String {
        hasReading ? String(format: "%.2f", entry.data.miles) : "?"
    }

    private var floorsText: String {
        hasReading ? "\(entry.data.floors)" : "?"
    }

    // Say why the numbers are missing or how stale they are, whichever applies
    private var caption: String? {
        if entry.data.failed {
            if entry.data.denied { return "Motion access is off" }
            return PedometerService.isAvailable ? "No motion data yet" : "Motion is unavailable"
        }

        return entry.cachedAt.map { "Saved \(CacheAge.describe(from: $0, to: entry.date))" }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Pedometer")
                .font(.system(size: 17, weight: .bold))
                .foregroundColor(WidgetTheme.header(for: colorScheme, accent: stepsAccent))

            // Hold a gap under the header so the rows never ride up against it
            Spacer(minLength: 14)

            VStack(alignment: .leading, spacing: 13) {
                StepsRow(symbol: "figure.walk", label: "Steps", value: stepsText)
                StepsRow(symbol: "point.topleft.down.to.point.bottomright.curvepath", label: "Miles", value: milesText)
                StepsRow(symbol: "figure.stairs", label: "Floors", value: floorsText)
            }

            Spacer(minLength: 0)

            if let caption = caption {
                Text(caption)
                    .font(.system(size: 9))
                    .foregroundColor(.white.opacity(0.55))
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
        }
        .foregroundColor(.white)
        .containerBackground(WidgetTheme.background(for: colorScheme, accent: stepsAccent), for: .widget)
    }
}

// Show how far the device says you have walked today
struct StepsWidget: Widget {
    let kind: String = "StepsWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: StepsProvider()) { entry in
            StepsWidgetEntryView(entry: entry)
                // Open the Fitness app where this data is sourced from
                .widgetURL(URL(string: "stepswidget://fitness"))
        }
        .configurationDisplayName("Pedometer")
        .description("Shows your steps, miles, and floors climbed today.")
        .supportedFamilies([.systemSmall])
    }
}

struct StepsWidget_Previews: PreviewProvider {
    static var previews: some View {
        Group {
            StepsWidgetEntryView(entry: StepsEntry(date: .now, data: .placeholder))
                .previewContext(WidgetPreviewContext(family: .systemSmall))
        }
        .environment(\.colorScheme, .dark)
    }
}
