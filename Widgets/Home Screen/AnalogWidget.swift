//
//  AnalogWidget.swift
//  CustomWidgets
//
//  Created by Sachin Agrawal on 7/16/25.
//

import WidgetKit
import SwiftUI
import AppIntents

// MARK: Configuration

// Name the three faces the user can pick between when editing the widget
enum ClockStyle: Int, AppEnum, CaseIterable {
    case numerals, ticks, squircle

    static var typeDisplayRepresentation = TypeDisplayRepresentation(name: "Clock Style")

    static var caseDisplayRepresentations: [ClockStyle: DisplayRepresentation] = [
        .numerals: "Clock I",
        .ticks: "Clock II",
        .squircle: "Clock III"
    ]
}

// Carry the chosen face since it is the only thing the user can set
struct AnalogConfigurationIntent: WidgetConfigurationIntent {
    static var title: LocalizedStringResource = "Clock Style"
    static var description = IntentDescription("Choose how the analog clock face is drawn.")

    @Parameter(title: "Style", default: .numerals)
    var style: ClockStyle
}

// MARK: Timeline

// Precompute an hour of minute entries so the hands move without a reload
struct AnalogProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> AnalogEntry {
        .placeholder
    }

    func snapshot(for configuration: AnalogConfigurationIntent, in context: Context) async -> AnalogEntry {
        AnalogEntry(date: .now, style: configuration.style)
    }

    func timeline(for configuration: AnalogConfigurationIntent, in context: Context) async -> Timeline<AnalogEntry> {
        // Emit one entry per minute for the next hour and reload at the end to keep ticking
        let now = Date()

        // Round down to the minute already running since bySetting would search forward into the next one
        let startOfMinute = Calendar.current.dateInterval(of: .minute, for: now)?.start ?? now
        let entries = (0..<60).map {
            AnalogEntry(date: startOfMinute.addingTimeInterval(Double($0) * 60), style: configuration.style)
        }
        return Timeline(entries: entries, policy: .atEnd)
    }

    // Offer the three face styles as swipeable pages in the widget gallery under the names the edit sheet uses
    func recommendations() -> [AppIntentRecommendation<AnalogConfigurationIntent>] {
        ClockStyle.allCases.map { style in
            let intent = AnalogConfigurationIntent()
            intent.style = style
            return AppIntentRecommendation(intent: intent,
                                           description: ClockStyle.caseDisplayRepresentations[style]?.title ?? "Clock")
        }
    }
}

// Carry the face style alongside the minute this entry draws
struct AnalogEntry: TimelineEntry {
    var date: Date = .now
    var style: ClockStyle = .numerals

    static var placeholder: Self { .init() }
}

// MARK: View

// Draw whichever face the configuration picked with hands over it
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

    // Draw both hands the same way since the gradient already hides the half below the pivot
    private func hand(width: CGFloat, length: CGFloat, angle: Double) -> some View {
        RoundedRectangle(cornerRadius: 4)
            .fill(handGradient(handColor))
            .frame(width: width, height: length)

            // Keep the hands solid in full color and lean on a shadow to lift them off the face instead
            .opacity(isFullColor ? 1 : 0.8)
            .rotationEffect(.degrees(angle), anchor: .center)
            .shadow(color: isFullColor ? .black.opacity(0.25) : .clear, radius: 1.5, y: 1)
    }

    // Fade the face in tinted mode so the hands drawn in the tint still read against it
    private var isFullColor: Bool { renderingMode == .fullColor }
    private var faceColor: Color { isFullColor ? .white : .white.opacity(0.35) }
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
            face

            switch entry.style {
            case .numerals:
                minuteTicks
                numerals(1..<13, size: 11, radius: 44)
            case .ticks:
                hourTicks
            case .squircle:
                squircleTicks
                numerals([12, 3, 6, 9], size: 14, radius: 34)
            }

            // Position both hands from the entry time
            hand(width: 6, length: 74, angle: hourAngle)
            hand(width: 4, length: 104, angle: minuteAngle)

            // Center knob
            Circle()
                .fill(isFullColor ? Color.orange : handColor)
                .frame(width: 10, height: 10)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .containerBackground(WidgetTheme.background(for: colorScheme, accent: .orange), for: .widget)
    }

    // Keep the tick geometry in step with the face it has to follow
    private static let faceHalf: Double = 65
    private static let faceCorner: Double = 20

    // Clock III trades the round dial for a rounded-square face
    private var face: some View {
        let size = Self.faceHalf * 2
        let shape = entry.style == .squircle
            ? AnyShape(RoundedRectangle(cornerRadius: Self.faceCorner, style: .continuous))
            : AnyShape(Circle())

        return shape
            .fill(faceColor)
            .frame(width: size, height: size)
    }

    // Clock I: sixty minute ticks around the rim with every fifth one bolder
    private var minuteTicks: some View {
        ForEach(0..<60, id: \.self) { tick in
            RoundedRectangle(cornerRadius: 0.5)
                .fill(handColor.opacity(tick % 5 == 0 ? 0.7 : 0.35))
                .frame(width: tick % 5 == 0 ? 2 : 1, height: 6)
                .offset(y: -58)
                .rotationEffect(.degrees(Double(tick) / 60 * 360))
        }
    }

    // Ring whichever hours the face calls for upright at the given distance from the center
    private func numerals(_ hours: some Sequence<Int>, size: CGFloat, radius: Double) -> some View {
        ForEach(Array(hours), id: \.self) { hour in
            let angle = Double(hour) / 12 * 360
            Text("\(hour)")
                .font(.system(size: size, weight: .semibold))
                .foregroundColor(handColor.opacity(0.9))
                .rotationEffect(.degrees(-angle))
                .offset(y: -radius)
                .rotationEffect(.degrees(angle))
        }
    }

    // Clock II: twelve equal hour ticks with no numerals
    private var hourTicks: some View {
        ForEach(0..<12, id: \.self) { tick in
            RoundedRectangle(cornerRadius: 1)
                .fill(handColor.opacity(0.6))
                .frame(width: 3, height: 16)
                .offset(y: -54)
                .rotationEffect(.degrees(Double(tick) / 12 * 360))
        }
    }

    // Walk the rounded-square face's own edge so every tick sits the same distance inside it
    private func squircleRadius(atDegrees degrees: Double, inset: Double) -> Double {
        let radians = degrees * .pi / 180
        let across = abs(sin(radians))
        let down = abs(cos(radians))
        let flat = Self.faceHalf - Self.faceCorner

        // Leave through a flat edge whenever the crossing point lands short of the corner arc
        let edge = min(across > 0 ? Self.faceHalf / across : .infinity,
                       down > 0 ? Self.faceHalf / down : .infinity)
        if edge * across <= flat || edge * down <= flat { return edge - inset }

        // Otherwise meet the corner arc centered on the inset square's own corner
        let reach = flat * (across + down)
        let arc = sqrt(reach * reach - (2 * flat * flat - Self.faceCorner * Self.faceCorner))
        return reach + arc - inset
    }

    // Clock III: sixty minute ticks traced along the squircle edge rather than a circle
    private var squircleTicks: some View {
        ForEach(0..<60, id: \.self) { tick in
            let angle = Double(tick) / 60 * 360
            let isHour = tick % 5 == 0

            // Run the hour marks twice as long inward so every tick still ends on the same edge
            let length: Double = isHour ? 12 : 6
            RoundedRectangle(cornerRadius: 0.5)
                .fill(handColor.opacity(isHour ? 0.7 : 0.35))
                .frame(width: isHour ? 2 : 1, height: length)
                .offset(y: -squircleRadius(atDegrees: angle, inset: 5 + length / 2))
                .rotationEffect(.degrees(angle))
        }
    }
}

// MARK: Widget

// Show an analog clock in one of three drawn faces
struct AnalogWidget: Widget {
    let kind: String = "AnalogWidget"

    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: kind, intent: AnalogConfigurationIntent.self, provider: AnalogProvider()) { entry in
            AnalogWidgetEntryView(entry: entry)
        }
        .configurationDisplayName("Clock 1")
        .description("Display one of three various analog clocks.")
        .supportedFamilies([.systemSmall])
    }
}

// MARK: Preview

struct AnalogWidget_Previews: PreviewProvider {
    static var previews: some View {
        Group {
            AnalogWidgetEntryView(entry: .init(style: .numerals))
            AnalogWidgetEntryView(entry: .init(style: .ticks))
            AnalogWidgetEntryView(entry: .init(style: .squircle))
        }
        .previewContext(WidgetPreviewContext(family: .systemSmall))
        .environment(\.colorScheme, .dark)
    }
}
