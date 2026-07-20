//
//  BirthdayWidget.swift
//  CustomWidgets
//
//  Created by Sachin Agrawal on 7/16/25.
//

import WidgetKit
import SwiftUI
import AppIntents

// MARK: Configuration

enum BirthMonth: Int, AppEnum {
    case january = 1, february, march, april, may, june, july, august, september, october, november, december

    static var typeDisplayRepresentation = TypeDisplayRepresentation(name: "Month")

    static var caseDisplayRepresentations: [BirthMonth: DisplayRepresentation] = [
        .january: "January", .february: "February", .march: "March", .april: "April",
        .may: "May", .june: "June", .july: "July", .august: "August",
        .september: "September", .october: "October", .november: "November", .december: "December"
    ]
}

// Provide scrollable option lists so the date is picked rather than typed
struct DayOptionsProvider: DynamicOptionsProvider {
    func results() async throws -> [Int] { Array(1...31) }
}

struct YearOptionsProvider: DynamicOptionsProvider {
    func results() async throws -> [Int] {
        let currentYear = Calendar.current.component(.year, from: Date())
        return Array((1900...currentYear).reversed())
    }
}

struct LifeExpectancyOptionsProvider: DynamicOptionsProvider {
    func results() async throws -> [Int] { Array(1...120) }
}

struct BirthdayConfigurationIntent: WidgetConfigurationIntent {
    static var title: LocalizedStringResource = "Birthday"
    static var description = IntentDescription("Track how far along someone is in their expected lifespan.")

    @Parameter(title: "Name", default: "Name")
    var name: String

    @Parameter(title: "Month", default: .january)
    var month: BirthMonth

    @Parameter(title: "Day", default: 1, optionsProvider: DayOptionsProvider())
    var day: Int

    @Parameter(title: "Year", default: 2000, optionsProvider: YearOptionsProvider())
    var year: Int

    // Fill the progress ring by how far through an expected lifespan this age is
    @Parameter(title: "Life Expectancy (years)", default: 80, optionsProvider: LifeExpectancyOptionsProvider())
    var lifeExpectancy: Int

    var resolvedBirthday: Date {
        var components = DateComponents()
        components.year = year
        components.month = month.rawValue
        components.day = day
        return Calendar.current.date(from: components) ?? Date()
    }
}

// MARK: Timeline

struct BirthdayProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> BirthdayEntry {
        BirthdayEntry(date: Date(), configuration: BirthdayConfigurationIntent())
    }

    func snapshot(for configuration: BirthdayConfigurationIntent, in context: Context) async -> BirthdayEntry {
        BirthdayEntry(date: Date(), configuration: configuration)
    }

    func timeline(for configuration: BirthdayConfigurationIntent, in context: Context) async -> Timeline<BirthdayEntry> {
        let currentDate = Date()
        let entry = BirthdayEntry(date: currentDate, configuration: configuration)

        // Refresh at the start of the next day so the day count stays current
        let nextMidnight = Calendar.current.nextDate(after: currentDate, matching: DateComponents(hour: 0, minute: 0), matchingPolicy: .nextTime) ?? currentDate.addingTimeInterval(3600)
        return Timeline(entries: [entry], policy: .after(nextMidnight))
    }
}

struct BirthdayEntry: TimelineEntry {
    let date: Date
    let configuration: BirthdayConfigurationIntent
}

// MARK: View

struct BirthdayWidgetEntryView: View {
    @Environment(\.colorScheme) private var colorScheme
    var entry: BirthdayProvider.Entry

    private var birthday: Date { entry.configuration.resolvedBirthday }

    private var daysLived: Int {
        Calendar.current.dateComponents([.day], from: birthday, to: entry.date).day ?? 0
    }

    // Compute age in fractional years from days lived
    private var ageInYears: Double {
        Double(daysLived) / 365.25
    }

    // Compute the fraction of an expected lifespan lived so far
    private var progress: Double {
        let span = max(1, Double(entry.configuration.lifeExpectancy))
        return max(0, min(1, ageInYears / span))
    }

    private var formattedBirthday: String {
        let formatter = DateFormatter()
        formatter.dateFormat = "MMM d yyyy"
        return formatter.string(from: birthday)
    }

    var body: some View {
        VStack(spacing: 0) {
            Spacer(minLength: 0)

            // Progress ring
            ZStack {
                Circle()
                    .stroke(Color.white.opacity(0.25), lineWidth: 9)

                Circle()
                    .trim(from: 0, to: progress)
                    .stroke(Color.white, style: StrokeStyle(lineWidth: 9, lineCap: .round))
                    .rotationEffect(.degrees(-90))
            }
            .frame(width: 46, height: 46)
            .padding(.bottom, 12)

            // Name
            Text("\(entry.configuration.name)'s Life")
                .font(.system(size: 18, weight: .bold))
                .foregroundColor(WidgetTheme.header(for: colorScheme, accent: .teal))
                .lineLimit(1)
                .minimumScaleFactor(0.7)

            // Birthday and days lived
            Text("\(formattedBirthday) · \(daysLived) days")
                .font(.system(size: 11, weight: .semibold))
                .foregroundColor(.white.opacity(0.7))
                .lineLimit(1)
                .minimumScaleFactor(0.75)
                .padding(.top, 3)

            // Big age number
            HStack(alignment: .center, spacing: 5) {
                Text(String(format: "%.2f", ageInYears))
                    .font(.system(size: 38, weight: .heavy))
                    .minimumScaleFactor(0.6)
                    .lineLimit(1)

                Text("years\nold")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundColor(.white.opacity(0.7))
                    .fixedSize()
            }
            .padding(.top, 4)

            Spacer(minLength: 0)
        }
        .foregroundColor(.white)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(.top, 8)
        .containerBackground(WidgetTheme.background(for: colorScheme, accent: .teal), for: .widget)
    }
}

// MARK: Widget

struct BirthdayWidget: Widget {
    let kind: String = "BirthdayWidget"

    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: kind, intent: BirthdayConfigurationIntent.self, provider: BirthdayProvider()) { entry in
            BirthdayWidgetEntryView(entry: entry)
        }
        .configurationDisplayName("Birthday")
        .description("Shows a user's life progress based on their birthday.")
        .supportedFamilies([.systemSmall])
    }
}

// MARK: Preview

extension BirthdayConfigurationIntent {
    fileprivate static var preview: BirthdayConfigurationIntent {
        let intent = BirthdayConfigurationIntent()
        intent.name = "Sachin"
        intent.month = .august
        intent.day = 8
        intent.year = 2007
        intent.lifeExpectancy = 80
        return intent
    }
}

struct BirthdayWidget_Previews: PreviewProvider {
    static var previews: some View {
        BirthdayWidgetEntryView(entry: BirthdayEntry(date: .now, configuration: .preview))
            .previewContext(WidgetPreviewContext(family: .systemSmall))
            .environment(\.colorScheme, .dark)
    }
}
