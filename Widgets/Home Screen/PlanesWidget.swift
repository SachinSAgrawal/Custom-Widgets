//
//  PlanesWidget.swift
//  CustomWidgets
//
//  Created by Sachin Agrawal on 8/18/26.
//

import WidgetKit
import SwiftUI
import UIKit
import CryptoKit
import CoreLocation

// Show this many of the closest flights
private let displayedFlights = 3

// Ask for the widest circle the feed allows in nautical miles since a quiet sky can be empty for a hundred of them
private let searchRadius = 250

// Ask about this many callsigns in the single route request since only the closest few will make the cut
private let maximumLookups = 100

// MARK: Model

// Hold one flight with its airline logo already downloaded as bytes
struct Flight: Codable, Hashable {
    var number: String
    var airline: String
    var route: [String]
    var aircraft: String

    // Carry the plane's own position too where nautical miles are from the user and a nil height means it is still on the ground
    var distance: Double
    var altitude: Int?

    var logo: Data?

    // Left unset by anything cached before freight was told apart from passenger traffic
    var isCargo: Bool?
}

// Flag a failed fetch so the provider knows to fall back to the cache
struct FlightsData: Codable {
    var flights: [Flight]
    var failed: Bool

    // Name the place the flights were found near by looking up the searched coordinates
    var location: String

    static var placeholder: FlightsData {
        FlightsData(flights: [
            Flight(number: "419", airline: "United", route: ["EWR", "SFO"], aircraft: "737-900", distance: 12, altitude: 34000, logo: nil, isCargo: false),
            Flight(number: "2288", airline: "Delta", route: ["BOS", "LGA"], aircraft: "A321neo", distance: 27, altitude: 18450, logo: nil, isCargo: false),
            Flight(number: "2242", airline: "FedEx", route: ["MEM", "OAK"], aircraft: "MD-11", distance: 41, altitude: nil, logo: nil, isCargo: true)
        ], failed: false, location: "New York, NY, US")
    }

    static var failure: FlightsData {
        FlightsData(flights: [], failed: true, location: "")
    }
}

// MARK: Networking

// Fetch nearby aircraft then ask the same feed where each callsign is actually going
enum FlightService {
    // Pull live positions from ADS-B receivers then resolve the closest few into routes
    static func fetch(latitude: Double, longitude: Double) async -> FlightsData {
        guard let url = URL(string: "https://api.adsb.lol/v2/point/\(latitude)/\(longitude)/\(searchRadius)") else { return .failure }

        do {
            let (data, _) = try await URLSession.shared.data(for: makeRequest(url: url))
            let decoded = try JSONDecoder().decode(NearbyResponse.self, from: data)

            let nearby = (decoded.ac ?? [])
                .compactMap(Nearby.init)
                .sorted { $0.distance < $1.distance }

            SharedStore.flightsNearbyCount = nearby.count

            // Only airline callsigns carry a route so a registration is never worth asking about
            let candidates = Array(nearby.filter({ $0.isAirline }).prefix(maximumLookups))
            SharedStore.flightsLookupCount = candidates.count

            // One request covers every candidate so walking out past the blanks costs nothing extra
            let routes = await routes(for: candidates)
            let matches = candidates.compactMap { aircraft in
                routes[aircraft.callsign].map { (aircraft, $0) }
            }.prefix(displayedFlights)

            let flights = await describe(Array(matches))

            // Name the searched spot itself and fall back to its coordinates rather than another place's name
            let name = await CLLocation(latitude: latitude, longitude: longitude).resolveDisplayName()
                ?? String(format: "%.2f, %.2f", latitude, longitude)

            // Report an empty sky as success
            return FlightsData(flights: flights, failed: false, location: name)
        } catch {
            return .failure
        }
    }

    // Ask the feed the map itself uses so the widget never disagrees with what adsb.lol shows
    private static func routes(for aircraft: [Nearby]) async -> [String: FlightRoute] {
        guard !aircraft.isEmpty,
              let url = URL(string: "https://api.adsb.lol/api/0/routeset") else { return [:] }

        do {
            var request = makeRequest(url: url)
            request.httpMethod = "POST"
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")

            // The endpoint stays silent unless the request looks like it came from the map it feeds
            request.setValue("https://adsb.lol/", forHTTPHeaderField: "Referer")
            request.httpBody = try JSONEncoder().encode(RouteRequest(planes: aircraft.map(RouteQuery.init)))

            let (data, _) = try await URLSession.shared.data(for: request)
            let decoded = try JSONDecoder().decode([RouteResponse].self, from: data)

            // Drop anything the feed cannot square with where the plane actually is
            let usable = decoded.compactMap(FlightRoute.init)
            return Dictionary(usable.map { ($0.callsign, $0) }, uniquingKeysWith: { first, _ in first })
        } catch {
            return [:]
        }
    }

    // Look the carriers up together since only the flights that made the cut still need one
    private static func describe(_ matches: [(Nearby, FlightRoute)]) async -> [Flight] {
        await withTaskGroup(of: (Int, Flight).self) { group in
            for (offset, match) in matches.enumerated() {
                group.addTask { (offset, await describe(match.0, route: match.1)) }
            }

            var resolved: [(offset: Int, flight: Flight)] = []
            for await (offset, flight) in group {
                resolved.append((offset, flight))
            }

            return resolved.sorted { $0.offset < $1.offset }.map(\.flight)
        }
    }

    // Put the carrier behind the callsign so the row reads as more than a code
    private static func describe(_ aircraft: Nearby, route: FlightRoute) async -> Flight {
        let carrier = await airline(for: route.airlineCode)

        // Take the correction over whatever came back so the name, the mark and the freight test all agree
        let correction = route.airlineCode.flatMap { corrections[$0] }
        let carrierName = correction?.name ?? carrier?.name
        let carrierCode = correction?.iata ?? carrier?.iata

        return Flight(
            number: route.number ?? String(aircraft.callsign.drop { $0.isLetter }),
            airline: shorten(carrierName ?? route.airlineCode ?? aircraft.callsign),
            route: route.stops,
            aircraft: name(for: aircraft.type),
            distance: aircraft.distance,
            altitude: aircraft.altitude,
            logo: await logo(for: carrierCode),
            isCargo: isFreight(name: carrierName, iata: carrierCode)
        )
    }

    // What the lookup gets wrong about a carrier, where nil leaves its own answer alone
    private struct Correction {
        var name: String?
        var iata: String?
    }

    // Correct the carriers this lookup files under a predecessor's code or another airline's name
    private static let corrections: [String: Correction] = [
        "RPA": Correction(iata: "YX"),                          /// answers RW, which draws a Chinese carrier
        "JIA": Correction(iata: "OH"),                          /// answers US, which draws the retired US Airways
        "PDT": Correction(iata: "PT"),                          /// answers PI, which draws the original Piedmont
        "PGT": Correction(iata: "PC"),                          /// answers H9, which draws Himalaya Airlines
        "CQH": Correction(iata: "9C"),                          /// answers 9S, which draws Southern Air
        "ENY": Correction(iata: "MQ"),                          /// answers no code at all
        "FLE": Correction(iata: "F8"),                          /// answers no code at all
        "SIL": Correction(name: "Silver Airways", iata: "3M"),  /// answers Servicios Aeronauticos Integrales
        "VXP": Correction(name: "Avelo Airlines", iata: "XP")   /// answers Mali Air Express, an unrelated carrier
    ]

    // Trade the three letter callsign prefix for a name and the two letter code the logos are filed under
    private static func airline(for icao: String?) async -> Airline? {
        guard let icao, !icao.isEmpty,
              let url = URL(string: "https://api.adsbdb.com/v0/airline/\(icao)") else { return nil }

        do {
            let (data, _) = try await URLSession.shared.data(for: makeRequest(url: url))
            return try JSONDecoder().decode(AirlineResponse.self, from: data).response?.first
        } catch {
            return nil
        }
    }

    // Try both public CDNs since each one substitutes a placeholder where the other carries the real mark
    private static func logo(for iata: String?) async -> Data? {
        guard let iata, iata.count == 2 else { return nil }
        if let mark = await kiwiLogo(for: iata) { return mark }
        return await flightsLogo(for: iata)
    }

    // Pull the carrier's mark from a public CDN that keys off the two letter IATA code
    private static func kiwiLogo(for iata: String) async -> Data? {
        guard let url = URL(string: "https://images.kiwi.com/airlines/64x64/\(iata).png") else { return nil }

        do {
            let (data, response) = try await URLSession.shared.data(for: makeRequest(url: url))

            // Skip the generic mark that an unrecognized code redirects to
            guard response.url?.lastPathComponent != "airlines.png" else { return nil }
            return isUsable(data) ? data : nil
        } catch {
            return nil
        }
    }

    // Fall back to the flight search marks, which carry the majors this CDN substitutes but not the regionals
    private static func flightsLogo(for iata: String) async -> Data? {
        guard let url = URL(string: "https://www.gstatic.com/flights/airline_logos/70px/\(iata).png") else { return nil }

        do {
            let (data, response) = try await URLSession.shared.data(for: makeRequest(url: url))

            // An unknown code answers with a page rather than an image here
            guard (response as? HTTPURLResponse)?.statusCode == 200 else { return nil }
            return isUsable(data) ? data : nil
        } catch {
            return nil
        }
    }

    // Both CDNs answer 200 for marks they do not really have so judge the bytes rather than the status
    private static func isUsable(_ data: Data) -> Bool {
        !isPlaceholder(data) && !isBlank(data)
    }

    // Reject a frame with nothing in it, which is how Kiwi files Breeze rather than admitting the miss
    private static func isBlank(_ data: Data) -> Bool {
        guard let image = UIImage(data: data)?.cgImage else { return true }

        // A thumbnail is enough to tell an empty frame from one that paints
        let side = 16
        var pixels = [UInt8](repeating: 0, count: side * side * 4)

        guard let context = CGContext(
            data: &pixels,
            width: side, height: side,
            bitsPerComponent: 8, bytesPerRow: side * 4,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return false }

        context.draw(image, in: CGRect(x: 0, y: 0, width: side, height: side))

        // Anything that would show on the widget leaves an alpha byte behind
        return !stride(from: 3, to: pixels.count, by: 4).contains { pixels[$0] > 40 }
    }

    // Recognize the stand in marks by content since both CDNs serve them under the carrier's own code
    private static func isPlaceholder(_ data: Data) -> Bool {
        let digest = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
        return placeholderDigests.contains(digest)
    }

    private static let placeholderDigests: Set<String> = [
        // Kiwi's own mark, which stands in for carriers it cannot show such as Southwest
        "e587ccb6d00b6fdf386e40023b935fb950872bf857e90abaef99383e6fe49cb4",

        // Kiwi's grey airliner, in case an unknown code ever arrives without the redirect
        "b34521e5d601195d58a33224df666c96ba9e43491209142133aefbc5c594b3c7",

        // The grey tail fin the flight search draws for regionals like SkyWest
        "b9ffde2bf8c2a7cb9eb6ee601ceece2a477b76157b8256290819c508832952fa"
    ]

    private static func makeRequest(url: URL) -> URLRequest {
        var request = URLRequest(url: url)
        request.setValue("CustomWidgets", forHTTPHeaderField: "User-Agent")
        request.timeoutInterval = 15
        return request
    }

    // Freight operators fly the same routes as anyone else so the row has to say which kind of traffic it is
    private static func isFreight(name: String?, iata: String?) -> Bool {
        if let iata, freightCodes.contains(iata) { return true }
        guard let name else { return false }

        // Catch the operators the list misses without matching Express, which passenger carriers use too
        let lowered = name.lowercased()
        return freightWords.contains { lowered.contains($0) }
    }

    private static let freightWords = ["cargo", "freight", "logistics", "parcel", "courier"]

    // The freight operators whose names give nothing away
    private static let freightCodes: Set<String> = [
        "FX", "5X", "K4", "M6", "LD", "RU", "8C", "5Y", "PO", "GB", "NC", "GG",
        "QY", "KZ", "CK", "3S", "MB", "7L", "QT", "6R", "D0", "ES", "Y8"
    ]

    // Drop the generic half of an airline name so it fits beside the route
    private static func shorten(_ name: String) -> String {
        let generic: Set<String> = ["Airlines", "Airways", "Airline", "Air", "Lines", "Inc.", "Co.", "Ltd.", "Limited", "International", "Group", "Holdings", "Express"]
        var words = name.split(separator: " ").map(String.init)
        while let last = words.last, words.count > 1, generic.contains(last) { words.removeLast() }
        return words.joined(separator: " ")
    }

    // Translate the ICAO type code into something a passenger would recognize
    private static func name(for code: String) -> String {
        aircraftNames[code] ?? code
    }

    private static let aircraftNames: [String: String] = [
        "A19N": "A319neo", "A20N": "A320neo", "A21N": "A321neo",
        "A318": "A318", "A319": "A319", "A320": "A320", "A321": "A321",
        "A332": "A330-200", "A333": "A330-300", "A339": "A330-900",
        "A343": "A340-300", "A346": "A340-600", "A359": "A350-900", "A35K": "A350-1000",
        "A388": "A380-800",
        "B712": "717-200", "B733": "737-300", "B734": "737-400", "B735": "737-500",
        "B736": "737-600", "B737": "737-700", "B738": "737-800", "B739": "737-900",
        "B37M": "MAX 7", "B38M": "MAX 8", "B39M": "MAX 9", "B3XM": "MAX 10",
        "B752": "757-200", "B753": "757-300",
        "B762": "767-200", "B763": "767-300", "B764": "767-400",
        "B772": "777-200", "B77L": "777-200LR", "B773": "777-300", "B77W": "777-300ER",
        "B788": "787-8", "B789": "787-9", "B78X": "787-10",
        "B744": "747-400", "B748": "747-8", "B77F": "777F",
        "CRJ2": "CRJ-200", "CRJ7": "CRJ-700", "CRJ9": "CRJ-900", "CRJX": "CRJ-1000",
        "E170": "E170", "E75L": "E175", "E75S": "E175", "E190": "E190", "E195": "E195",
        "E290": "E190-E2", "E295": "E195-E2", "E135": "ERJ-135", "E145": "ERJ-145",
        "DH8A": "Dash 8", "DH8B": "Dash 8", "DH8C": "Dash 8", "DH8D": "Q400",
        "AT43": "ATR 42", "AT45": "ATR 42", "AT72": "ATR 72", "AT76": "ATR 72",
        "MD11": "MD-11", "MD82": "MD-82", "MD83": "MD-83", "MD88": "MD-88", "MD90": "MD-90",
        "C208": "Caravan", "C172": "Cessna 172", "C182": "Cessna 182", "C25C": "Citation",
        "C56X": "Citation", "C68A": "Citation", "CL60": "Challenger", "E55P": "Phenom",
        "GLF5": "G550", "GLF6": "G650", "LJ45": "Learjet",
        "P28A": "Piper 28", "SR22": "Cirrus", "PC12": "PC-12", "TBM9": "TBM 900",
        "B407": "Bell 407", "B429": "Bell 429", "EC35": "H135", "EC45": "H145",
        "A109": "A109", "R44": "R44", "S76": "S-76"
    ]
}

// Flatten the feed's aircraft into just what the widget needs
private struct Nearby {
    let callsign: String
    let type: String
    let distance: Double
    let altitude: Int?
    let latitude: Double
    let longitude: Double

    // Treat three letters followed by a digit as an airline callsign like UAL2446
    var isAirline: Bool {
        callsign.prefix(3).allSatisfy(\.isLetter) && callsign.dropFirst(3).first?.isNumber == true
    }

    init?(_ aircraft: NearbyAircraft) {
        let callsign = (aircraft.flight ?? "").trimmingCharacters(in: .whitespaces)

        // A plane with no callsign or no position of its own can be neither named nor placed
        guard !callsign.isEmpty, let latitude = aircraft.lat, let longitude = aircraft.lon else { return nil }
        self.callsign = callsign
        self.type = aircraft.t ?? "—"
        self.distance = aircraft.dst ?? .greatestFiniteMagnitude
        self.altitude = aircraft.altBaro?.feet
        self.latitude = latitude
        self.longitude = longitude
    }
}

// ADS-B decoding
private struct NearbyResponse: Decodable { let ac: [NearbyAircraft]? }

// Match the ADS-B field names where flight is the callsign and dst the distance
private struct NearbyAircraft: Decodable {
    let flight: String?
    let t: String?
    let dst: Double?
    let lat: Double?
    let lon: Double?
    let altBaro: BarometricAltitude?

    enum CodingKeys: String, CodingKey {
        case flight, t, dst, lat, lon
        case altBaro = "alt_baro"
    }
}

// Read the height as feet or as nothing at all since the feed writes a word where a parked aircraft would have a number
private struct BarometricAltitude: Decodable {
    let feet: Int?

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        feet = (try? container.decode(Double.self)).map { Int($0.rounded()) }
    }
}

// Send the position too since it decides which leg of a multi stop route the plane is on
private struct RouteRequest: Encodable { let planes: [RouteQuery] }

private struct RouteQuery: Encodable {
    let callsign: String
    let lat: Double
    let lng: Double

    init(_ aircraft: Nearby) {
        callsign = aircraft.callsign
        lat = aircraft.latitude
        lng = aircraft.longitude
    }
}

// Decode the underscore keys that carry the airports the feed settled on
private struct RouteResponse: Decodable {
    let callsign: String
    let number: String?
    let plausible: Bool?
    let airlineCode: String?
    let airportCodesIata: String?

    enum CodingKeys: String, CodingKey {
        case callsign, number, plausible
        case airlineCode = "airline_code"
        case airportCodesIata = "_airport_codes_iata"
    }
}

// Keep only the answers the feed stands behind so a stale schedule never reaches the widget
private struct FlightRoute {
    let callsign: String
    let number: String?
    let airlineCode: String?
    let stops: [String]

    init?(_ response: RouteResponse) {
        guard response.plausible == true, let codes = response.airportCodesIata else { return nil }

        let stops = codes.split(separator: "-").map(String.init)
        guard stops.count >= 2 else { return nil }

        self.callsign = response.callsign
        self.number = response.number
        self.airlineCode = response.airlineCode
        self.stops = stops
    }
}

// Airline decoding
private struct AirlineResponse: Decodable { let response: [Airline]? }
private struct Airline: Decodable { let name: String?; let iata: String? }

// MARK: Cache

// Keep serving the last good fetch for six hours before admitting the sky is unknown
let flightsCache = TimedCache<FlightsData>(key: "lastSuccessfulPlanesEntry", maximumAge: 6 * 3600)

// MARK: Timeline

// Fetch on every reload and fall back to the cache whenever the network refuses
struct PlanesProvider: TimelineProvider {
    // Keep the manager alive for the whole provider so a pending fix is not dropped
    private let locationManager = WidgetLocationManager()

    func placeholder(in context: Context) -> PlanesEntry {
        PlanesEntry(date: .now, data: .placeholder)
    }

    func getSnapshot(in context: Context, completion: @escaping (PlanesEntry) -> Void) {
        completion(PlanesEntry(date: .now, data: .placeholder))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<PlanesEntry>) -> Void) {
        Task {
            SharedStore.flightsLastAttempt = Date()

            // Search around the device itself and use the last saved spot only when there is no fix
            let fix = await locationManager.currentFix()?.coordinate
            var data = await FlightService.fetch(latitude: fix?.latitude ?? SharedStore.weatherLatitude,
                                                 longitude: fix?.longitude ?? SharedStore.weatherLongitude)

            // Remember the fetch's own verdict since a cache hit would otherwise report it as a success
            let fetchFailed = data.failed

            // Note when the fallback was saved so the widget can caption how old the flights are
            var cachedAt: Date?

            if fetchFailed {
                if let cached = flightsCache.load() {
                    data = cached
                    cachedAt = flightsCache.stored()?.savedAt
                }
            } else {
                flightsCache.save(data)
                SharedStore.flightsLastSuccess = Date()
            }

            SharedStore.flightsLastFetchFailed = fetchFailed
            SharedStore.flightsShownCount = data.flights.count

            // Refresh in five minutes
            let entry = PlanesEntry(date: .now, data: data, cachedAt: cachedAt)
            let nextUpdate = Date().addingTimeInterval(300)
            SharedStore.flightsNextScheduled = nextUpdate
            completion(Timeline(entries: [entry], policy: .after(nextUpdate)))
        }
    }
}

// Carry the flights along with whether they came from a failed fetch
struct PlanesEntry: TimelineEntry {
    let date: Date
    let data: FlightsData

    // Stamp when a cached list was saved so the caption can own up to being out of date
    var cachedAt: Date?
}

// MARK: View

// Give each flight three rows with the airline and number above the route and aircraft and the position below both
private struct FlightRow: View {
    let flight: Flight

    private let markSize: CGFloat = 11

    private var mark: UIImage? {
        flight.logo.flatMap(UIImage.init(data:))
    }

    // Round to whole miles since a widget has no room for a decimal that moves every minute
    private var distance: String {
        "\(Int(flight.distance.rounded())) nm"
    }

    // Say so outright when the aircraft has not left the ground yet
    private var altitude: String {
        guard let feet = flight.altitude else { return "Ground" }
        return "\(feet.formatted(.number)) ft"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 4) {
                Group {
                    if let mark {
                        Image(uiImage: mark)
                            .resizable()

                            // Desaturate the mark in tinted mode so it keeps its shape instead of going flat
                            .widgetAccentedRenderingMode(.desaturated)
                            .aspectRatio(contentMode: .fit)
                    } else {
                        // Stand in for a carrier with no mark on either CDN, saying which kind of traffic it is
                        Image(systemName: flight.isCargo == true ? "shippingbox.fill" : "airplane")
                            .font(.system(size: 8))
                            .foregroundColor(.white.opacity(0.6))
                    }
                }
                .frame(width: markSize, height: markSize)

                // Sit the mark on the text's cap rather than its line box, which rides high next to a 10pt name
                .offset(y: 2)

                // A name too long for the row is cut with an ellipsis rather than scaled down
                Text(flight.airline)
                    .font(.system(size: 10))
                    .lineLimit(1)

                Spacer(minLength: 0)

                Text(flight.number)
                    .font(.system(size: 10))
                    .foregroundColor(.white.opacity(0.65))
                    .lineLimit(1)

                    // A flight number is a few digits, so let it hold its width and leave the rest to the name
                    .fixedSize()
            }

            HStack(spacing: 4) {
                Text(flight.route.joined(separator: " → "))
                    .font(.system(size: 9))
                    .foregroundColor(.white.opacity(0.85))
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)

                Spacer(minLength: 0)

                Text(flight.aircraft)
                    .font(.system(size: 8.5))
                    .foregroundColor(.white.opacity(0.65))
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
            }

            // Line the route up under the airline rather than under its mark
            .padding(.leading, markSize + 4)

            HStack(spacing: 4) {
                Text(distance)
                    .font(.system(size: 9))
                    .foregroundColor(.white.opacity(0.65))
                    .lineLimit(1)

                Spacer(minLength: 0)

                Text(altitude)
                    .font(.system(size: 9))
                    .foregroundColor(.white.opacity(0.65))
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
            .padding(.leading, markSize + 4)
        }
    }
}

// List the nearest flights or explain why there are none
struct PlanesWidgetEntryView: View {
    @Environment(\.colorScheme) private var colorScheme
    var entry: PlanesProvider.Entry

    // Fall back to wherever the app thinks the device is when a failed fetch carried no name of its own
    private var location: String {
        entry.data.location.isEmpty ? SharedStore.weatherLocationName : entry.data.location
    }

    // Separate a sky with nothing in it from a fetch that never got to look
    private var emptyMessage: String {
        entry.data.failed ? "Couldn't load flights." : "No routed flights nearby."
    }

    // Own up to serving saved flights rather than captioning them like a live reading
    private var caption: String {
        guard let cachedAt = entry.cachedAt else { return location }

        // Measure against the entry rather than now so the caption reads the same every redraw
        return "\(location) · \(CacheAge.describe(from: cachedAt, to: entry.date))"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            // Keep the caption tucked under the header rather than spaced like another flight
            VStack(alignment: .leading, spacing: 1) {
                Text("Nearby Flights")
                    .font(.system(size: 13, weight: .bold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .foregroundColor(WidgetTheme.header(for: colorScheme, accent: .cyan))

                Text(caption)
                    .font(.system(size: 9))
                    .foregroundColor(.white.opacity(0.7))
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
            }

            if entry.data.flights.isEmpty {
                Spacer(minLength: 0)
                Text(emptyMessage)
                    .font(.system(size: 10))
                    .foregroundColor(.white.opacity(0.7))
                Spacer(minLength: 0)
            } else {
                ForEach(entry.data.flights, id: \.self) { flight in
                    FlightRow(flight: flight)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .foregroundColor(.white)
        .containerBackground(WidgetTheme.background(for: colorScheme, accent: .cyan), for: .widget)
    }
}

// Show the airliners currently overhead
struct PlanesWidget: Widget {
    let kind: String = "PlanesWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: PlanesProvider()) { entry in
            PlanesWidgetEntryView(entry: entry)
                // Open Flightradar24 since it provides a similar function
                .widgetURL(URL(string: "planeswidget://flightradar24"))
        }
        .configurationDisplayName("Flights")
        .description("Lists the three closest flights overhead.")
        .supportedFamilies([.systemSmall])
    }
}

struct PlanesWidget_Previews: PreviewProvider {
    static var previews: some View {
        Group {
            PlanesWidgetEntryView(entry: PlanesEntry(date: .now, data: .placeholder))
                .previewContext(WidgetPreviewContext(family: .systemSmall))
        }
        .environment(\.colorScheme, .dark)
    }
}
