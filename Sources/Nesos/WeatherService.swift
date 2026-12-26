import CoreLocation
import SwiftUI

struct WeatherNow: Equatable {
    let temperature: Double
    let code: Int          // codice WMO restituito da Open-Meteo
    let isDay: Bool
    let low: Double
    let high: Double

    var symbol: String {
        switch code {
        case 0: return isDay ? "sun.max.fill" : "moon.stars.fill"
        case 1, 2: return isDay ? "cloud.sun.fill" : "cloud.moon.fill"
        case 3: return "cloud.fill"
        case 45, 48: return "cloud.fog.fill"
        case 51...57: return "cloud.drizzle.fill"
        case 61, 63, 66, 80, 81: return "cloud.rain.fill"
        case 65, 67, 82: return "cloud.heavyrain.fill"
        case 71...77, 85, 86: return "cloud.snow.fill"
        case 95...99: return "cloud.bolt.rain.fill"
        default: return "cloud.fill"
        }
    }

    var label: String {
        switch code {
        case 0: return "Sereno"
        case 1: return "Quasi sereno"
        case 2: return "Poco nuvoloso"
        case 3: return "Nuvoloso"
        case 45, 48: return "Nebbia"
        case 51...57: return "Pioviggine"
        case 61...67, 80...82: return "Pioggia"
        case 71...77, 85, 86: return "Neve"
        case 95...99: return "Temporale"
        default: return "—"
        }
    }
}

private struct OpenMeteoResponse: Decodable {
    struct Current: Decodable {
        let temperature_2m: Double
        let weather_code: Int
        let is_day: Int
    }
    struct Daily: Decodable {
        let temperature_2m_max: [Double]
        let temperature_2m_min: [Double]
    }
    let current: Current
    let daily: Daily
}

/// Meteo da Open-Meteo (open source, senza chiave né account).
/// Privacy: le coordinate vengono arrotondate a 2 decimali (~1 km) prima di essere inviate.
/// Per non usare affatto la posizione, imposta una località fissa:
///   defaults write com.kristianrama.nesos weatherLat -float 41.90
///   defaults write com.kristianrama.nesos weatherLon -float 12.50
///   defaults write com.kristianrama.nesos weatherPlace "Roma"
@MainActor
final class WeatherService: NSObject, ObservableObject, CLLocationManagerDelegate {
    @Published private(set) var current: WeatherNow?
    @Published private(set) var place = ""
    @Published private(set) var locationDenied = false

    private let manager = CLLocationManager()
    private var coordinate: CLLocationCoordinate2D?
    private var usesFixedPlace = false
    private var timer: Timer?

    override init() {
        super.init()
        manager.desiredAccuracy = kCLLocationAccuracyThreeKilometers
        reconfigure()

        let t = Timer(timeInterval: 30 * 60, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                if self.usesFixedPlace { self.refresh() } else { self.manager.requestLocation() }
            }
        }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    /// Legge di nuovo la scelta posizione automatica / città fissa (Impostazioni › Meteo).
    func reconfigure() {
        let d = UserDefaults.standard
        if d.object(forKey: "weatherLat") != nil, d.object(forKey: "weatherLon") != nil {
            usesFixedPlace = true
            manager.delegate = nil
            coordinate = CLLocationCoordinate2D(latitude: d.double(forKey: "weatherLat"),
                                                longitude: d.double(forKey: "weatherLon"))
            place = d.string(forKey: "weatherPlace") ?? ""
            refresh()
        } else {
            usesFixedPlace = false
            manager.delegate = self
            manager.requestWhenInUseAuthorization()
            manager.requestLocation()
        }
    }

    // MARK: CLLocationManagerDelegate (richiamato sul main thread)

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let loc = locations.last else { return }
        MainActor.assumeIsolated { self.didLocate(loc) }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {}

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        MainActor.assumeIsolated {
            let s = self.manager.authorizationStatus
            self.locationDenied = (s == .denied || s == .restricted)
            if s != .notDetermined && !self.locationDenied { self.manager.requestLocation() }
        }
    }

    private func didLocate(_ loc: CLLocation) {
        let lat = (loc.coordinate.latitude * 100).rounded() / 100
        let lon = (loc.coordinate.longitude * 100).rounded() / 100
        coordinate = CLLocationCoordinate2D(latitude: lat, longitude: lon)
        refresh()
        Task {
            let marks = try? await CLGeocoder().reverseGeocodeLocation(loc)
            place = marks?.first?.locality ?? ""
        }
    }

    func refresh() {
        guard let c = coordinate,
              var comps = URLComponents(string: "https://api.open-meteo.com/v1/forecast") else { return }
        comps.queryItems = [
            URLQueryItem(name: "latitude", value: String(format: "%.2f", c.latitude)),
            URLQueryItem(name: "longitude", value: String(format: "%.2f", c.longitude)),
            URLQueryItem(name: "current", value: "temperature_2m,weather_code,is_day"),
            URLQueryItem(name: "daily", value: "temperature_2m_max,temperature_2m_min"),
            URLQueryItem(name: "timezone", value: "auto"),
            URLQueryItem(name: "forecast_days", value: "1"),
        ]
        guard let url = comps.url else { return }

        Task {
            guard let result = try? await URLSession.shared.data(from: url),
                  let r = try? JSONDecoder().decode(OpenMeteoResponse.self, from: result.0)
            else { return }
            current = WeatherNow(temperature: r.current.temperature_2m,
                                 code: r.current.weather_code,
                                 isDay: r.current.is_day == 1,
                                 low: r.daily.temperature_2m_min.first ?? r.current.temperature_2m,
                                 high: r.daily.temperature_2m_max.first ?? r.current.temperature_2m)
        }
    }
}
