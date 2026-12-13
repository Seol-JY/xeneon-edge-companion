import CoreLocation
import EdgeCore
import MapKit

/// Finds the weather widget's place for Settings: suggestions from Apple Maps while typing, or the
/// Mac's own location when asked. Used on the main thread only.
final class PlaceFinder: NSObject, ObservableObject, MKLocalSearchCompleterDelegate, CLLocationManagerDelegate {
  enum Problem { case search, locationDenied, locationUnavailable }

  @Published private(set) var suggestions: [MKLocalSearchCompletion] = []
  @Published private(set) var isLocating = false
  @Published var problem: Problem?

  private let completer = MKLocalSearchCompleter()
  private var search: MKLocalSearch?
  private var manager: CLLocationManager?
  private var located: ((WeatherPlace) -> Void)?

  override init() {
    super.init()
    completer.resultTypes = [.address]
    completer.delegate = self
  }

  // MARK: Search

  /// Suggests places for what has been typed so far.
  func suggest(_ text: String) {
    let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
    problem = nil
    if text.isEmpty {
      completer.cancel()
      suggestions = []
    } else {
      completer.queryFragment = text
    }
  }

  /// Looks up where a suggestion is.
  func resolve(_ suggestion: MKLocalSearchCompletion, done: @escaping (WeatherPlace) -> Void) {
    search?.cancel()
    let search = MKLocalSearch(request: MKLocalSearch.Request(completion: suggestion))
    self.search = search
    search.start { [weak self] response, _ in
      DispatchQueue.main.async {
        guard let self, self.search === search else { return }
        self.search = nil
        guard let item = response?.mapItems.first else {
          self.problem = .search
          return
        }
        let coordinate = item.placemark.coordinate
        done(WeatherPlace(name: suggestion.title, region: suggestion.subtitle,
                          latitude: Self.rounded(coordinate.latitude), longitude: Self.rounded(coordinate.longitude)))
      }
    }
  }

  func completerDidUpdateResults(_ completer: MKLocalSearchCompleter) {
    suggestions = Array(completer.results.prefix(6))
  }

  func completer(_ completer: MKLocalSearchCompleter, didFailWithError error: Error) {
    suggestions = []
  }

  // MARK: The Mac's location

  /// Reads the Mac's location once; macOS asks for permission the first time.
  func locate(done: @escaping (WeatherPlace) -> Void) {
    guard !isLocating else { return }
    let manager = self.manager ?? CLLocationManager()
    manager.delegate = self
    manager.desiredAccuracy = kCLLocationAccuracyKilometer
    self.manager = manager
    located = done
    problem = nil
    isLocating = true
    switch manager.authorizationStatus {
    case .notDetermined: manager.requestWhenInUseAuthorization()
    case .denied, .restricted: fail(.locationDenied)
    default: manager.requestLocation()
    }
  }

  func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
    guard isLocating else { return }
    switch manager.authorizationStatus {
    case .notDetermined: break
    case .denied, .restricted: fail(.locationDenied)
    default: manager.requestLocation()
    }
  }

  func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
    guard isLocating, let location = locations.last else { return }
    CLGeocoder().reverseGeocodeLocation(location) { [weak self] placemarks, _ in
      DispatchQueue.main.async {
        guard let self, self.isLocating else { return }
        let mark = placemarks?.first
        let name = mark?.subLocality ?? mark?.locality ?? mark?.administrativeArea ?? ""
        let region = [mark?.locality, mark?.administrativeArea, mark?.country]
          .compactMap { $0 }.filter { !$0.isEmpty && $0 != name }
        var unique: [String] = []
        for part in region where !unique.contains(part) { unique.append(part) }
        let place = WeatherPlace(name: name, region: unique.joined(separator: ", "),
                                 latitude: Self.rounded(location.coordinate.latitude),
                                 longitude: Self.rounded(location.coordinate.longitude))
        self.isLocating = false
        self.located?(place)
        self.located = nil
      }
    }
  }

  func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
    guard isLocating else { return }
    fail((error as? CLError)?.code == .denied ? .locationDenied : .locationUnavailable)
  }

  private func fail(_ problem: Problem) {
    isLocating = false
    located = nil
    self.problem = problem
  }

  /// About a kilometre: enough for a forecast, and no more precise than it needs to be.
  private static func rounded(_ degrees: Double) -> Double { (degrees * 100).rounded() / 100 }
}
