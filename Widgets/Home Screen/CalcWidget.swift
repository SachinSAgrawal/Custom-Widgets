//
//  CalcWidget.swift
//  CustomWidgets
//
//  Created by Sachin Agrawal on 8/18/26.
//

import WidgetKit
import SwiftUI
import AppIntents

// MARK: Model

// Hold the display alongside the pending operation so a reload resumes mid sum
struct CalculatorState: Codable {
    var display: String = "0"
    var accumulator: Double?
    var pending: String?
    var isTyping: Bool = false

    // Hold the exact answer behind the rounded display until something new is typed
    var result: Double?
}

// Lay the keys out exactly like the rows in the stock calculator app
private let calculatorKeys: [[String]] = [
    ["delete", "AC", "%", "÷"],
    ["7", "8", "9", "×"],
    ["4", "5", "6", "−"],
    ["1", "2", "3", "+"],
    ["±", "0", ".", "="]
]

// Hold the key handling so the intent and the previews share one implementation
enum CalculatorLogic {
    static let errorText = "Error"

    // Stop typing before the display starts scaling itself into illegibility
    private static let maximumDigits = 9

    // Recognize the ten keys that extend the number being typed
    private static func isDigit(_ key: String) -> Bool {
        key.count == 1 && key.first?.isNumber == true
    }

    static func apply(_ key: String, to input: CalculatorState) -> CalculatorState {
        var state = input

        // Let a fresh number recover from a divide by zero without reaching for AC
        if state.display == errorText, key != "AC" {
            guard isDigit(key) || key == "." else { return state }
            state = CalculatorState()
        }

        switch key {
        case "AC":
            state = CalculatorState()
        case "delete":
            guard state.isTyping else { break }
            state.display.removeLast()
            state.result = nil
            if state.display.isEmpty || state.display == "-" {
                state.display = "0"
                state.isTyping = false
            }
        case "%":
            state = show(value(of: state) / 100, in: state)
            state.isTyping = true
        case "±":
            state.result = state.result.map { -$0 }
            if state.display.hasPrefix("-") {
                state.display.removeFirst()
            } else if state.display != "0" {
                state.display = "-" + state.display
            }
        case ".":
            state.result = nil
            if !state.isTyping {
                state.display = "0."
                state.isTyping = true
            } else if !state.display.contains(".") {
                state.display += "."
            }
        case "+", "−", "×", "÷":
            // Swap the operator instead of folding when nothing new has been typed
            if state.isTyping || state.pending == nil {
                state = resolve(state)
                state.accumulator = value(of: state)
            }
            state.pending = key
            state.isTyping = false
        case "=":
            state = resolve(state)
            state.accumulator = nil
            state.pending = nil
            state.isTyping = false
        default:
            guard isDigit(key) else { break }
            state.result = nil
            if !state.isTyping {
                state.display = key
                state.isTyping = true
            } else if state.display == "0" {
                state.display = key
            } else if state.display == "-0" {
                state.display = "-" + key
            } else if state.display.count < maximumDigits {
                state.display += key
            }
        }

        return state
    }

    // Fold the pending operation into the display and leave the operator for the caller to clear
    private static func resolve(_ input: CalculatorState) -> CalculatorState {
        guard let pending = input.pending, let left = input.accumulator else { return input }

        let right = value(of: input)
        let result: Double
        switch pending {
        case "+": result = left + right
        case "−": result = left - right
        case "×": result = left * right
        default: result = right == 0 ? .nan : left / right
        }

        return show(result, in: input)
    }

    // Round only what is shown and keep the exact value for the next step
    private static func show(_ value: Double, in input: CalculatorState) -> CalculatorState {
        var state = input
        state.display = format(value)
        state.result = value.isFinite ? value : nil
        return state
    }

    private static func value(of state: CalculatorState) -> Double {
        state.result ?? Double(state.display) ?? 0
    }

    // Trim trailing zeros so whole answers read as integers like they do in the stock app
    private static func format(_ value: Double) -> String {
        guard value.isFinite else { return errorText }

        if abs(value) >= 1e9 || (value != 0 && abs(value) < 1e-6) {
            return String(format: "%.3e", value)
        }

        if value.rounded() == value {
            return String(Int(value))
        }

        var text = String(format: "%.6f", value)
        while text.hasSuffix("0") { text.removeLast() }
        if text.hasSuffix(".") { text.removeLast() }
        return text
    }
}

// Share the kind so the intent can ask for its own widget to reload
private let calcKind = "CalcWidget"

// MARK: Storage

// Persist the running sum in the App Group so it survives a reload
enum CalculatorStore {
    private static let key = "calculatorState"

    static var state: CalculatorState {
        get { SharedStore.defaults.codable(forKey: key) ?? CalculatorState() }
        set { SharedStore.defaults.setCodable(newValue, forKey: key) }
    }
}

// Route every key through one intent since they only differ by the key string
struct CalculatorKeyIntent: AppIntent {
    static var title: LocalizedStringResource = "Press Calculator Key"

    @Parameter(title: "Key")
    var key: String

    init(key: String) {
        self.key = key
    }

    init() {}

    func perform() async throws -> some IntentResult {
        CalculatorStore.state = CalculatorLogic.apply(key, to: CalculatorStore.state)
        SharedStore.recordTap()
        WidgetCenter.shared.reloadTimelines(ofKind: calcKind)
        return .result()
    }
}

// MARK: Timeline

// Read the saved state since a key press is the only thing that changes it
struct CalcProvider: TimelineProvider {
    func placeholder(in context: Context) -> CalcEntry {
        CalcEntry(date: .now, state: CalculatorState())
    }

    func getSnapshot(in context: Context, completion: @escaping (CalcEntry) -> Void) {
        completion(CalcEntry(date: .now, state: CalculatorStore.state))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<CalcEntry>) -> Void) {
        // Emit a single entry since every key press reloads the widget on its own
        let entry = CalcEntry(date: .now, state: CalculatorStore.state)
        completion(Timeline(entries: [entry], policy: .never))
    }
}

// Carry the whole state so the view never touches storage
struct CalcEntry: TimelineEntry {
    let date: Date
    let state: CalculatorState
}

// MARK: View

// Reuse the stock calculator's own palette rather than the shared widget theme
private let calculatorOrange = Color(red: 1.00, green: 0.62, blue: 0.04)
private let calculatorFunction = Color(white: 0.42)
private let calculatorDigit = Color(white: 0.20)

// Draw one key in its row colour and wire it to the key intent
private struct CalculatorKeyButton: View {
    @Environment(\.widgetRenderingMode) private var renderingMode
    let key: String

    // Separate the three key groups by opacity once the tint has flattened their colors
    private var fill: Color {
        let tinted = renderingMode != .fullColor
        switch key {
        case "÷", "×", "−", "+", "=": return tinted ? .white.opacity(0.55) : calculatorOrange
        case "AC", "%", "delete": return tinted ? .white.opacity(0.34) : calculatorFunction
        default: return tinted ? .white.opacity(0.16) : calculatorDigit
        }
    }

    @ViewBuilder private var label: some View {
        switch key {
        case "delete": Image(systemName: "delete.backward")
        case "±": Image(systemName: "plus.forwardslash.minus")
        default: Text(key)
        }
    }

    var body: some View {
        Button(intent: CalculatorKeyIntent(key: key)) {
            label
                .font(.system(size: 14, weight: .medium))
                .foregroundColor(.white)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(fill, in: RoundedRectangle(cornerRadius: 11))
        }
        .buttonStyle(.plain)
    }
}

// Put the display above the five rows of keys
struct CalcWidgetEntryView: View {
    var entry: CalcProvider.Entry

    var body: some View {
        VStack(spacing: 3) {
            Text(entry.state.display)
                .font(.system(size: 24, weight: .light))
                .foregroundColor(.white)
                .lineLimit(1)
                .minimumScaleFactor(0.4)
                .frame(maxWidth: .infinity, alignment: .trailing)
                .padding(.horizontal, 4)

            ForEach(calculatorKeys, id: \.self) { row in
                HStack(spacing: 3) {
                    ForEach(row, id: \.self) { key in
                        CalculatorKeyButton(key: key)
                    }
                }
            }
        }
        .padding(12)
        .containerBackground(Color.black, for: .widget)
    }
}

// Work a full calculator without ever opening the app
struct CalcWidget: Widget {
    let kind: String = calcKind

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: CalcProvider()) { entry in
            CalcWidgetEntryView(entry: entry)
                // Leave the keys to their own buttons and send the rest of the face to the Calculator app
                .widgetURL(URL(string: "calcwidget://calculator"))
        }
        .configurationDisplayName("Calculator")
        .description("A working calculator that mirrors the default app.")
        .supportedFamilies([.systemSmall])

        // Reclaim the default margins so twenty keys still fit at a tappable size
        .contentMarginsDisabled()
    }
}

struct CalcWidget_Previews: PreviewProvider {
    static var previews: some View {
        Group {
            CalcWidgetEntryView(entry: CalcEntry(date: .now, state: CalculatorState(display: "1024", accumulator: nil, pending: nil, isTyping: true)))
                .previewContext(WidgetPreviewContext(family: .systemSmall))
        }
        .environment(\.colorScheme, .dark)
    }
}
