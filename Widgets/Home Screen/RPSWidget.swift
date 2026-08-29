//
//  RPSWidget.swift
//  CustomWidgets
//
//  Created by Sachin Agrawal on 8/18/26.
//

import WidgetKit
import SwiftUI
import AppIntents

// MARK: Model

// Leave both throws nil before the first round so the view can prompt instead of score
struct RPSState: Codable {
    var player: String?
    var opponent: String?
}

// Hold the rules and the emoji so the intent and the view agree on a round
enum RPS {
    static let choices = ["rock", "paper", "scissors"]

    // Map each throw to the one it beats so scoring is a single lookup
    private static let beats = ["rock": "scissors", "paper": "rock", "scissors": "paper"]

    private static let emojis = ["rock": "✊", "paper": "✋", "scissors": "✌️"]

    // Stand a question mark in for a slot that has not been thrown yet
    static func emoji(for choice: String?) -> String {
        choice.flatMap { emojis[$0] } ?? "❔"
    }

    static func outcome(player: String, opponent: String) -> String {
        if player == opponent { return "Draw" }
        return beats[player] == opponent ? "You Win" : "You Lose"
    }

    // Let the opponent pick at random since anything smarter would just be a tell
    static func play(_ choice: String) -> RPSState {
        RPSState(player: choice, opponent: choices.randomElement() ?? "rock")
    }
}

// Share the kind under its original spelling so the intent can reload without orphaning it
private let rpsKind = "RockPaperScissorsWidget"

// MARK: Storage

// Persist the last round in the App Group so the result survives a reload
enum RPSStore {
    private static let key = "rockPaperScissorsState"

    static var state: RPSState {
        get { SharedStore.defaults.codable(forKey: key) ?? RPSState() }
        set { SharedStore.defaults.setCodable(newValue, forKey: key) }
    }
}

// Play one round from a widget button and reload to show the result
struct RPSPlayIntent: AppIntent {
    static var title: LocalizedStringResource = "Throw Rock Paper Scissors"

    @Parameter(title: "Choice", default: "")
    var choice: String

    init(choice: String) {
        self.choice = choice
    }

    init() {}

    func perform() async throws -> some IntentResult {
        if choice == "reset" {
            RPSStore.state = RPSState()
        } else if RPS.choices.contains(choice) {
            RPSStore.state = RPS.play(choice)
        } else {
            // Ignore a press that arrived without a readable choice rather than acting on it
            return .result()
        }

        SharedStore.recordTap()
        WidgetCenter.shared.reloadTimelines(ofKind: rpsKind)
        return .result()
    }
}

// MARK: Timeline

// Read the saved round since a throw is the only thing that changes it
struct RPSProvider: TimelineProvider {
    func placeholder(in context: Context) -> RPSEntry {
        RPSEntry(date: .now, state: RPSState(player: "rock", opponent: "scissors"))
    }

    func getSnapshot(in context: Context, completion: @escaping (RPSEntry) -> Void) {
        completion(RPSEntry(date: .now, state: RPSStore.state))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<RPSEntry>) -> Void) {
        // Emit a single entry since every throw reloads the widget on its own
        let entry = RPSEntry(date: .now, state: RPSStore.state)
        completion(Timeline(entries: [entry], policy: .never))
    }
}

// Carry the finished round so the view never touches storage
struct RPSEntry: TimelineEntry {
    let date: Date
    let state: RPSState
}

// MARK: View

// Draw a throw as a bitmap so it can opt into desaturated accent instead of flattening to a silhouette
private struct RPSThrow: View {
    let emoji: String
    let size: CGFloat

    var body: some View {
        Image(uiImage: WidgetTheme.emojiImage(emoji))
            .resizable()
            .widgetAccentedRenderingMode(.desaturated)
            .aspectRatio(contentMode: .fit)
            .frame(width: size, height: size)
    }
}

// Show both throws with the outcome and the three buttons underneath
struct RPSWidgetEntryView: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.widgetRenderingMode) private var renderingMode
    var entry: RPSProvider.Entry

    // Black reads as a recess over a colored face but as nothing at all over clear glass
    private var buttonFill: Color {
        renderingMode == .fullColor ? .black.opacity(0.25) : .white.opacity(0.22)
    }

    private var hasPlayed: Bool {
        entry.state.player != nil
    }

    // Leave only the middle slot live once a round has been played
    private func isActive(_ index: Int) -> Bool {
        !hasPlayed || index == 1
    }

    private var result: String {
        guard let player = entry.state.player, let opponent = entry.state.opponent else { return "Pick a throw" }
        return RPS.outcome(player: player, opponent: opponent)
    }

    var body: some View {
        VStack(spacing: 0) {
            Text("Rock Paper Scissors")
                .font(.system(size: 13, weight: .bold))
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .foregroundColor(WidgetTheme.header(for: colorScheme, accent: .teal))

            Spacer(minLength: 0)

            // Hold one stable layout so a throw swaps the text instead of rebuilding the view
            VStack(spacing: 2) {
                HStack(spacing: 6) {
                    RPSThrow(emoji: RPS.emoji(for: entry.state.player), size: 26)
                    Text("vs")
                        .font(.system(size: 10))
                        .foregroundColor(.white.opacity(0.7))
                    RPSThrow(emoji: RPS.emoji(for: entry.state.opponent), size: 26)
                }

                Text(result)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundColor(entry.state.player == nil ? .white.opacity(0.7) : .white)
            }

            // Snap to the new throw rather than letting WidgetKit blur between entries
            .contentTransition(.identity)
            .transaction { $0.animation = nil }

            Spacer(minLength: 0)

            // Hold three slots either way so the surviving reset stays centered
            HStack(spacing: 6) {
                ForEach(0..<3, id: \.self) { index in
                    Button(intent: RPSPlayIntent(choice: hasPlayed ? "reset" : RPS.choices[index])) {
                        Group {
                            if hasPlayed {
                                Image(systemName: "arrow.circlepath")
                                    .font(.system(size: 15, weight: .semibold))
                            } else {
                                RPSThrow(emoji: RPS.emoji(for: RPS.choices[index]), size: 18)
                            }
                        }
                        .frame(maxWidth: .infinity, minHeight: 28)
                        .background(buttonFill, in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .opacity(isActive(index) ? 1 : 0)
                    .disabled(!isActive(index))
                }
            }
            .transaction { $0.animation = nil }
        }
        .padding(.vertical, 2)
        .foregroundColor(.white)
        .containerBackground(WidgetTheme.background(for: colorScheme, accent: .teal), for: .widget)
    }
}

// Throw against the widget without ever opening the app
struct RPSWidget: Widget {
    let kind: String = rpsKind

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: RPSProvider()) { entry in
            RPSWidgetEntryView(entry: entry)
        }
        .configurationDisplayName("Rock Paper Scissors")
        .description("Throw against the widget and see who wins.")
        .supportedFamilies([.systemSmall])
    }
}

struct RPSWidget_Previews: PreviewProvider {
    static var previews: some View {
        Group {
            RPSWidgetEntryView(entry: RPSEntry(date: .now, state: RPSState(player: "paper", opponent: "rock")))
                .previewContext(WidgetPreviewContext(family: .systemSmall))
            RPSWidgetEntryView(entry: RPSEntry(date: .now, state: RPSState()))
                .previewContext(WidgetPreviewContext(family: .systemSmall))
        }
        .environment(\.colorScheme, .dark)
    }
}
