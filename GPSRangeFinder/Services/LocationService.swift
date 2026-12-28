import CoreLocation
import Observation

/// Thin, battery-aware wrapper around CLLocationManager.
///
/// High-accuracy updates run only while `start()` is active (during a round, or briefly while
/// browsing courses), never in the background.
@MainActor
@Observable
final class LocationService: NSObject {
    enum Quality { case none, poor, fair, good }

    private(set) var location: CLLocation?
    private(set) var authorization: CLAuthorizationStatus = .notDetermined
    private(set) var isRunning = false

    /// Called on the main actor for every accepted fix.
    var onUpdate: (@MainActor (CLLocation) -> Void)?

    private let manager = CLLocationManager()

    override init() {
        super.init()
        authorization = manager.authorizationStatus
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyBest
        manager.distanceFilter = 1
        manager.activityType = .fitness
        manager.pausesLocationUpdatesAutomatically = false
    }

    var isDenied: Bool { authorization == .denied || authorization == .restricted }
    var needsPermission: Bool { authorization == .notDetermined }

    var point: GeoPoint? {
        guard let c = location?.coordinate else { return nil }
        let p = GeoPoint(latitude: c.latitude, longitude: c.longitude)
        return p.isValid ? p : nil
    }

    /// GPS quality bucket used for the accuracy badge (and to warn before trusting a number).
    var quality: Quality {
        guard let acc = location?.horizontalAccuracy, acc >= 0 else { return .none }
        if acc <= 8 { return .good }
        if acc <= 20 { return .fair }
        return .poor
    }

    func requestPermission() {
        if needsPermission { manager.requestWhenInUseAuthorization() }
    }

    func start() {
        requestPermission()
        guard !isRunning else { return }
        isRunning = true
        manager.startUpdatingLocation()
    }

    func stop() {
        guard isRunning else { return }
        isRunning = false
        manager.stopUpdatingLocation()
    }

    /// One-off coarse fix for finding nearby courses, without leaving GPS running.
    func requestOneShot() {
        requestPermission()
        if !isRunning { manager.requestLocation() }
    }

    fileprivate func accept(_ loc: CLLocation) {
        // Drop invalid, stale (cached from minutes ago) and useless fixes. Coarse fixes (Wi-Fi/cell)
        // are kept: they're fine for finding courses, and the accuracy badge flags them in a round.
        guard loc.horizontalAccuracy >= 0, loc.horizontalAccuracy < 500,
              abs(loc.timestamp.timeIntervalSinceNow) < 15 else { return }
        location = loc
        onUpdate?(loc)
    }
}

extension LocationService: CLLocationManagerDelegate {
    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let last = locations.last else { return }
        Task { @MainActor in self.accept(last) }
    }

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        let status = manager.authorizationStatus
        Task { @MainActor in
            self.authorization = status
            if (status == .authorizedWhenInUse || status == .authorizedAlways) && !self.isRunning {
                self.manager.requestLocation()
            }
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        // kCLErrorLocationUnknown is transient; the manager keeps trying. Nothing to surface.
    }
}
