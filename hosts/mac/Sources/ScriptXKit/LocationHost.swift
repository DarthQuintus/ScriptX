import Contacts
import CoreLocation
import Foundation

/// sys.location und sys.geocode. Jede Abfrage ist ein eigenes Objekt, das sich bis zur Antwort selbst am Leben hält.
final class LocationRequest: NSObject, CLLocationManagerDelegate, @unchecked Sendable {
    typealias Done = @Sendable (Result<Any?, Error>) -> Void
    private let manager = CLLocationManager()
    private let done: Done
    private var keep: LocationRequest?
    private var requested = false

    /// Nur auf dem Haupt-Thread benutzen: CLLocationManager meldet sich auf dem Thread, der ihn angelegt hat.
    private init(accuracy: String?, done: @escaping Done) {
        self.done = done
        super.init()
        keep = self
        let accuracies: [String: CLLocationAccuracy] = ["tenMeters": kCLLocationAccuracyNearestTenMeters, "hundredMeters": kCLLocationAccuracyHundredMeters,
                                                        "kilometer": kCLLocationAccuracyKilometer, "threeKilometers": kCLLocationAccuracyThreeKilometers]
        manager.desiredAccuracy = accuracy.flatMap { accuracies[$0] } ?? kCLLocationAccuracyBest
        manager.delegate = self // ruft gleich locationManagerDidChangeAuthorization auf
        // Die Antwort auf „Standort verwenden?“ kann dauern, danach muss der Standort aber kommen.
        DispatchQueue.main.asyncAfter(deadline: .now() + 120) { [weak self] in
            self?.finish(.failure(WireError("host_error", "Der Standort ließ sich nicht bestimmen (Zeitüberschreitung).")))
        }
    }

    static func start(accuracy: String?, done: @escaping Done) {
        DispatchQueue.main.async { _ = LocationRequest(accuracy: accuracy, done: done) }
    }

    func locationManagerDidChangeAuthorization(_ m: CLLocationManager) {
        switch m.authorizationStatus {
        case .notDetermined: m.requestWhenInUseAuthorization()
        case .denied, .restricted: finish(.failure(MacSystemServices.denied("deinen Standort", "Ortungsdienste")))
        default:
            guard !requested else { return }
            requested = true
            m.requestLocation()
        }
    }

    func locationManager(_ m: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let l = locations.last else { return }
        finish(.success(["latitude": l.coordinate.latitude, "longitude": l.coordinate.longitude, "altitude": l.altitude,
                         "horizontalAccuracy": l.horizontalAccuracy, "verticalAccuracy": l.verticalAccuracy]))
    }

    func locationManager(_ m: CLLocationManager, didFailWithError error: Error) {
        // Ablehnung meldet schon locationManagerDidChangeAuthorization, aber nicht bei ausgeschalteten Ortungsdiensten.
        if (error as? CLError)?.code == .denied { finish(.failure(MacSystemServices.denied("deinen Standort", "Ortungsdienste"))); return }
        finish(.failure(WireError("host_error", "Der Standort ließ sich nicht bestimmen: \(error.localizedDescription)")))
    }

    private func finish(_ result: Result<Any?, Error>) {
        guard keep != nil else { return }
        keep = nil
        manager.delegate = nil
        done(result)
    }

    // MARK: Adresse zu Koordinaten

    static func geocode(_ p: [String: Any], done: @escaping Done) {
        guard let lat = p.number("latitude"), let lon = p.number("longitude"), CLLocationCoordinate2DIsValid(.init(latitude: lat, longitude: lon)) else {
            done(.failure(WireError("invalid_params", "Ungültige Koordinaten")))
            return
        }
        let geocoder = CLGeocoder()
        geocoder.reverseGeocodeLocation(CLLocation(latitude: lat, longitude: lon), preferredLocale: p.text("locale").map(Locale.init(identifier:))) { marks, error in
            withExtendedLifetime(geocoder) {
                if let marks { done(.success(["placemarks": marks.map(wirePlacemark)])) }
                else { done(.failure(WireError("host_error", "Keine Adresse gefunden: \(error?.localizedDescription ?? "")"))) }
            }
        }
    }

    private static func wirePlacemark(_ m: CLPlacemark) -> [String: Any] {
        var o: [String: Any] = [
            "name": wire(m.name), "isoCountryCode": wire(m.isoCountryCode), "country": wire(m.country), "postalCode": wire(m.postalCode),
            "administrativeArea": wire(m.administrativeArea), "subAdministrativeArea": wire(m.subAdministrativeArea), "locality": wire(m.locality),
            "subLocality": wire(m.subLocality), "thoroughfare": wire(m.thoroughfare), "subThoroughfare": wire(m.subThoroughfare),
            "inlandWater": wire(m.inlandWater), "ocean": wire(m.ocean), "areasOfInterest": m.areasOfInterest ?? [], "timeZone": wire(m.timeZone?.identifier),
        ]
        if let l = m.location { o["location"] = ["latitude": l.coordinate.latitude, "longitude": l.coordinate.longitude] }
        if let a = m.postalAddress {
            o["postalAddress"] = ["street": a.street, "city": a.city, "state": a.state, "postalCode": a.postalCode, "country": a.country,
                                  "isoCountryCode": a.isoCountryCode, "subLocality": a.subLocality, "subAdministrativeArea": a.subAdministrativeArea]
        }
        return o
    }
}
