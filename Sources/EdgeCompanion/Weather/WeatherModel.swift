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

  /// Why nothing new could be shown.
  enum Problem: Equatable {
    /// The request failed; it is tried again.
    case network
    /// KMA is chosen but no service key has been entered.
    case missingKey
    /// KMA refused the service key.
    case refusedKey
    /// KMA is chosen for a place outside Korea.
    case outsideKorea
  }

  @Published private(set) var forecast: WeatherForecast?
  /// Set when the last request failed; `forecast` still holds the previous reply, if any.
  @Published private(set) var problem: Problem?
  var failed: Bool { problem != nil }
  /// When the forecast shown was received.
  private(set) var updated: Date?

  /// The shown values are old enough to be misleading.
  var isStale: Bool { updated.map { Date().timeIntervalSince($0) > 3600 } ?? false }

  private var place: WeatherPlace?
  private var source = WeatherSource.auto
  private var users = 0
  private var timer: Timer?
  private var task: Task<Void, Never>?
  private var failures = 0
  private var nextAttempt = Date.distantPast
  private var cancellables = Set<AnyCancellable>()

  private init() {
    SettingsStore.shared.$settings.map { Request(place: $0.weatherPlace, source: $0.weatherSource) }.removeDuplicates()
      .sink { [weak self] request in self?.requestChanged(request) }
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

  private struct Request: Equatable {
    var place: WeatherPlace?
    var source: WeatherSource
  }

  private func requestChanged(_ request: Request) {
    place = request.place
    source = request.source
    task?.cancel()
    task = nil
    forecast = nil
    updated = nil
    problem = nil
    failures = 0
    nextAttempt = .distantPast
    refreshIfDue()
  }

  /// The KMA service key was saved or removed in Settings.
  func keyChanged() {
    requestChanged(Request(place: place, source: source))
  }

  private func refreshIfDue() {
    guard users > 0, !TelemetryHub.shared.isSuspended, task == nil, Date() >= nextAttempt, let place else { return }
    let source = source
    task = Task { [weak self] in
      let result: Result<WeatherForecast, Error>
      do {
        result = .success(try await source == .kma ? Self.loadKMA(place) : Self.loadOpenMeteo(place, source: source))
      } catch {
        result = .failure(error)
      }
      // A reply for a place or source that has since been changed is dropped.
      guard let self, !Task.isCancelled, self.place == place, self.source == source else { return }
      self.finish(result)
    }
  }

  private func finish(_ result: Result<WeatherForecast, Error>) {
    task = nil
    switch result {
    case let .success(forecast):
      updated = Date()
      failures = 0
      nextAttempt = Date().addingTimeInterval(Self.interval)
      self.forecast = forecast
      problem = nil
    case let .failure(error):
      let problem = Self.problem(for: error)
      // Retry after 1, 2, 4, 8, then every 15 minutes. What only Settings can fix waits the full time.
      nextAttempt = Date().addingTimeInterval(problem == .network ? min(60 * pow(2, Double(failures)), Self.interval) : Self.interval)
      failures += 1
      self.problem = problem
      if problem != .network { forecast = nil }
      if failures == 1 { Log.info(.dashboard, "weather: \(Self.describe(error))") }
    }
  }

  private static func problem(for error: Error) -> Problem {
    switch error {
    case Setup.missingKey: return .missingKey
    case KMA.Failure.key: return .refusedKey
    case KMA.Failure.outsideKorea: return .outsideKorea
    default: return .network
    }
  }

  private enum Setup: Error { case missingKey }

  // MARK: Sources

  nonisolated private static func loadOpenMeteo(_ place: WeatherPlace, source: WeatherSource) async throws -> WeatherForecast {
    guard let url = OpenMeteo.forecastURL(for: place, source: source) else { throw URLError(.badURL) }
    return try OpenMeteo.forecast(from: await fetch(url))
  }

  /// Three requests: the newest forecast, today's 02:00 one for the day's low and high, and the
  /// latest observation for the weather right now. Only the first has to succeed.
  nonisolated private static func loadKMA(_ place: WeatherPlace) async throws -> WeatherForecast {
    guard let cell = KMA.grid(latitude: place.latitude, longitude: place.longitude) else { throw KMA.Failure.outsideKorea }
    guard let key = WeatherKeychain.get(WeatherKeychain.kmaKey), !key.isEmpty else { throw Setup.missingKey }
    let now = Date()
    let latestBase = KMA.forecastBase(at: now), dayBase = KMA.dayBase(at: now)
    guard let latestURL = KMA.forecastURL(key: key, base: latestBase, x: cell.x, y: cell.y),
          let dayURL = KMA.forecastURL(key: key, base: dayBase, x: cell.x, y: cell.y),
          let observedURL = KMA.observationURL(key: key, base: KMA.observationBase(at: now), x: cell.x, y: cell.y) else { throw URLError(.badURL) }
    async let latestData = fetch(latestURL, refusal: KMA.Failure.key)
    async let dayItems = dayBase == latestBase ? [] : (try? KMA.items(from: await fetch(dayURL))) ?? []
    async let observed = (try? KMA.observation(from: await fetch(observedURL))) ?? [:]
    let latest = try KMA.items(from: await latestData)
    return try KMA.forecast(latest: latest, day: await dayItems, observed: await observed, place: place, now: now)
  }

  /// `refusal` is thrown for a 401 or 403, which is how a service turns down a key.
  nonisolated private static func fetch(_ url: URL, refusal: Error? = nil) async throws -> Data {
    let request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 20)
    let (data, response) = try await URLSession.shared.data(for: request)
    let status = (response as? HTTPURLResponse)?.statusCode
    if let refusal, status == 401 || status == 403 { throw refusal }
    guard status == 200 else { throw URLError(.badServerResponse) }
    return data
  }

  /// URL errors carry the request address, and with it the place and the key; log only the code.
  private static func describe(_ error: Error) -> String {
    switch error {
    case let error as URLError: return "request failed (\(error.code.rawValue))"
    case let error as KMA.Failure: return "KMA: \(error)"
    case Setup.missingKey: return "KMA: no service key"
    default: return "unrecognized reply"
    }
  }
}
