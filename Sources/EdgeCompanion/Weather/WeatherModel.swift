import Combine
import EdgeCore
import Foundation

/// Temperature unit for the weather widget; wind follows it (km/h or mph).
enum WeatherUnit: String, Codable, CaseIterable {
  case system, celsius, fahrenheit

  var isFahrenheit: Bool {
    switch self {
    case .system: return UnitTemperature(forLocale: .current) == .fahrenheit
    case .celsius: return false
    case .fahrenheit: return true
    }
  }
}

/// Forecast for the place chosen in Settings, fetched only while a weather widget is on screen.
@MainActor final class WeatherModel: ObservableObject {
  static let shared = WeatherModel()
  private static let interval: TimeInterval = 15 * 60

  @Published private(set) var forecast: WeatherForecast?
  /// The last request failed; `forecast` still holds the previous reply, if any.
  @Published private(set) var failed = false
  private var updated: Date?

  /// The shown values are old enough to be misleading.
  var isStale: Bool { updated.map { Date().timeIntervalSince($0) > 3600 } ?? false }

  private var place: WeatherPlace?
  private var users = 0
  private var timer: Timer?
  private var task: URLSessionDataTask?
  private var failures = 0
  private var nextAttempt = Date.distantPast
  private var cancellables = Set<AnyCancellable>()

  private init() {
    SettingsStore.shared.$settings.map(\.weatherPlace).removeDuplicates()
      .sink { [weak self] place in self?.placeChanged(place) }
      .store(in: &cancellables)
    NotificationCenter.default.publisher(for: .edgeDashboardSuspensionChanged)
      .sink { [weak self] _ in self?.refreshIfDue() }
      .store(in: &cancellables)
  }

  func retain() {
    users += 1
    guard users == 1 else { return }
    let t = Timer(timeInterval: 60, repeats: true) { [weak self] _ in
      MainActor.assumeIsolated { self?.refreshIfDue() }
    }
    t.tolerance = 10
    RunLoop.main.add(t, forMode: .common)
    timer = t
    refreshIfDue()
  }

  func release() {
    users = max(0, users - 1)
    guard users == 0 else { return }
    timer?.invalidate()
    timer = nil
  }

  private func placeChanged(_ place: WeatherPlace?) {
    self.place = place
    task?.cancel()
    task = nil
    forecast = nil
    updated = nil
    failed = false
    failures = 0
    nextAttempt = .distantPast
    refreshIfDue()
  }

  private func refreshIfDue() {
    guard users > 0, !TelemetryHub.shared.isSuspended, task == nil, Date() >= nextAttempt,
          let place, let url = OpenMeteo.forecastURL(for: place) else { return }
    let request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 20)
    let task = URLSession.shared.dataTask(with: request) { [weak self] data, response, error in
      let result = Result { try OpenMeteo.forecast(from: Self.body(data, response, error)) }
      DispatchQueue.main.async {
        // A reply for a place that has since been changed is dropped.
        guard let self, self.place == place else { return }
        self.finish(result)
      }
    }
    self.task = task
    task.resume()
  }

  private func finish(_ result: Result<WeatherForecast, Error>) {
    task = nil
    switch result {
    case let .success(forecast):
      updated = Date()
      failures = 0
      nextAttempt = Date().addingTimeInterval(Self.interval)
      self.forecast = forecast
      failed = false
    case let .failure(error):
      // Retry after 1, 2, 4, 8, then every 15 minutes.
      nextAttempt = Date().addingTimeInterval(min(60 * pow(2, Double(failures)), Self.interval))
      failures += 1
      failed = true
      if failures == 1 { Log.info(.dashboard, "weather: \(Self.describe(error))") }
    }
  }

  /// Places matching a name typed in Settings.
  static func search(_ name: String) async throws -> [WeatherPlace] {
    guard let url = OpenMeteo.searchURL(name: name, language: tr("ko", "en")) else { return [] }
    let (data, response) = try await URLSession.shared.data(for: URLRequest(url: url, timeoutInterval: 20))
    return try OpenMeteo.places(from: body(data, response, nil))
  }

  nonisolated private static func body(_ data: Data?, _ response: URLResponse?, _ error: Error?) throws -> Data {
    if let error { throw error }
    guard let data, (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
    return data
  }

  /// URL errors carry the request address, and with it the place; log only the code.
  private static func describe(_ error: Error) -> String {
    (error as? URLError).map { "request failed (\($0.code.rawValue))" } ?? "unrecognized reply"
  }
}
