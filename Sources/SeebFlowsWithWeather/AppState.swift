import AppKit
import Combine

@MainActor
final class AppState: ObservableObject {
    static let shared = AppState()

    // MARK: Published state

    @Published private(set) var snapshot: WeatherSnapshot?
    @Published private(set) var locationName = ""
    @Published private(set) var lastUpdated: Date?
    @Published private(set) var status: String? = "Fetching weather…"
    @Published private(set) var themeNotice: String?
    @Published private(set) var isRefreshing = false

    /// nil = follow live weather; otherwise preview/force a condition.
    @Published var override: WeatherCondition? { didSet { apply() } }
    /// nil = follow the real sun; otherwise preview a time of day.
    @Published var phaseOverride: DayPhase? { didSet { apply() } }

    @Published var soundEnabled: Bool { didSet { save(soundEnabled, Keys.sound) } }
    @Published var volume: Double { didSet { save(volume, Keys.volume) } }
    @Published var paused = false { didSet { apply() } }
    @Published var pauseOnBattery: Bool { didSet { save(pauseOnBattery, Keys.pauseOnBattery) } }

    @Published var themeWallpaper: Bool { didSet { save(themeWallpaper, Keys.themeWallpaper) } }
    @Published var themeDarkMode: Bool { didSet { save(themeDarkMode, Keys.themeDarkMode) } }
    @Published var themeAccent: Bool { didSet { save(themeAccent, Keys.themeAccent) } }

    @Published private(set) var manualCity: String

    var effectiveCondition: WeatherCondition { override ?? snapshot?.condition ?? .clear }

    var livePhase: DayPhase {
        DayPhase.compute(sunrise: snapshot?.sunrise, sunset: snapshot?.sunset, isDayFallback: snapshot?.isDay ?? true)
    }

    var effectivePhase: DayPhase { phaseOverride ?? livePhase }
    var isDay: Bool { effectivePhase.isDaylight }

    var isThrottledByPower: Bool { pauseOnBattery && power.shouldConservePower }

    // MARK: Collaborators

    private let defaults = UserDefaults.standard
    private let service = WeatherService()
    private let locationProvider = LocationProvider()
    private let power = PowerMonitor()
    private let desktop = DesktopWindowController()
    private let audio = AmbientAudio()
    private let theme = ThemeManager()

    private var cachedPlace: Place?
    private var timers: [Timer] = []
    private var started = false

    private enum Keys {
        static let sound = "soundEnabled"
        static let volume = "volume"
        static let pauseOnBattery = "pauseOnBattery"
        static let city = "manualCity"
        static let themeWallpaper = "themeWallpaper"
        static let themeDarkMode = "themeDarkMode"
        static let themeAccent = "themeAccent"
    }

    private init() {
        defaults.register(defaults: [
            Keys.sound: true, Keys.volume: 0.5, Keys.pauseOnBattery: true,
            Keys.themeWallpaper: true, Keys.themeDarkMode: true, Keys.themeAccent: false,
        ])
        soundEnabled = defaults.bool(forKey: Keys.sound)
        volume = defaults.double(forKey: Keys.volume)
        pauseOnBattery = defaults.bool(forKey: Keys.pauseOnBattery)
        themeWallpaper = defaults.bool(forKey: Keys.themeWallpaper)
        themeDarkMode = defaults.bool(forKey: Keys.themeDarkMode)
        themeAccent = defaults.bool(forKey: Keys.themeAccent)
        manualCity = defaults.string(forKey: Keys.city) ?? ""
    }

    private func save(_ value: Any, _ key: String) {
        defaults.set(value, forKey: key)
        apply()
    }

    // MARK: Lifecycle

    func start() {
        guard !started else { return }
        started = true

        desktop.onLightning = { [weak self] in self?.audio.thunder() }
        desktop.onScreensChanged = { [weak self] in
            self?.theme.invalidateWallpapers()
            self?.apply()
        }
        desktop.start()

        theme.onNotice = { [weak self] in self?.themeNotice = $0 }

        power.onChange = { [weak self] in self?.apply() }
        power.start()

        timers = [
            Timer.scheduledTimer(withTimeInterval: 15 * 60, repeats: true) { _ in
                Task { @MainActor in await AppState.shared.refresh() }
            },
            // Day → golden hour → night happens between weather refreshes.
            Timer.scheduledTimer(withTimeInterval: 5 * 60, repeats: true) { _ in
                Task { @MainActor in AppState.shared.apply() }
            },
        ]
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification, object: nil, queue: .main
        ) { _ in
            Task { @MainActor in await AppState.shared.refresh() }
        }

        apply()
        Task { await refresh() }
    }

    /// Called on quit: leave the Mac looking the way we found it.
    func shutdown() {
        theme.restoreAll()
    }

    func setCity(_ city: String) {
        let trimmed = city.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed != manualCity else { return }
        manualCity = trimmed
        cachedPlace = nil
        defaults.set(trimmed, forKey: Keys.city)
        Task { await refresh() }
    }

    func refresh() async {
        guard !isRefreshing else { return }
        isRefreshing = true
        defer { isRefreshing = false }

        do {
            let place = try await resolvePlace()
            snapshot = try await service.fetch(latitude: place.latitude, longitude: place.longitude)
            locationName = place.name
            lastUpdated = Date()
            status = nil
        } catch {
            status = error.localizedDescription
        }
        apply()
    }

    private func resolvePlace() async throws -> Place {
        if !manualCity.isEmpty {
            if let cachedPlace { return cachedPlace }
            let place = try await service.geocode(city: manualCity)
            cachedPlace = place
            return place
        }
        do {
            let location = try await locationProvider.requestLocation()
            return Place(
                name: "Current location",
                latitude: location.coordinate.latitude,
                longitude: location.coordinate.longitude
            )
        } catch {
            throw WeatherError.noLocation
        }
    }

    // MARK: Applying

    /// Pushes the current state to the desktop scenes, audio and system theme.
    private func apply() {
        guard started else { return }
        objectWillChange.send()  // phase is time-derived; keep the menu current

        let running = !paused && !isThrottledByPower
        let condition = effectiveCondition
        let phase = effectivePhase

        var params = SceneParameters()
        params.condition = condition
        params.phase = phase
        if let snapshot {
            params.windSpeed = snapshot.windSpeed
            params.windDirection = snapshot.windDirection
            params.temperature = snapshot.temperature
        }

        desktop.update(params, running: running)
        audio.update(
            mix: AmbientMix(condition: condition, windSpeed: params.windSpeed),
            enabled: soundEnabled && running,
            volume: Float(volume)
        )

        // Don't theme the system from placeholder data before the first forecast arrives.
        let options = ThemeManager.Options(wallpaper: themeWallpaper, darkMode: themeDarkMode, accent: themeAccent)
        if snapshot != nil || override != nil {
            theme.apply(WeatherTheme(condition: condition, phase: phase), condition: condition, phase: phase, options: options)
        } else {
            // Still honour "off" right away (e.g. restore after a crash last session).
            theme.restoreDisabled(options)
        }
    }
}
