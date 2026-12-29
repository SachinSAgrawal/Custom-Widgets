//
//  ContentView.swift
//  CustomWidgets
//
//  Created by Sachin Agrawal on 6/24/24.
//

import SwiftUI
import CoreLocation
import MapKit
import Combine
import Network
import WidgetKit

// Track the device fix and mirror it into the App Group for the widgets to read
class LocationManager: NSObject, ObservableObject, CLLocationManagerDelegate {
    var locationManager: CLLocationManager?

    @Published var latitude: Double = 40.7
    @Published var longitude: Double = -74.0
    @Published var accuracy: Double = 0.0

    // Tell a real fix apart from the saved or default spot shown before it
    @Published private(set) var hasFix = false

    @Published var locationString: String = LocationManager.unknownAddress

    // Share one fallback string so the display and the freshness check agree on a failed lookup
    static let unknownAddress = "Reverse Geolocation Failed"

    // Skip a repeat lookup until the fix actually moves since the Location tab polls every few seconds
    private static let geocodeDistanceThreshold: CLLocationDistance = 50
    private var lastGeocodedLocation: CLLocation?

    override init() {
        super.init()
        DispatchQueue.main.async {
            self.checkLocationServices()
        }
    }

    // Ask off the main thread since locationServicesEnabled blocks while it answers
    func checkLocationServices() {
        DispatchQueue.global(qos: .background).async {
            let servicesEnabled = CLLocationManager.locationServicesEnabled()
            DispatchQueue.main.async {
                guard servicesEnabled else {
                    print("Location services are not enabled")
                    return
                }

                if self.locationManager == nil {
                    let manager = CLLocationManager()
                    manager.delegate = self
                    self.locationManager = manager
                } else {
                    self.checkLocationAuthorization()
                }
            }
        }
    }

    // Branch on the authorization status and fall back to saved data when there is no fix
    private func checkLocationAuthorization() {
        guard let locationManager = locationManager else { return }

        switch locationManager.authorizationStatus {
        case .notDetermined:
            locationManager.requestWhenInUseAuthorization()
        case .restricted, .denied:
            print("Location authorization restricted or denied")
        case .authorizedWhenInUse, .authorizedAlways:
            if locationManager.location != nil {
                updateLocationData(location: locationManager.location!)
            } else {
                loadSavedLocationData()
            }
        @unknown default:
            print("Unknown location authorization status")
        }
    }

    // Re-run the checks once the user answers the permission prompt
    func locationManager(_ manager: CLLocationManager, didChangeAuthorization status: CLAuthorizationStatus) {
        checkLocationAuthorization()
    }

    // Take the newest fix and ignore the backlog behind it
    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let location = locations.last else { return }
        updateLocationData(location: location)
        print("On Location Updated: \(location)")
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        print("Failed to get user location: \(error.localizedDescription)")
    }

    // Publish the new fix and reverse geocode it only once it has moved far enough
    private func updateLocationData(location: CLLocation) {
        self.latitude = location.coordinate.latitude
        self.longitude = location.coordinate.longitude
        self.accuracy = location.horizontalAccuracy
        if !hasFix { hasFix = true }

        // Save the new coordinates even when the address lookup is skipped
        guard shouldGeocode(location) else {
            saveLocationData()
            return
        }
        lastGeocodedLocation = location

        // Fall back to the placeholder when the lookup comes back with no usable lines
        location.resolvePlace { place, _ in
            let lines = place?.addressLines ?? []
            let addressText = lines.isEmpty ? Self.unknownAddress : lines.joined(separator: "\n")

            self.locationString = addressText

            // Persist once the lookup returns so the save below cannot store the previous address
            SharedStore.locationAddress = addressText
        }

        saveLocationData()
    }

    // Re-geocode only when the fix moved or the last attempt never produced an address
    private func shouldGeocode(_ location: CLLocation) -> Bool {
        guard locationString != Self.unknownAddress, let last = lastGeocodedLocation else { return true }
        return location.distance(from: last) >= Self.geocodeDistanceThreshold
    }

    // Read through the App Group so the app and the widget always agree on where the user is
    private func loadSavedLocationData() {
        self.latitude = SharedStore.weatherLatitude
        self.longitude = SharedStore.weatherLongitude
        self.accuracy = SharedStore.defaults.object(forKey: SharedStore.WeatherKey.accuracy) as? Double ?? 0.0
        self.locationString = SharedStore.locationAddress
    }

    // Write the detailed address to its own key so it never lands on the widget's caption key
    private func saveLocationData() {
        SharedStore.weatherLatitude = latitude
        SharedStore.weatherLongitude = longitude
        SharedStore.defaults.set(accuracy, forKey: SharedStore.WeatherKey.accuracy)
        SharedStore.locationAddress = locationString
    }
}

// Watch connectivity so the app can flag being offline and retry a failed fetch
class NetworkMonitor: ObservableObject {
    private var monitor: NWPathMonitor
    private var queue = DispatchQueue.global(qos: .background)

    @Published var isConnected: Bool = true
    @Published var connectionType: String = "Unknown"

    // Remember the previous state so a false to true transition can be detected
    private var wasConnected = true

    init() {
        self.monitor = NWPathMonitor()
        self.startMonitoring()
    }

    // Hop to the main thread since the monitor calls back on its own queue
    private func startMonitoring() {
        monitor.pathUpdateHandler = { path in
            let connected = path.status == .satisfied
            let type = Self.describe(path)

            DispatchQueue.main.async {
                let reconnected = connected && !self.wasConnected
                self.wasConnected = connected
                self.isConnected = connected
                self.connectionType = type

                // Pull the widget forward on reconnect since a failed fetch left it showing stale data
                if reconnected {
                    WeatherRefreshCoordinator.refreshIfLastFetchFailed(reason: "network restored")
                }
            }
        }
        monitor.start(queue: queue)
    }

    // Name the interface carrying the connection for the settings page
    private static func describe(_ path: NWPath) -> String {
        guard path.status == .satisfied else { return "Offline" }
        if path.usesInterfaceType(.wifi) { return "Wi-Fi" }
        if path.usesInterfaceType(.cellular) { return "Cellular" }
        if path.usesInterfaceType(.wiredEthernet) { return "Wired" }
        if path.usesInterfaceType(.loopback) { return "Loopback" }
        return "Other"
    }

    func stopMonitoring() {
        monitor.cancel()
    }
}

// MARK: Weather Refresh

// Decide when the widget deserves an out of band reload instead of waiting for its next slot
enum WeatherRefreshCoordinator {
    // Avoid burning through the WidgetKit reload budget when the network flaps
    private static let minimumInterval: TimeInterval = 2 * 60
    private static var lastRequested: Date?

    // Ask for a reload only when there is stale data to replace
    static func refreshIfLastFetchFailed(reason: String) {
        guard SharedStore.weatherLastFetchFailed else { return }
        requestRefresh(reason: reason)
    }

    // Rate limit the request unless the user asked for it themselves
    static func requestRefresh(reason: String, force: Bool = false) {
        let now = Date()
        if !force, let last = lastRequested, now.timeIntervalSince(last) < minimumInterval {
            print("Skipping weather refresh (\(reason)): requested too recently")
            return
        }

        lastRequested = now
        SharedStore.reloadWeatherWidget()
        print("Requested weather refresh: \(reason)")
    }
}

// MARK: Debug Snapshot

// Capture everything the debug page shows in one read so the values stay internally consistent
struct WeatherDebugSnapshot {

    // Weather fetch timing and its last result
    var lastSuccess: Date?
    var lastAttempt: Date?
    var nextScheduled: Date?
    var lastError: String?
    var lastFetchFailed: Bool
    var manualRefreshRequest: Date?
    var manualRefreshIsPending: Bool
    var rawJSON: String?

    // Coordinates the last fetch actually used
    var latitude: Double
    var longitude: Double
    var accuracy: Double?

    // Shape of the saved forecast on disk
    var cacheFetchedAt: Date?
    var cacheTimezone: String?
    var cachedDayCount: Int
    var upcomingDayCount: Int
    var cacheFirstDay: Date?
    var cacheLastDay: Date?
    var cacheLocationName: String?
    var cacheLatitude: Double?
    var cacheLongitude: Double?

    // Values the user configures through the intent
    var apiKey: String
    var temperatureUnit: String
    var usesCustomLocation: Bool

    // GitHub fetch timing and its last result
    var gitHubUsername: String
    var gitHubToken: String
    var gitHubLastSuccess: Date?
    var gitHubLastAttempt: Date?
    var gitHubLastFetchFailed: Bool

    // Flights fetch timing plus how many planes survived each stage
    var flightsLastSuccess: Date?
    var flightsLastAttempt: Date?
    var flightsNextScheduled: Date?
    var flightsLastFetchFailed: Bool
    var flightsNearbyCount: Int
    var flightsLookupCount: Int
    var flightsShownCount: Int

    // Pedometer query timing plus what the device is willing to report
    var pedometerLastSuccess: Date?
    var pedometerLastAttempt: Date?
    var pedometerNextScheduled: Date?
    var pedometerLastFetchFailed: Bool
    var pedometerAvailable: Bool
    var pedometerAuthorization: String

    // Shape of the pedometer cache that fills the widget in when a query is refused
    var pedometerCacheSavedAt: Date?
    var pedometerCacheByteCount: Int?
    var pedometerCacheSteps: Int?
    var pedometerCacheMiles: Double?
    var pedometerCacheFloors: Int?

    // What the Audio widget's last button press managed to do
    var audioLastAttempt: Date?
    var audioLastAction: String?
    var audioLastSessionError: String?
    var audioLastPlayerError: String?
    var audioLastStarted: Bool

    // Shape of the GitHub cache that keeps the widget populated between fetches
    var gitHubCacheSavedAt: Date?
    var gitHubCacheByteCount: Int?
    var gitHubCacheLogin: String?
    var gitHubCacheWeekCount: Int?
    var gitHubCacheFailed: Bool?

    // Shape of the flights cache that keeps the widget populated between fetches
    var flightsCacheSavedAt: Date?
    var flightsCacheByteCount: Int?
    var flightsCacheLocation: String?
    var flightsCacheFlightCount: Int?
    var flightsCacheFailed: Bool?

    // Counters behind the Achievements widget's badges
    var usageTaps: Int
    var usageActiveDays: Int
    var usageLastActiveDay: Int
    var usageWidgetsAdded: Int

    // Saved state for the widgets that play out entirely on the home screen
    var calculator: CalculatorState
    var rps: RPSState
    var countValue: Int
    var countLastReset: Date?

    // Values with no home in a formatted section above
    var locationAddress: String
    var lastURL: String?
    var cacheByteCount: Int?
    var note: String

    // Read every value in one pass so the page never mixes old and new state
    static func capture() -> WeatherDebugSnapshot {
        let defaults = SharedStore.defaults
        let cache = WeatherCache.load()
        let now = Date()
        let upcoming = cache?.upcomingDays(asOf: now) ?? []

        // Read each cache past its expiry since an aged out entry still explains what the widget is showing
        let gitHubStored = gitHubCache.stored()
        let flightsStored = flightsCache.stored()
        let pedometerStored = pedometerCache.stored()

        return WeatherDebugSnapshot(
            lastSuccess: SharedStore.weatherLastSuccess,
            lastAttempt: SharedStore.weatherLastAttempt,
            nextScheduled: SharedStore.weatherNextScheduled,
            lastError: SharedStore.weatherLastError,
            lastFetchFailed: SharedStore.weatherLastFetchFailed,
            manualRefreshRequest: SharedStore.weatherManualRefreshRequest,
            manualRefreshIsPending: SharedStore.weatherManualRefreshIsPending,
            rawJSON: SharedStore.weatherRawJSON,
            latitude: SharedStore.weatherLatitude,
            longitude: SharedStore.weatherLongitude,
            accuracy: defaults.object(forKey: SharedStore.WeatherKey.accuracy) as? Double,
            cacheFetchedAt: cache?.fetchedAt,
            cacheTimezone: cache?.timezone,
            cachedDayCount: cache?.daily.count ?? 0,
            upcomingDayCount: upcoming.count,
            cacheFirstDay: cache?.daily.first.map { Date(timeIntervalSince1970: TimeInterval($0.dt)) },
            cacheLastDay: cache?.daily.last.map { Date(timeIntervalSince1970: TimeInterval($0.dt)) },
            cacheLocationName: cache?.locationName,
            cacheLatitude: cache?.latitude,
            cacheLongitude: cache?.longitude,
            apiKey: SharedStore.weatherAPIKey,
            temperatureUnit: SharedStore.weatherTemperatureUnit,
            usesCustomLocation: SharedStore.weatherUsesCustomLocation,
            gitHubUsername: SharedStore.gitHubUsername,
            gitHubToken: SharedStore.gitHubToken,
            gitHubLastSuccess: SharedStore.gitHubLastSuccess,
            gitHubLastAttempt: SharedStore.gitHubLastAttempt,
            gitHubLastFetchFailed: SharedStore.gitHubLastFetchFailed,
            flightsLastSuccess: SharedStore.flightsLastSuccess,
            flightsLastAttempt: SharedStore.flightsLastAttempt,
            flightsNextScheduled: SharedStore.flightsNextScheduled,
            flightsLastFetchFailed: SharedStore.flightsLastFetchFailed,
            flightsNearbyCount: SharedStore.flightsNearbyCount,
            flightsLookupCount: SharedStore.flightsLookupCount,
            flightsShownCount: SharedStore.flightsShownCount,
            pedometerLastSuccess: SharedStore.pedometerLastSuccess,
            pedometerLastAttempt: SharedStore.pedometerLastAttempt,
            pedometerNextScheduled: SharedStore.pedometerNextScheduled,
            pedometerLastFetchFailed: SharedStore.pedometerLastFetchFailed,
            pedometerAvailable: PedometerService.isAvailable,
            pedometerAuthorization: PedometerService.authorizationDescription,
            pedometerCacheSavedAt: pedometerStored?.savedAt,
            pedometerCacheByteCount: pedometerCache.storedByteCount,
            pedometerCacheSteps: pedometerStored?.value.steps,
            pedometerCacheMiles: pedometerStored?.value.miles,
            pedometerCacheFloors: pedometerStored?.value.floors,
            audioLastAttempt: SharedStore.audioLastAttempt,
            audioLastAction: SharedStore.audioLastAction,
            audioLastSessionError: SharedStore.audioLastSessionError,
            audioLastPlayerError: SharedStore.audioLastPlayerError,
            audioLastStarted: SharedStore.audioLastStarted,
            gitHubCacheSavedAt: gitHubStored?.savedAt,
            gitHubCacheByteCount: gitHubCache.storedByteCount,
            gitHubCacheLogin: gitHubStored?.value.login,
            gitHubCacheWeekCount: gitHubStored?.value.weeks.count,
            gitHubCacheFailed: gitHubStored?.value.failed,
            flightsCacheSavedAt: flightsStored?.savedAt,
            flightsCacheByteCount: flightsCache.storedByteCount,
            flightsCacheLocation: flightsStored?.value.location,
            flightsCacheFlightCount: flightsStored?.value.flights.count,
            flightsCacheFailed: flightsStored?.value.failed,
            usageTaps: SharedStore.usageTaps,
            usageActiveDays: SharedStore.usageActiveDays,
            usageLastActiveDay: SharedStore.usageLastActiveDay,
            usageWidgetsAdded: SharedStore.usageWidgetsAdded,
            calculator: CalculatorStore.state,
            rps: RPSStore.state,
            countValue: EventCounter.storedValue(id: EventCounter.placeholder.id),
            countLastReset: SharedStore.countLastReset,
            locationAddress: SharedStore.locationAddress,
            lastURL: SharedStore.weatherLastURL,
            cacheByteCount: defaults.data(forKey: SharedStore.WeatherKey.cache)?.count,
            note: SharedStore.note
        )
    }

    // Report whether the live reading is still inside its three hour window
    var currentReadingIsFresh: Bool? {
        guard let fetchedAt = cacheFetchedAt else { return nil }
        return Date().timeIntervalSince(fetchedAt) <= WeatherFreshness.currentWeatherMaxAge
    }
}

// MARK: Formatting

// Format dates and secrets one way so every page prints them identically
enum DebugFormat {
    // Print the full date and time when the exact moment matters
    static func absolute(_ date: Date?) -> String {
        guard let date = date else { return "Never" }
        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        formatter.timeStyle = .medium
        return formatter.string(from: date)
    }

    // Print just the day for values that only resolve to a date
    static func day(_ date: Date?) -> String {
        guard let date = date else { return "—" }
        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        formatter.timeStyle = .none
        return formatter.string(from: date)
    }

    // Print how long ago something happened in words
    static func relative(_ date: Date?) -> String {
        guard let date = date else { return "never" }
        let formatter = RelativeDateTimeFormatter()
        formatter.unitsStyle = .full
        return formatter.localizedString(for: date, relativeTo: Date())
    }

    // Pair both forms since each answers a different question at a glance
    static func stamp(_ date: Date?) -> String {
        guard let date = date else { return "Never" }
        return "\(absolute(date))  (\(relative(date)))"
    }

    // Report when a stored entry ages out so an empty widget explains itself
    static func expiry(_ savedAt: Date?, maximumAge: TimeInterval) -> String {
        guard let savedAt = savedAt else { return "—" }
        return stamp(savedAt.addingTimeInterval(maximumAge))
    }

    // Turn the stored day number back into a date since the raw count means nothing on its own
    static func dayNumber(_ dayNumber: Int) -> String {
        guard dayNumber > 0, let date = SharedStore.date(forLocalDayNumber: dayNumber) else { return "Never" }
        return day(date)
    }

    // Print a stored number in full since a rounded coordinate hides a bad fix
    static func exact(_ value: Double) -> String {
        String(value)
    }

    // Shorten a long stored string so a single value cannot fill the page
    static func compact(_ value: String, limit: Int = 120) -> String {
        guard value.count > limit else { return value }
        return value.prefix(limit) + "… (\(value.count) chars)"
    }

    // Treat the intent's default placeholder as unset since that is what an unconfigured widget stores
    static func maskedKey(_ key: String, placeholder: String = "API Key") -> String {
        let trimmed = key.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed != placeholder else { return "Not set" }
        guard trimmed.count > 8 else { return String(repeating: "•", count: trimmed.count) }
        return trimmed.prefix(4) + String(repeating: "•", count: max(4, trimmed.count - 8)) + trimmed.suffix(4)
    }
}

// MARK: Debug Popover

// Report runtime state only so this page never repeats a value that Settings already shows
struct WeatherDebugView: View {
    @Environment(\.dismiss) private var dismiss

    @State private var snapshot = WeatherDebugSnapshot.capture()
    @State private var showingRawJSON = false
    @State private var refreshMessage: String?

    var body: some View {
        NavigationStack {
            List {
                Section {
                    LabeledRow("Last Success", DebugFormat.stamp(snapshot.lastSuccess))
                    LabeledRow("Last Attempt", DebugFormat.stamp(snapshot.lastAttempt))
                    LabeledRow("Next Scheduled", DebugFormat.stamp(snapshot.nextScheduled))
                    LabeledRow("Manual Request", DebugFormat.stamp(snapshot.manualRefreshRequest))

                    HStack {
                        Text("Manual Status")
                        Spacer()
                        if snapshot.manualRefreshRequest == nil {
                            Text("Never").foregroundStyle(.secondary)
                        } else {
                            Text(snapshot.manualRefreshIsPending ? "Pending" : "Served")
                                .foregroundStyle(snapshot.manualRefreshIsPending ? .orange : .green)
                        }
                    }

                    HStack {
                        Text("Last Result")
                        Spacer()
                        Text(snapshot.lastFetchFailed ? "Failed" : "Succeeded")
                            .foregroundStyle(snapshot.lastFetchFailed ? .red : .green)
                    }

                    if let error = snapshot.lastError {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Last Error")
                            Text(error)
                                .font(.system(size: 13, design: .monospaced))
                                .foregroundStyle(.red)
                        }
                    }

                    // Show the request itself since the key is already redacted on the way in
                    if let lastURL = snapshot.lastURL {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Request URL")
                            Text(lastURL)
                                .font(.system(size: 12, design: .monospaced))
                                .foregroundStyle(.secondary)
                                .textSelection(.enabled)
                        }
                    }
                } header: {
                    Text("Weather Fetch Timing")
                } footer: {
                    Text("Next Scheduled is what the widget asked WidgetKit for, not a promise. Request URL is from the last success, with the key stripped out.")
                }

                Section {
                    // Report the blob itself so a stored but unreadable cache is not mistaken for a missing one
                    LabeledRow("Stored Size", snapshot.cacheByteCount.map { "\($0) bytes" } ?? "Not stored")
                    LabeledRow("Fetched At", DebugFormat.stamp(snapshot.cacheFetchedAt))
                    LabeledRow("Timezone", snapshot.cacheTimezone ?? "—")
                    LabeledRow("Days Stored", "\(snapshot.cachedDayCount)")
                    LabeledRow("Days Still Usable", "\(snapshot.upcomingDayCount)")
                    LabeledRow("First Day", DebugFormat.day(snapshot.cacheFirstDay))
                    LabeledRow("Last Day", DebugFormat.day(snapshot.cacheLastDay))
                    LabeledRow("Location Shown", snapshot.cacheLocationName ?? "—")
                    LabeledRow("Coords Shown", {
                        guard let lat = snapshot.cacheLatitude, let lon = snapshot.cacheLongitude else { return "—" }
                        return String(format: "%.2f, %.2f", lat, lon)
                    }())

                    HStack {
                        Text("Current Reading")
                        Spacer()
                        switch snapshot.currentReadingIsFresh {
                        case .some(true):
                            Text("Fresh").foregroundStyle(.green)
                        case .some(false):
                            Text("Outdated").foregroundStyle(.orange)
                        case nil:
                            Text("None").foregroundStyle(.secondary)
                        }
                    }
                } header: {
                    Text("Weather Cache")
                } footer: {
                    Text("Days Still Usable drops on its own as days pass. The location shown is the one baked into the saved copy, not where you are now.")
                }

                Section {
                    LabeledRow("Last Success", DebugFormat.stamp(snapshot.gitHubLastSuccess))
                    LabeledRow("Last Attempt", DebugFormat.stamp(snapshot.gitHubLastAttempt))

                    HStack {
                        Text("Last Result")
                        Spacer()
                        Text(snapshot.gitHubLastFetchFailed ? "Failed" : "Succeeded")
                            .foregroundStyle(snapshot.gitHubLastFetchFailed ? .red : .green)
                    }
                } header: {
                    Text("GitHub Fetch Timing")
                } footer: {
                    Text("Nothing is scheduled here because the widget asks for a reload an hour out rather than storing a time.")
                }

                Section {
                    CacheStatusRow(savedAt: snapshot.gitHubCacheSavedAt, maximumAge: gitHubCache.maximumAge)
                    LabeledRow("Stored Size", snapshot.gitHubCacheByteCount.map { "\($0) bytes" } ?? "Not stored")
                    LabeledRow("Saved At", DebugFormat.stamp(snapshot.gitHubCacheSavedAt))
                    LabeledRow("Expires At", DebugFormat.expiry(snapshot.gitHubCacheSavedAt, maximumAge: gitHubCache.maximumAge))

                    // Name whose data is cached since changing the username leaves the old profile on screen
                    LabeledRow("Cached User", snapshot.gitHubCacheLogin ?? "—")
                    LabeledRow("Weeks Stored", snapshot.gitHubCacheWeekCount.map { "\($0)" } ?? "—")
                } header: {
                    Text("GitHub Cache")
                } footer: {
                    Text("Cached User is whose graph is stored, so changing the username leaves the old account here until the next success. An expired copy is dropped rather than shown.")
                }

                Section {
                    LabeledRow("Last Success", DebugFormat.stamp(snapshot.flightsLastSuccess))
                    LabeledRow("Last Attempt", DebugFormat.stamp(snapshot.flightsLastAttempt))
                    LabeledRow("Next Scheduled", DebugFormat.stamp(snapshot.flightsNextScheduled))

                    HStack {
                        Text("Last Result")
                        Spacer()
                        Text(snapshot.flightsLastFetchFailed ? "Failed" : "Succeeded")
                            .foregroundStyle(snapshot.flightsLastFetchFailed ? .red : .green)
                    }

                    LabeledRow("Aircraft Nearby", "\(snapshot.flightsNearbyCount)")
                    LabeledRow("Route Lookups", "\(snapshot.flightsLookupCount)")
                    LabeledRow("Flights Shown", "\(snapshot.flightsShownCount)")
                } header: {
                    Text("Nearby Flights Fetch Timing")
                } footer: {
                    Text("The counts narrow at each step: aircraft in range, then airline callsigns worth a route lookup, then the ones that fit the widget.")
                }

                Section {
                    CacheStatusRow(savedAt: snapshot.flightsCacheSavedAt, maximumAge: flightsCache.maximumAge)
                    LabeledRow("Stored Size", snapshot.flightsCacheByteCount.map { "\($0) bytes" } ?? "Not stored")
                    LabeledRow("Saved At", DebugFormat.stamp(snapshot.flightsCacheSavedAt))
                    LabeledRow("Expires At", DebugFormat.expiry(snapshot.flightsCacheSavedAt, maximumAge: flightsCache.maximumAge))
                    LabeledRow("Location", snapshot.flightsCacheLocation ?? "—")
                    LabeledRow("Flights Stored", snapshot.flightsCacheFlightCount.map { "\($0)" } ?? "—")
                } header: {
                    Text("Nearby Flights Cache")
                } footer: {
                    Text("Location is where the search ran from, so a copy saved elsewhere is no longer what is overhead.")
                }

                Section {
                    LabeledRow("Last Button", snapshot.audioLastAction ?? "None")
                    LabeledRow("Last Press", DebugFormat.stamp(snapshot.audioLastAttempt))

                    HStack {
                        Text("Last Result")
                        Spacer()
                        if snapshot.audioLastAttempt == nil {
                            Text("None").foregroundStyle(.secondary)
                        } else {
                            Text(snapshot.audioLastStarted ? "Playing" : "Silent")
                                .foregroundStyle(snapshot.audioLastStarted ? .green : .red)
                        }
                    }

                    // Name the refusal outright since the widget itself has no room to show one
                    if let error = snapshot.audioLastSessionError {
                        LabeledRow("Session Error", error)
                    }

                    if let error = snapshot.audioLastPlayerError {
                        LabeledRow("Player Error", error)
                    }
                } header: {
                    Text("Audio Widget Playback")
                } footer: {
                    Text("A session error means another app holds the audio; a player error means the sound itself failed. The widget cannot report either.")
                }

                Section {
                    LabeledRow("Last Success", DebugFormat.stamp(snapshot.pedometerLastSuccess))
                    LabeledRow("Last Attempt", DebugFormat.stamp(snapshot.pedometerLastAttempt))
                    LabeledRow("Next Scheduled", DebugFormat.stamp(snapshot.pedometerNextScheduled))

                    HStack {
                        Text("Last Result")
                        Spacer()
                        Text(snapshot.pedometerLastFetchFailed ? "Failed" : "Succeeded")
                            .foregroundStyle(snapshot.pedometerLastFetchFailed ? .red : .green)
                    }

                    // Separate a device that cannot count steps from one that has only been told not to
                    HStack {
                        Text("Step Counting")
                        Spacer()
                        Text(snapshot.pedometerAvailable ? "Available" : "Unavailable")
                            .foregroundStyle(snapshot.pedometerAvailable ? .green : .red)
                    }

                    LabeledRow("Motion Access", snapshot.pedometerAuthorization)
                } header: {
                    Text("Pedometer Query Timing")
                } footer: {
                    Text("Step Counting is whether the hardware can answer at all, separate from Motion Access. A denial can only be undone in Settings.")
                }

                Section {
                    CacheStatusRow(savedAt: snapshot.pedometerCacheSavedAt, maximumAge: pedometerCache.maximumAge)
                    LabeledRow("Stored Size", snapshot.pedometerCacheByteCount.map { "\($0) bytes" } ?? "Not stored")
                    LabeledRow("Saved At", DebugFormat.stamp(snapshot.pedometerCacheSavedAt))
                    LabeledRow("Expires At", DebugFormat.expiry(snapshot.pedometerCacheSavedAt, maximumAge: pedometerCache.maximumAge))
                    LabeledRow("Steps Stored", snapshot.pedometerCacheSteps.map { "\($0)" } ?? "—")
                    LabeledRow("Miles Stored", snapshot.pedometerCacheMiles.map { String(format: "%.2f", $0) } ?? "—")
                    LabeledRow("Floors Stored", snapshot.pedometerCacheFloors.map { "\($0)" } ?? "—")
                } header: {
                    Text("Pedometer Cache")
                } footer: {
                    Text("The last reading the device answered with. The widget only falls back to it when a query fails and the reading is still from today, since the counters start over at midnight.")
                }

                Section {
                    LabeledRow("Taps", "\(snapshot.usageTaps)")
                    LabeledRow("Days Active", "\(snapshot.usageActiveDays)")

                    // Spell out the day the counter last rolled over since it is stored as a bare day number
                    LabeledRow("Last Active Day", DebugFormat.dayNumber(snapshot.usageLastActiveDay))
                    LabeledRow("Widgets Added", "\(snapshot.usageWidgetsAdded)")
                } header: {
                    Text("Achievements Usage")
                } footer: {
                    Text("The counters behind the badges. Widgets Added is the highest number WidgetKit has ever reported, so removing a widget never takes a badge away.")
                }

                Section {
                    LabeledRow("Calculator Display", snapshot.calculator.display)
                    LabeledRow("Calculator Accumulator", snapshot.calculator.accumulator.map { DebugFormat.exact($0) } ?? "None")
                    LabeledRow("Calculator Pending", snapshot.calculator.pending ?? "None")
                    LabeledRow("Calculator Typing", snapshot.calculator.isTyping ? "Yes" : "No")
                    LabeledRow("Rock Paper Scissors You", snapshot.rps.player ?? "None")
                    LabeledRow("Rock Paper Scissors Opponent", snapshot.rps.opponent ?? "None")
                    LabeledRow("Count Value", "\(snapshot.countValue)")
                    LabeledRow("Count Last Reset", DebugFormat.stamp(snapshot.countLastReset))
                } header: {
                    Text("Interactive Widget State")
                } footer: {
                    Text("What each widget would resume from on its next reload. An unplayed widget reports its starting state rather than nothing at all.")
                }

                Section {
                    if snapshot.note.isEmpty {
                        Text("Empty")
                            .foregroundStyle(.secondary)
                    } else {
                        Text(DebugFormat.compact(snapshot.note))
                            .font(.system(size: 12, design: .monospaced))
                            .textSelection(.enabled)
                    }
                } header: {
                    Text("Shared Note")
                } footer: {
                    Text("What the Notes tab wrote into the \(SharedStore.suiteName) App Group container for the Notes widget to read.")
                }

                Section {
                    Button {
                        showingRawJSON = true
                    } label: {
                        Label("View Raw JSON", systemImage: "curlybraces")
                    }
                    .disabled(snapshot.rawJSON == nil)

                    Button {
                        WeatherRefreshCoordinator.requestRefresh(reason: "manual", force: true)
                        refreshMessage = "Refresh requested. Reload this page in a moment to see the result."
                        snapshot = .capture()
                    } label: {
                        Label("Fetch Now", systemImage: "arrow.clockwise")
                    }

                    if let refreshMessage = refreshMessage {
                        Text(refreshMessage)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                } footer: {
                    Text("A manual fetch asks WidgetKit to rebuild the timeline immediately, which is useful after travelling a long distance. WidgetKit rate limits reloads, so it may take a moment to take effect.")
                }
            }
            .navigationTitle("Debug")
            .navigationBarTitleDisplayMode(.inline)

            // Re-read the container on pull since fetching new data is what Fetch Now is for
            .refreshable {
                snapshot = .capture()
            }
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
            .navigationDestination(isPresented: $showingRawJSON) {
                RawJSONView(json: snapshot.rawJSON ?? "")
            }
        }
        .onAppear { snapshot = .capture() }
    }
}

// Show the untouched response body with a copy button for pasting elsewhere
struct RawJSONView: View {
    let json: String

    var body: some View {
        ScrollView([.vertical, .horizontal]) {
            Text(json)
                .font(.system(size: 11, design: .monospaced))
                .textSelection(.enabled)
                .padding()
        }
        .navigationTitle("Raw JSON")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    UIPasteboard.general.string = json
                } label: {
                    Image(systemName: "doc.on.doc")
                }
            }
        }
    }
}

// MARK: Settings

// Show configuration and human readable state while runtime diagnostics stay in Debug
struct SettingsView: View {
    @Environment(\.dismiss) private var dismiss

    @ObservedObject var networkMonitor: NetworkMonitor

    @State private var revealAPIKey = false
    @State private var revealGitHubToken = false
    @State private var snapshot = WeatherDebugSnapshot.capture()

    var body: some View {
        NavigationStack {
            List {
                Section {
                    HStack {
                        Text("OpenWeatherMap")
                        Spacer()
                        Text(revealAPIKey ? displayedKey : DebugFormat.maskedKey(snapshot.apiKey))
                            .font(.system(size: 13, design: .monospaced))
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.trailing)
                            .fixedSize(horizontal: false, vertical: true)
                            .textSelection(.enabled)
                    }

                    Toggle("Reveal Key", isOn: $revealAPIKey)

                    LabeledRow("Units", snapshot.temperatureUnit == "metric" ? "Celsius" : "Fahrenheit")
                } header: {
                    Text("Weather Widget")
                } footer: {
                    Text("These values come from the widget's own configuration. To change them, press and hold the Weather widget on your lock screen and choose Edit Widget.")
                }

                Section("Location") {
                    LabeledRow("Mode", snapshot.usesCustomLocation ? "Custom" : "Device GPS")

                    // Print what is stored rather than a rounded form since this is the only page that shows it
                    LabeledRow("Latitude", DebugFormat.exact(snapshot.latitude))
                    LabeledRow("Longitude", DebugFormat.exact(snapshot.longitude))
                    LabeledRow("Accuracy", snapshot.accuracy.map { "\(DebugFormat.exact($0)) m" } ?? "—")

                    // Show the app's detailed address since the widget's short caption already appears in Debug
                    LabeledRow("Address", snapshot.locationAddress)
                }

                Section("Network") {
                    HStack {
                        Text("Status")
                        Spacer()
                        Text(networkMonitor.isConnected ? "Connected" : "Offline")
                            .foregroundStyle(networkMonitor.isConnected ? .green : .red)
                    }
                    LabeledRow("Interface", networkMonitor.connectionType)

                    Button {
                        SettingsLauncher.openSettings()
                    } label: {
                        Label("Open Settings", systemImage: "gear")
                    }
                }

                Section {
                    HStack {
                        Text("Access Token")
                        Spacer()
                        Text(revealGitHubToken ? displayedGitHubToken : DebugFormat.maskedKey(snapshot.gitHubToken, placeholder: "GitHub (classic)"))
                            .font(.system(size: 13, design: .monospaced))
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.trailing)
                            .fixedSize(horizontal: false, vertical: true)
                            .textSelection(.enabled)
                    }

                    Toggle("Reveal Token", isOn: $revealGitHubToken)

                    LabeledRow("Username", snapshot.gitHubUsername.isEmpty ? "Not set" : snapshot.gitHubUsername)
                } header: {
                    Text("GitHub Widget")
                } footer: {
                    Text("Press and hold the GitHub widget on your home screen and choose Edit Widget to change these.")
                }

                Section {
                    LabeledRow("Weather Refresh", "Every 30 minutes")
                    LabeledRow("Weather Retry", "10 minutes after a failure")
                    LabeledRow("Current Reading Expires", "After 3 hours")
                    LabeledRow("GitHub Refresh", "Every hour")
                    LabeledRow("Nearby Flights Refresh", "Every 5 minutes")
                    LabeledRow("Pedometer Refresh", "Every 15 minutes")
                } header: {
                    Text("Refresh Policy")
                } footer: {
                    Text("The saved forecast is kept until its days run out, which is roughly a week. Only the current temperature is dropped once it is more than three hours old. Open the Debug page to see when the last fetch actually happened.")
                }
            }
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .onAppear {
            snapshot = .capture()
        }
    }

    // Reveal the stored key in full and treat the intent placeholder as unset
    private var displayedKey: String {
        let trimmed = snapshot.apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty || trimmed == "API Key" ? "Not set" : trimmed
    }

    // Reveal the stored token in full and treat the intent placeholder as unset
    private var displayedGitHubToken: String {
        let trimmed = snapshot.gitHubToken.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty || trimmed == "GitHub (classic)" ? "Not set" : trimmed
    }
}

// MARK: Launchers

// Try a list of URLs in order until one of them opens
enum CandidateOpener {
    // Mark an https candidate app only so iOS hands it to the app that claims it instead of opening Safari
    struct Candidate {
        let string: String
        let appOnly: Bool

        init(_ string: String, appOnly: Bool = false) {
            self.string = string
            self.appOnly = appOnly
        }
    }

    static func open(_ candidates: [Candidate], describing destination: String) {
        open(candidates, at: 0, describing: destination)
    }

    // Walk the candidates in order and move on only once iOS reports a failure
    private static func open(_ candidates: [Candidate], at index: Int, describing destination: String) {
        guard index < candidates.count else {
            print("Unable to open \(destination)")
            return
        }

        let candidate = candidates[index]

        guard let url = URL(string: candidate.string) else {
            open(candidates, at: index + 1, describing: destination)
            return
        }

        // An app only candidate fails rather than falling back to the browser, which lets the walk continue
        let options: [UIApplication.OpenExternalURLOptionsKey: Any] = candidate.appOnly ? [.universalLinksOnly: true] : [:]

        UIApplication.shared.open(url, options: options) { success in
            if !success {
                open(candidates, at: index + 1, describing: destination)
            }
        }
    }
}

// Open the system Settings app from inside this app
enum SettingsLauncher {
    // Ask for the root of Settings since panes stopped resolving and openSettingsURLString opens this app
    private static let rootCandidates = [
        CandidateOpener.Candidate("App-Prefs:"),
        CandidateOpener.Candidate("prefs:")
    ]

    static func openSettings() {
        CandidateOpener.open(rootCandidates, describing: "Settings")
    }
}

// Hand a widget tap off to the app that widget mirrors
enum CompanionAppLauncher {
    // Name the scheme each widget links with and the URLs that open its app
    private static let destinations: [String: (name: String, candidates: [CandidateOpener.Candidate])] = [
        "weatherwidget": ("Weather", [CandidateOpener.Candidate("weather://")]),
        "monthwidget": ("Calendar", [CandidateOpener.Candidate("calshow://")]),
        "calendarwidget": ("Calendar", [CandidateOpener.Candidate("calshow://")]),

        // Flightradar24 answers to its bundle identifier, and otherwise to the address its app claims
        "planeswidget": ("Flightradar24", [
            CandidateOpener.Candidate("se.resenatverket.FlightRadar24-Free://"),
            CandidateOpener.Candidate("https://www.flightradar24.com/", appOnly: true)
        ]),

        // Fitness answers to its launch scheme rather than to its name
        "stepswidget": ("Fitness", [CandidateOpener.Candidate("fitnessapp://")]), /// activitytoday:// opens it too

        "githubwidget": ("GitHub", [CandidateOpener.Candidate("github://")]),

        // Clock and Calculator answer to no scheme at all, so the helper shortcut is what opens them
        "calcwidget": ("Calculator", [helper(opening: "calc")]),
        "clockwidget": ("Clock", [helper(opening: "clock")]),
        "analogwidget": ("Clock", [helper(opening: "clock")]),
        "timerwidget": ("Clock", [helper(opening: "clock")])
    ]

    // Let one shortcut cover both by handing it the name of the app to open as its text input
    static let helperShortcutName = "Widget Opener"

    // The shortcut's iCloud link, which the Add page offers as a one tap install
    static let helperShortcutLink = "https://www.icloud.com/shortcuts/43c6af4dc15f480ea39cd422f7dc3688"

    private static func helper(opening target: String) -> CandidateOpener.Candidate {
        var components = URLComponents()
        components.scheme = "shortcuts"
        components.host = "run-shortcut"
        components.queryItems = [
            URLQueryItem(name: "name", value: helperShortcutName),
            URLQueryItem(name: "input", value: "text"),
            URLQueryItem(name: "text", value: target)
        ]

        return CandidateOpener.Candidate(components.string ?? "")
    }

    // Report whether the scheme was one of ours so the caller knows to stop routing the URL
    @discardableResult
    static func open(for scheme: String?) -> Bool {
        guard let scheme, let destination = destinations[scheme] else { return false }

        CandidateOpener.open(destination.candidates, describing: destination.name)
        return true
    }
}

// MARK: Shared Rows

// Pair a label with a trailing value so every settings and debug row lines up
struct LabeledRow: View {
    let label: String
    let value: String

    init(_ label: String, _ value: String) {
        self.label = label
        self.value = value
    }

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(label)
                .layoutPriority(1)
            Spacer(minLength: 12)
            Text(value)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.trailing)
                .fixedSize(horizontal: false, vertical: true)
                .textSelection(.enabled)
        }
    }
}

// Colour the three states a cache can be in the same way in every section
struct CacheStatusRow: View {
    let savedAt: Date?
    let maximumAge: TimeInterval

    var body: some View {
        HStack {
            Text("Status")
            Spacer()
            if let savedAt = savedAt {
                let isFresh = Date().timeIntervalSince(savedAt) <= maximumAge
                Text(isFresh ? "Fresh" : "Expired")
                    .foregroundStyle(isFresh ? .green : .orange)
            } else {
                Text("None")
                    .foregroundStyle(.secondary)
            }
        }
    }
}

// MARK: About

// Describe one widget for the About grid
struct WidgetSummary: Identifiable {
    let id = UUID()
    let name: String
    let icon: String
    let detail: String
}

// Keep every widget the app ships in one list so the page and its counts never drift
enum WidgetCatalog {
    static let homeScreen: [WidgetSummary] = [
        WidgetSummary(name: "Calculator", icon: "plus.forwardslash.minus", detail: "A working calculator that mirrors the default app."),
        WidgetSummary(name: "2048", icon: "square.grid.2x2", detail: "Play a full game of 2048 directly on your home screen."),
        WidgetSummary(name: "Audio", icon: "speaker.wave.2", detail: "Play and pause music directly in the background."),
        WidgetSummary(name: "Count", icon: "number", detail: "Interact with buttons to increment or reset a counter."),
        WidgetSummary(name: "Clock (Analog)", icon: "clock", detail: "Display one of three various analog clocks."),
        WidgetSummary(name: "Clock (Digital)", icon: "textformat.123", detail: "Display digital clocks shown in various formats."),
        WidgetSummary(name: "Timer", icon: "timer", detail: "Set a countdown by the minute, then press play to start."),
        WidgetSummary(name: "Pedometer", icon: "figure.walk", detail: "Shows your steps, miles, and floors climbed today."),
        WidgetSummary(name: "Birthday", icon: "birthday.cake", detail: "Shows a user's life progress based on their birthday."),
        WidgetSummary(name: "RPS Game", icon: "hand.raised", detail: "Throw against the widget and see who wins."),
        WidgetSummary(name: "Flights", icon: "airplane", detail: "Lists the three closest flights overhead."),
        WidgetSummary(name: "Month", icon: "calendar", detail: "Display the current month and page through the ones on either side."),
        WidgetSummary(name: "Moon", icon: "moonphase.waxing.gibbous", detail: "Shows the current moon phase and how much is lit."),
        WidgetSummary(name: "Progress", icon: "chart.bar", detail: "Shows how far you are through the day, week, month, and year."),
        WidgetSummary(name: "Input", icon: "keyboard", detail: "Displays inputted text that can be deep linked."),
        WidgetSummary(name: "Notes", icon: "note.text", detail: "Displays text you write in the app, updated live."),
        WidgetSummary(name: "Achievements", icon: "trophy", detail: "Track your use of these widgets and unlock badges for it."),
        WidgetSummary(name: "GitHub", icon: "chevron.left.forwardslash.chevron.right", detail: "Shows contribution graph and profile stats for a user."),
        WidgetSummary(name: "Live", icon: "play.rectangle", detail: "Plays a looping rickroll animation, which shouldn't be possible."),
        WidgetSummary(name: "Image", icon: "photo", detail: "Displays an extra large image of Minecraft.")
    ]

    static let lockScreen: [WidgetSummary] = [
        WidgetSummary(name: "Weather", icon: "cloud.sun", detail: "Displays a fancy 4-day weather forecast on your lock screen."),
        WidgetSummary(name: "Storage", icon: "internaldrive", detail: "Shows how much storage is free on your phone."),
        WidgetSummary(name: "Calendar", icon: "calendar", detail: "Shows this week between the last one and the next.")
    ]

    static var total: Int { homeScreen.count + lockScreen.count }
}

// Show each widget as a compact tile so the whole catalog fits on one screen
struct WidgetTile: View {
    let widget: WidgetSummary
    @Binding var selectedID: UUID?

    // Ease the longest names down a point so they still wrap to two comfortable lines
    private var nameFontSize: CGFloat { widget.name.count > 12 ? 10 : 11 }

    // Drive the popover from the shared selection so only one tile is ever open
    private var isSelected: Binding<Bool> {
        Binding(
            get: { selectedID == widget.id },
            set: { selectedID = $0 ? widget.id : nil }
        )
    }

    var body: some View {
        Button {
            selectedID = widget.id
        } label: {
            VStack(spacing: 6) {
                Image(systemName: widget.icon)
                    .font(.system(size: 20))
                    .foregroundStyle(.blue)

                    // Pin every glyph to one box so the names below them stay level
                    .frame(height: 24)

                Text(widget.name)
                    .font(.system(size: nameFontSize))
                    .foregroundStyle(.primary)

                    // Keep every name on one line so no tile reserves empty space
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                    .frame(height: 14)
            }

            // Center the fixed size pair so the block sits in the middle of a taller card
            .padding(.horizontal, 4)
            .frame(maxWidth: .infinity, minHeight: 64)
            .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 12))
            .contentShape(RoundedRectangle(cornerRadius: 12))
        }
        .buttonStyle(.plain)
        .popover(isPresented: isSelected) {
            VStack(alignment: .leading, spacing: 6) {
                Label(widget.name, systemImage: widget.icon)
                    .font(.system(size: 15, weight: .semibold))

                Text(widget.detail)
                    .font(.system(size: 13))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(14)
            .frame(width: 240)

            // Keep it an anchored popover on iPhone rather than adapting into a sheet
            .presentationCompactAdaptation(.popover)
        }
    }
}

// Lay the catalog out as a grid of tiles that open into a description on tap
struct AboutTab: View {
    @State private var selectedID: UUID?

    @Environment(\.horizontalSizeClass) private var sizeClass

    // Double the columns on wide windows so the tiles do not stretch
    private var columns: [GridItem] {
        Array(repeating: GridItem(.flexible(), spacing: 8), count: sizeClass == .regular ? 8 : 4)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                sectionHeader("Home Screen · \(WidgetCatalog.homeScreen.count)")

                LazyVGrid(columns: columns, spacing: 8) {
                    ForEach(WidgetCatalog.homeScreen) { widget in
                        WidgetTile(widget: widget, selectedID: $selectedID)
                    }
                }

                sectionHeader("Lock Screen · \(WidgetCatalog.lockScreen.count)")
                    .padding(.top, 16)

                LazyVGrid(columns: columns, spacing: 8) {
                    ForEach(WidgetCatalog.lockScreen) { widget in
                        WidgetTile(widget: widget, selectedID: $selectedID)
                    }
                }

                Spacer(minLength: 16)
            }

            // Pad the content rather than the ScrollView so the scroll indicator stays at the edge
            .padding(.horizontal, 20)
            .padding(.top, 4)
        }
    }

    // Style the uppercase divider above each group of tiles
    private func sectionHeader(_ title: String) -> some View {
        Text(title)
            .font(.system(size: 12, weight: .semibold))
            .foregroundStyle(.secondary)
            .textCase(.uppercase)
            .padding(.bottom, 8)
    }
}

// MARK: Content

// Host the five tabs and the state they share
struct ContentView: View {
    // The Input tab shows one feature at a time so neither half runs off the screen
    private enum InputSection: Hashable {
        case deepLink
        case notes
    }

    @State private var hiddenText: String?
    @State private var selectedTab: Int = 0
    @State private var note: String = ""
    @State private var inputSection: InputSection = .deepLink

    @StateObject private var locationManager = LocationManager()
    @StateObject private var networkMonitor = NetworkMonitor()

    @State private var locationCheckTimer: Timer?

    // Hold the pending reload so each keystroke can cancel the one before it
    @State private var noteReloadTask: Task<Void, Never>?
    @State private var mapCoordinate: CLLocationCoordinate2D?

    @State private var shouldUpdateMap: Bool = true

    @State private var showingDebug = false
    @State private var showingSettings = false
    @State private var showingNetworkAlert = false

    var body: some View {
        TabView(selection: $selectedTab) {
            aboutTab
                .tabItem { Label("About", systemImage: "square.grid.2x2") }
                .tag(0)

            addWidgetsTab
                .tabItem { Label("Add", systemImage: "plus.app") }
                .tag(1)

            locationTab
                .tabItem { Label("Location", systemImage: "location") }
                .tag(2)

            inputTab
                .tabItem { Label("Input", systemImage: "keyboard") }
                .tag(3)

            otherTab
                .tabItem { Label("Other", systemImage: "ellipsis.circle") }
                .tag(4)
        }
        .onOpenURL { url in
            // Keep the top of the Weather widget pointed at the Location page rather than the Weather app
            if url.scheme == "weatherwidget" && url.host != "apple" {
                selectedTab = 2
                return
            }

            // Bounce the widgets that mirror a stock app straight through to it
            if CompanionAppLauncher.open(for: url.scheme) {
                return
            }

            if url.scheme == "noteswidget" {
                note = SharedStore.note
                inputSection = .notes
                selectedTab = 3
                return
            }

            guard let urlComponents = URLComponents(url: url, resolvingAgainstBaseURL: false),
                  let queryItems = urlComponents.queryItems else {
                return
            }

            for queryItem in queryItems {
                if queryItem.name == "text", let text = queryItem.value {
                    // Take the value as it comes since queryItems has already decoded it once
                    hiddenText = text
                    inputSection = .deepLink
                    selectedTab = 3

                    DispatchQueue.main.asyncAfter(deadline: .now() + 3) {
                        hiddenText = nil
                    }
                }
            }
        }
        .onAppear {
            locationManager.checkLocationServices()
            DispatchQueue.main.async {
                _ = PreloadedMap.shared
            }

            // Catch the case where the device recovered while the app was closed
            WeatherRefreshCoordinator.refreshIfLastFetchFailed(reason: "app launched")

            // Keep the Achievements widget honest about today and how many widgets are installed
            SharedStore.recordActiveDay()
            SharedStore.refreshInstalledWidgetCount()

            // Ask for motion access here since the Pedometer widget cannot present a prompt itself
            PedometerService.requestAccess()
        }
    }

    // MARK: Tabs

    // List every widget the app ships
    private var aboutTab: some View {
        AboutTab()
            .pageChrome(title: "About", tag: 0, chrome: chrome)
    }

    // Parse the markdown here since interpolating a URL into a Text turns the destination into a format placeholder
    private var helperShortcutInstall: AttributedString {
        let markdown = "Add [\(CompanionAppLauncher.helperShortcutName)](\(CompanionAppLauncher.helperShortcutLink)) and keep the name it arrives with. Until it exists, those taps land in Shortcuts, while every other widget opens its app on its own."
        return (try? AttributedString(markdown: markdown)) ?? AttributedString(markdown)
    }

    // Walk through adding a widget to the home screen
    private var addWidgetsTab: some View {
        ScrollView {
            VStack(alignment: .leading) {
                Text("Widgets:")
                    .padding(.bottom, 8)
                    .font(.system(size: 18))

                HStack(alignment: .top, spacing: 12) {
                    Image("AddWidgets")
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .frame(width: 100)
                        .cornerRadius(8)

                    VStack(alignment: .leading, spacing: 4) {
                        Text("1. From the Home Screen, touch and hold on an empty area of your screen until the apps jiggle.")

                        Text("2. Tap the Edit button in the upper-left corner, the select the Add Widgets button.")

                        Text("3. Scroll down to the Custom Widgets app section and select your desired widget.")

                        Text("4. Add the widget, move it, then tap the Done button in the upper-right corner.")
                    }
                    .font(.system(size: 16))
                }
                .padding(.bottom, 8)

                Text("For more information, please visit Apple Support: https://support.apple.com/en-us/118610")
                    .font(.system(size: 16))
                    .padding(.bottom, 16)

                Text("Helper Shortcut:")
                    .padding(.bottom, 8)
                    .font(.system(size: 18))

                Text("Tapping a widget opens the app it mirrors. Clock and Calculator answer to no URL of their own, so those taps go through a shortcut instead.")
                    .padding(.bottom, 8)
                    .font(.system(size: 16))

                Group {
                    if !CompanionAppLauncher.helperShortcutLink.isEmpty {
                        Text(helperShortcutInstall)
                    } else {
                        Text("In [Shortcuts](https://apps.apple.com/app/shortcuts/id915249334), make one shortcut named `\(CompanionAppLauncher.helperShortcutName)` that takes Shortcut Input, opens Calculator when that input contains `calc`, and otherwise opens Clock. The name has to match exactly. Until it exists, those taps land in Shortcuts, while every other widget opens its app on its own.")
                    }
                }
                .font(.system(size: 16))
                .tint(.blue)

                Spacer()
            }
            .padding(.horizontal, 20)
            .padding(.top, 8)
        }
        .pageChrome(title: "Add", tag: 1, chrome: chrome)
    }

    // Show the live fix beside the map and the resolved address
    private var locationTab: some View {
        ScrollView {
            VStack(alignment: .leading) {
                Text(String(format: "Latitude: %.5f", locationManager.latitude))
                    .padding(.bottom, 8)
                    .font(.system(size: 16))

                Text(String(format: "Longitude: %.5f", locationManager.longitude))
                    .padding(.bottom, 8)
                    .font(.system(size: 16))

                Text(String(format: "Accuracy: %.0f meters", locationManager.accuracy))
                    .padding(.bottom, 8)
                    .font(.system(size: 16))

                MapView(coordinate: mapCoordinate ?? CLLocationCoordinate2D(latitude: locationManager.latitude, longitude: locationManager.longitude))
                    .frame(height: 320)
                    .cornerRadius(8)
                    .padding(.bottom, 10)

                if !networkMonitor.isConnected {
                    Text("No Internet Connection")
                        .padding(.bottom, 8)
                        .font(.system(size: 16))
                } else {
                    ForEach(Array(locationManager.locationString.components(separatedBy: "\n").enumerated()), id: \.offset) { _, line in
                        Text(line)
                            .padding(.bottom, 8)
                            .font(.system(size: 16))
                    }
                }

                Spacer()
            }
            .padding(.horizontal, 20)
            .padding(.top, 8)
        }
        .pageChrome(title: "Location", tag: 2, chrome: chrome)
        .onAppear {
            startLocationCheckTimer()
            pinMap()
        }
        .onChange(of: locationManager.hasFix) { pinMap() }
        .onDisappear {
            stopLocationCheckTimer()
        }
    }

    // Hold the map on the first real fix so it never stays on the default spot
    private func pinMap() {
        guard shouldUpdateMap, locationManager.hasFix else { return }
        mapCoordinate = CLLocationCoordinate2D(latitude: locationManager.latitude, longitude: locationManager.longitude)
        shouldUpdateMap = false
    }

    // Switch between the deep link and notes demonstrations
    private var inputTab: some View {
        ScrollView {
            VStack(alignment: .leading) {
                Picker("Section", selection: $inputSection) {
                    Text("Deep Link").tag(InputSection.deepLink)
                    Text("Notes").tag(InputSection.notes)
                }
                .pickerStyle(.segmented)
                .padding(.bottom, 16)

                switch inputSection {
                case .deepLink:
                    deepLinkSection
                case .notes:
                    notesSection
                }

                Spacer()
            }
            .padding(.horizontal, 20)
            .padding(.top, 8)
        }
        .pageChrome(title: "Input", tag: 3, chrome: chrome)
        .onAppear {
            note = SharedStore.note
        }
    }

    // Receive the text the Input widget deep links over
    private var deepLinkSection: some View {
        VStack(alignment: .leading) {
            Text("A deep link is a URL that opens straight to a specific place inside an app. The Input widget builds one from your text and sends it to the box below, which clears itself after three seconds.")
                .padding(.bottom, 8)
                .font(.system(size: 16))

            DeepLinkValueView(text: hiddenText)
                .padding(.bottom, 8)

            Text("Add the Input widget to your home screen. Press and hold on the widget to edit the input text. Finally tap on the widget to have the text be deep linked to here.")
                .font(.system(size: 16))
        }
    }

    // Send the typed text back out to the Notes widget
    private var notesSection: some View {
        VStack(alignment: .leading) {
            Text("Type below and it appears live in the Notes widget on your home screen. This is the reverse of a deep link: instead of the widget sending text to the app, the app sends text to the widget.")
                .padding(.bottom, 8)
                .font(.system(size: 16))

            TextField("Type a note…", text: $note)
                .padding(12)
                .background(Color(.secondarySystemBackground))
                .cornerRadius(8)
                .font(.system(size: 18))
                .submitLabel(.done)
                .onChange(of: note) { _, newValue in
                    // Write straight away since only the reload is worth waiting on
                    SharedStore.note = newValue

                    // Let the typing settle first since WidgetKit only grants a few dozen reloads a day
                    noteReloadTask?.cancel()
                    noteReloadTask = Task {
                        try? await Task.sleep(for: .seconds(1.0))
                        guard !Task.isCancelled else { return }
                        WidgetCenter.shared.reloadTimelines(ofKind: SharedStore.notesWidgetKind)
                    }
                }

            HStack {
                Button(action: { note = "" }) {
                    Text("Clear")
                        .font(.headline)
                }
                .buttonStyle(.glass)
                .disabled(note.isEmpty)

                Spacer()

                Text("\(note.count) characters")
                    .font(.system(size: 14))
                    .foregroundColor(.secondary)
            }
            .padding(.top, 8)

            Text("Add the Notes widget to your home screen to see it update. Tapping the widget brings you back to this page.")
                .padding(.top, 8)
                .font(.system(size: 16))
        }
    }

    // Collect the app icons and the two API key instructions
    private var otherTab: some View {
        ScrollView {
            VStack(alignment: .leading) {
                Text("App Icons:")
                    .padding(.bottom, 8)
                    .font(.system(size: 18))

                Text("Updated to support the new iOS 26 rendering modes, including light, dark, clear, and tinted.")
                    .padding(.bottom, 8)
                    .font(.system(size: 16))

                HStack(spacing: 16) {
                    Image("IconLight")
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .frame(height: 80)

                    Image("IconDark")
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .frame(height: 80)

                    Image("IconTinted")
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .frame(height: 80)
                }
                .padding(.bottom, 16)

                Text("API Keys:")
                    .padding(.bottom, 8)
                    .font(.system(size: 18))

                Text("The Weather and GitHub widgets need your own free key. Press and hold the widget to paste it in.")
                    .padding(.bottom, 8)
                    .font(.system(size: 16))

                VStack(alignment: .leading, spacing: 8) {
                    Text("Weather - Sign up at [openweathermap.org](https://home.openweathermap.org/users/sign_up), subscribe to the free One Call API 3.0 plan (requires a credit card), then copy your key from the API keys tab.")

                    Text("GitHub - On [github.com](https://github.com/settings/tokens), generate a classic token with the `read:user` and `read:org` scopes and copy it as its only shown once, then paste it into the widget along with your username.")
                }
                .font(.system(size: 16))
                .tint(.blue)
                .padding(.bottom, 8)

                Spacer()
            }
            .padding(.horizontal, 20)
            .padding(.top, 8)
        }
        .pageChrome(title: "Other", tag: 4, chrome: chrome)
    }

    // Hand every tab the same set of bindings so the toolbar is declared once
    private var chrome: PageChrome.Configuration {
        PageChrome.Configuration(
            isOffline: !networkMonitor.isConnected,
            showingSettings: $showingSettings,
            showingDebug: $showingDebug,
            showingNetworkAlert: $showingNetworkAlert,
            networkMonitor: networkMonitor,
            selectedTab: selectedTab
        )
    }

    // Poll for authorization changes since the delegate stays quiet while Settings is open
    private func startLocationCheckTimer() {
        locationCheckTimer = Timer.scheduledTimer(withTimeInterval: 3.0, repeats: true) { _ in
            locationManager.checkLocationServices()
        }
    }

    private func stopLocationCheckTimer() {
        locationCheckTimer?.invalidate()
        locationCheckTimer = nil
    }
}

// MARK: Page Chrome

// Wrap each tab in its own navigation bar so the settings and debug buttons get real toolbar slots
struct PageChrome: ViewModifier {
    struct Configuration {
        let isOffline: Bool
        let showingSettings: Binding<Bool>
        let showingDebug: Binding<Bool>
        let showingNetworkAlert: Binding<Bool>
        let networkMonitor: NetworkMonitor
        let selectedTab: Int
    }

    let title: String
    let tag: Int
    let configuration: Configuration

    private var isActive: Bool { configuration.selectedTab == tag }

    // Route the bindings through the active tab only so several tabs never present at once
    private func scoped(_ source: Binding<Bool>) -> Binding<Bool> {
        Binding(
            get: { isActive && source.wrappedValue },
            set: { source.wrappedValue = $0 }
        )
    }

    func body(content: Content) -> some View {
        NavigationStack {
            content
                .navigationTitle(title)
                .navigationBarTitleDisplayMode(.large)
                .toolbar {
                    ToolbarItem(placement: .topBarLeading) {
                        Button {
                            configuration.showingSettings.wrappedValue = true
                        } label: {
                            Image(systemName: "gearshape")
                        }
                        .sheet(isPresented: scoped(configuration.showingSettings)) {
                            SettingsView(networkMonitor: configuration.networkMonitor)
                        }
                    }

                    if configuration.isOffline {
                        ToolbarItem(placement: .topBarLeading) {
                            Button {
                                configuration.showingNetworkAlert.wrappedValue = true
                            } label: {
                                Image(systemName: "wifi.slash")
                            }
                            .tint(.red)
                        }
                    }

                    ToolbarItem(placement: .topBarTrailing) {
                        Button {
                            configuration.showingDebug.wrappedValue = true
                        } label: {
                            Image(systemName: "ladybug")
                        }
                        .sheet(isPresented: scoped(configuration.showingDebug)) {
                            WeatherDebugView()
                        }
                    }
                }
                .alert("No Internet Connection", isPresented: scoped(configuration.showingNetworkAlert)) {
                    Button("Open Settings") {
                        SettingsLauncher.openSettings()
                    }
                    Button("Dismiss", role: .cancel) { }
                } message: {
                    Text("Your device isn't connected to the internet. To view the most updated weather in the lock screen widget, turn off Airplane mode or connect to a Wi-Fi/cellular network.\n\nThe saved forecast stays on screen in the meantime, though the current temperature drops off after three hours.")
                }
        }
    }
}

// Apply the page chrome without spelling the modifier out at every call site
extension View {
    func pageChrome(title: String, tag: Int, chrome: PageChrome.Configuration) -> some View {
        modifier(PageChrome(title: title, tag: tag, configuration: chrome))
    }
}

// Set the received text apart from the surrounding prose so it reads as a value rather than a sentence
struct DeepLinkValueView: View {
    let text: String?

    var body: some View {
        Text(text ?? "<null>")
            .font(.system(size: 17, weight: text == nil ? .regular : .semibold, design: .monospaced))
            .foregroundStyle(text == nil ? Color.secondary : Color.blue)
            .textSelection(.enabled)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.vertical, 12)
            .padding(.horizontal, 14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 10)
                    .fill(Color(.secondarySystemBackground))
            )
            .animation(.easeInOut(duration: 0.2), value: text)
    }
}

// Build the map once and reuse it so the Location tab does not stutter on first open
final class PreloadedMap {
    static let shared = PreloadedMap()
    let mapView: MKMapView

    private init() {
        mapView = MKMapView()
        mapView.showsUserLocation = true
        mapView.showsUserTrackingButton = true
    }
}

// Bridge MKMapView into SwiftUI and keep it centered on the current fix
struct MapView: UIViewRepresentable {
    var coordinate: CLLocationCoordinate2D

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    // Hand back the shared map so the view is never rebuilt
    func makeUIView(context: Context) -> MKMapView {
        return PreloadedMap.shared.mapView
    }

    // Animate to each new coordinate once the opening region has been set
    func updateUIView(_ uiView: MKMapView, context: Context) {
        uiView.setRegion(MKCoordinateRegion(
            center: coordinate,
            span: MKCoordinateSpan(latitudeDelta: 0.1, longitudeDelta: 0.1)
        ), animated: context.coordinator.didSetInitialRegion)
        context.coordinator.didSetInitialRegion = true
    }

    // Remember whether the opening region is set so the first jump is not animated
    class Coordinator {
        var didSetInitialRegion = false
    }
}

#Preview {
    ContentView()
}
