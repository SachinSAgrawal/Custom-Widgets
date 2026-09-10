//
//  LiveWidget.swift
//  CustomWidgets
//
//  Created by Sachin Agrawal on 8/19/26.
//

import WidgetKit
import SwiftUI

// MARK: Animation

// Bake the animation frames into color fonts so a ticking timer advances the picture for free
enum LiveAnimation {
    // Deal the frames across sixteen fonts so each timer only changes every two seconds
    static let frameCount = 16

    // Space neighboring timers one eighth of a second apart
    static let frameDuration = 1.0 / 8.0

    // Anchor every timer to the top of the minute so the frames and the mask stay in step
    static var referenceDate: Date {
        let now = Date().timeIntervalSinceReferenceDate
        return Date(timeIntervalSinceReferenceDate: (now / 60).rounded(.down) * 60) - 60
    }
}

// MARK: Widget

// Serve one entry and never reload since the fonts carry the animation
struct LiveProvider: TimelineProvider {
    func placeholder(in context: Context) -> LiveEntry {
        LiveEntry(date: Date())
    }

    func getSnapshot(in context: Context, completion: @escaping (LiveEntry) -> Void) {
        completion(LiveEntry(date: Date()))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<LiveEntry>) -> Void) {
        // Never reload since the fonts do all the work from here
        completion(Timeline(entries: [LiveEntry(date: Date())], policy: .never))
    }
}

// Carry only the date because the timers derive everything else
struct LiveEntry: TimelineEntry {
    let date: Date
}

// Stack the sixteen timers and uncover them one frame at a time
struct LiveWidgetEntryView: View {
    var entry: LiveProvider.Entry

    var body: some View {
        GeometryReader { geometry in
            let size = max(geometry.size.width, geometry.size.height)
            let referenceDate = LiveAnimation.referenceDate

            ZStack {
                // Leave the first frame unmasked so there is always something to cover up
                Text(referenceDate + 1, style: .timer)
                    .font(.custom("AnimFont0-Regular", size: size))
                    .centerLastCharacter(size: size)

                ForEach(1 ..< LiveAnimation.frameCount / 2, id: \.self) { index in
                    frame(index, referenceDate: referenceDate, size: size)
                }

                // Blink the mask so the back half clears in time for the front half to loop
                ZStack {
                    ForEach(LiveAnimation.frameCount / 2 ..< LiveAnimation.frameCount, id: \.self) { index in
                        frame(index, referenceDate: referenceDate, size: size)
                    }
                }
                .mask(
                    BlinkView(referenceDate: referenceDate, offset: 1)
                        .frame(width: size, height: size)
                )
            }
            .frame(width: geometry.size.width, height: geometry.size.height)
        }
        .containerBackground(.black, for: .widget)
    }

    // Reveal each frame one duration after the one before it
    private func frame(_ index: Int, referenceDate: Date, size: CGFloat) -> some View {
        Text(referenceDate + 1 + LiveAnimation.frameDuration * Double(index), style: .timer)
            .font(.custom("AnimFont\(index)-Regular", size: size))
            .centerLastCharacter(size: size)
            .mask(
                BlinkView(referenceDate: referenceDate,
                          offset: -LiveAnimation.frameDuration * Double(index))
                    .frame(width: size, height: size)
            )
    }
}

// Draw the shutter that uncovers each stacked frame on alternating seconds
private struct BlinkView: View {
    let referenceDate: Date
    let offset: TimeInterval

    var body: some View {
        GeometryReader { geometry in
            let size = max(geometry.size.width, geometry.size.height)

            Text(referenceDate - offset, style: .timer)
                .font(.custom("AnimBlink-Regular", size: size))
                .centerLastCharacter(size: size, isInGeometryReader: true)
        }
        .clipped()
    }
}

// Center the glyph a timer draws last since its width changes with the digit count
private extension Text {
    // Pin the last glyph in the middle since a timer is only as wide as the digits it needs
    func centerLastCharacter(size: CGFloat, isInGeometryReader: Bool = false) -> some View {
        self
            .frame(width: size * 9, height: size)
            .multilineTextAlignment(.trailing)
            .offset(x: -size * (isInGeometryReader ? 8 : 4))
    }
}

// Play a looping animation without any reloads
struct LiveWidget: Widget {
    let kind: String = "LiveWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: LiveProvider()) { entry in
            LiveWidgetEntryView(entry: entry)
        }
        .contentMarginsDisabled()
        .containerBackgroundRemovable(false)
        .configurationDisplayName("Live")
        .description("Plays a looping rickroll animation, which shouldn't be possible.")
        .supportedFamilies([.systemLarge])
    }
}

struct LiveWidget_Previews: PreviewProvider {
    static var previews: some View {
        Group {
            LiveWidgetEntryView(entry: LiveEntry(date: .now))
                .previewContext(WidgetPreviewContext(family: .systemLarge))
        }
        .environment(\.colorScheme, .dark)
    }
}
