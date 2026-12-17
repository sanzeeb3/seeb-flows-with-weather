import Foundation

enum WeatherError: LocalizedError {
    case badResponse
    case cityNotFound(String)
    case noLocation

    var errorDescription: String? {
        switch self {
        case .badResponse: return "Weather service returned an unexpected response."
        case .cityNotFound(let city): return "Couldn't find “\(city)”."
        case .noLocation: return "Location unavailable — set a city below."
        }
    }
}

struct Place: Equatable {
    var name: String
    var latitude: Double
    var longitude: Double
}

/// Open-Meteo: free, no API key. https://open-meteo.com
struct WeatherService {
    private let session: URLSession = {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 20
        return URLSession(configuration: config)
    }()

    func fetch(latitude: Double, longitude: Double) async throws -> WeatherSnapshot {
        var components = URLComponents(string: "https://api.open-meteo.com/v1/forecast")!
        components.queryItems = [
            URLQueryItem(name: "latitude", value: String(latitude)),
            URLQueryItem(name: "longitude", value: String(longitude)),
            URLQueryItem(name: "current", value: "temperature_2m,weather_code,wind_speed_10m,wind_direction_10m,is_day"),
            URLQueryItem(name: "daily", value: "sunrise,sunset"),
            URLQueryItem(name: "timezone", value: "auto"),
            URLQueryItem(name: "forecast_days", value: "1"),
        ]

        struct Response: Decodable {
            struct Current: Decodable {
                let temperature_2m: Double
                let weather_code: Int
                let wind_speed_10m: Double
                let wind_direction_10m: Double
                let is_day: Int
            }
            struct Daily: Decodable {
                let sunrise: [String]
                let sunset: [String]
            }
            let current: Current
            let daily: Daily?
            let utc_offset_seconds: Int?
        }

        let response: Response = try await get(components.url!)
        let c = response.current

        // Daily times are local to the location ("2026-12-17T06:47") — parse with its offset.
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd'T'HH:mm"
        formatter.timeZone = TimeZone(secondsFromGMT: response.utc_offset_seconds ?? 0)
        let sunrise = response.daily?.sunrise.first.flatMap(formatter.date(from:))
        let sunset = response.daily?.sunset.first.flatMap(formatter.date(from:))

        return WeatherSnapshot(
            condition: .fromWMO(c.weather_code),
            temperature: c.temperature_2m,
            windSpeed: c.wind_speed_10m,
            windDirection: c.wind_direction_10m,
            isDay: c.is_day == 1,
            sunrise: sunrise,
            sunset: sunset
        )
    }

    func geocode(city: String) async throws -> Place {
        var components = URLComponents(string: "https://geocoding-api.open-meteo.com/v1/search")!
        components.queryItems = [
            URLQueryItem(name: "name", value: city),
            URLQueryItem(name: "count", value: "1"),
        ]

        struct Response: Decodable {
            struct Result: Decodable {
                let name: String
                let latitude: Double
                let longitude: Double
                let country: String?
            }
            let results: [Result]?
        }

        let response: Response = try await get(components.url!)
        guard let first = response.results?.first else { throw WeatherError.cityNotFound(city) }
        let name = [first.name, first.country].compactMap { $0 }.joined(separator: ", ")
        return Place(name: name, latitude: first.latitude, longitude: first.longitude)
    }

    private func get<T: Decodable>(_ url: URL) async throws -> T {
        let (data, response) = try await session.data(from: url)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw WeatherError.badResponse }
        return try JSONDecoder().decode(T.self, from: data)
    }
}
