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

/// The forecast for one place from one source, fetched only while a widget showing it is on screen.
/// Widgets asking for the same place and source share a model, and with it the requests.
@MainActor final class WeatherModel: ObservableObject {
  private static let interval: TimeInterval = 15 * 60
  private static var models: [Request: WeatherModel] = [:]
  private static var settings: AnyCancellable?

  static func of(_ place: WeatherPlace, source: WeatherSource) -> WeatherModel {
    let request = Request(place: place, source: source)
    if let model = models[request] { return model }
    let model = WeatherModel(request)
    models[request] = model
    // Forecasts nothing shows any more are let go once the settings stop asking for them.
    if settings == nil {
      settings = SettingsStore.shared.$settings.map(\.slots).removeDuplicates().receive(on: RunLoop.main)
        .sink { _ in MainActor.assumeIsolated { prune() } }
    }
    return model
  }

  private static func prune() {
    let settings = SettingsStore.shared.settings
    let wanted = Set(settings.slots.compactMap { slot -> Request? in
      guard let place = slot.options.place else { return nil }
      switch slot.kind {
      case .weather: return Request(place: place, source: slot.weatherSource)
      case .clock: return Request(place: place, source: settings.weatherSource(for: place))
      default: return nil
      }
    })
    models = models.filter { wanted.contains($0.key) || $0.value.users > 0 }
  }

  /// The KMA service key was saved or removed in Settings.
  static func keyChanged() {
    models.values.forEach { $0.restart() }
  }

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

  private let place: WeatherPlace
  private let source: WeatherSource
  private var users = 0
  private var timer: Timer?
  private var task: Task<Void, Never>?
  private var failures = 0
  private var nextAttempt = Date.distantPast
  private var cancellables = Set<AnyCancellable>()

  private init(_ request: Request) {
    place = request.place
    source = request.source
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

  private struct Request: Hashable {
    var place: WeatherPlace
    var source: WeatherSource
  }

  private func restart() {
    task?.cancel()
    task = nil
    forecast = nil
    updated = nil
    problem = nil
    failures = 0
    nextAttempt = .distantPast
    refreshIfDue()
  }

  private func refreshIfDue() {
    guard users > 0, !TelemetryHub.shared.isSuspended, task == nil, Date() >= nextAttempt else { return }
    let place = place, source = source
    task = Task { [weak self] in
      let result: Result<WeatherForecast, Error>
      do {
        result = .success(try await source == .kma ? Self.loadKMA(place) : Self.loadOpenMeteo(place, source: source))
      } catch {
        result = .failure(error)
      }
      guard let self, !Task.isCancelled else { return }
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
