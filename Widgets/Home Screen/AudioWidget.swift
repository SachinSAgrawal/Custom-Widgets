//
//  AudioWidget.swift
//  CustomWidgets
//
//  Created by Sachin Agrawal on 7/6/24.
//

import WidgetKit
import SwiftUI
import AVFoundation
import AppIntents

// MARK: Player

// Name the bundled audio file so the player can look it up by case
enum Sound: String {
    case song

    // Stay optional so a missing file leaves the buttons inert rather than trapping the extension
    var url: URL? {
        Bundle.main.url(forResource: rawValue, withExtension: "mp3")
    }
}

// Hold one player for the whole extension since each intent runs in a fresh call
final class AudioPlayer {
    static let shared = AudioPlayer()

    private var player: AVAudioPlayer?

    private init() {}

    // Claim the session on the tap itself since only an AudioPlaybackIntent may do so
    private func prepareSession() {
        let session = AVAudioSession.sharedInstance()

        // Take it exclusively first so the song interrupts whatever else is playing
        do {
            try session.setCategory(.playback, mode: .default)
            try session.setActive(true)
            SharedStore.audioLastSessionError = nil
            return
        } catch {
            SharedStore.audioLastSessionError = String(describing: error)
        }

        // Fall back to mixing which the system refuses far less often
        do {
            try session.setCategory(.playback, mode: .default, options: [.mixWithOthers])
            try session.setActive(true)
            SharedStore.audioLastSessionError = nil
        } catch {
            SharedStore.audioLastSessionError = String(describing: error)
        }
    }

    // Build the player on first play and reuse it so pause can resume where it stopped
    func play(sound: Sound) {
        SharedStore.recordAudioAttempt("Play")

        // Start the song even when the session was refused since the player may still be allowed to run
        prepareSession()
        player = player ?? createPlayer(for: sound)

        guard let player else { return }
        let started = player.play()
        SharedStore.audioLastStarted = started
        SharedStore.audioLastPlayerError = started ? nil : "AVAudioPlayer refused to start"
    }

    func pause() {
        SharedStore.recordAudioAttempt("Pause")
        player?.pause()
        SharedStore.audioLastStarted = false
    }

    // Drop the player so the next play starts the song over from the beginning
    func stop() {
        SharedStore.recordAudioAttempt("Stop")
        player?.stop()
        player = nil
        SharedStore.audioLastStarted = false
    }

    // Return nil rather than throwing since a missing file should just leave the buttons inert
    private func createPlayer(for sound: Sound) -> AVAudioPlayer? {
        guard let url = sound.url else {
            SharedStore.audioLastPlayerError = "\(sound.rawValue).mp3 is missing from the widget bundle"
            return nil
        }

        do {
            return try AVAudioPlayer(contentsOf: url)
        } catch {
            SharedStore.audioLastPlayerError = String(describing: error)
            return nil
        }
    }
}

// MARK: Intents

// Conform all three to AudioPlaybackIntent and keep them in the widget target alone or taps stop arriving

// Start playback from a widget button and let the system keep the audio alive
struct AudioWidgetPlayIntent: AudioPlaybackIntent {
    static var title: LocalizedStringResource = "Play Music"

    // Name the song inline since a plain stored property is not something App Intents can carry across a tap
    func perform() async throws -> some IntentResult {
        AudioPlayer.shared.play(sound: .song)
        SharedStore.recordTap()
        return .result()
    }
}

// Hold the song in place so the next play resumes rather than restarts
struct AudioWidgetPauseIntent: AudioPlaybackIntent {
    static var title: LocalizedStringResource = "Pause Music"

    func perform() async throws -> some IntentResult {
        AudioPlayer.shared.pause()
        SharedStore.recordTap()
        return .result()
    }
}

// End playback and rewind the song
struct AudioWidgetStopIntent: AudioPlaybackIntent {
    static var title: LocalizedStringResource = "Stop Music"

    func perform() async throws -> some IntentResult {
        AudioPlayer.shared.stop()
        SharedStore.recordTap()
        return .result()
    }
}

// MARK: Timeline

// Serve a single entry since the buttons drive the audio rather than the timeline
struct AudioProvider: TimelineProvider {
    func placeholder(in context: Context) -> AudioEntry {
        AudioEntry()
    }

    func getSnapshot(in context: Context, completion: @escaping (AudioEntry) -> Void) {
        completion(AudioEntry())
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<AudioEntry>) -> Void) {
        completion(Timeline(entries: [AudioEntry()], policy: .never))
    }
}

// Carry nothing but the date since the widget draws the same face however the song is doing
struct AudioEntry: TimelineEntry {
    var date: Date = .now
}

// MARK: View

// Stack the title over the artwork and the transport buttons
struct AudioWidgetEntryView: View {
    @Environment(\.colorScheme) private var colorScheme
    var entry: AudioEntry

    var body: some View {
        VStack(alignment: .leading) {
            Text("Audio Player")
                .font(.system(size: 17, weight: .bold))
                .foregroundColor(WidgetTheme.header(for: colorScheme, accent: .pink))

            Spacer()

            AudioTrackView()

            Spacer()

            AudioButtonsView()
        }
        .containerBackground(WidgetTheme.background(for: colorScheme, accent: .pink), for: .widget)
        .foregroundColor(.white)
    }
}

// Show the album art beside the track and artist
struct AudioTrackView: View {
    var body: some View {
        HStack {
            // Desaturating only takes effect in the accented modes so full color needs no branch of its own
            Image("albumcover")
                .resizable()
                .widgetAccentedRenderingMode(.desaturated)
                .frame(width: 40, height: 40)
                .padding(.leading, 2)
                .cornerRadius(2)

            VStack(alignment: .leading, spacing: 2) {
                Text("Never Gonna Give You Up")
                    .font(.system(size: 12))
                Text("Rick Astley")
                    .font(.system(size: 10))
            }
        }
    }
}

// Group the three transport buttons that each fire their own intent
struct AudioButtonsView: View {
    var body: some View {
        HStack(spacing: 8) {
            Button(intent: AudioWidgetPlayIntent()) {
                symbol("play")
            }

            Button(intent: AudioWidgetPauseIntent()) {
                symbol("pause")
            }

            Button(intent: AudioWidgetStopIntent()) {
                symbol("stop")
            }
        }
        .buttonStyle(.bordered)
        .tint(.black)
    }

    // Share the label alone since each button carries an intent of its own
    private func symbol(_ name: String) -> some View {
        Image(systemName: name)
            .font(.system(size: 12))
            .frame(width: 12)
    }
}

// MARK: Widget

// Play and pause a bundled song straight from the home screen
struct AudioWidget: Widget {
    let kind: String = "AudioWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: AudioProvider()) { entry in
            AudioWidgetEntryView(entry: entry)
        }
        .configurationDisplayName("Audio")
        .description("Play and pause music directly in the background.")
        .supportedFamilies([.systemSmall])
    }
}

// MARK: Preview

struct AudioWidget_Previews: PreviewProvider {
    static var previews: some View {
        Group {
            AudioWidgetEntryView(entry: AudioEntry())
                .previewContext(WidgetPreviewContext(family: .systemSmall))
        }
        .environment(\.colorScheme, .dark)
    }
}
