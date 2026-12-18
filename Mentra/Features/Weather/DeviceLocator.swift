import CoreLocation

/// The Mac's own location through CoreLocation: one fix at a time, named by CLGeocoder.
/// Only `requestPermission()` makes macOS ask the user for access.
@MainActor
final class DeviceLocator: NSObject, CLLocationManagerDelegate {
    var onPermissionChange: (@MainActor (LocationPermission) -> Void)?
    private let manager = CLLocationManager()
    private var waiting: [CheckedContinuation<CLLocation, Error>] = []
    private var timeout: Task<Void, Never>?

    override init() {
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyKilometer
    }

    var permission: LocationPermission { LocationPermission(manager.authorizationStatus) }

    func requestPermission() {
        manager.requestWhenInUseAuthorization()
    }

    /// The Mac's current place. Call it only while `permission` is `.granted`, because asking for a fix
    /// without permission makes macOS prompt the user.
    func currentPlace() async throws -> Place {
        let location = try await locate()
        let placemark = try? await CLGeocoder().reverseGeocodeLocation(location).first
        let name = placemark?.locality ?? placemark?.subAdministrativeArea ?? placemark?.administrativeArea
        return Place(name: name ?? "Current Location",
                     region: placemark?.administrativeArea,
                     country: placemark?.country,
                     coordinate: Coordinate(latitude: location.coordinate.latitude,
                                            longitude: location.coordinate.longitude))
    }

    private func locate() async throws -> CLLocation {
        try await withCheckedThrowingContinuation { continuation in
            waiting.append(continuation)
            guard waiting.count == 1 else { return }
            manager.requestLocation()
            timeout = Task { [weak self] in
                try? await Task.sleep(for: .seconds(20))
                guard !Task.isCancelled, let self else { return }
                manager.stopUpdatingLocation()
                finish(.failure(CLError(.locationUnknown)))
            }
        }
    }

    private func finish(_ result: Result<CLLocation, Error>) {
        timeout?.cancel()
        timeout = nil
        let continuations = waiting
        waiting = []
        continuations.forEach { $0.resume(with: result) }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let location = locations.last else { return }
        MainActor.assumeIsolated { finish(.success(location)) }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        MainActor.assumeIsolated { finish(.failure(error)) }
    }

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        MainActor.assumeIsolated { onPermissionChange?(permission) }
    }
}

private extension LocationPermission {
    init(_ status: CLAuthorizationStatus) {
        switch status {
        case .notDetermined: self = .notDetermined
        case .authorizedAlways: self = .granted
        case .restricted, .denied: self = .denied
        @unknown default: self = .denied
        }
    }
}
