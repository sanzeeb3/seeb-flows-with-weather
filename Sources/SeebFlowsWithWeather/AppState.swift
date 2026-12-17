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
    @Published private(set) var isRefreshing = false

    /// nil = follow live weather; otherwise preview/force a condition.
    @Published var override: WeatherCondition? { didSet { apply() } }

    @Published var soundEnabled: Bool { didSet { defaults.set(soundEnabled, forKey: Keys.sound); apply() } }
    @Published var volume: Double { didSet { defaults.set(volume, forKey: Keys.volume); apply() } }
    @Published var paused = false { didSet { apply() } }
    @Published var pauseOnBattery: Bool { didSet { defaults.set(pauseOnBattery, forKey: Keys.pauseOnBattery); apply() } }
    @Published private(set) var manualCity: String

    var effectiveCondition: WeatherCondition { override ?? snapshot?.condition ?? .clear }
    var isDay: Bool { snapshot?.isDay ?? true }

    var isThrottledByPower: Bool { pauseOnBattery && power.shouldConservePower }

    // MARK: Collaborators

    private let defaults = UserDefaults.standard
    private let service = WeatherService()
    private let locationProvider = LocationProvider()
    private let power = PowerMonitor()
    private let desktop = DesktopWindowController()
    private let audio = AmbientAudio()

    private var cachedPlace: Place?
    private var refreshTimer: Timer?
    private var started = false

    private enum Keys {
        static let sound = "soundEnabled"
        static let volume = "volume"
        static let pauseOnBattery = "pauseOnBattery"
        static let city = "manualCity"
    }

    private init() {
        defaults.register(defaults: [Keys.sound: true, Keys.volume: 0.5, Keys.pauseOnBattery: true])
        soundEnabled = defaults.bool(forKey: Keys.sound)
        volume = defaults.double(forKey: Keys.volume)
        pauseOnBattery = defaults.bool(forKey: Keys.pauseOnBattery)
        manualCity = defaults.string(forKey: Keys.city) ?? ""
    }

    func start() {
        guard !started else { return }
        started = true

        desktop.onLightning = { [weak self] in self?.audio.thunder() }
        desktop.start()

        power.onChange = { [weak self] in self?.apply() }
        power.start()

        refreshTimer = Timer.scheduledTimer(withTimeInterval: 20 * 60, repeats: true) { _ in
            Task { @MainActor in await AppState.shared.refresh() }
        }
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification, object: nil, queue: .main
        ) { _ in
            Task { @MainActor in await AppState.shared.refresh() }
        }

        apply()
        Task { await refresh() }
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

    /// Pushes the current state to the desktop scenes and the audio engine.
    private func apply() {
        guard started else { return }
        let running = !paused && !isThrottledByPower

        var params = SceneParameters()
        params.condition = effectiveCondition
        if let snapshot {
            params.windSpeed = snapshot.windSpeed
            params.windDirection = snapshot.windDirection
            params.isDay = snapshot.isDay
            params.temperature = snapshot.temperature
        }

        desktop.update(params, running: running)
        audio.update(
            mix: AmbientMix(condition: params.condition, windSpeed: params.windSpeed),
            enabled: soundEnabled && running,
            volume: Float(volume)
        )
    }
}
