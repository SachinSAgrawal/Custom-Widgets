//
//  NotesWidget.swift
//  CustomWidgets
//
//  Created by Sachin Agrawal on 7/16/25.
//

import WidgetKit
import SwiftUI

// Reverse the Input widget's deep link so the app writes text that this widget displays

struct NotesProvider: TimelineProvider {
    func placeholder(in context: Context) -> NotesEntry {
        NotesEntry(date: .now, note: "Hello from the app!")
    }

    func getSnapshot(in context: Context, completion: @escaping (NotesEntry) -> Void) {
        completion(NotesEntry(date: .now, note: SharedStore.note))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<NotesEntry>) -> Void) {
        // Emit a single entry since the app reloads the widget whenever the note changes
        let entry = NotesEntry(date: .now, note: SharedStore.note)
        completion(Timeline(entries: [entry], policy: .never))
    }
}

struct NotesEntry: TimelineEntry {
    let date: Date
    let note: String
}

struct NotesWidgetEntryView: View {
    @Environment(\.colorScheme) private var colorScheme
    var entry: NotesProvider.Entry

    private var trimmedNote: String {
        entry.note.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var body: some View {
        VStack(spacing: 8) {
            Text("Notes:")
                .font(.system(size: 24))
                .foregroundColor(WidgetTheme.header(for: colorScheme, accent: .brown))

            if trimmedNote.isEmpty {
                Text("Write a note on inside the app and it will appear here. Tap to open the editor.")
                    .font(.system(size: 13))
                    .foregroundColor(.white.opacity(0.7))
                    .multilineTextAlignment(.center)
            } else {
                Text(trimmedNote)
                    .font(.system(size: 18))
                    .multilineTextAlignment(.center)
                    .minimumScaleFactor(0.6)
                    .lineLimit(5)
            }
        }
        .padding(4)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .foregroundColor(.white)
        .containerBackground(WidgetTheme.background(for: colorScheme, accent: .brown), for: .widget)
    }
}

struct NotesWidget: Widget {
    let kind: String = SharedStore.notesWidgetKind

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: NotesProvider()) { entry in
            NotesWidgetEntryView(entry: entry)
                // Open the app to the Notes page for editing
                .widgetURL(URL(string: "noteswidget://show"))
        }
        .configurationDisplayName("Notes")
        .description("Displays text you write in the app, updated live.")
        .supportedFamilies([.systemMedium])
    }
}

struct NotesWidget_Previews: PreviewProvider {
    static var previews: some View {
        Group {
            NotesWidgetEntryView(entry: NotesEntry(date: .now, note: "Pick up milk, eggs, and bread"))
                .previewContext(WidgetPreviewContext(family: .systemMedium))
            NotesWidgetEntryView(entry: NotesEntry(date: .now, note: ""))
                .previewContext(WidgetPreviewContext(family: .systemMedium))
        }
        .environment(\.colorScheme, .dark)
    }
}
