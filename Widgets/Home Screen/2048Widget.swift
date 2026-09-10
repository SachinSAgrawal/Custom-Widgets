//
//  Game2048Widget.swift
//  CustomWidgets
//
//  Created by Sachin Agrawal on 8/18/26.
//

import WidgetKit
import SwiftUI
import AppIntents

// MARK: Model

// Keep one move of history alongside the board so undo needs no separate stack
struct Game2048State: Codable {
    var board: [Int]
    var score: Int
    var best: Int
    var previousBoard: [Int]?
    var previousScore: Int?
}

// Hold the rules so the intent and the previews share one implementation
enum Game2048Logic {
    // Walk each row or column from the edge the tiles are sliding toward
    private static func indices(for direction: String, line: Int) -> [Int] {
        switch direction {
        case "left": return (0..<4).map { line * 4 + $0 }
        case "right": return (0..<4).map { line * 4 + (3 - $0) }
        case "up": return (0..<4).map { $0 * 4 + line }
        default: return (0..<4).map { (3 - $0) * 4 + line }
        }
    }

    // Squeeze one line toward the front and merge each pair only once
    private static func collapse(_ values: [Int]) -> (values: [Int], gained: Int) {
        var result: [Int] = []
        var gained = 0
        var pending: Int?

        for value in values where value != 0 {
            if let previous = pending, previous == value {
                result.append(previous * 2)
                gained += previous * 2
                pending = nil
            } else {
                if let previous = pending { result.append(previous) }
                pending = value
            }
        }
        if let previous = pending { result.append(previous) }

        return (result + Array(repeating: 0, count: 4 - result.count), gained)
    }

    // Collapse every line toward the direction then drop a new tile if anything shifted
    static func move(_ direction: String, in input: Game2048State) -> Game2048State {
        var state = input
        var board = state.board
        var gained = 0

        for line in 0..<4 {
            let path = indices(for: direction, line: line)
            let (collapsed, points) = collapse(path.map { board[$0] })
            gained += points
            for (offset, index) in path.enumerated() { board[index] = collapsed[offset] }
        }

        // Ignore a swipe that changes nothing so it cannot spawn a free tile
        guard board != state.board else { return state }

        state.previousBoard = state.board
        state.previousScore = state.score
        state.board = board
        state.score += gained
        spawn(in: &state)
        state.best = max(state.best, state.score)
        return state
    }

    static func undo(_ input: Game2048State) -> Game2048State {
        var state = input
        guard let board = state.previousBoard, let score = state.previousScore else { return state }
        state.board = board
        state.score = score
        state.previousBoard = nil
        state.previousScore = nil
        return state
    }

    // Carry the high score across games since it is the whole point of tracking it
    static func newGame(best: Int) -> Game2048State {
        var state = Game2048State(board: Array(repeating: 0, count: 16), score: 0, best: best, previousBoard: nil, previousScore: nil)
        spawn(in: &state)
        spawn(in: &state)
        return state
    }

    // Drop a 2 nine times out of ten like the original game does
    private static func spawn(in state: inout Game2048State) {
        let empty = state.board.indices.filter { state.board[$0] == 0 }
        guard let index = empty.randomElement() else { return }
        state.board[index] = Int.random(in: 0..<10) == 0 ? 4 : 2
    }
}

// Share the kind so the intent can ask for its own widget to reload
private let game2048Kind = "Game2048Widget"

// MARK: Storage

// Persist the board in the App Group so a reload picks up where the last tap left off
enum Game2048Store {
    private static let key = "game2048State"

    static var state: Game2048State {
        get { load() }
        set { SharedStore.defaults.setCodable(newValue, forKey: key) }
    }

    // Save a fresh game on the way out so a second read cannot deal a different board
    private static func load() -> Game2048State {
        if let saved = savedState() { return saved }

        let fresh = Game2048Logic.newGame(best: savedBest())
        SharedStore.defaults.setCodable(fresh, forKey: key)
        return fresh
    }

    // Accept the saved board only when it is one this widget can actually play
    private static func savedState() -> Game2048State? {
        guard let saved: Game2048State = SharedStore.defaults.codable(forKey: key),
              saved.board.count == 16, saved.board.contains(where: { $0 != 0 }) else { return nil }
        return saved
    }

    // Carry the high score across a board that could not be read back rather than starting it over
    private static func savedBest() -> Int {
        let saved: Game2048State? = SharedStore.defaults.codable(forKey: key)
        return saved?.best ?? 0
    }
}

// Route every button through one intent since they only differ by the action string
struct Game2048ActionIntent: AppIntent {
    static var title: LocalizedStringResource = "Play 2048"

    @Parameter(title: "Action")
    var action: String

    init(action: String) {
        self.action = action
    }

    init() {}

    func perform() async throws -> some IntentResult {
        let current = Game2048Store.state
        switch action {
        case "reset": Game2048Store.state = Game2048Logic.newGame(best: current.best)
        case "undo": Game2048Store.state = Game2048Logic.undo(current)
        default: Game2048Store.state = Game2048Logic.move(action, in: current)
        }
        SharedStore.recordTap()
        WidgetCenter.shared.reloadTimelines(ofKind: game2048Kind)
        return .result()
    }
}

// MARK: Timeline

// Read the saved board since the intents drive every change
struct Game2048Provider: TimelineProvider {
    func placeholder(in context: Context) -> Game2048Entry {
        Game2048Entry(date: .now, state: Game2048Logic.newGame(best: 0))
    }

    func getSnapshot(in context: Context, completion: @escaping (Game2048Entry) -> Void) {
        completion(Game2048Entry(date: .now, state: Game2048Store.state))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<Game2048Entry>) -> Void) {
        // Emit a single entry since every move reloads the widget on its own
        let entry = Game2048Entry(date: .now, state: Game2048Store.state)
        completion(Timeline(entries: [entry], policy: .never))
    }
}

// Carry the whole board so the view never touches storage
struct Game2048Entry: TimelineEntry {
    let date: Date
    let state: Game2048State
}

// MARK: View

// Reuse the original game's palette rather than the shared widget theme
private let boardColor = Color(red: 0.73, green: 0.68, blue: 0.63)
private let emptyCellColor = Color(red: 0.80, green: 0.76, blue: 0.71)
private let pageColor = Color(red: 0.98, green: 0.97, blue: 0.94)
private let controlColor = Color(red: 0.56, green: 0.48, blue: 0.40)
private let boardTextColor = Color(red: 0.47, green: 0.43, blue: 0.40)

// Rank a tile by how many doublings it is past empty so both ladders are a single lookup
private func tileRank(_ value: Int) -> Int {
    value > 1 ? Int(log2(Double(value))) : 0
}

// Climb the same ladder in opacity that the palette climbs in color
private let tileOpacities: [Double] = [0.10, 0.18, 0.23, 0.28, 0.33, 0.38, 0.43, 0.47, 0.51, 0.55, 0.59, 0.63]

// Run from the empty cell up to 2048 with one last color for anything past the end of the ladder
private let tileColors: [Color] = [
    emptyCellColor,
    Color(red: 0.93, green: 0.89, blue: 0.85),
    Color(red: 0.93, green: 0.88, blue: 0.78),
    Color(red: 0.95, green: 0.69, blue: 0.47),
    Color(red: 0.96, green: 0.58, blue: 0.39),
    Color(red: 0.96, green: 0.49, blue: 0.37),
    Color(red: 0.96, green: 0.37, blue: 0.23),
    Color(red: 0.93, green: 0.81, blue: 0.45),
    Color(red: 0.93, green: 0.80, blue: 0.38),
    Color(red: 0.93, green: 0.78, blue: 0.31),
    Color(red: 0.93, green: 0.77, blue: 0.25),
    Color(red: 0.93, green: 0.76, blue: 0.18),
    Color(red: 0.24, green: 0.23, blue: 0.20)
]

// Draw one cell and color it by value the way the original game does
private struct Game2048Tile: View {
    @Environment(\.widgetRenderingMode) private var renderingMode
    let value: Int

    // Shrink the type as the tile gains digits so four figures still fit
    private var fontSize: CGFloat {
        switch value {
        case 0..<100: return 15
        case 100..<1000: return 12
        default: return 10
        }
    }

    var body: some View {
        let tinted = renderingMode != .fullColor
        let rank = tileRank(value)

        RoundedRectangle(cornerRadius: 3)
            .fill(tinted ? .white.opacity(tileOpacities[min(rank, tileOpacities.count - 1)])
                         : tileColors[min(rank, tileColors.count - 1)])
            .overlay {
                if value > 0 {
                    Text("\(value)")
                        .font(.system(size: fontSize, weight: .bold))
                        .foregroundColor(tinted ? .white : (value <= 4 ? boardTextColor : .white))
                        .lineLimit(1)
                        .minimumScaleFactor(0.5)
                        .padding(1)
                }
            }
    }
}

// Wrap one arrow or command button around its intent
private struct Game2048Control: View {
    @Environment(\.widgetRenderingMode) private var renderingMode
    let action: String
    let symbol: String
    var size: CGFloat = 12

    var body: some View {
        Button(intent: Game2048ActionIntent(action: action)) {
            Image(systemName: symbol)
                .font(.system(size: size, weight: .bold))

                // Swap the brown ink for white once the cream background is stripped away
                .foregroundColor(renderingMode == .fullColor ? controlColor : .white)
                .frame(maxWidth: .infinity, maxHeight: .infinity)

                // Keep the whole slot tappable now that there is no filled background
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

// Stack a label over its number for the score and best pair
private struct Game2048ScoreBox: View {
    @Environment(\.widgetRenderingMode) private var renderingMode
    let label: String
    let value: Int

    var body: some View {
        let ink: Color = renderingMode == .fullColor ? boardTextColor : .white

        VStack(spacing: 0) {
            Text(label)
                .font(.system(size: 5, weight: .bold))
                .foregroundColor(ink.opacity(0.7))
            Text("\(value)")
                .font(.system(size: 10, weight: .bold))
                .foregroundColor(ink)
                .lineLimit(1)
                .minimumScaleFactor(0.5)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

// Fit the board plus eight controls into a small widget
struct Game2048WidgetEntryView: View {
    @Environment(\.widgetRenderingMode) private var renderingMode
    var entry: Game2048Provider.Entry

    // Sit the tray a step below its lightest tile so the grid still reads
    private var boardTray: Color {
        renderingMode == .fullColor ? boardColor : .white.opacity(0.06)
    }

    // Keep the controls thin so the board itself gets most of the widget
    private let controlThickness: CGFloat = 14
    private let cornerWidth: CGFloat = 12
    private let scoreWidth: CGFloat = 34

    var body: some View {
        VStack(spacing: 4) {
            // Shrink reset and undo below the arrows since they are used far less often
            HStack(spacing: 4) {
                Game2048Control(action: "reset", symbol: "arrow.circlepath", size: 9)
                    .frame(width: cornerWidth)
                Game2048Control(action: "up", symbol: "chevron.up")
                Game2048Control(action: "undo", symbol: "arrow.uturn.backward", size: 9)
                    .frame(width: cornerWidth)
            }
            .frame(height: controlThickness)

            // Pull both corners in off the edges of the widget
            .padding(.horizontal, 10)

            HStack(spacing: 4) {
                Game2048Control(action: "left", symbol: "chevron.left")
                    .frame(width: controlThickness)

                VStack(spacing: 3) {
                    ForEach(0..<4, id: \.self) { row in
                        HStack(spacing: 3) {
                            ForEach(0..<4, id: \.self) { column in
                                Game2048Tile(value: entry.state.board[row * 4 + column])
                            }
                        }
                    }
                }
                .padding(3)
                .background(boardTray, in: RoundedRectangle(cornerRadius: 5))

                Game2048Control(action: "right", symbol: "chevron.right")
                    .frame(width: controlThickness)
            }

            // Widen the two score boxes since they hold numbers rather than a glyph
            HStack(spacing: 4) {
                Game2048ScoreBox(label: "SCORE", value: entry.state.score)
                    .frame(width: scoreWidth)
                Game2048Control(action: "down", symbol: "chevron.down")
                Game2048ScoreBox(label: "BEST", value: entry.state.best)
                    .frame(width: scoreWidth)
            }
            .frame(height: 18)

            // Match the inset on the reset and undo row above
            .padding(.horizontal, 10)
        }
        .padding(6)
        .containerBackground(pageColor, for: .widget)
    }
}

// Play a full game of 2048 without ever opening the app
struct Game2048Widget: Widget {
    let kind: String = game2048Kind

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: Game2048Provider()) { entry in
            Game2048WidgetEntryView(entry: entry)
        }
        .configurationDisplayName("2048")
        .description("Play a full game of 2048 directly on your home screen.")
        .supportedFamilies([.systemSmall])

        // Reclaim the default margins so the board and its eight controls all fit
        .contentMarginsDisabled()
    }
}

struct Game2048Widget_Previews: PreviewProvider {
    static var previews: some View {
        Group {
            Game2048WidgetEntryView(entry: Game2048Entry(date: .now, state: Game2048State(board: [2, 4, 8, 16, 32, 64, 128, 256, 512, 1024, 2048, 0, 2, 0, 0, 4], score: 4820, best: 11264, previousBoard: nil, previousScore: nil)))
                .previewContext(WidgetPreviewContext(family: .systemSmall))
        }
        .environment(\.colorScheme, .dark)
    }
}
