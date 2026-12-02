import Combine
import EdgeCore
import Foundation

/// Quotes for the stocks widget from Yahoo Finance's public chart endpoint (no account or key).
/// Requests are made only while a stocks widget is on screen, plus once when the symbols are
/// applied in Settings: every minute while a market is open, every 15 minutes otherwise.
@MainActor
final class StockService: ObservableObject {
  static let shared = StockService()

  enum Problem: Equatable { case notFound, failed }

  @Published private(set) var quotes: [String: StockQuote] = [:]
  /// Why the last request for a symbol brought nothing. Its earlier quote, if any, stays in `quotes`.
  @Published private(set) var problems: [String: Problem] = [:]

  private var symbols: [String] = []
  private var users = 0
  private var timer: Timer?
  private var inFlight = Set<String>()
  private var lastAttempt: [String: Date] = [:]
  private var failures: [String: Int] = [:]
  private var subscriptions = Set<AnyCancellable>()

  private let session: URLSession = {
    let config = URLSessionConfiguration.ephemeral
    config.timeoutIntervalForRequest = 15
    config.requestCachePolicy = .reloadIgnoringLocalCacheData
    config.httpShouldSetCookies = false
    return URLSession(configuration: config)
  }()

  private init() {
    SettingsStore.shared.$settings.map(\.stockSymbols).removeDuplicates().sink { [weak self] symbols in
      MainActor.assumeIsolated { self?.use(symbols) }
    }
    .store(in: &subscriptions)
    NotificationCenter.default.publisher(for: .edgeDashboardSuspensionChanged).sink { [weak self] _ in
      MainActor.assumeIsolated { self?.updateTimer() }
    }
    .store(in: &subscriptions)
  }

  /// The widget calls this on appear/disappear.
  func retain() {
    users += 1
    updateTimer()
  }

  func release() {
    users = max(0, users - 1)
    updateTimer()
  }

  /// Asks for every symbol now, even with no widget on screen, so Settings can point out typos.
  func check() {
    symbols.forEach(fetch)
  }

  /// The last quote is old because requests keep failing.
  func isStale(_ symbol: String) -> Bool {
    problems[symbol] != nil && failures[symbol, default: 0] >= 3
  }

  private func use(_ new: [String]) {
    symbols = new
    let keep = Set(new)
    quotes = quotes.filter { keep.contains($0.key) }
    problems = problems.filter { keep.contains($0.key) }
    lastAttempt = lastAttempt.filter { keep.contains($0.key) }
    failures = failures.filter { keep.contains($0.key) }
    if timer != nil { fetchDue() }
  }

  private func updateTimer() {
    guard users > 0, !TelemetryHub.shared.isSuspended else {
      timer?.invalidate()
      timer = nil
      return
    }
    guard timer == nil else { return }
    let t = Timer(timeInterval: StockPolling.tick, repeats: true) { [weak self] _ in
      MainActor.assumeIsolated { self?.fetchDue() }
    }
    t.tolerance = 5
    RunLoop.main.add(t, forMode: .common)
    timer = t
    fetchDue()
  }

  private func fetchDue() {
    let now = Date()
    for symbol in symbols {
      let delay = StockPolling.delay(
        isLive: quotes[symbol]?.isLive(at: now) ?? false,
        notFound: problems[symbol] == .notFound,
        failures: failures[symbol, default: 0])
      if let last = lastAttempt[symbol], now.timeIntervalSince(last) < delay { continue }
      fetch(symbol)
    }
  }

  private func fetch(_ symbol: String) {
    guard let url = StockChartParser.url(for: symbol), inFlight.insert(symbol).inserted else { return }
    lastAttempt[symbol] = Date()
    Task {
      var outcome: StockChartParser.Outcome?
      var detail = ""
      do {
        let (data, response) = try await session.data(from: url)
        outcome = await Task.detached(priority: .utility) { StockChartParser.parse(data, symbol: symbol) }.value
        detail = "HTTP \((response as? HTTPURLResponse)?.statusCode ?? 0)"
      } catch {
        detail = error.localizedDescription
      }
      inFlight.remove(symbol)
      // Removed in Settings while the request was under way.
      guard symbols.contains(symbol) else { return }
      apply(outcome, to: symbol, detail: detail)
    }
  }

  private func apply(_ outcome: StockChartParser.Outcome?, to symbol: String, detail: String) {
    switch outcome {
    case let .quote(quote):
      failures[symbol] = nil
      if problems[symbol] != nil { problems[symbol] = nil }
      if quotes[symbol] != quote { quotes[symbol] = quote }
    case .notFound:
      failures[symbol] = nil
      quotes[symbol] = nil
      problems[symbol] = .notFound
    case .unrecognized, nil:
      // Log the first failure of a run only; an offline Mac would fill the log otherwise.
      if failures[symbol] == nil { Log.info(.dashboard, "Stock quote failed: \(detail)") }
      failures[symbol, default: 0] += 1
      problems[symbol] = .failed
    }
  }
}
