import Foundation
import CoreLocation
import Observation

@MainActor
protocol LocationManaging: AnyObject {
    var delegate: (any CLLocationManagerDelegate)? { get set }
    var desiredAccuracy: CLLocationAccuracy { get set }
    var authorizationStatus: CLAuthorizationStatus { get }
    func requestWhenInUseAuthorization()
    func requestLocation()
}

extension CLLocationManager: LocationManaging {}

/// Opt-in, one-shot location so sunrise/sunset can be computed locally.
@MainActor
@Observable
final class LocationService: NSObject, CLLocationManagerDelegate {
    static let shared = LocationService()

    private(set) var coordinate: CLLocationCoordinate2D?
    private(set) var authorization: CLAuthorizationStatus = .notDetermined
    private let makeManager: () -> any LocationManaging
    private var manager: (any LocationManaging)?

    init(makeManager: @escaping () -> any LocationManaging = { CLLocationManager() }) {
        self.makeManager = makeManager
        super.init()
    }

    var isAuthorized: Bool {
        #if os(iOS)
        authorization == .authorizedWhenInUse || authorization == .authorizedAlways
        #else
        authorization == .authorized || authorization == .authorizedAlways
        #endif
    }

    func setEnabled(_ enabled: Bool) {
        guard enabled != (manager != nil) else { return }
        if enabled {
            let manager = makeManager()
            self.manager = manager
            authorization = manager.authorizationStatus
            manager.desiredAccuracy = kCLLocationAccuracyReduced
            manager.delegate = self

            if authorization == .notDetermined {
                manager.requestWhenInUseAuthorization()
            } else if isAuthorized {
                manager.requestLocation()
            }
        } else {
            manager?.delegate = nil
            manager = nil
            coordinate = nil
            authorization = .notDetermined
        }
    }

    func authorizationChanged(_ status: CLAuthorizationStatus, from source: any LocationManaging) {
        guard let manager, source === manager, status != authorization else { return }
        authorization = status
        if isAuthorized {
            manager.requestLocation()
        } else {
            coordinate = nil
        }
    }

    func receivedLocation(_ coordinate: CLLocationCoordinate2D, from source: any LocationManaging) {
        guard let manager, source === manager, isAuthorized else { return }
        self.coordinate = coordinate
    }

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        // Core Location calls delegates on the run loop where the manager was created.
        let status = manager.authorizationStatus
        let source = ObjectIdentifier(manager)
        MainActor.assumeIsolated {
            guard let current = self.manager, ObjectIdentifier(current) == source else { return }
            self.authorizationChanged(status, from: current)
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let coordinate = locations.last?.coordinate else { return }
        let source = ObjectIdentifier(manager)
        MainActor.assumeIsolated {
            guard let current = self.manager, ObjectIdentifier(current) == source else { return }
            self.receivedLocation(coordinate, from: current)
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {}
}
