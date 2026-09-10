//
//  TimerWidget.swift
//  CustomWidgets
//
//  Created by Sachin Agrawal on 6/24/24.
//

import WidgetKit
import SwiftUI
import AppIntents

// MARK: Model

// Keep the chosen length beside the deadline so a restart knows what to count from
struct TimerState: Codable {
    var duration: TimeInterval = TimerRules.defaultDuration
    var endDate: Date?
}

// Hold the bounds and the formatting in one place so the view and the intents agree
enum TimerRules {
    static let step: TimeInterval = 60
    static let minimumDuration: TimeInterval = 60
    static let maximumDuration: TimeInterval = 60 * 60
    static let defaultDuration: TimeInterval = 60

    // Switch the countdown to red for the last stretch the way the widget always has
    static let nearEndThreshold: TimeInterval = 10

    static func clamp(_ duration: TimeInterval) -> TimeInterval {
        min(max(duration, minimumDuration), maximumDuration)
    }

    // Spell an idle length the same way the running countdown does so the swap is invisible
    static func format(_ duration: TimeInterval) -> String {
        let total = Int(duration.rounded())
        let hours = total / 3600
        let minutes = (total % 3600) / 60
        let seconds = total % 60

        if hours > 0 {
            return String(format: "%d:%02d:%02d", hours, minutes, seconds)
        }

        return String(format: "%d:%02d", minutes, seconds)
    }
}

// Share the kind so the intents can reload the timeline they just changed
private let timerKind = "TimerWidget"

// MARK: Storage

// Persist the timer in the App Group so a reload never loses the deadline
enum TimerStore {
    private static let key = "timerState"

    static var state: TimerState {
        get { SharedStore.defaults.codable(forKey: key) ?? TimerState() }
        set { SharedStore.defaults.setCodable(newValue, forKey: key) }
    }
}

// MARK: Intents

// Move the length by a minute and carry a running countdown along with it
struct TimerAdjustIntent: AppIntent {
    static var title: LocalizedStringResource = "Adjust Timer"

    @Parameter(title: "Minutes", default: 0)
    var minutes: Int

    init(minutes: Int) {
        self.minutes = minutes
    }

    init() {}

    func perform() async throws -> some IntentResult {
        var state = TimerStore.state
        state.duration = TimerRules.clamp(state.duration + Double(minutes) * TimerRules.step)

        TimerStore.state = state
        SharedStore.recordTap()
        WidgetCenter.shared.reloadTimelines(ofKind: timerKind)
        return .result()
    }
}

// Count the chosen length down from now
struct TimerStartIntent: AppIntent {
    static var title: LocalizedStringResource = "Start Timer"

    init() {}

    func perform() async throws -> some IntentResult {
        var state = TimerStore.state
        state.duration = TimerRules.clamp(state.duration)
        state.endDate = Date().addingTimeInterval(state.duration)

        TimerStore.state = state
        SharedStore.recordTap()
        WidgetCenter.shared.reloadTimelines(ofKind: timerKind)
        return .result()
    }
}

// Put a started countdown back to its full length so the length can be edited and started again
struct TimerResetIntent: AppIntent {
    static var title: LocalizedStringResource = "Reset Timer"

    init() {}

    func perform() async throws -> some IntentResult {
        var state = TimerStore.state
        state.endDate = nil

        TimerStore.state = state
        SharedStore.recordTap()
        WidgetCenter.shared.reloadTimelines(ofKind: timerKind)
        return .result()
    }
}

// MARK: Timeline

// Hand WidgetKit the moments the countdown changes appearance, or one entry when it is idle
struct TimerProvider: TimelineProvider {
    func placeholder(in context: Context) -> TimerEntry {
        .placeholder
    }

    func getSnapshot(in context: Context, completion: @escaping (TimerEntry) -> Void) {
        completion(.placeholder)
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<TimerEntry>) -> Void) {
        let state = TimerStore.state
        let now = Date()

        // Stop at a single entry while nothing is counting since only a button can move it on
        guard let endDate = state.endDate, endDate > now else {
            let stage: TimerEntry.CountdownState = state.endDate == nil ? .idle : .end
            let entry = TimerEntry(date: now, displayDate: now, duration: state.duration, countdownState: stage)
            completion(Timeline(entries: [entry], policy: .never))
            return
        }

        let nearEndDate = endDate.addingTimeInterval(-TimerRules.nearEndThreshold)
        let startsRed = nearEndDate <= now

        var entries = [
            TimerEntry(date: now, displayDate: endDate, duration: state.duration, countdownState: startsRed ? .nearEnd : .counting)
        ]

        // Skip the red entry when the countdown is already inside that window
        if !startsRed {
            entries.append(TimerEntry(date: nearEndDate, displayDate: endDate, duration: state.duration, countdownState: .nearEnd))
        }

        entries.append(TimerEntry(date: endDate, displayDate: endDate, duration: state.duration, countdownState: .end))
        completion(Timeline(entries: entries, policy: .never))
    }
}

// Carry the deadline and the chosen length alongside which stage of the countdown this entry is
struct TimerEntry: TimelineEntry {
    let date: Date
    var displayDate: Date
    var duration: TimeInterval
    var countdownState: CountdownState

    static var placeholder: Self {
        .counting
    }

    // Build each stage from how much of the countdown it has left to run
    private static func stage(_ state: CountdownState, remaining: TimeInterval) -> Self {
        .init(date: .now, displayDate: .now + remaining, duration: TimerRules.defaultDuration, countdownState: state)
    }

    static var idle: Self { stage(.idle, remaining: 0) }
    static var counting: Self { stage(.counting, remaining: 60) }
    static var nearEnd: Self { stage(.nearEnd, remaining: 10) }
    static var end: Self { stage(.end, remaining: 0) }

    // Hold the restart in place once a countdown has been started, ended or not, until it is pressed
    var isIdle: Bool {
        countdownState == .idle
    }

    // Name the stages so the view can switch on them instead of comparing dates
    enum CountdownState: Codable {
        case idle
        case counting
        case nearEnd
        case end
    }
}

// MARK: View

// Show the countdown with the three buttons that set and run it
struct TimerWidgetEntryView: View {
    var entry: TimerProvider.Entry

    @Environment(\.widgetRenderingMode) var renderingMode
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        VStack(alignment: .leading) {
            Text("Timer")
                .font(.system(size: 17, weight: .bold))
                .foregroundStyle(WidgetTheme.header(for: colorScheme, accent: .green))

            Spacer()

            // Center the countdown itself while the title stays pinned to the leading edge
            contentView
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity, alignment: .center)

            Spacer()

            buttonRow
        }
        .foregroundColor(.white)
        .containerBackground(WidgetTheme.background(for: colorScheme, accent: .green), for: .widget)
    }

    @ViewBuilder
    private var contentView: some View {
        timerView
            .font(.system(size: 30))
            .lineLimit(1)
            .minimumScaleFactor(0.5)
            .foregroundStyle(textColor)

            // Give each stage its own identity so SwiftUI restarts the text instead of animating
            .id(entry.countdownState)
    }

    @ViewBuilder
    private var timerView: some View {
        switch entry.countdownState {
        case .idle:
            Text(TimerRules.format(entry.duration))
        case .counting, .nearEnd:
            Text(entry.displayDate, style: .timer)
        case .end:
            Text("End")
        }
    }

    // Fade the accent colors outside full color since the tint would flatten them
    private var textColor: Color {
        switch entry.countdownState {
        case .idle:
            .white
            .opacity(0.7)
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

    private var buttonRow: some View {
        HStack(spacing: 8) {
            adjustButton(minutes: -1, inactive: entry.duration <= TimerRules.minimumDuration)
            adjustButton(minutes: 1, inactive: entry.duration >= TimerRules.maximumDuration)

            // Stay on the reset once started since the length cannot be edited until it is pressed
            if entry.isIdle {
                Button(intent: TimerStartIntent()) {
                    symbol("play")
                }
            } else {
                Button(intent: TimerResetIntent()) {
                    symbol("arrow.circlepath")
                }
            }
        }
        .buttonStyle(.bordered)
        .tint(.black)

        // Snap to the new state rather than letting WidgetKit blur between entries
        .transaction { $0.animation = nil }
    }

    // Dim a step with nowhere left to go, and every step until a started countdown is reset
    private func adjustButton(minutes: Int, inactive: Bool) -> some View {
        let disabled = !entry.isIdle || inactive

        return Button(intent: TimerAdjustIntent(minutes: minutes)) {
            symbol(minutes < 0 ? "minus" : "plus")
        }
        .opacity(disabled ? 0.4 : 1)
        .disabled(disabled)
    }

    // Share the label alone since each button carries an intent of its own
    private func symbol(_ name: String) -> some View {
        Image(systemName: name)
            .font(.system(size: 12))

            // Fix the height too since a dash is far shorter than a triangle and would size its button down
            .frame(width: 12, height: 12)
    }
}

struct TimerWidget: Widget {
    let kind: String = timerKind

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: TimerProvider()) { entry in
            TimerWidgetEntryView(entry: entry)
                // Leave the controls to their own buttons and send the rest of the face to the Clock app
                .widgetURL(URL(string: "timerwidget://clock"))
        }
        .configurationDisplayName("Timer")
        .description("Set a countdown by the minute, then press play to start.")
        .supportedFamilies([.systemSmall])
    }
}

struct TimerWidget_Previews: PreviewProvider {
    static var previews: some View {
        Group {
            TimerWidgetEntryView(entry: .idle)
                .previewContext(WidgetPreviewContext(family: .systemSmall))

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
