//
//  InputWidget.swift
//  CustomWidgets
//
//  Created by Sachin Agrawal on 6/24/24.
//

import WidgetKit
import SwiftUI
import AppIntents

// Back the Input widget's edit sheet with a single text parameter
struct InputConfigurationIntent: WidgetConfigurationIntent {
    static var title: LocalizedStringResource = "Input"
    static var description = IntentDescription("Input text that can be displayed in the widget.")

    // Hold the text the user types when editing the widget
    @Parameter(title: "Input", default: "Default")
    var input: String
}

// Read the text off the configuration intent rather than out of storage
struct InputProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> InputEntry {
        InputEntry(date: Date(), configuration: InputConfigurationIntent())
    }

    func snapshot(for configuration: InputConfigurationIntent, in context: Context) async -> InputEntry {
        InputEntry(date: Date(), configuration: configuration)
    }
    
    func timeline(for configuration: InputConfigurationIntent, in context: Context) async -> Timeline<InputEntry> {
        let currentDate = Date()

        // Pad out five hourly entries so the widget stays alive between edits
        let entries = (0 ..< 5).map {
            InputEntry(date: currentDate.addingTimeInterval(Double($0) * 3600), configuration: configuration)
        }

        return Timeline(entries: entries, policy: .atEnd)
    }
}

struct InputEntry: TimelineEntry {
    let date: Date
    let configuration: InputConfigurationIntent
}

// Show the configured text with how to edit it and how to deep link it
struct InputWidgetEntryView: View {
    @Environment(\.colorScheme) private var colorScheme
    var entry: InputProvider.Entry

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Input")
                .font(.system(size: 20, weight: .bold))
                .foregroundColor(WidgetTheme.header(for: colorScheme, accent: .purple))

            Text(entry.configuration.input)
                .font(.system(size: 16))
                .multilineTextAlignment(.center)
                .minimumScaleFactor(0.6)
                .lineLimit(5)
                .frame(maxWidth: .infinity, maxHeight: .infinity)

            Text("Hold to edit the text, or tap to deep link it.")
                .font(.system(size: 12))
                .foregroundColor(.white.opacity(0.7))
        }
        .padding(4)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .containerBackground(WidgetTheme.background(for: colorScheme, accent: .purple), for: .widget)
        .foregroundColor(.white)
    }
}

// Send the configured text to the app through a percent encoded deep link
struct InputWidget: Widget {
    let kind: String = "InputWidget"

    // Let URLComponents do the escaping since urlQueryAllowed leaves an ampersand to split the query in two
    private static func deepLink(for text: String) -> URL? {
        var components = URLComponents()
        components.scheme = "inputwidget"
        components.host = "show"
        components.queryItems = [URLQueryItem(name: "text", value: text)]
        return components.url
    }

    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: kind, intent: InputConfigurationIntent.self, provider: InputProvider()) { entry in
            InputWidgetEntryView(entry: entry)
                .widgetURL(Self.deepLink(for: entry.configuration.input))
        }
        .configurationDisplayName("Input")
        .description("Displays inputted text that can be deep linked.")
        .supportedFamilies([.systemMedium])
    }
}

// Give previews a filled in intent since the real one arrives from the system
extension InputConfigurationIntent {
    fileprivate static var def: InputConfigurationIntent {
        let intent = InputConfigurationIntent()
        intent.input = "Default"
        return intent
    }
}

 
struct InputWidget_Previews: PreviewProvider {
    static var previews: some View {
        Group {
            InputWidgetEntryView(entry: InputEntry(date: .now, configuration: .def))
                .previewContext(WidgetPreviewContext(family: .systemMedium))
        }
        .environment(\.colorScheme, .dark)
    }
}
