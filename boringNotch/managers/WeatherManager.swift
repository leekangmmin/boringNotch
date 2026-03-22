import CoreLocation
import Defaults
import Foundation
import SwiftUI

@MainActor
final class WeatherManager: NSObject, ObservableObject {
    static let shared = WeatherManager()

    struct Snapshot: Equatable {
        var city: String = "현재 위치"
        var temperature: Double?
        var apparentTemperature: Double?
        var weatherCode: Int?
        var isDay: Bool = true
        var updatedAt: Date?

        var summary: String {
            if let temperature {
                return "\(Int(temperature.rounded()))°"
            }
            return "날씨 불러오는 중"
        }

        var conditionText: String {
            guard let weatherCode else { return "위치 기반 날씨" }
            switch weatherCode {
            case 0: return isDay ? "맑음" : "맑은 밤"
            case 1, 2: return isDay ? "대체로 맑음" : "구름 조금"
            case 3: return "흐림"
            case 45, 48: return "안개"
            case 51, 53, 55, 56, 57: return "이슬비"
            case 61, 63, 65, 66, 67, 80, 81, 82: return "비"
            case 71, 73, 75, 77, 85, 86: return "눈"
            case 95, 96, 99: return "뇌우"
            default: return "현재 날씨"
            }
        }

        var symbolName: String {
            guard let weatherCode else { return isDay ? "location.fill" : "moon.stars.fill" }
            switch weatherCode {
            case 0: return isDay ? "sun.max.fill" : "moon.stars.fill"
            case 1, 2: return isDay ? "cloud.sun.fill" : "cloud.moon.fill"
            case 3: return "cloud.fill"
            case 45, 48: return "cloud.fog.fill"
            case 51, 53, 55, 56, 57: return "cloud.drizzle.fill"
            case 61, 63, 65, 66, 67, 80, 81, 82: return "cloud.rain.fill"
            case 71, 73, 75, 77, 85, 86: return "cloud.snow.fill"
            case 95, 96, 99: return "cloud.bolt.rain.fill"
            default: return "cloud.fill"
            }
        }

        var gradient: LinearGradient {
            let colors: [Color]
            switch weatherCode ?? -1 {
            case 0:
                colors = isDay ? [Color(red: 0.20, green: 0.52, blue: 0.98), Color(red: 0.53, green: 0.82, blue: 0.99)] : [Color(red: 0.06, green: 0.10, blue: 0.24), Color(red: 0.23, green: 0.30, blue: 0.55)]
            case 1, 2:
                colors = isDay ? [Color(red: 0.28, green: 0.47, blue: 0.79), Color(red: 0.67, green: 0.79, blue: 0.93)] : [Color(red: 0.12, green: 0.16, blue: 0.29), Color(red: 0.30, green: 0.36, blue: 0.52)]
            case 3, 45, 48:
                colors = [Color(red: 0.23, green: 0.28, blue: 0.34), Color(red: 0.53, green: 0.58, blue: 0.64)]
            case 51, 53, 55, 56, 57, 61, 63, 65, 66, 67, 80, 81, 82:
                colors = [Color(red: 0.13, green: 0.25, blue: 0.43), Color(red: 0.34, green: 0.55, blue: 0.74)]
            case 71, 73, 75, 77, 85, 86:
                colors = [Color(red: 0.48, green: 0.62, blue: 0.78), Color(red: 0.82, green: 0.89, blue: 0.95)]
            case 95, 96, 99:
                colors = [Color(red: 0.18, green: 0.14, blue: 0.31), Color(red: 0.44, green: 0.34, blue: 0.62)]
            default:
                colors = [Color.white.opacity(0.10), Color.white.opacity(0.04)]
            }

            return LinearGradient(colors: colors, startPoint: .topLeading, endPoint: .bottomTrailing)
        }
    }

    @Published private(set) var snapshot = Snapshot()
    @Published private(set) var authorizationStatus: CLAuthorizationStatus = .notDetermined
    @Published private(set) var lastErrorMessage: String?

    private let locationManager = CLLocationManager()
    private let geocoder = CLGeocoder()
    private var lastCoordinate: CLLocationCoordinate2D?
    private var weatherRefreshTask: Task<Void, Never>?
    private var weatherRecoveryTask: Task<Void, Never>?

    private var hasLocationAccess: Bool {
        #if os(macOS)
        if authorizationStatus == .authorizedAlways { return true }
        if authorizationStatus == .authorized { return true }
        return false
        #else
        return authorizationStatus == .authorizedAlways || authorizationStatus == .authorizedWhenInUse
        #endif
    }

    override private init() {
        super.init()
        locationManager.delegate = self
        locationManager.desiredAccuracy = kCLLocationAccuracyKilometer
        authorizationStatus = locationManager.authorizationStatus
        startRecoveryLoop()
    }

    func refreshIfNeeded(force: Bool = false) {
        authorizationStatus = locationManager.authorizationStatus
        if force || authorizationStatus == .notDetermined {
            locationManager.requestWhenInUseAuthorization()
        }

        guard hasLocationAccess else {
            if authorizationStatus == .denied || authorizationStatus == .restricted {
                lastErrorMessage = "위치 권한이 꺼져 있어 날씨를 가져올 수 없습니다"
            }
            refreshFallbackWeatherIfNeeded(force: force)
            return
        }

        lastErrorMessage = nil
        locationManager.requestLocation()
    }

    private func startRecoveryLoop() {
        weatherRecoveryTask?.cancel()
        weatherRecoveryTask = Task { [weak self] in
            while let self, !Task.isCancelled {
                try? await Task.sleep(for: .seconds(180))
                guard !Task.isCancelled else { return }
                self.refreshIfStale()
            }
        }
    }

    private func refreshIfStale() {
        let stale = snapshot.updatedAt == nil
            || (snapshot.updatedAt.map { Date().timeIntervalSince($0) > 900 } ?? true)
        guard stale else { return }
        refreshIfNeeded(force: false)
    }

    private func refreshFallbackWeatherIfNeeded(force: Bool) {
        let isStale = snapshot.updatedAt == nil
            || (snapshot.updatedAt.map { Date().timeIntervalSince($0) > 900 } ?? true)
        guard force || isStale || snapshot.temperature == nil else { return }

        let fallbackCity = Defaults[.smartWeatherFallbackCity].trimmingCharacters(in: .whitespacesAndNewlines)
        guard !fallbackCity.isEmpty else { return }

        weatherRefreshTask?.cancel()
        weatherRefreshTask = Task { [weak self] in
            guard let self else { return }
            await self.fetchWeather(forFallbackCity: fallbackCity)
        }
    }

    private func fetchWeather(forFallbackCity cityName: String) async {
        var components = URLComponents(string: "https://geocoding-api.open-meteo.com/v1/search")
        components?.queryItems = [
            URLQueryItem(name: "name", value: cityName),
            URLQueryItem(name: "count", value: "1"),
            URLQueryItem(name: "language", value: "ko"),
            URLQueryItem(name: "format", value: "json")
        ]

        guard let url = components?.url else {
            return
        }

        do {
            let (data, response) = try await URLSession.shared.data(from: url)
            guard let http = response as? HTTPURLResponse, http.statusCode == 200 else {
                return
            }

            let decoded = try JSONDecoder().decode(OpenMeteoGeocodeResponse.self, from: data)
            guard let first = decoded.results?.first else {
                return
            }

            snapshot.city = first.name
            await fetchWeather(latitude: first.latitude, longitude: first.longitude)
        } catch {
            // Ignore fallback geocoding errors and keep last snapshot.
        }
    }

    private func updateWeather(for location: CLLocation) {
        let coordinate = location.coordinate
        if let lastCoordinate,
           abs(lastCoordinate.latitude - coordinate.latitude) < 0.01,
           abs(lastCoordinate.longitude - coordinate.longitude) < 0.01,
           let updatedAt = snapshot.updatedAt,
           Date().timeIntervalSince(updatedAt) < 900 {
            return
        }

        lastCoordinate = coordinate
        weatherRefreshTask?.cancel()
        weatherRefreshTask = Task { [weak self] in
            guard let self else { return }
            await self.fetchWeather(latitude: coordinate.latitude, longitude: coordinate.longitude)
            await self.resolveLocality(for: location)
        }
    }

    private func fetchWeather(latitude: Double, longitude: Double) async {
        var components = URLComponents(string: "https://api.open-meteo.com/v1/forecast")
        components?.queryItems = [
            URLQueryItem(name: "latitude", value: String(latitude)),
            URLQueryItem(name: "longitude", value: String(longitude)),
            URLQueryItem(name: "current", value: "temperature_2m,apparent_temperature,is_day,weather_code"),
            URLQueryItem(name: "timezone", value: "auto")
        ]

        guard let url = components?.url else {
            lastErrorMessage = "날씨 요청 URL을 만들 수 없습니다"
            return
        }

        do {
            let (data, response) = try await URLSession.shared.data(from: url)
            guard let http = response as? HTTPURLResponse, http.statusCode == 200 else {
                lastErrorMessage = "날씨 정보를 가져오지 못했습니다"
                return
            }

            let decoded = try JSONDecoder().decode(OpenMeteoResponse.self, from: data)
            snapshot.temperature = decoded.current.temperature
            snapshot.apparentTemperature = decoded.current.apparentTemperature
            snapshot.weatherCode = decoded.current.weatherCode
            snapshot.isDay = decoded.current.isDay == 1
            snapshot.updatedAt = ISO8601DateFormatter().date(from: decoded.current.time) ?? Date()
            lastErrorMessage = nil
        } catch {
            lastErrorMessage = "날씨 요청 실패"
        }
    }

    private func resolveLocality(for location: CLLocation) async {
        guard !Task.isCancelled else { return }
        do {
            let placemarks = try await geocoder.reverseGeocodeLocation(location)
            if let placemark = placemarks.first {
                let locality = placemark.locality ?? placemark.subLocality ?? placemark.administrativeArea
                if let locality, !locality.isEmpty {
                    snapshot.city = locality
                }
            }
        } catch {
            // Keep existing city label on reverse geocode failure.
        }
    }
}

extension WeatherManager: CLLocationManagerDelegate {
    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        Task { @MainActor in
            authorizationStatus = manager.authorizationStatus
            if hasLocationAccess {
                lastErrorMessage = nil
                manager.requestLocation()
            } else if authorizationStatus == .denied || authorizationStatus == .restricted {
                lastErrorMessage = "위치 권한이 꺼져 있어 날씨를 가져올 수 없습니다"
                refreshFallbackWeatherIfNeeded(force: false)
            }
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let location = locations.last else { return }
        Task { @MainActor in
            updateWeather(for: location)
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        Task { @MainActor in
            lastErrorMessage = "위치를 가져오지 못했습니다"
            refreshFallbackWeatherIfNeeded(force: false)
        }
    }
}

private struct OpenMeteoResponse: Decodable {
    struct Current: Decodable {
        let time: String
        let temperature: Double
        let apparentTemperature: Double
        let isDay: Int
        let weatherCode: Int

        enum CodingKeys: String, CodingKey {
            case time
            case temperature = "temperature_2m"
            case apparentTemperature = "apparent_temperature"
            case isDay = "is_day"
            case weatherCode = "weather_code"
        }
    }

    let current: Current
}

private struct OpenMeteoGeocodeResponse: Decodable {
    struct Result: Decodable {
        let name: String
        let latitude: Double
        let longitude: Double
    }

    let results: [Result]?
}