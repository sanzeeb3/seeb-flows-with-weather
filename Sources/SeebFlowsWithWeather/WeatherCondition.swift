import Foundation

enum WeatherCondition: String, CaseIterable, Identifiable, Codable {
    case clear
    case partlyCloudy
    case cloudy
    case fog
    case drizzle
    case rain
    case heavyRain
    case snow
    case thunderstorm

    var id: String { rawValue }

    var label: String {
        switch self {
        case .clear: return "Clear"
        case .partlyCloudy: return "Partly cloudy"
        case .cloudy: return "Cloudy"
        case .fog: return "Fog"
        case .drizzle: return "Drizzle"
        case .rain: return "Rain"
        case .heavyRain: return "Heavy rain"
        case .snow: return "Snow"
        case .thunderstorm: return "Thunderstorm"
        }
    }

    func symbol(isDay: Bool = true) -> String {
        switch self {
        case .clear: return isDay ? "sun.max.fill" : "moon.stars.fill"
        case .partlyCloudy: return isDay ? "cloud.sun.fill" : "cloud.moon.fill"
        case .cloudy: return "cloud.fill"
        case .fog: return "cloud.fog.fill"
        case .drizzle: return "cloud.drizzle.fill"
        case .rain: return "cloud.rain.fill"
        case .heavyRain: return "cloud.heavyrain.fill"
        case .snow: return "cloud.snow.fill"
        case .thunderstorm: return "cloud.bolt.rain.fill"
        }
    }

    /// Maps WMO weather interpretation codes (used by Open-Meteo).
    static func fromWMO(_ code: Int) -> WeatherCondition {
        switch code {
        case 0: return .clear
        case 1, 2: return .partlyCloudy
        case 3: return .cloudy
        case 45, 48: return .fog
        case 51...57: return .drizzle
        case 61, 63, 66, 80, 81: return .rain
        case 65, 67, 82: return .heavyRain
        case 71...77, 85, 86: return .snow
        case 95...99: return .thunderstorm
        default: return .cloudy
        }
    }
}

struct WeatherSnapshot: Equatable {
    var condition: WeatherCondition
    var temperature: Double      // °C
    var windSpeed: Double        // km/h
    var windDirection: Double    // degrees, direction the wind comes FROM
    var isDay: Bool
    var sunrise: Date?
    var sunset: Date?
}
