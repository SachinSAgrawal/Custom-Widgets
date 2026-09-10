//
//  SharedStore.swift
//  CustomWidgets
//
//  Created by Sachin Agrawal on 7/16/25.
//

import Foundation
import WidgetKit

// MARK: Shared Storage

// Share data through a common App Group container since the app and widget run in separate sandboxes
enum SharedStore {
    static let suiteName = "group.SachinAgrawal.CustomWidgets"

    // Store the text the Notes page writes and the Notes widget displays
    static let noteKey = "sharedNote"

    // Identify the widget to reload after the app updates shared data
    static let notesWidgetKind = "NotesWidget"
    static let weatherWidgetKind = "WeatherWidget"
    static let badgesWidgetKind = "BadgesWidget"

    static var defaults: UserDefaults {
        UserDefaults(suiteName: suiteName) ?? .standard
    }

    static var note: String {
        get { defaults.string(forKey: noteKey) ?? "" }
        set { defaults.set(newValue, forKey: noteKey) }
    }

    // MARK: Weather Keys

    // Keep every weather key in one place so the debug page and the widget never drift apart
    enum WeatherKey {
        static let latitude = "latitude"
        static let longitude = "longitude"
        static let accuracy = "accuracy"

        // Keep the widget's short display name apart from the app's multi line address
        static let locationName = "weatherLocationName"
        static let address = "locationAddress"

        static let cache = "weatherCache"
        static let rawJSON = "weatherRawJSON"
        static let lastSuccess = "weatherLastSuccess"
        static let lastAttempt = "weatherLastAttempt"
        static let lastError = "weatherLastError"
        static let nextScheduled = "weatherNextScheduled"
        static let lastFetchFailed = "weatherLastFetchFailed"
        static let manualRefreshRequest = "weatherManualRefreshRequest"
        static let manualRefreshHandled = "weatherManualRefreshHandled"
        static let apiKey = "weatherAPIKey"
        static let temperatureUnit = "weatherTemperatureUnit"
        static let usesCustomLocation = "weatherUsesCustomLocation"
        static let lastURL = "weatherLastURL"
    }

    // MARK: Weather Accessors

    static var weatherLatitude: Double {
        get { defaults.object(forKey: WeatherKey.latitude) as? Double ?? 40.7 }
        set { defaults.set(newValue, forKey: WeatherKey.latitude) }
    }

    static var weatherLongitude: Double {
        get { defaults.object(forKey: WeatherKey.longitude) as? Double ?? -74.0 }
        set { defaults.set(newValue, forKey: WeatherKey.longitude) }
    }

    static var weatherLocationName: String {
        get { defaults.string(forKey: WeatherKey.locationName) ?? "New York, NY, US" }
        set { defaults.set(newValue, forKey: WeatherKey.locationName) }
    }

    // Hold the app's detailed multi line reverse geocode for the Location tab
    static var locationAddress: String {
        get { defaults.string(forKey: WeatherKey.address) ?? "Reverse Geolocation Failed" }
        set { defaults.set(newValue, forKey: WeatherKey.address) }
    }

    static var weatherRawJSON: String? {
        get { defaults.string(forKey: WeatherKey.rawJSON) }
        set { defaults.set(newValue, forKey: WeatherKey.rawJSON) }
    }

    static var weatherLastSuccess: Date? {
        get { defaults.object(forKey: WeatherKey.lastSuccess) as? Date }
        set { defaults.set(newValue, forKey: WeatherKey.lastSuccess) }
    }

    static var weatherLastAttempt: Date? {
        get { defaults.object(forKey: WeatherKey.lastAttempt) as? Date }
        set { defaults.set(newValue, forKey: WeatherKey.lastAttempt) }
    }

    static var weatherLastError: String? {
        get { defaults.string(forKey: WeatherKey.lastError) }
        set { defaults.set(newValue, forKey: WeatherKey.lastError) }
    }

    static var weatherNextScheduled: Date? {
        get { defaults.object(forKey: WeatherKey.nextScheduled) as? Date }
        set { defaults.set(newValue, forKey: WeatherKey.nextScheduled) }
    }

    // Track whether the most recent attempt failed so a reconnect can trigger an early retry
    static var weatherLastFetchFailed: Bool {
        get { defaults.bool(forKey: WeatherKey.lastFetchFailed) }
        set { defaults.set(newValue, forKey: WeatherKey.lastFetchFailed) }
    }

    // Stamp a manual refresh so the provider can tell an asked for rebuild from a scheduled one
    static var weatherManualRefreshRequest: Date? {
        get { defaults.object(forKey: WeatherKey.manualRefreshRequest) as? Date }
        set { defaults.set(newValue, forKey: WeatherKey.manualRefreshRequest) }
    }

    // Echo back the request the provider actually served so a pending one can be told apart
    static var weatherManualRefreshHandled: Date? {
        get { defaults.object(forKey: WeatherKey.manualRefreshHandled) as? Date }
        set { defaults.set(newValue, forKey: WeatherKey.manualRefreshHandled) }
    }

    // Report whether a request is still waiting on the provider to run
    static var weatherManualRefreshIsPending: Bool {
        guard let requested = weatherManualRefreshRequest else { return false }
        guard let handled = weatherManualRefreshHandled else { return true }
        return requested > handled
    }

    static var weatherAPIKey: String {
        get { defaults.string(forKey: WeatherKey.apiKey) ?? "" }
        set { defaults.set(newValue, forKey: WeatherKey.apiKey) }
    }

    static var weatherTemperatureUnit: String {
        get { defaults.string(forKey: WeatherKey.temperatureUnit) ?? "imperial" }
        set { defaults.set(newValue, forKey: WeatherKey.temperatureUnit) }
    }

    static var weatherUsesCustomLocation: Bool {
        get { defaults.bool(forKey: WeatherKey.usesCustomLocation) }
        set { defaults.set(newValue, forKey: WeatherKey.usesCustomLocation) }
    }

    // Keep the request URL with the key redacted so the debug page can show it safely
    static var weatherLastURL: String? {
        get { defaults.string(forKey: WeatherKey.lastURL) }
        set { defaults.set(newValue, forKey: WeatherKey.lastURL) }
    }

    // Ask the widget to rebuild its timeline right now
    static func reloadWeatherWidget() {
        weatherManualRefreshRequest = Date()
        WidgetCenter.shared.reloadTimelines(ofKind: weatherWidgetKind)
    }

    // MARK: GitHub Keys

    enum GitHubKey {
        static let username = "gitHubUsername"
        static let token = "gitHubToken"
        static let lastSuccess = "gitHubLastSuccess"
        static let lastAttempt = "gitHubLastAttempt"
        static let lastFetchFailed = "gitHubLastFetchFailed"
    }

    // MARK: GitHub Accessors

    static var gitHubUsername: String {
        get { defaults.string(forKey: GitHubKey.username) ?? "" }
        set { defaults.set(newValue, forKey: GitHubKey.username) }
    }

    static var gitHubToken: String {
        get { defaults.string(forKey: GitHubKey.token) ?? "" }
        set { defaults.set(newValue, forKey: GitHubKey.token) }
    }

    static var gitHubLastSuccess: Date? {
        get { defaults.object(forKey: GitHubKey.lastSuccess) as? Date }
        set { defaults.set(newValue, forKey: GitHubKey.lastSuccess) }
    }

    static var gitHubLastAttempt: Date? {
        get { defaults.object(forKey: GitHubKey.lastAttempt) as? Date }
        set { defaults.set(newValue, forKey: GitHubKey.lastAttempt) }
    }

    static var gitHubLastFetchFailed: Bool {
        get { defaults.bool(forKey: GitHubKey.lastFetchFailed) }
        set { defaults.set(newValue, forKey: GitHubKey.lastFetchFailed) }
    }

    // MARK: Flights Keys

    enum FlightsKey {
        static let lastSuccess = "flightsLastSuccess"
        static let lastAttempt = "flightsLastAttempt"
        static let lastFetchFailed = "flightsLastFetchFailed"
        static let nextScheduled = "flightsNextScheduled"
        static let nearbyCount = "flightsNearbyCount"
        static let lookupCount = "flightsLookupCount"
        static let shownCount = "flightsShownCount"
    }

    // MARK: Flights Accessors

    static var flightsLastSuccess: Date? {
        get { defaults.object(forKey: FlightsKey.lastSuccess) as? Date }
        set { defaults.set(newValue, forKey: FlightsKey.lastSuccess) }
    }

    static var flightsLastAttempt: Date? {
        get { defaults.object(forKey: FlightsKey.lastAttempt) as? Date }
        set { defaults.set(newValue, forKey: FlightsKey.lastAttempt) }
    }

    static var flightsLastFetchFailed: Bool {
        get { defaults.bool(forKey: FlightsKey.lastFetchFailed) }
        set { defaults.set(newValue, forKey: FlightsKey.lastFetchFailed) }
    }

    static var flightsNextScheduled: Date? {
        get { defaults.object(forKey: FlightsKey.nextScheduled) as? Date }
        set { defaults.set(newValue, forKey: FlightsKey.nextScheduled) }
    }

    // Count every aircraft the receivers reported inside the search radius
    static var flightsNearbyCount: Int {
        get { defaults.integer(forKey: FlightsKey.nearbyCount) }
        set { defaults.set(newValue, forKey: FlightsKey.nearbyCount) }
    }

    // Count the route lookups it took to fill the widget since unlisted flights are skipped
    static var flightsLookupCount: Int {
        get { defaults.integer(forKey: FlightsKey.lookupCount) }
        set { defaults.set(newValue, forKey: FlightsKey.lookupCount) }
    }

    static var flightsShownCount: Int {
        get { defaults.integer(forKey: FlightsKey.shownCount) }
        set { defaults.set(newValue, forKey: FlightsKey.shownCount) }
    }

    // MARK: Pedometer Keys

    // Keep the step query's timing where the debug page can read it since the widget only shows the totals
    enum PedometerKey {
        static let lastSuccess = "pedometerLastSuccess"
        static let lastAttempt = "pedometerLastAttempt"
        static let lastFetchFailed = "pedometerLastFetchFailed"
        static let nextScheduled = "pedometerNextScheduled"
    }

    // MARK: Pedometer Accessors

    static var pedometerLastSuccess: Date? {
        get { defaults.object(forKey: PedometerKey.lastSuccess) as? Date }
        set { defaults.set(newValue, forKey: PedometerKey.lastSuccess) }
    }

    static var pedometerLastAttempt: Date? {
        get { defaults.object(forKey: PedometerKey.lastAttempt) as? Date }
        set { defaults.set(newValue, forKey: PedometerKey.lastAttempt) }
    }

    static var pedometerLastFetchFailed: Bool {
        get { defaults.bool(forKey: PedometerKey.lastFetchFailed) }
        set { defaults.set(newValue, forKey: PedometerKey.lastFetchFailed) }
    }

    static var pedometerNextScheduled: Date? {
        get { defaults.object(forKey: PedometerKey.nextScheduled) as? Date }
        set { defaults.set(newValue, forKey: PedometerKey.nextScheduled) }
    }

    // MARK: Audio Keys

    // Record what each Audio widget button actually did since a widget has no way to report a failure itself
    enum AudioKey {
        static let lastAttempt = "audioLastAttempt"
        static let lastAction = "audioLastAction"
        static let lastSessionError = "audioLastSessionError"
        static let lastPlayerError = "audioLastPlayerError"
        static let lastStarted = "audioLastStarted"
    }

    // MARK: Audio Accessors

    static var audioLastAttempt: Date? {
        get { defaults.object(forKey: AudioKey.lastAttempt) as? Date }
        set { defaults.set(newValue, forKey: AudioKey.lastAttempt) }
    }

    static var audioLastAction: String? {
        get { defaults.string(forKey: AudioKey.lastAction) }
        set { defaults.set(newValue, forKey: AudioKey.lastAction) }
    }

    // Hold the reason the audio session was refused so the debug page can name it
    static var audioLastSessionError: String? {
        get { defaults.string(forKey: AudioKey.lastSessionError) }
        set { defaults.set(newValue, forKey: AudioKey.lastSessionError) }
    }

    static var audioLastPlayerError: String? {
        get { defaults.string(forKey: AudioKey.lastPlayerError) }
        set { defaults.set(newValue, forKey: AudioKey.lastPlayerError) }
    }

    static var audioLastStarted: Bool {
        get { defaults.bool(forKey: AudioKey.lastStarted) }
        set { defaults.set(newValue, forKey: AudioKey.lastStarted) }
    }

    // Stamp the press before anything can fail so a silent button still leaves a trace
    static func recordAudioAttempt(_ action: String) {
        audioLastAttempt = Date()
        audioLastAction = action
        audioLastPlayerError = nil
    }

    // MARK: Count Keys

    // Keep the counter in the App Group so the debug page can read what the widget is showing
    enum CountKey {
        static let lastReset = "countLastReset"
    }

    // MARK: Count Accessors

    // Stamp the reset so a counter sitting at zero can say whether it was ever used
    static var countLastReset: Date? {
        get { defaults.object(forKey: CountKey.lastReset) as? Date }
        set { defaults.set(newValue, forKey: CountKey.lastReset) }
    }

    // MARK: Usage Keys

    // Track how the widgets themselves get used so the Achievements widget has something to show
    enum UsageKey {
        static let taps = "usageTaps"
        static let activeDays = "usageActiveDays"
        static let lastActiveDay = "usageLastActiveDay"
        static let widgetsAdded = "usageWidgetsAdded"
    }

    // MARK: Usage Accessors

    static var usageTaps: Int {
        get { defaults.integer(forKey: UsageKey.taps) }
        set { defaults.set(newValue, forKey: UsageKey.taps) }
    }

    static var usageActiveDays: Int {
        get { defaults.integer(forKey: UsageKey.activeDays) }
        set { defaults.set(newValue, forKey: UsageKey.activeDays) }
    }

    // Remember the last counted day as a day number so a rollover is a simple comparison
    static var usageLastActiveDay: Int {
        get { defaults.integer(forKey: UsageKey.lastActiveDay) }
        set { defaults.set(newValue, forKey: UsageKey.lastActiveDay) }
    }

    // Keep the highest count ever seen so removing a widget does not undo a badge
    static var usageWidgetsAdded: Int {
        get { defaults.integer(forKey: UsageKey.widgetsAdded) }
        set { defaults.set(newValue, forKey: UsageKey.widgetsAdded) }
    }

    // Count today once no matter how many times it is recorded
    static func recordActiveDay() {
        let today = localDayNumber(for: Date())
        guard today != usageLastActiveDay else { return }
        usageLastActiveDay = today
        usageActiveDays += 1
    }

    // Anchor the numbering on a local midnight so the count rolls over when the user's day does
    private static var dayNumberReference: Date {
        Calendar.current.startOfDay(for: Date(timeIntervalSince1970: 0))
    }

    // Number the day in the device's own calendar rather than by UTC epoch division
    static func localDayNumber(for date: Date) -> Int {
        let calendar = Calendar.current
        return calendar.dateComponents([.day], from: dayNumberReference, to: calendar.startOfDay(for: date)).day ?? 0
    }

    // Turn a stored day number back into the day it names so the debug page can print it
    static func date(forLocalDayNumber dayNumber: Int) -> Date? {
        Calendar.current.date(byAdding: .day, value: dayNumber, to: dayNumberReference)
    }

    // Tally every button press across the interactive widgets
    static func recordTap() {
        usageTaps += 1
        recordActiveDay()
    }

    // Ask WidgetKit how many widgets are currently installed on the home screen
    static func refreshInstalledWidgetCount(completion: (() -> Void)? = nil) {
        WidgetCenter.shared.getCurrentConfigurations { result in
            if case let .success(widgets) = result, widgets.count > usageWidgetsAdded {
                usageWidgetsAdded = widgets.count
            }
            completion?()
        }
    }
}

// MARK: Codable Storage

// Keep the JSON round trip in one place since every widget that saves state repeats it
extension UserDefaults {
    // Treat an unreadable value as missing so a stale format just starts the widget over
    func codable<T: Decodable>(forKey key: String) -> T? {
        data(forKey: key).flatMap { try? JSONDecoder().decode(T.self, from: $0) }
    }

    // Drop the write silently since a failed encode should not break a timeline
    func setCodable<T: Encodable>(_ value: T, forKey key: String) {
        guard let data = try? JSONEncoder().encode(value) else { return }
        set(data, forKey: key)
    }
}

// MARK: Cache Age

// Describe how old a saved entry is so every widget captions a fallback the same way
enum CacheAge {
    // Round to the largest unit that still fits a caption sized for a single line
    static func describe(from savedAt: Date, to now: Date) -> String {
        let minutes = max(0, Int(now.timeIntervalSince(savedAt) / 60))
        if minutes < 60 { return "\(minutes)m ago" }

        let hours = minutes / 60
        return hours < 24 ? "\(hours)h ago" : "\(hours / 24)d ago"
    }
}

// MARK: Timed Cache

// Serve the last good fetch until it ages out so an offline stretch still has something to show
struct TimedCache<Value: Codable> {
    let key: String
    let maximumAge: TimeInterval
    var defaults: UserDefaults = SharedStore.defaults

    // Stamp the value on the way in so its age can be judged on the way out
    private struct Entry: Codable {
        let date: Date
        let data: Value
    }

    func save(_ value: Value) {
        defaults.setCodable(Entry(date: Date(), data: value), forKey: key)
    }

    func load() -> Value? {
        guard let stored = stored(), Date().timeIntervalSince(stored.savedAt) <= maximumAge else { return nil }
        return stored.value
    }

    // Read the entry without judging its age so the debug page can describe an expired one
    func stored() -> (savedAt: Date, value: Value)? {
        guard let entry: Entry = defaults.codable(forKey: key) else { return nil }
        return (entry.date, entry.data)
    }

    // Measure the blob itself so a stored but unreadable entry is not mistaken for a missing one
    var storedByteCount: Int? {
        defaults.data(forKey: key)?.count
    }
}
