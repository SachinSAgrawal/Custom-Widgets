//
//  LocationNaming.swift
//  CustomWidgets
//
//  Created by Sachin Agrawal on 8/21/26.
//

import Foundation
import CoreLocation
import MapKit

// MARK: Resolved Place

// Normalize a reverse geocode into the pieces both targets need so the naming rules live in one place
struct ResolvedPlace {
    let neighborhood: String?
    let city: String?
    let state: String?
    let regionName: String?
    let regionCode: String?

    // Build the app's multi line address and drop any line the geocoder had nothing for
    var addressLines: [String] {
        [neighborhood, Self.joined([city, state]), regionName].compactMap { $0 }
    }

    // Build the widget's caption and always name the country so the place is never ambiguous
    var shortName: String? {
        guard city != nil else { return nil }
        return Self.joined([city, state, regionCode])
    }

    // Prefer the modern address fields and fall back to the placemark for the pieces they no longer carry
    init(mapItem: MKMapItem) {
        let address = mapItem.addressRepresentations
        let placemark = mapItem.placemark

        let city = Self.cityName(from: address?.cityName) ?? Self.cleaned(placemark.locality)
        let neighborhood = Self.cleaned(placemark.subLocality)
        let regionCode = Self.cleaned(address?.region?.identifier) ?? Self.cleaned(placemark.isoCountryCode)
        let regionName = Self.cleaned(address?.regionName) ?? Self.cleaned(placemark.country)

        // Read the state off the placemark since cityWithContext comes back empty for boroughs like Brooklyn
        var state = Self.cleaned(placemark.administrativeArea)

        // Drop a state that only repeats the city or the country as provinces and city states report
        if Self.matches(state, city) || Self.matches(state, regionCode) || Self.matches(state, regionName) {
            state = nil
        }

        // Skip the neighborhood when it just repeats the city as boroughs report
        self.neighborhood = Self.matches(neighborhood, city) ? nil : neighborhood
        self.city = city
        self.state = state
        self.regionCode = regionCode

        // Skip the country when the city line already spells it out as a city state reports
        self.regionName = Self.matches(regionName, Self.joined([city, state])) ? nil : regionName
    }

    // Compare two fields case insensitively so a repeated name gets dropped however MapKit cased it
    private static func matches(_ lhs: String?, _ rhs: String?) -> Bool {
        guard let lhs, let rhs else { return false }
        return lhs.caseInsensitiveCompare(rhs) == .orderedSame
    }

    // Keep only the city itself since cityName prefixes the district in places like Westminster
    private static func cityName(from value: String?) -> String? {
        guard let cleaned = cleaned(value) else { return nil }
        return cleaned.components(separatedBy: ",").compactMap { self.cleaned($0) }.last
    }

    // Treat an empty or whitespace only field as missing so it never widens the joined string
    private static func cleaned(_ value: String?) -> String? {
        let trimmed = value?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return trimmed.isEmpty ? nil : trimmed
    }

    // Join whichever pieces came back so a missing state or country never leaves a dangling comma
    private static func joined(_ parts: [String?]) -> String? {
        let kept = parts.compactMap { $0 }
        return kept.isEmpty ? nil : kept.joined(separator: ", ")
    }
}

// MARK: Reverse Geocoding

enum LocationNamingError: Error {
    case noResult
}

extension CLLocation {
    // Reverse geocode through MapKit and hand back the normalized fields rather than raw address strings
    func resolvePlace(completion: @escaping (ResolvedPlace?, Error?) -> Void) {
        guard let request = MKReverseGeocodingRequest(location: self) else {
            completion(nil, LocationNamingError.noResult)
            return
        }

        request.getMapItems { mapItems, error in
            guard let mapItem = mapItems?.first else {
                completion(nil, error ?? LocationNamingError.noResult)
                return
            }
            completion(ResolvedPlace(mapItem: mapItem), nil)
        }
    }

    func resolvePlace() async -> ResolvedPlace? {
        await withCheckedContinuation { continuation in
            resolvePlace { place, _ in
                continuation.resume(returning: place)
            }
        }
    }
}
