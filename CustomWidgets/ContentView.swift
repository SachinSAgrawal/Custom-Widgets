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

class LocationManager: NSObject, ObservableObject, CLLocationManagerDelegate {
    var locationManager: CLLocationManager?
    
    @Published var latitude: Double = 40.7
    @Published var longitude: Double = -74.0
    @Published var accuracy: Double = 0.0
    @Published var locationString: String = "Reverse Geolocation Failed"

    override init() {
        super.init()
        DispatchQueue.main.async {
            self.checkLocationServices()
        }
    }
    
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
    
    func locationManager(_ manager: CLLocationManager, didChangeAuthorization status: CLAuthorizationStatus) {
        checkLocationAuthorization()
    }
    
    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let location = locations.last else { return }
        updateLocationData(location: location)
        print("On Location Updated: \(location)")
    }
    
    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        print("Failed to get user location: \(error.localizedDescription)")
    }
    
    private func updateLocationData(location: CLLocation) {
        self.latitude = location.coordinate.latitude
        self.longitude = location.coordinate.longitude
        self.accuracy = location.horizontalAccuracy

        location.fetchMoreLocationDetails { neighborhood, cityWithContext, regionName, error in
            var addressText = ""
            if let neighborhood = neighborhood, !neighborhood.isEmpty {
                addressText += "\(neighborhood)\n"
            }
            if let cityWithContext = cityWithContext, !cityWithContext.isEmpty {
                addressText += cityWithContext + "\n"
            }
            if let regionName = regionName, !regionName.isEmpty {
                addressText += regionName
            }
            if addressText.isEmpty {
                addressText = "Reverse Geolocation Failed"
            }
            self.locationString = addressText
        }
        
        saveLocationData()
    }
    
    private func loadSavedLocationData() {
        self.latitude = UserDefaults.standard.object(forKey: "latitude") as? Double ?? 40.7
        self.longitude = UserDefaults.standard.object(forKey: "longitude") as? Double ?? -74.0
        self.accuracy = UserDefaults.standard.object(forKey: "accuracy") as? Double ?? 0.0
        self.locationString = UserDefaults.standard.object(forKey: "location") as? String ?? "Reverse Geolocation Failed"
    }
    
    private func saveLocationData() {
        UserDefaults.standard.setValue(latitude, forKey: "latitude")
        UserDefaults.standard.setValue(longitude, forKey: "longitude")
        UserDefaults.standard.setValue(accuracy, forKey: "accuracy")
        UserDefaults.standard.setValue(locationString, forKey: "location")
    }
}

class NetworkMonitor: ObservableObject {
    private var monitor: NWPathMonitor
    private var queue = DispatchQueue.global(qos: .background)
    
    @Published var isConnected: Bool = true

    init() {
        self.monitor = NWPathMonitor()
        self.startMonitoring()
    }
    
    private func startMonitoring() {
        monitor.pathUpdateHandler = { path in
            DispatchQueue.main.async {
                self.isConnected = path.status == .satisfied
            }
        }
        monitor.start(queue: queue)
    }
    
    func stopMonitoring() {
        monitor.cancel()
    }
}

struct ContentView: View {
    @State private var hiddenText: String?
    @State private var selectedTab: Int = 0
    @State private var note: String = ""
    
    @StateObject private var locationManager = LocationManager()
    @StateObject private var networkMonitor = NetworkMonitor()
    
    @State private var locationCheckTimer: Timer?
    @State private var mapCoordinate: CLLocationCoordinate2D?
    
    @State private var shouldUpdateMap: Bool = true

    var body: some View {
        TabView(selection: $selectedTab) {
            VStack {
                if !networkMonitor.isConnected {
                    Image(systemName: "wifi.slash")
                        .font(.system(size: 50))
                        .padding(.bottom, 16)
                        .foregroundColor(.blue)
                        .multilineTextAlignment(.center)
                    
                    Text("No Internet Connection")
                        .font(.title2)
                        .padding(.bottom, 12)
                    
                    Text("Your device isn't connected to the internet. To view the most updated weather in the lock screen widget, turn off Airplane mode or connect to a Wi-Fi/cellular network.")
                        .multilineTextAlignment(.center)
                        .padding(.bottom, 12)
                    
                    Button(action: {
                        if let url = URL(string:"App-prefs:MOBILE_DATA_SETTINGS_ID") {
                            if UIApplication.shared.canOpenURL(url) {
                                UIApplication.shared.open(url)
                            }
                        }
                    }) {
                        Text("Go to Settings")
                            .font(.headline)
                    }
                } else {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("About")
                            .font(.title)
                            .padding(.bottom, 8)
                            .padding(.top, 32)
                    
                        Text("There are 13 widgets total, 12 for your home screen and 1 for your lock screen.")
                            .padding(.bottom, 8)
                            .font(.system(size: 18))

                        Text("Audio Widget - Play and pause music directly in the background. ")

                        Text("Count Widget - Interact with buttons to increment or reset a counter.")
                        
                        Text("Clock Widget 1 - Display an analog clock for the current time.")

                        Text("Clock Widget 2 - Display digital clocks shown in various formats.")

                        Text("Timer Widget - Displays the time counting down from 1 minute.")

                        Text("Birthday Widget - Shows a user's life progress based on their birthday.")

                        Text("Month Widget - Displays the current month with dates.")

                        Text("Progress Widget - Shows how far you are through the day, week, month, and year.")

                        Text("Input Widget - Displays inputted text that can be deep linked.")
                        
                        Text("Notes Widget - Displays text you write in the app, updated live.")

                        Text("GitHub Widget - Shows contribution graph and profile stats for a user.")

                        Text("Image Widget - Displays a large image of Rick Astley.")

                        Text("Weather Widget - Displays a fancy 4-day weather forecast on your lock screen.")
                            .padding(.bottom, 8)
                        
                        Spacer()
                    }
                    .font(.system(size: 16))
                }
            }
            .padding([.leading, .trailing], 20)
            .tag(0)
            
            VStack(alignment: .leading) {
                Text("Add Widgets")
                    .font(.title)
                    .padding(.bottom, 8)
                    .padding(.top, 32)
                
                VStack(alignment: .leading, spacing: 4) {
                    Text("1. From the Home Screen, touch and hold on an empty area of your screen until the apps jiggle.")
                    
                    Text("2. Tap the Edit button in the upper-left corner, the select the Add Widgets button.")
                    
                    Text("3. Scroll down to the Custom Widgets app section and select your desired widget.")
                    
                    Text("4. Add the widget, move it, then tap the Done button in the upper-right corner.")
                }
                .font(.system(size: 16))
                .padding(.bottom, 8)
                
                Image("AddWidgets")
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .frame(width: 100)
                    .cornerRadius(8)
                    .padding(.bottom, 8)
                
                Text("For more information, please visit Apple Support: https://support.apple.com/en-us/118610")
                    .font(.system(size: 16))
                
                Spacer()
            }
            .padding([.leading, .trailing], 20)
            .tag(1)
            
            VStack(alignment: .leading) {
                Text("Location")
                    .font(.title)
                    .padding(.bottom, 8)
                    .padding(.top, 32)
                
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
                    .frame(height: 350)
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
            .padding([.leading, .trailing], 20)
            .tag(2)
            .onAppear {
                startLocationCheckTimer()
                if shouldUpdateMap {
                    mapCoordinate = CLLocationCoordinate2D(latitude: locationManager.latitude, longitude: locationManager.longitude)
                    shouldUpdateMap = false
                }
            }
            .onDisappear {
                stopLocationCheckTimer()
            }

            VStack(alignment: .leading) {
                Text("Input")
                    .font(.title)
                    .padding(.bottom, 8)
                    .padding(.top, 32)
                
                Text("Deep Link:")
                    .padding(.top, 16)
                    .padding(.bottom, 8)
                    .font(.system(size: 18))

                if let hiddenText = hiddenText {
                    Text(hiddenText)
                        .padding(.bottom, 8)
                        .multilineTextAlignment(.center)
                        .font(.system(size: 16))
                } else {
                    Text("<null>")
                        .padding(.bottom, 8)
                        .multilineTextAlignment(.center)
                        .font(.system(size: 16))
                }

                Text("Add the Input widget to your home screen. Press and hold on the widget to edit the input text. Finally tap on the widget to have the text be deep linked to here.")
                    .padding(.bottom, 8)
                    .font(.system(size: 16))
                
                Text("Notes:")
                    .padding(.top, 16)
                    .padding(.bottom, 8)
                    .font(.system(size: 18))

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
                        SharedStore.note = newValue
                        WidgetCenter.shared.reloadTimelines(ofKind: SharedStore.notesWidgetKind)
                    }

                HStack {
                    Button(action: { note = "" }) {
                        Text("Clear")
                            .font(.headline)
                    }

                    Spacer()

                    Text("\(note.count) characters")
                        .font(.system(size: 14))
                        .foregroundColor(.secondary)
                }
                .padding(.top, 8)

                Text("Add the Notes widget to your home screen to see it update. Tapping the widget brings you back to this page.")
                    .padding(.top, 8)
                    .font(.system(size: 16))

                Spacer()
            }
            .padding([.leading, .trailing], 20)
            .tag(3)
            .onAppear {
                note = SharedStore.note
            }

            VStack(alignment: .leading) {
                Text("Other")
                    .font(.title)
                    .padding(.bottom, 8)
                    .padding(.top, 32)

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
                    Text("Weather - Sign up at [openweathermap.org](https://home.openweathermap.org/users/sign_up), subscribe to the free One Call API 3.0 plan (requires card), then copy your key from the API keys tab.")

                    Text("GitHub - On [github.com](https://github.com/settings/tokens), generate a classic token with the `read:user` and `read:org` scopes and copy it as its only shown once, then paste it into the widget along with your username.")
                }
                .font(.system(size: 16))
                .tint(.blue)
                .padding(.bottom, 8)

                Spacer()
            }
            .padding([.leading, .trailing], 20)
            .tag(4)
        }
        .tabViewStyle(PageTabViewStyle(indexDisplayMode: .always))
        .ignoresSafeArea(.keyboard, edges: .bottom)
        .onOpenURL { url in
            if url.scheme == "weatherwidget" {
                if url.host == "apple" {
                    if let weatherURL = URL(string: "weather://") {
                        UIApplication.shared.open(weatherURL)
                    }
                    return
                }
                selectedTab = 2
                return
            }

            if url.scheme == "noteswidget" {
                note = SharedStore.note
                selectedTab = 3
                return
            }

            guard let urlComponents = URLComponents(url: url, resolvingAgainstBaseURL: false),
                  let queryItems = urlComponents.queryItems else {
                return
            }
            
            for queryItem in queryItems {
                if queryItem.name == "text", let text = queryItem.value {
                    hiddenText = text.removingPercentEncoding
                    selectedTab = 3

                    DispatchQueue.main.asyncAfter(deadline: .now() + 3) {
                        hiddenText = nil
                    }
                }
            }
        }
        .onAppear {
            setupPageControlAppearance()
            locationManager.checkLocationServices()
            DispatchQueue.main.async {
                _ = PreloadedMap.shared
            }
        }
    }
    
    private func setupPageControlAppearance() {
        UIPageControl.appearance().currentPageIndicatorTintColor = .gray
        UIPageControl.appearance().pageIndicatorTintColor = UIColor.gray.withAlphaComponent(0.3)
    }
    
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

final class PreloadedMap {
    static let shared = PreloadedMap()
    let mapView: MKMapView

    private init() {
        mapView = MKMapView()
        mapView.showsUserLocation = true
        mapView.showsUserTrackingButton = true
    }
}

struct MapView: UIViewRepresentable {
    var coordinate: CLLocationCoordinate2D

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func makeUIView(context: Context) -> MKMapView {
        return PreloadedMap.shared.mapView
    }

    func updateUIView(_ uiView: MKMapView, context: Context) {
        uiView.setRegion(MKCoordinateRegion(
            center: coordinate,
            span: MKCoordinateSpan(latitudeDelta: 0.1, longitudeDelta: 0.1)
        ), animated: context.coordinator.didSetInitialRegion)
        context.coordinator.didSetInitialRegion = true
    }

    class Coordinator {
        var didSetInitialRegion = false
    }
}

extension MKMapItem {
    var neighborhood: String? {
        placemark.subLocality
    }
}

extension CLLocation {
    func fetchMoreLocationDetails(completion: @escaping (_ neighborhood: String?, _ cityWithContext: String?, _ regionName: String?, _ error: Error?) -> Void) {
        if let request = MKReverseGeocodingRequest(location: self) {
            request.getMapItems { mapItems, error in
                let mapItem = mapItems?.first
                completion(
                    mapItem?.neighborhood,
                    mapItem?.addressRepresentations?.cityWithContext,
                    mapItem?.addressRepresentations?.regionName,
                    error
                )
            }
        }
    }
}

#Preview {
    ContentView()
}
