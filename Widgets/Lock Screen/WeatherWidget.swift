//
//  WeatherWidget.swift
//  CustomWidgets
//
//  Created by Sachin Agrawal on 6/24/24.
//

import WidgetKit
import SwiftUI
import Charts
import MapKit
import CoreLocation
import Combine
import AppIntents

// Carry the OpenWeatherMap units parameter as the raw value so the URL can use it directly
enum TemperatureUnit: String, AppEnum {
    case celsius = "metric"
    case fahrenheit = "imperial"

    static var typeDisplayRepresentation = TypeDisplayRepresentation(name: "Temperature Unit")

    // Name the cases for the edit sheet since the raw values are API terms
    static var caseDisplayRepresentations: [TemperatureUnit: DisplayRepresentation] = [
        .celsius: DisplayRepresentation(title: "Celsius"),
        .fahrenheit: DisplayRepresentation(title: "Fahrenheit")
    ]
}

// Collect everything the user can set when editing the widget
struct UnitAppIntent: WidgetConfigurationIntent {
    static var title: LocalizedStringResource = "Weather"
    static var description = IntentDescription("Use Celsius/Fahrenheit or a custom location for the weather.")

    @Parameter(title: "Temperature Unit", default: .fahrenheit)
    var temperatureUnit: TemperatureUnit

    // Override the device fix with a typed coordinate when this is switched on
    @Parameter(title: "Custom Location", default: false)
    var useCustomLocation: Bool

    @Parameter(title: "Latitude", default: 40.7)
    var latitude: Double?

    @Parameter(title: "Longitude", default: -74)
    var longitude: Double?

    @Parameter(title: "OpenWeatherMap", default: "API Key")
    var apiKey: String
}

// MARK: Freshness Policy

// Govern how long cached weather stays usable once the network stops cooperating
enum WeatherFreshness {
    // Show the live reading only while it is plausibly still the current conditions
    static let currentWeatherMaxAge: TimeInterval = 3 * 3600

    // Rebuild the timeline on this cadence while fetches keep succeeding
    static let successRefreshInterval: TimeInterval = 30 * 60

    // Come back sooner after a failure so a restored connection is picked up quickly
    static let failureRetryInterval: TimeInterval = 10 * 60
}

// Wrap CoreLocation in a one shot request since an extension has no lifecycle to lean on
class WidgetLocationManager: NSObject, CLLocationManagerDelegate {
    var locationManager: CLLocationManager?

    // Hold the callback until a fix actually arrives
    private var handler: ((CLLocation) -> Void)?

    override init() {
        super.init()
        DispatchQueue.main.async {
            self.checkLocationServices()
        }
    }

    // Build the manager only once services are on so the delegate has something to talk to
    private func checkLocationServices() {
        if CLLocationManager.locationServicesEnabled() {
            self.locationManager = CLLocationManager()
            self.locationManager?.delegate = self
        } else {
            print("Location services are not enabled")
        }
    }

    // Mirror an authorized fix into the App Group so the app and the widget agree
    private func checkLocationAuthorization() {
        guard let locationManager = locationManager else { return }

        switch locationManager.authorizationStatus {
        case .notDetermined:
            locationManager.requestWhenInUseAuthorization()
        case .restricted, .denied:
            print("Location authorization restricted or denied")
        case .authorizedWhenInUse, .authorizedAlways:
            guard let location = locationManager.location else { return }
            print("Check Authorization: \(location.coordinate)")

            SharedStore.weatherLatitude = location.coordinate.latitude
            SharedStore.weatherLongitude = location.coordinate.longitude
        @unknown default:
            print("Unknown location authorization status")
        }
    }

    // Request a single fix and hand it back through the stored handler
    func fetchLocation(handler: @escaping (CLLocation) -> Void) {
        self.handler = handler
        guard let locationManager = self.locationManager else {
            print("Location manager is not initialized")
            return
        }

        if locationManager.authorizationStatus == .authorizedWhenInUse || locationManager.authorizationStatus == .authorizedAlways {
            locationManager.requestLocation()
        } else {
            print("Location services are not authorized")
        }
    }

    // Wait for a single fix and give up after five seconds so a timeline never hangs
    func currentFix() async -> CLLocation? {
        await withCheckedContinuation { continuation in
            var resumed = false

            fetchLocation { location in
                guard !resumed else { return }
                resumed = true
                continuation.resume(returning: location)
            }

            DispatchQueue.main.asyncAfter(deadline: .now() + 5) {
                guard !resumed else { return }
                resumed = true
                continuation.resume(returning: nil)
            }
        }
    }

    func locationManager(_ manager: CLLocationManager, didChangeAuthorization status: CLAuthorizationStatus) {
        checkLocationAuthorization()
    }

    // Deliver the newest fix to whoever asked for it
    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        if let location = locations.last {
            self.handler?(location)
        }
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        print("Failed to get user location: \(error.localizedDescription)")
    }
}

// Carry the decoded response alongside the raw bytes so the debug page can show the untouched JSON
struct WeatherFetchResult {
    let response: WeatherResponse
    let rawJSON: String
    let requestURL: String
}

// Talk to the OpenWeatherMap One Call endpoint
class NetworkService {
    static let shared = NetworkService()

    // Fetch the forecast and hand back the decoded body alongside the raw bytes
    func fetchDailyForecast(latitude: Double, longitude: Double, temperatureUnit: TemperatureUnit, apiKey: String, completion: @escaping (Result<WeatherFetchResult, Error>) -> Void) {

        let baseURL = "https://api.openweathermap.org/data/3.0/onecall?exclude=minutely,hourly,alerts"

        let rawKey = apiKey.isEmpty ? "tokenMustBeSetUsingConfigIntent" : apiKey
        let key = rawKey
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .components(separatedBy: CharacterSet.alphanumerics.inverted)
            .joined()

        // Build both spellings off one template so the redacted copy can never drift from the real request
        func url(withKey key: String) -> String {
            "\(baseURL)&lat=\(latitude)&lon=\(longitude)&appid=\(key)&units=\(temperatureUnit.rawValue)"
        }

        let urlString = url(withKey: key)

        // Swap the key out before anything gets persisted or printed
        let redactedURL = url(withKey: "<redacted>")

        print(redactedURL)

        guard let url = URL(string: urlString) else {
            completion(.failure(NetworkError.invalidURL))
            return
        }

        URLSession.shared.dataTask(with: url) { data, response, error in
            if let error = error {
                completion(.failure(error))
                return
            }

            guard let data = data else {
                completion(.failure(NetworkError.noData))
                return
            }

            if let httpResponse = response as? HTTPURLResponse, !(200...299).contains(httpResponse.statusCode) {
                let body = String(data: data, encoding: .utf8) ?? ""
                completion(.failure(NetworkError.badStatus(httpResponse.statusCode, body)))
                return
            }

            do {
                let decoder = JSONDecoder()
                decoder.dateDecodingStrategy = .secondsSince1970
                let forecast = try decoder.decode(WeatherResponse.self, from: data)
                let pretty = Self.prettyPrinted(data)
                completion(.success(WeatherFetchResult(response: forecast, rawJSON: pretty, requestURL: redactedURL)))
            } catch {
                completion(.failure(error))
            }
        }.resume()
    }

    // Reformat the payload so the debug page shows something readable rather than one long line
    private static func prettyPrinted(_ data: Data) -> String {
        guard let object = try? JSONSerialization.jsonObject(with: data),
              let pretty = try? JSONSerialization.data(withJSONObject: object, options: [.prettyPrinted, .sortedKeys]),
              let string = String(data: pretty, encoding: .utf8) else {
            return String(data: data, encoding: .utf8) ?? "<unreadable>"
        }
        return string
    }
}

// Name the failures the debug page has to explain to the user
enum NetworkError: LocalizedError {
    case invalidURL
    case noData
    case badStatus(Int, String)

    // Fold the response body in since the API explains most refusals there
    var errorDescription: String? {
        switch self {
        case .invalidURL:
            return "Invalid URL"
        case .noData:
            return "No data returned"
        case .badStatus(let code, let body):
            let trimmed = body.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty ? "HTTP \(code)" : "HTTP \(code): \(trimmed)"
        }
    }
}

// Mirror only the parts of the One Call payload the widget actually draws
struct WeatherResponse: Codable {
    let timezone: String
    let daily: [Daily]
    let current: Current
}

// Hold one forecast day where dt is the Unix timestamp and pop the chance of rain
struct Daily: Codable, Equatable, Hashable {
    let dt: Int
    let temp: Temperature
    let weather: [Conditions]
    let pop: Double
}

// Carry the four readings the chart plots plus the daily extremes
struct Temperature: Codable, Equatable, Hashable {
    let morn: Double
    let day: Double
    let eve: Double
    let night: Double
    let min: Double
    let max: Double
}

// Name the icon code that maps to an SF Symbol
struct Conditions: Codable, Equatable, Hashable {
    let icon: String
}

// Hold the live reading shown in the bottom left
struct Current: Codable, Equatable, Hashable {
    let temp: Double
    let weather: [Condition]
}

// Spell the current conditions out in words
struct Condition: Codable, Equatable, Hashable {
    let description: String
}

// MARK: Cache

// Keep every day the API hands back so an offline stretch still has a forecast to fall back on
struct WeatherCache: Codable {
    let fetchedAt: Date
    let timezone: String
    let daily: [Daily]
    let current: Current

    // Pin the location to the data itself so a saved forecast is never captioned with a later place
    let locationName: String
    let latitude: Double
    let longitude: Double

    // Drop days already past by comparing each timestamp against the start of today
    func upcomingDays(asOf now: Date) -> [Daily] {
        let today = Calendar.current.startOfDay(for: now).timeIntervalSince1970
        return daily.filter { TimeInterval($0.dt) >= today }
    }

    // Return nil rather than throwing since a failed decode just means no cache
    static func load() -> WeatherCache? {
        guard let data = SharedStore.defaults.data(forKey: SharedStore.WeatherKey.cache) else { return nil }
        return try? JSONDecoder().decode(WeatherCache.self, from: data)
    }

    // Drop the write silently since a failed encode should not break the timeline
    func save() {
        guard let data = try? JSONEncoder().encode(self) else { return }
        SharedStore.defaults.set(data, forKey: SharedStore.WeatherKey.cache)
    }
}

// MARK: Entry

// Describe how trustworthy the displayed numbers are so a genuine reading of 0° never reads as missing
enum WeatherStatus: String, Codable {
    case live
    case currentStale
    case unavailable
    case placeholder
    case snapshot

    // Caption the widget with the reason its numbers might be wrong
    var summary: String {
        switch self {
        case .live: return ""
        case .currentStale: return "data outdated"
        case .unavailable: return "no saved data"
        case .placeholder: return "placeholder"
        case .snapshot: return "snapshot"
        }
    }
}

struct WeatherEntry: TimelineEntry, Codable {
    // Mark when WidgetKit should show this entry rather than when the data was fetched
    let date: Date
    let dailyForecasts: [Daily]
    let currentWeather: Current?
    let status: WeatherStatus

    // Drive the on-screen timer from the fetch since date walks forward through the timeline
    let fetchedAt: Date?

    let locationName: String
    let latitude: Double
    let longitude: Double

    // Fall back to the last known place so even an empty entry names somewhere
    static func empty(date: Date, status: WeatherStatus) -> WeatherEntry {
        WeatherEntry(
            date: date,
            dailyForecasts: [],
            currentWeather: nil,
            status: status,
            fetchedAt: nil,
            locationName: SharedStore.weatherLocationName,
            latitude: SharedStore.weatherLatitude,
            longitude: SharedStore.weatherLongitude
        )
    }
}

// Fetch when the data is due and fall back to the cache whenever it is not
class WeatherProvider: AppIntentTimelineProvider {
    typealias Intent = UnitAppIntent

    func placeholder(in context: Context) -> WeatherEntry {
        WeatherEntry.empty(date: Date(), status: .placeholder)
    }

    func snapshot(for configuration: UnitAppIntent, in context: Context) async -> WeatherEntry {
        WeatherEntry.empty(date: Date(), status: .snapshot)
    }

    // Keep the manager alive for the whole provider so a pending fix is not dropped
    var widgetLocationManager = WidgetLocationManager()

    // Resolve where we are and fetch only when due before turning the result into entries
    func timeline(for configuration: UnitAppIntent, in context: Context) async -> Timeline<WeatherEntry> {
        let coordinate = await resolveCoordinate(for: configuration)

        SharedStore.weatherLatitude = coordinate.latitude
        SharedStore.weatherLongitude = coordinate.longitude
        print(String(format: "Location: %.2f, %.2f", coordinate.latitude, coordinate.longitude))

        let temperatureUnit = configuration.temperatureUnit
        let apiKey = configuration.apiKey

        // Mirror the widget configuration so the settings page can show what the widget is actually using
        SharedStore.weatherTemperatureUnit = temperatureUnit.rawValue
        SharedStore.weatherUsesCustomLocation = configuration.useCustomLocation
        SharedStore.weatherAPIKey = apiKey

        // Note the request before fetching so one arriving mid flight is not marked as already served
        let manualRequest = SharedStore.weatherManualRefreshRequest

        let result = await fetchForecast(coordinate: coordinate, temperatureUnit: temperatureUnit, apiKey: apiKey)

        let currentDate = Date()
        SharedStore.weatherLastAttempt = currentDate

        // Close the loop now that the fetch the request asked for has actually run
        if let manualRequest {
            SharedStore.weatherManualRefreshHandled = manualRequest
        }

        let entries: [WeatherEntry]
        let nextUpdate: Date

        switch result {
        case .success(let fetch):
            // Resolve the place name before saving so the cache is never captioned with a later name
            let resolvedName = await CLLocation(latitude: coordinate.latitude, longitude: coordinate.longitude).resolveDisplayName()
                ?? SharedStore.weatherLocationName

            let cache = WeatherCache(
                fetchedAt: currentDate,
                timezone: fetch.response.timezone,
                daily: fetch.response.daily,
                current: fetch.response.current,
                locationName: resolvedName,
                latitude: coordinate.latitude,
                longitude: coordinate.longitude
            )
            cache.save()

            SharedStore.weatherLocationName = resolvedName
            SharedStore.weatherRawJSON = fetch.rawJSON
            SharedStore.weatherLastURL = fetch.requestURL
            SharedStore.weatherLastSuccess = currentDate
            SharedStore.weatherLastError = nil
            SharedStore.weatherLastFetchFailed = false

            entries = Self.entries(from: cache, now: currentDate)
            nextUpdate = currentDate.addingTimeInterval(WeatherFreshness.successRefreshInterval)

        case .failure(let error):
            print("Failed to fetch weather data: \(error.localizedDescription)")

            SharedStore.weatherLastError = error.localizedDescription
            SharedStore.weatherLastFetchFailed = true

            entries = Self.cachedEntries(asOf: currentDate)
            nextUpdate = currentDate.addingTimeInterval(WeatherFreshness.failureRetryInterval)
        }

        SharedStore.weatherNextScheduled = nextUpdate

        return Timeline(entries: entries.isEmpty ? [WeatherEntry.empty(date: currentDate, status: .unavailable)] : entries,
                        policy: .after(nextUpdate))
    }

    // Pick the coordinate the forecast is for by waiting on the device fix rather than firing it off
    private func resolveCoordinate(for configuration: UnitAppIntent) async -> CLLocationCoordinate2D {
        let defaultLatitude: Double = 40.7
        let defaultLongitude: Double = -74.0

        if configuration.useCustomLocation {
            // Fall back to the default whenever a typed value is missing or off the globe
            func inRange(_ value: Double?, limit: Double, fallback: Double) -> Double {
                guard let value, abs(value) <= limit else { return fallback }
                return value
            }

            return CLLocationCoordinate2D(
                latitude: inRange(configuration.latitude, limit: 90, fallback: defaultLatitude),
                longitude: inRange(configuration.longitude, limit: 180, fallback: defaultLongitude)
            )
        }

        guard let located = await widgetLocationManager.currentFix() else {
            // Reuse the last known position rather than jumping to a default the user never chose
            return CLLocationCoordinate2D(latitude: SharedStore.weatherLatitude, longitude: SharedStore.weatherLongitude)
        }

        return located.coordinate
    }

    // Bridge the completion handler API into async so the timeline can await it
    private func fetchForecast(coordinate: CLLocationCoordinate2D, temperatureUnit: TemperatureUnit, apiKey: String) async -> Result<WeatherFetchResult, Error> {
        await withCheckedContinuation { continuation in
            NetworkService.shared.fetchDailyForecast(
                latitude: coordinate.latitude,
                longitude: coordinate.longitude,
                temperatureUnit: temperatureUnit,
                apiKey: apiKey
            ) { result in
                continuation.resume(returning: result)
            }
        }
    }

    // Precompute every moment the display changes so staleness arrives on time even if no code runs
    static func entries(from cache: WeatherCache, now: Date) -> [WeatherEntry] {
        let calendar = Calendar.current
        var moments: [Date] = [now]

        // Note the instant the current reading stops being current
        let staleAt = cache.fetchedAt.addingTimeInterval(WeatherFreshness.currentWeatherMaxAge)
        if staleAt > now {
            moments.append(staleAt)
        }

        // Note each midnight when today's column falls off the front of the forecast
        var day = calendar.startOfDay(for: now)
        for _ in 0..<cache.daily.count {
            guard let next = calendar.date(byAdding: .day, value: 1, to: day) else { break }
            day = next
            moments.append(next)
        }

        var entries: [WeatherEntry] = []
        for moment in moments.sorted() {
            let upcoming = cache.upcomingDays(asOf: moment)

            // Stop once the saved forecast has nothing left to say about the future
            guard !upcoming.isEmpty else { break }

            let isFresh = moment.timeIntervalSince(cache.fetchedAt) <= WeatherFreshness.currentWeatherMaxAge
            entries.append(WeatherEntry(
                date: moment,
                dailyForecasts: upcoming,
                currentWeather: isFresh ? cache.current : nil,
                status: isFresh ? .live : .currentStale,
                fetchedAt: cache.fetchedAt,
                locationName: cache.locationName,
                latitude: cache.latitude,
                longitude: cache.longitude
            ))
        }

        return entries
    }

    // Fall back to whatever is still valid in the cache since the forecast outlives the live reading
    static func cachedEntries(asOf now: Date) -> [WeatherEntry] {
        guard let cache = WeatherCache.load() else {
            return [WeatherEntry.empty(date: now, status: .unavailable)]
        }

        let entries = entries(from: cache, now: now)
        return entries.isEmpty ? [WeatherEntry.empty(date: now, status: .unavailable)] : entries
    }
}

// Draw one column of the forecast with its chart above the icon and the high low pair
struct DailyForecastView: View {
    // Accept nothing at all so a missing day renders as unknown without faking a zeroed reading
    var daily: Daily?
    var minTemp: Double
    var maxTemp: Double

    var body: some View {
            VStack {
                ZStack {
                    if let daily = daily {
                        TemperatureChartForDay(daily: daily, minTemp: minTemp, maxTemp: maxTemp)
                            .frame(height: 30)
                            .opacity(0.5)
                    }

                    VStack(spacing: -1) {
                        Text(dayText)
                            .font(.system(size: 7))
                            .textCase(.uppercase)

                        Text("H: \(tempText(daily?.temp.max))°")
                            .font(.system(size: 8, weight: .bold))

                        Text("L: \(tempText(daily?.temp.min))°")
                            .font(.system(size: 8, weight: .bold))

                        Image(systemName: weatherIconMap[daily?.weather.first?.icon ?? ""] ?? "questionmark.circle")
                            .font(.system(size: 8))
                            .frame(height: 14)

                        Divider()
                            .frame(height: 0.5)
                            .overlay(.white)
                    }
                }

                // Fill the drops up to the chance of rain and leave the rest as outlines
                HStack(spacing: 1) {
                    let raindropCount = daily.map { Int($0.pop * 5) } ?? 0
                    ForEach(0..<5, id: \.self) { drop in
                        Image(systemName: drop < raindropCount ? "drop.fill" : "drop")
                            .font(.system(size: 5))
                    }
                }
            }
    }

    // Show a dash once the cache has run out of days to name
    private var dayText: String {
        guard let daily = daily else { return "—" }
        return abbreviatedDayOfWeek(from: daily.dt)
    }

    // Format any real value including zero and fall back to a question mark only when there is none
    func tempText(_ value: Double?) -> String {
        guard let value = value else { return "?" }
        return String(format: "%.0f", value)
    }

    // Build the formatter once since four columns redraw it on every entry
    private static let dayFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "EEE"
        return formatter
    }()

    // Shorten the day to three letters so four columns fit the rectangular family
    func abbreviatedDayOfWeek(from timestamp: Int) -> String {
        Self.dayFormatter.string(from: Date(timeIntervalSince1970: TimeInterval(timestamp)))
    }
}

// Sketch the day's shape as a smoothed line behind the numbers
struct TemperatureChartForDay: View {
    var daily: Daily
    var minTemp: Double
    var maxTemp: Double

    var body: some View {
        let data = [
            (time: "9am", temperature: daily.temp.morn),
            (time: "1pm", temperature: daily.temp.day),
            (time: "5pm", temperature: daily.temp.eve),
            (time: "9pm", temperature: daily.temp.night)
        ]

        return Chart {
            ForEach(data, id: \.time) { point in
                LineMark(
                    x: .value("Time", point.time),
                    y: .value("Temperature", point.temperature)
                )
                .interpolationMethod(.catmullRom)
            }
        }
        .chartXAxis(.hidden)
        .chartYAxis(.hidden)
        .frame(height: 30)

        // Share one scale across every column so the lines can be read against each other
        .chartYScale(domain: minTemp...maxTemp)
    }
}

// Lay the current reading beside the four day forecast
struct WeatherWidgetEntryView : View {
    var entry: WeatherProvider.Entry

    // Fall back to a question mark once the live reading has gone stale
    private var currentTempText: String {
        guard let current = entry.currentWeather else { return "?" }
        return String(format: "%.0f", current.temp)
    }

    // Describe the conditions or say why there is nothing to describe
    private var currentDescription: String {
        if let current = entry.currentWeather, let description = current.weather.first?.description {
            return description
        }
        return entry.status.summary.isEmpty ? "unknown" : entry.status.summary
    }

    // Squeeze the widest place names into the caption slot rather than letting them truncate
    private var locationFont: Font {
        let width: Font.Width
        switch entry.locationName.count {
        case ...32: width = .standard
        case 33...40: width = .condensed
        default: width = .compressed
        }
        return .system(size: 7).width(width)
    }

    // Always lay out four columns and pad with unknown days when the cache is short
    private var displayedDays: [Daily?] {
        (0..<4).map { index in index < entry.dailyForecasts.count ? entry.dailyForecasts[index] : nil }
    }

    // Separate every column with the same hairline
    private var columnDivider: some View {
        Divider()
            .frame(width: 0.5, height: 46)
            .overlay(.white)
    }

    var body: some View {

        // Scale every chart to one shared range so no column misleads against another
        let temps = entry.dailyForecasts.prefix(4).flatMap { [$0.temp.morn, $0.temp.day, $0.temp.eve, $0.temp.night] }
        let minTemp = temps.min() ?? 0
        let maxTemp = temps.max() ?? 1

        VStack(spacing: 0) {
            // Read the place off the entry since storage reflects wherever the device is now
            let locationString = String(format: "%.2f, %.2f", entry.latitude, entry.longitude)

            HStack {
                Text(entry.locationName)
                    .font(locationFont)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)

                Spacer()

                Text(locationString)
                    .font(.system(size: 7))
            }

            HStack(spacing: 0) {
                columnDivider

                ForEach(Array(displayedDays.enumerated()), id: \.offset) { _, daily in
                    DailyForecastView(daily: daily, minTemp: minTemp, maxTemp: max(maxTemp, minTemp + 1))

                    columnDivider
                }
            }

            HStack(spacing: 2) {
                Text("Current: \(currentTempText)° & \(currentDescription)")
                    .font(.system(size: 6))
                    .frame(width: 110, alignment: .leading)

                // Count from the fetch since entry.date walks forward through the timeline
                Group {
                    if let fetchedAt = entry.fetchedAt {
                        Text(fetchedAt, style: .timer)
                    } else {
                        Text("--:--")
                    }
                }
                .font(.system(size: 6))
                .frame(width: 36)
            }
            .multilineTextAlignment(.trailing)
        }
        .foregroundColor(.white)

        // Split the face into two invisible links so each half opens a different place
        .overlay {
            GeometryReader { geometry in
                VStack(spacing: 0) {
                    Link(destination: URL(string: "weatherwidget://location")!) {
                        Color.clear.contentShape(Rectangle())
                    }
                    .frame(height: geometry.size.height / 3)

                    Link(destination: URL(string: "weatherwidget://apple")!) {
                        Color.clear.contentShape(Rectangle())
                    }
                    .frame(height: geometry.size.height * 2 / 3)
                }
            }
        }
        .containerBackground(.white.gradient, for: .widget)
        .unredacted()
    }
}

// Translate each OpenWeatherMap icon code into the closest SF Symbol
let weatherIconMap: [String: String] = [
    "01d": "sun.max",
    "01n": "moon",
    "02d": "cloud.sun",
    "02n": "cloud.moon",
    "03d": "cloud",
    "03n": "cloud.fill",
    "04d": "cloud",
    "04n": "cloud.fill",
    "09d": "cloud.rain",
    "09n": "cloud.rain.fill",
    "10d": "cloud.sun.rain",
    "10n": "cloud.moon.rain",
    "11d": "cloud.bolt",
    "11n": "cloud.bolt.fill",
    "13d": "snowflake",
    "13n": "snowflake",
    "50d": "cloud.fog",
    "50n": "cloud.fog.fill"
]

// Show a four day forecast in the rectangular lock screen family
struct WeatherWidget: Widget {
    let kind: String = "WeatherWidget"

    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: kind, intent: UnitAppIntent.self, provider: WeatherProvider()) { entry in
            WeatherWidgetEntryView(entry: entry)
        }
        .configurationDisplayName("Weather")
        .description("Displays the 4-day weather forecast.")
        .supportedFamilies([.accessoryRectangular])
    }
}

struct WeatherWidget_Previews: PreviewProvider {
    static var previews: some View {
        WeatherWidgetEntryView(entry: WeatherEntry(date: Date(), dailyForecasts: [
            Daily(dt: 1719676800, temp: Temperature(morn: 12, day: 28, eve: 22, night: 17, min: 20, max: 25), weather: [Conditions(icon: "09d")], pop: 0.6),
            Daily(dt: 1719763200, temp: Temperature(morn: 10, day: 30, eve: 20, night: 15, min: 20, max: 25), weather: [Conditions(icon: "10d")], pop: 0.4),
            Daily(dt: 1719849600, temp: Temperature(morn: 12, day: 22, eve: 24, night: 21, min: 20, max: 25), weather: [Conditions(icon: "01d")], pop: 0.0),
            Daily(dt: 1719936000, temp: Temperature(morn: 21, day: 28, eve: 18, night: 9, min: 20, max: 25), weather: [Conditions(icon: "03d")], pop: 0.2)
        ], currentWeather: Current(temp: -3, weather: [Condition(description: "snow")]), status: .live,
           fetchedAt: Date(), locationName: "Brooklyn, US", latitude: 40.62, longitude: -73.79))
            .previewContext(WidgetPreviewContext(family: .accessoryRectangular))
    }
}

extension CLLocation {
    // Build the short label the widget shows and return nil when the lookup is too thin to be useful
    func resolveDisplayName() async -> String? {
        await resolvePlace()?.shortName
    }
}
