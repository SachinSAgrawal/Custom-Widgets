//
//  BadgesWidget.swift
//  CustomWidgets
//
//  Created by Sachin Agrawal on 8/18/26.
//

import WidgetKit
import SwiftUI

// MARK: Model

// Snapshot the three counters the badges are judged against
struct AchievementStats: Codable {
    let daysActive: Int
    let widgetsAdded: Int
    let taps: Int

    static var current: AchievementStats {
        AchievementStats(daysActive: SharedStore.usageActiveDays, widgetsAdded: SharedStore.usageWidgetsAdded, taps: SharedStore.usageTaps)
    }

    static var placeholder: AchievementStats {
        AchievementStats(daysActive: 9, widgetsAdded: 6, taps: 74)
    }
}

// Describe one badge and the counter it watches
struct Achievement: Hashable {
    let name: String
    let symbol: String

    // Point straight at the counter a badge reads so one comparison covers all of them
    let metric: KeyPath<AchievementStats, Int>
    let requirement: Int

    func isUnlocked(by stats: AchievementStats) -> Bool {
        stats[keyPath: metric] >= requirement
    }
}

// Order the case by how long each badge takes to earn
private let achievements: [Achievement] = [
    Achievement(name: "Installed", symbol: "square.grid.2x2.fill", metric: \.widgetsAdded, requirement: 1),
    Achievement(name: "First Tap", symbol: "hand.tap.fill", metric: \.taps, requirement: 1),
    Achievement(name: "Collector", symbol: "square.stack.3d.up.fill", metric: \.widgetsAdded, requirement: 5),
    Achievement(name: "Tapper", symbol: "hand.point.up.left.fill", metric: \.taps, requirement: 50),
    Achievement(name: "Regular", symbol: "calendar", metric: \.daysActive, requirement: 7),
    Achievement(name: "Curator", symbol: "square.grid.3x3.fill", metric: \.widgetsAdded, requirement: 10),
    Achievement(name: "Marathon", symbol: "bolt.fill", metric: \.taps, requirement: 500),
    Achievement(name: "Devoted", symbol: "star.fill", metric: \.daysActive, requirement: 30)
]

// MARK: Timeline

// Record a day of use on every render then rebuild the badges
struct BadgesProvider: TimelineProvider {
    func placeholder(in context: Context) -> BadgesEntry {
        BadgesEntry(date: .now, stats: .placeholder)
    }

    func getSnapshot(in context: Context, completion: @escaping (BadgesEntry) -> Void) {
        completion(BadgesEntry(date: .now, stats: .current))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<BadgesEntry>) -> Void) {
        // Every render counts as a day the widgets were on screen
        SharedStore.recordActiveDay()

        SharedStore.refreshInstalledWidgetCount {
            // Refresh hourly so a day rollover shows up without waiting for a tap
            let entry = BadgesEntry(date: .now, stats: .current)
            let nextUpdate = Date().addingTimeInterval(3600)
            completion(Timeline(entries: [entry], policy: .after(nextUpdate)))
        }
    }
}

// Carry the counters so each badge can decide for itself
struct BadgesEntry: TimelineEntry {
    let date: Date
    let stats: AchievementStats
}

// MARK: View

// Use a trophy gold since none of the stock colors are left and it suits a badge case
private let badgesAccent = Color(red: 0.85, green: 0.65, blue: 0.13)

// Stack one counter over its label for the row along the top
private struct AchievementStat: View {
    let value: Int
    let label: String

    var body: some View {
        VStack(spacing: 1) {
            Text("\(value)")
                .font(.system(size: 27, weight: .semibold))
                .lineLimit(1)
                .minimumScaleFactor(0.5)
            Text(label)
                .font(.system(size: 11))
                .foregroundColor(.white.opacity(0.75))
        }
        .frame(maxWidth: .infinity)
    }
}

// Draw one badge and dim it until its requirement is met
private struct AchievementBadge: View {
    @Environment(\.widgetRenderingMode) private var renderingMode
    let achievement: Achievement
    let unlocked: Bool

    // Fade the disc in accented modes since a white disc has nothing left to sit against
    private var discOpacity: Double {
        if renderingMode == .fullColor { return unlocked ? 0.95 : 0.15 }
        return unlocked ? 0.28 : 0.08
    }

    // Let the glyph carry the brightness once the disc behind it has faded
    private var glyphColor: Color {
        if renderingMode == .fullColor { return unlocked ? badgesAccent : .white.opacity(0.4) }
        return unlocked ? .white : .white.opacity(0.35)
    }

    var body: some View {
        VStack(spacing: 3) {
            Circle()
                .fill(Color.white.opacity(discOpacity))
                .frame(width: 26, height: 26)
                .overlay {
                    Image(systemName: achievement.symbol)
                        .font(.system(size: 12))
                        .foregroundColor(glyphColor)
                }

            Text(achievement.name)
                .font(.system(size: 7))
                .foregroundColor(.white.opacity(unlocked ? 0.9 : 0.45))
                .lineLimit(1)
                .minimumScaleFactor(0.6)
        }
        .frame(maxWidth: .infinity)
    }
}

// Put the three counters above the grid of eight badges
struct BadgesWidgetEntryView: View {
    @Environment(\.colorScheme) private var colorScheme
    var entry: BadgesProvider.Entry

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Achievements")
                .font(.system(size: 20, weight: .bold))
                .foregroundColor(WidgetTheme.header(for: colorScheme, accent: badgesAccent))

            HStack(spacing: 0) {
                AchievementStat(value: entry.stats.daysActive, label: "Days Active")
                AchievementStat(value: entry.stats.widgetsAdded, label: "Widgets Added")
                AchievementStat(value: entry.stats.taps, label: "Total Taps")
            }

            HStack(spacing: 4) {
                ForEach(achievements, id: \.self) { achievement in
                    AchievementBadge(achievement: achievement, unlocked: achievement.isUnlocked(by: entry.stats))
                }
            }

            // Separate the case from the stats above it
            .padding(.top, 8)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .foregroundColor(.white)
        .containerBackground(WidgetTheme.background(for: colorScheme, accent: badgesAccent), for: .widget)
    }
}

// Track how much the widgets themselves get used
struct BadgesWidget: Widget {
    let kind: String = SharedStore.badgesWidgetKind

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: BadgesProvider()) { entry in
            BadgesWidgetEntryView(entry: entry)
        }
        .configurationDisplayName("Achievements")
        .description("Track your use of these widgets and unlock badges for it.")
        .supportedFamilies([.systemMedium])
    }
}

struct BadgesWidget_Previews: PreviewProvider {
    static var previews: some View {
        Group {
            BadgesWidgetEntryView(entry: BadgesEntry(date: .now, stats: .placeholder))
                .previewContext(WidgetPreviewContext(family: .systemMedium))
        }
        .environment(\.colorScheme, .dark)
    }
}
