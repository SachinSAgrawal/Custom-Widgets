//
//  ImageWidget.swift
//  CustomWidgets
//
//  Created by Sachin Agrawal on 6/24/24.
//

import WidgetKit
import SwiftUI

// Serve one static entry since the picture never changes
struct ImageProvider: TimelineProvider {
    func placeholder(in context: Context) -> ImageEntry {
        ImageEntry(date: Date())
    }

    func getSnapshot(in context: Context, completion: @escaping (ImageEntry) -> Void) {
        completion(ImageEntry(date: Date()))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<ImageEntry>) -> Void) {
        completion(Timeline(entries: [ImageEntry(date: Date())], policy: .atEnd))
    }
}

struct ImageEntry: TimelineEntry {
    let date: Date
}

// Fill the whole widget with the artwork and round it to match the container
struct ImageWidgetEntryView: View {
    var entry: ImageProvider.Entry

    var body: some View {
        VStack {
            Image("minecraft")
                .resizable()
                .aspectRatio(contentMode: .fill)
                .cornerRadius(10)
        }
        .containerBackground(.black, for: .widget)
    }
}

// Show a single full bleed image at the largest size WidgetKit offers
struct ImageWidget: Widget {
    let kind: String = "ImageWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: ImageProvider()) { entry in
            ImageWidgetEntryView(entry: entry)
        }
        .contentMarginsDisabled()
        .containerBackgroundRemovable(false)
        .configurationDisplayName("Image")
        .description("Displays an extra large image of Minecraft.")

        // Ask for the portrait family since it fills a whole home screen page
        .supportedFamilies([.systemExtraLargePortrait])
    }
}

struct ImageWidget_Previews: PreviewProvider {
    static var previews: some View {
        Group {
            ImageWidgetEntryView(entry: ImageEntry(date: .now))
                .previewContext(WidgetPreviewContext(family: .systemExtraLarge))
        }
        .environment(\.colorScheme, .dark)
    }
}
