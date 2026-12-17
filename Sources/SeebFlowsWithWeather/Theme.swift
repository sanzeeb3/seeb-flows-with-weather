import AppKit

/// Time of day as the theme sees it.
enum DayPhase: String, CaseIterable, Identifiable {
    case day
    case golden   // ~40 min either side of sunrise / sunset
    case night

    var id: String { rawValue }

    var label: String {
        switch self {
        case .day: return "Day"
        case .golden: return "Golden hour"
        case .night: return "Night"
        }
    }

    var isDaylight: Bool { self != .night }

    static func compute(now: Date = Date(), sunrise: Date?, sunset: Date?, isDayFallback: Bool) -> DayPhase {
        guard let sunrise, let sunset else { return isDayFallback ? .day : .night }
        let window: TimeInterval = 40 * 60
        if abs(now.timeIntervalSince(sunrise)) < window || abs(now.timeIntervalSince(sunset)) < window {
            return .golden
        }
        return (now > sunrise && now < sunset) ? .day : .night
    }
}

/// System accent colours, matching the values System Settings writes.
enum AccentColor: Int {
    case graphite = -1, red = 0, orange = 1, yellow = 2, green = 3, blue = 4, purple = 5, pink = 6

    var highlight: String {
        switch self {
        case .graphite: return "0.847059 0.847059 0.862745 Graphite"
        case .red: return "1.000000 0.733333 0.721569 Red"
        case .orange: return "1.000000 0.874510 0.701961 Orange"
        case .yellow: return "1.000000 0.937255 0.690196 Yellow"
        case .green: return "0.752941 0.964706 0.678431 Green"
        case .blue: return "0.698039 0.843137 1.000000 Blue"
        case .purple: return "0.968627 0.831373 1.000000 Purple"
        case .pink: return "1.000000 0.749020 0.823529 Pink"
        }
    }
}

enum CelestialBody { case none, sun, moon }

struct WallpaperPalette {
    var sky: [CGColor]          // top, middle, horizon
    var mountains: [CGColor]    // far → near
    var body: CelestialBody
    var stars: Bool
    var snowCaps: Bool          // caps on every range (far range always has some)
    var haze: CGFloat           // 0...1 atmospheric haze between ranges
    var lowSun = false          // golden hour: sun near the horizon
}

/// Everything that makes up the look for one condition at one time of day.
struct WeatherTheme {
    var palette: WallpaperPalette
    var prefersDark: Bool
    var accent: AccentColor

    /// Bump when the drawing changes so cached wallpapers are re-rendered.
    static let renderVersion = 2

    init(condition: WeatherCondition, phase: DayPhase) {
        palette = WeatherTheme.palette(condition, phase)
        prefersDark = phase == .night || condition == .thunderstorm || condition == .heavyRain
        accent = WeatherTheme.accent(condition, phase)
    }

    private static func accent(_ c: WeatherCondition, _ phase: DayPhase) -> AccentColor {
        switch c {
        case .clear: return phase == .night ? .purple : phase == .golden ? .orange : .yellow
        case .partlyCloudy: return phase == .golden ? .orange : .blue
        case .cloudy, .fog: return .graphite
        case .drizzle, .rain, .heavyRain, .snow: return .blue
        case .thunderstorm: return .purple
        }
    }

    // MARK: Palettes

    private static func palette(_ c: WeatherCondition, _ phase: DayPhase) -> WallpaperPalette {
        var p = dayPalette(c)

        switch phase {
        case .day:
            break
        case .golden:
            switch c {
            case .clear:
                p.sky = hex(0x2B3F7A, 0xD9776A, 0xFFC37A)
                p.mountains = hex(0x8A6A7E, 0x5B4560, 0x2F2440)
                p.lowSun = true
            case .partlyCloudy:
                p.sky = hex(0x3C4E80, 0xC98A7E, 0xF2C79A)
                p.mountains = hex(0x8C7486, 0x5E4E66, 0x342B45)
                p.lowSun = true
            default:
                // Overcast: just a warm glow low on the horizon.
                p.sky[2] = mix(p.sky[2], hexColor(0xFFB070), 0.3)
            }
        case .night:
            if c == .clear || c == .partlyCloudy {
                p.sky = hex(0x050A1F, 0x0D1A3A, 0x1E2E55)
                p.mountains = hex(0x1A2440, 0x121A30, 0x0A0F1E)
                p.stars = true
            } else {
                p.sky = p.sky.map(nightShift)
                p.mountains = p.mountains.map(nightShift)
            }
            p.body = (c == .clear || c == .partlyCloudy) ? .moon : .none
        }
        return p
    }

    private static func dayPalette(_ c: WeatherCondition) -> WallpaperPalette {
        switch c {
        case .clear:
            return .init(sky: hex(0x2E7BD6, 0x6FB0EA, 0xF3D9A6), mountains: hex(0x7C9CC0, 0x4F6F92, 0x2C445E),
                         body: .sun, stars: false, snowCaps: false, haze: 0.15)
        case .partlyCloudy:
            return .init(sky: hex(0x4A84C4, 0x8DB6DE, 0xDCE6EE), mountains: hex(0x8299B3, 0x576F8A, 0x33465C),
                         body: .sun, stars: false, snowCaps: false, haze: 0.2)
        case .cloudy:
            return .init(sky: hex(0x7D8794, 0xA3ABB5, 0xC9CED3), mountains: hex(0x8B939C, 0x646C76, 0x424951),
                         body: .none, stars: false, snowCaps: false, haze: 0.3)
        case .fog:
            return .init(sky: hex(0xB9BEC3, 0xCDD1D5, 0xDDE0E3), mountains: hex(0xBFC4C8, 0xA9AFB4, 0x8F969C),
                         body: .none, stars: false, snowCaps: false, haze: 0.7)
        case .drizzle:
            return .init(sky: hex(0x6E7883, 0x8C959F, 0xAEB5BC), mountains: hex(0x78828C, 0x59626B, 0x3B434B),
                         body: .none, stars: false, snowCaps: false, haze: 0.35)
        case .rain:
            return .init(sky: hex(0x4D5763, 0x69737E, 0x8C949C), mountains: hex(0x5A646E, 0x424B54, 0x2A3138),
                         body: .none, stars: false, snowCaps: false, haze: 0.4)
        case .heavyRain:
            return .init(sky: hex(0x353D47, 0x4A535D, 0x646C75), mountains: hex(0x434B54, 0x30373F, 0x1E2329),
                         body: .none, stars: false, snowCaps: false, haze: 0.45)
        case .snow:
            return .init(sky: hex(0xA9B8C9, 0xC9D4DF, 0xE8EDF2), mountains: hex(0xD6DEE7, 0xB8C4D1, 0x93A2B2),
                         body: .none, stars: false, snowCaps: true, haze: 0.35)
        case .thunderstorm:
            return .init(sky: hex(0x262A36, 0x3A3F4E, 0x565A68), mountains: hex(0x343846, 0x252833, 0x16181F),
                         body: .none, stars: false, snowCaps: false, haze: 0.3)
        }
    }

    // MARK: Colour helpers

    static func hexColor(_ value: Int) -> CGColor {
        CGColor(red: CGFloat((value >> 16) & 0xFF) / 255,
                green: CGFloat((value >> 8) & 0xFF) / 255,
                blue: CGFloat(value & 0xFF) / 255, alpha: 1)
    }

    private static func hex(_ values: Int...) -> [CGColor] { values.map(hexColor) }

    static func mix(_ a: CGColor, _ b: CGColor, _ t: CGFloat) -> CGColor {
        let ca = rgb(a), cb = rgb(b)
        return CGColor(red: ca.0 + (cb.0 - ca.0) * t, green: ca.1 + (cb.1 - ca.1) * t,
                       blue: ca.2 + (cb.2 - ca.2) * t, alpha: 1)
    }

    private static func nightShift(_ c: CGColor) -> CGColor {
        let v = rgb(c)
        return CGColor(red: v.0 * 0.25 + 0.01, green: v.1 * 0.25 + 0.02, blue: v.2 * 0.3 + 0.06, alpha: 1)
    }

    static func rgb(_ c: CGColor) -> (CGFloat, CGFloat, CGFloat) {
        let comps = c.converted(to: CGColorSpaceCreateDeviceRGB(), intent: .defaultIntent, options: nil)?.components ?? [0, 0, 0, 1]
        return (comps[0], comps[1], comps[2])
    }
}
