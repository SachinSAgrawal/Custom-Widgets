//
//  CountWidget.swift
//  WidgetsExtension
//
//  Created by Sachin Agrawal on 7/6/24.
//

import SwiftUI
import WidgetKit
import AppIntents

// Read the counter out of defaults each time an intent asks for a reload
struct CountProvider: TimelineProvider {
    func placeholder(in context: Context) -> CountEntry {
        .placeholder
    }

    func getSnapshot(in context: Context, completion: @escaping (CountEntry) -> Void) {
        completion(.placeholder)
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<CountEntry>) -> Void) {
        let id = EventCounter.placeholder.id
        let entry = CountEntry(counter: .init(id: id, value: EventCounter.storedValue(id: id)))

        // Never expire since the buttons are what trigger the next reload
        completion(.init(entries: [entry], policy: .never))
    }
}

struct CountEntry: TimelineEntry {
    var date: Date = .now
    var counter: EventCounter

    static var placeholder: Self {
        .init(counter: .placeholder)
    }
}

// Show the running count with the two buttons that drive it
struct CountWidgetEntryView: View {
    @Environment(\.colorScheme) private var colorScheme
    let entry: CountEntry

    var body: some View {
        VStack {
            CountWidgetHeaderView(title: "Interactive")
                .foregroundColor(WidgetTheme.header(for: colorScheme, accent: .red))

            Spacer()
            
            HStack {
                Text("Counter: \(entry.counter.value)")
                    .font(.subheadline)
                
                Spacer()
            }
            
            Spacer()
            
            HStack {
                Button(intent: CountWidgetIncreaseIntent(counter: entry.counter)) {
                    Image(systemName: "plus")
                        .font(.system(size: 12))
                        .frame(width: 12)
                        .padding(1)
                }
                
                Button(intent: CountWidgetResetIntent(counter: entry.counter)) {
                    Image(systemName: "arrow.circlepath")
                        .font(.system(size: 12))
                        .frame(width: 12)
                }
            }
            .buttonStyle(.bordered)
            .tint(.black)
        }
        .containerBackground(WidgetTheme.background(for: colorScheme, accent: .red), for: .widget)
        .foregroundColor(.white)
    }
}

struct CountWidget: Widget {
    private let kind: String = "CountWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: CountProvider()) {
            CountWidgetEntryView(entry: $0)
        }
        .configurationDisplayName("Count")
        .description("Interact with buttons to increment or reset a counter.")
        .supportedFamilies([.systemSmall])
    }
}

struct CountWidgetPreviews: PreviewProvider {
    static var previews: some View {
        Group {
            CountWidgetEntryView(entry: .placeholder)
                .previewContext(WidgetPreviewContext(family: .systemSmall))
        }
        .environment(\.colorScheme, .dark)
    }
}

// Model one counter so the widget and its intents agree on the identity
struct EventCounter: Identifiable {
    var id: Int
    var value: Int

    static var placeholder: Self {
        .init(id: 1, value: 1)
    }

    // Keep the read and the write together since every caller reaches for the same key
    static func storedValue(id: Int) -> Int {
        SharedStore.defaults.integer(forKey: CounterDefaultKey.eventCounter(id: id))
    }

    static func store(_ value: Int, id: Int) {
        SharedStore.defaults.set(value, forKey: CounterDefaultKey.eventCounter(id: id))
    }
}

// Pin the title to the leading edge above the counter
struct CountWidgetHeaderView: View {
    var title: LocalizedStringResource

    var body: some View {
        HStack {
            Text(title)
                .font(.system(size: 17, weight: .bold))
                .fixedSize()
            Spacer(minLength: 0)
        }
    }
}

// Bump the stored count and let WidgetKit redraw from it
struct CountWidgetIncreaseIntent: AppIntent {
    static var title: LocalizedStringResource = "Increase Event Counter"

    @Parameter(title: "Event Counter")
    var counter: EventCounterEntity

    init(counter: EventCounter) {
        self.counter = .init(from: counter)
    }

    init() {}

    func perform() async throws -> some IntentResult {
        EventCounter.store(counter.value + 1, id: counter.id)
        SharedStore.recordTap()
        return .result()
    }
}

// Clear the stored count back to zero
struct CountWidgetResetIntent: AppIntent {
    static var title: LocalizedStringResource = "Reset Event Counter"

    @Parameter(title: "Event Counter")
    var counter: EventCounterEntity

    init(counter: EventCounter) {
        self.counter = .init(from: counter)
    }

    init() {}

    func perform() async throws -> some IntentResult {
        EventCounter.store(0, id: counter.id)
        SharedStore.countLastReset = Date()
        SharedStore.recordTap()
        return .result()
    }
}

// Expose the counter to App Intents so a button can carry it as a parameter
struct EventCounterEntity: AppEntity, Identifiable, Hashable {
    var id: EventCounter.ID
    var value: Int

    var displayRepresentation: DisplayRepresentation {
        .init(title: "\(value)")
    }

    static var typeDisplayRepresentation = TypeDisplayRepresentation(name: "Event Counter")
    static var defaultQuery = EventCounterEntityQuery()
}

// Convert in an extension so the memberwise initializer stays synthesized
extension EventCounterEntity {
    init(from counter: EventCounter) {
        self.init(id: counter.id, value: counter.value)
    }
}

// Resolve an entity back to its stored value when the system rehydrates an intent
struct EventCounterEntityQuery: EntityQuery, Sendable {
    func entities(for identifiers: [EventCounterEntity.ID]) async throws -> [EventCounterEntity] {
        identifiers.map { .init(id: $0, value: EventCounter.storedValue(id: $0)) }
    }

    func suggestedEntities() async throws -> [EventCounterEntity] {
        [.init(from: .placeholder)]
    }
}

// Build the key from the counter id so several counters could coexist
enum CounterDefaultKey {
    static func eventCounter(id: Int) -> String {
        "eventCounter-\(id)"
    }
}
