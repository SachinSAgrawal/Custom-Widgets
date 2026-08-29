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

// Show the note or a prompt when nothing has been written yet
struct NotesWidgetEntryView: View {
    @Environment(\.colorScheme) private var colorScheme
    var entry: NotesProvider.Entry

    // Treat a whitespace only note as empty
    private var trimmedNote: String {
        entry.note.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Notes")
                .font(.system(size: 20, weight: .bold))
                .foregroundColor(WidgetTheme.header(for: colorScheme, accent: .brown))

            Text(trimmedNote.isEmpty ? "Blank" : trimmedNote)
                .font(.system(size: 16))
                .multilineTextAlignment(.center)
                .minimumScaleFactor(0.6)
                .lineLimit(5)
                .foregroundColor(trimmedNote.isEmpty ? .white.opacity(0.7) : .white)
                .frame(maxWidth: .infinity, maxHeight: .infinity)

            Text("Tap to open the editor and write a note in the app.")
                .font(.system(size: 12))
                .foregroundColor(.white.opacity(0.7))
        }
        .padding(4)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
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
