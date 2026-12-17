import CoreLocation

/// One-shot CoreLocation lookup wrapped in async/await, with a timeout so an
/// unanswered permission prompt never blocks weather refreshes.
final class LocationProvider: NSObject, CLLocationManagerDelegate {
    private let manager = CLLocationManager()
    private var continuation: CheckedContinuation<CLLocation, Error>?
    private var timeoutWork: DispatchWorkItem?

    override init() {
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyKilometer
    }

    @MainActor
    func requestLocation(timeout: TimeInterval = 15) async throws -> CLLocation {
        guard continuation == nil else { throw WeatherError.noLocation }

        return try await withCheckedThrowingContinuation { cont in
            continuation = cont

            let work = DispatchWorkItem { [weak self] in self?.finish(.failure(WeatherError.noLocation)) }
            timeoutWork = work
            DispatchQueue.main.asyncAfter(deadline: .now() + timeout, execute: work)

            switch manager.authorizationStatus {
            case .notDetermined:
                manager.requestWhenInUseAuthorization()
            case .denied, .restricted:
                finish(.failure(WeatherError.noLocation))
            default:
                manager.requestLocation()
            }
        }
    }

    private func finish(_ result: Result<CLLocation, Error>) {
        timeoutWork?.cancel()
        timeoutWork = nil
        guard let cont = continuation else { return }
        continuation = nil
        cont.resume(with: result)
    }

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        guard continuation != nil else { return }
        switch manager.authorizationStatus {
        case .notDetermined:
            break
        case .denied, .restricted:
            finish(.failure(WeatherError.noLocation))
        default:
            manager.requestLocation()
        }
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        if let location = locations.last { finish(.success(location)) }
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        finish(.failure(error))
    }
}
