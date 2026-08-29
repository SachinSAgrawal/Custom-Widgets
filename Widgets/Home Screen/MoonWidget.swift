//
//  MoonWidget.swift
//  CustomWidgets
//
//  Created by Sachin Agrawal on 8/18/26.
//

import WidgetKit
import SwiftUI

// MARK: Model

// Compute the phase from the lunation length alone so nothing has to be fetched
enum MoonPhase {
    // Average length of one lunation in days
    private static let synodicMonth = 29.530588853

    // Anchor on the new moon of January 7th 1970 so the age is a single subtraction
    private static let referenceNewMoon = Date(timeIntervalSince1970: 592500)

    // Days elapsed since the most recent new moon
    static func age(on date: Date) -> Double {
        let elapsed = date.timeIntervalSince(referenceNewMoon) / 86400
        let age = elapsed.truncatingRemainder(dividingBy: synodicMonth)
        return age < 0 ? age + synodicMonth : age
    }

    // Compute the lit fraction of the disc which follows a cosine across the cycle
    static func illumination(on date: Date) -> Double {
        (1 - cos(2 * .pi * age(on: date) / synodicMonth)) / 2
    }

    // Name the eight phases in cycle order alongside the symbol that draws each one
    private static let phases: [(name: String, symbol: String)] = [
        ("New Moon", "moonphase.new.moon"),
        ("Waxing Crescent", "moonphase.waxing.crescent"),
        ("First Quarter", "moonphase.first.quarter"),
        ("Waxing Gibbous", "moonphase.waxing.gibbous"),
        ("Full Moon", "moonphase.full.moon"),
        ("Waning Gibbous", "moonphase.waning.gibbous"),
        ("Last Quarter", "moonphase.last.quarter"),
        ("Waning Crescent", "moonphase.waning.crescent")
    ]

    // Round the cycle position to the nearest eighth so the exact phases get their own narrow window
    static func phase(on date: Date) -> (name: String, symbol: String) {
        phases[Int((age(on: date) / synodicMonth * 8).rounded()) % 8]
    }
}

// MARK: Timeline

// Precompute a full day of entries so the widget never needs an early reload
struct MoonProvider: TimelineProvider {
    func placeholder(in context: Context) -> MoonEntry {
        MoonEntry(date: Date())
    }

    func getSnapshot(in context: Context, completion: @escaping (MoonEntry) -> Void) {
        completion(MoonEntry(date: Date()))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<MoonEntry>) -> Void) {
        // Refresh hourly since the illumination only moves a few percent a day
        let currentDate = Date()
        let entries = (0..<24).map { MoonEntry(date: currentDate.addingTimeInterval(Double($0) * 3600)) }
        completion(Timeline(entries: entries, policy: .atEnd))
    }
}

// Derive everything from the date so only the date has to be stored
struct MoonEntry: TimelineEntry {
    let date: Date

    var illumination: Int { Int((MoonPhase.illumination(on: date) * 100).rounded()) }
    var name: String { MoonPhase.phase(on: date).name }
    var symbol: String { MoonPhase.phase(on: date).symbol }
}

// MARK: View

// Use a night sky periwinkle since none of the stock colors read as moonlight
private let moonAccent = Color(red: 0.45, green: 0.48, blue: 0.75)

// Show the phase symbol with its name and percent lit
struct MoonWidgetEntryView: View {
    @Environment(\.colorScheme) private var colorScheme
    var entry: MoonProvider.Entry

    var body: some View {
        VStack(spacing: 4) {
            Text("Moon")
                .font(.system(size: 17, weight: .bold))
                .foregroundColor(WidgetTheme.header(for: colorScheme, accent: moonAccent))
                .frame(maxWidth: .infinity, alignment: .leading)

            Spacer(minLength: 0)

            Image(systemName: entry.symbol)
                .font(.system(size: 46))

            Text("\(entry.illumination)% Lit")
                .font(.system(size: 18, weight: .semibold))
                .padding(.top, 4)

            Text(entry.name)
                .font(.system(size: 11))
                .foregroundColor(.white.opacity(0.75))

            Spacer(minLength: 0)
        }
        .foregroundColor(.white)
        .containerBackground(WidgetTheme.background(for: colorScheme, accent: moonAccent), for: .widget)
    }
}

// Show tonight's moon phase without any network access
struct MoonWidget: Widget {
    let kind: String = "MoonWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: MoonProvider()) { entry in
            MoonWidgetEntryView(entry: entry)
        }
        .configurationDisplayName("Moon")
        .description("Shows the current moon phase and how much is lit.")
        .supportedFamilies([.systemSmall])
    }
}

struct MoonWidget_Previews: PreviewProvider {
    static var previews: some View {
        Group {
            MoonWidgetEntryView(entry: MoonEntry(date: .now))
                .previewContext(WidgetPreviewContext(family: .systemSmall))
        }
        .environment(\.colorScheme, .dark)
    }
}
