import Foundation

/// The symbols typed in Settings, in the form Yahoo Finance uses ("AAPL", "^GSPC", "005930.KS", "BTC-USD").
public enum StockSymbols {
  public static let limit = 24

  /// Splits on commas and whitespace, uppercases, and drops duplicates and anything that can't be a symbol.
  public static func parse(_ text: String) -> [String] {
    clean(text.components(separatedBy: CharacterSet(charactersIn: ",;").union(.whitespacesAndNewlines)))
  }

  public static func clean(_ symbols: [String]) -> [String] {
    var seen = Set<String>()
    return Array(symbols.map { $0.uppercased() }.filter { isValid($0) && seen.insert($0).inserted }.prefix(limit))
  }

  private static let allowed = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789.-^=&")

  private static func isValid(_ symbol: String) -> Bool {
    (1 ... 20).contains(symbol.count)
      && symbol.unicodeScalars.allSatisfy(allowed.contains)
      && symbol.contains { $0.isLetter || $0.isNumber }
  }
}

/// One symbol's latest price and the day's line.
public struct StockQuote: Equatable, Sendable {
  public struct Point: Equatable, Sendable {
    public var date: Date
    public var price: Double
    public init(date: Date, price: Double) { self.date = date; self.price = price }
  }

  public var symbol: String
  public var name: String?
  public var price: Double
  /// The price the change is measured from, usually the previous close.
  public var reference: Double
  public var changePercent: Double
  public var decimals: Int
  public var points: [Point]
  /// The trading day the points belong to; the line fills it from the left as the day goes on.
  public var session: DateInterval?
  /// The current or next regular trading hours.
  public var tradingHours: DateInterval?

  public var change: Double { price - reference }

  /// Indices, currencies and futures read better by name ("S&P 500") than by symbol ("^GSPC").
  public var title: String {
    if symbol.contains(where: { $0 == "^" || $0 == "=" }), let name { return name }
    return symbol
  }

  public var subtitle: String? { title == symbol ? name : symbol }

  /// Some exchanges are delayed by up to 20 minutes, so prices keep moving after the close.
  public func isLive(at now: Date) -> Bool {
    guard let tradingHours else { return false }
    return now >= tradingHours.start && now <= tradingHours.end.addingTimeInterval(20 * 60)
  }

  // MARK: Text

  public var priceText: String { Self.number(price, decimals: decimals) }

  public var changeText: String { Self.signed(change, decimals: decimals) }

  public var percentText: String { Self.signed(changePercent, decimals: 2) + "%" }

  private static func signed(_ value: Double, decimals: Int) -> String {
    let text = number(abs(value), decimals: decimals)
    // A change that rounds to zero has no direction.
    guard text.contains(where: { ("1" ... "9").contains($0) }) else { return text }
    return (value < 0 ? "−" : "+") + text
  }

  private static func number(_ value: Double, decimals: Int) -> String {
    value.formatted(.number.precision(.fractionLength(decimals)).locale(Locale(identifier: "en_US")))
  }

  // MARK: Chart

  public struct Chart: Equatable, Sendable {
    /// 0–1 from the left and from the bottom.
    public var line: [CGPoint]
    public var reference: CGFloat
  }

  /// The day's line scaled to a unit square that always includes the reference price.
  public var chart: Chart? {
    guard let first = points.first, let last = points.last, points.count > 1 else { return nil }
    let start = min(session?.start ?? first.date, first.date)
    let end = max(session?.end ?? last.date, last.date)
    let span = end.timeIntervalSince(start)
    let prices = points.map(\.price) + [reference]
    guard span > 0, let low = prices.min(), let high = prices.max() else { return nil }
    func y(_ price: Double) -> CGFloat { high > low ? (price - low) / (high - low) : 0.5 }
    return Chart(line: points.map { CGPoint(x: $0.date.timeIntervalSince(start) / span, y: y($0.price)) }, reference: y(reference))
  }
}

/// Reads Yahoo Finance's chart reply (`/v8/finance/chart/<symbol>?range=1d`). The endpoint is
/// undocumented, so everything except the price is optional.
public enum StockChartParser {
  public enum Outcome: Equatable, Sendable {
    case quote(StockQuote)
    case notFound
    case unrecognized
  }

  public static func url(for symbol: String) -> URL? {
    guard let path = symbol.addingPercentEncoding(withAllowedCharacters: .alphanumerics) else { return nil }
    return URL(string: "https://query1.finance.yahoo.com/v8/finance/chart/\(path)?interval=5m&range=1d")
  }

  public static func parse(_ data: Data, symbol: String) -> Outcome {
    guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
          let chart = root["chart"] as? [String: Any] else { return .unrecognized }
    guard let result = (chart["result"] as? [[String: Any]])?.first else {
      let code = (chart["error"] as? [String: Any])?["code"] as? String
      return code == "Not Found" ? .notFound : .unrecognized
    }
    guard let meta = result["meta"] as? [String: Any],
          let price = number(meta["regularMarketPrice"]), price > 0 else { return .unrecognized }

    let previousClose = number(meta["previousClose"]) ?? number(meta["chartPreviousClose"])
    let (reference, percent) = change(price: price, previousClose: previousClose, reported: number(meta["regularMarketChangePercent"]))
    let hours = ((meta["currentTradingPeriod"] as? [String: Any])?["regular"]).flatMap(interval)
    let session = (meta["tradingPeriods"] as? [[Any]])?.last?.first.flatMap(interval)

    return .quote(StockQuote(
      symbol: symbol,
      name: (meta["longName"] as? String) ?? (meta["shortName"] as? String),
      price: price,
      reference: reference,
      changePercent: percent,
      decimals: decimals(currency: meta["currency"] as? String, hint: number(meta["priceHint"])),
      points: points(result),
      session: session ?? hours,
      tradingHours: hours))
  }

  /// The reported percentage is what Yahoo itself shows. For crypto it covers the last 24 hours rather
  /// than the day since the previous close, and then the reference price has to follow it.
  static func change(price: Double, previousClose: Double?, reported: Double?) -> (reference: Double, percent: Double) {
    let close = previousClose.flatMap { $0 > 0 ? $0 : nil }
    let computed = close.map { (price / $0 - 1) * 100 }
    guard let reported, reported > -100 else { return (close ?? price, computed ?? 0) }
    if let close, let computed, abs(computed - reported) < 0.01 { return (close, reported) }
    return (price / (1 + reported / 100), reported)
  }

  private static func decimals(currency: String?, hint: Double?) -> Int {
    if let currency, ["KRW", "JPY", "VND", "IDR", "CLP"].contains(currency) { return 0 }
    return Int(min(max(hint ?? 2, 2), 6))
  }

  private static func points(_ result: [String: Any]) -> [StockQuote.Point] {
    let times = result["timestamp"] as? [Any] ?? []
    let quote = ((result["indicators"] as? [String: Any])?["quote"] as? [[String: Any]])?.first
    let closes = quote?["close"] as? [Any] ?? []
    // Intervals without a trade have a null close.
    return zip(times, closes).compactMap { time, close in
      guard let time = number(time), let close = number(close) else { return nil }
      return StockQuote.Point(date: Date(timeIntervalSince1970: time), price: close)
    }
  }

  private static func interval(_ value: Any) -> DateInterval? {
    guard let period = value as? [String: Any], let start = number(period["start"]), let end = number(period["end"]), end > start else { return nil }
    return DateInterval(start: Date(timeIntervalSince1970: start), end: Date(timeIntervalSince1970: end))
  }

  private static func number(_ value: Any?) -> Double? {
    guard let number = (value as? NSNumber)?.doubleValue, number.isFinite else { return nil }
    return number
  }
}

/// How long to wait before asking for a symbol again.
public enum StockPolling {
  /// How often the service looks for symbols that are due.
  public static let tick: TimeInterval = 60

  public static func delay(isLive: Bool, notFound: Bool, failures: Int) -> TimeInterval {
    if notFound { return 3600 }
    let wait = failures > 0 ? min(tick * pow(2, Double(min(failures, 10) - 1)), 900) : isLive ? tick : 900
    // Slightly short of whole ticks, so timer tolerance never skips one.
    return wait - 10
  }
}

/// Arranges symbols inside the widget, in columns read top to bottom. Few symbols get large tiles;
/// more than fit continue on further pages.
public struct StockLayout: Equatable, Sendable {
  public static let rowGap: CGFloat = 10
  public static let columnGap: CGFloat = 28
  public static let minimumRowHeight: CGFloat = 42

  public let columns: Int
  public let rows: Int
  public let pages: Int

  /// `size` is the room for content; `dotsHeight` is what the page dots take when there are several pages.
  public init(count: Int, size: CGSize, maxColumns: Int, dotsHeight: CGFloat) {
    let maxColumns = max(maxColumns, 1)
    func rowsFitting(_ height: CGFloat) -> Int {
      max(1, Int((height + Self.rowGap) / (Self.minimumRowHeight + Self.rowGap)))
    }
    let maxRows = rowsFitting(size.height)
    guard count > maxColumns * maxRows else {
      var best = (columns: 1, rows: max(count, 1), score: CGFloat.infinity)
      for columns in 1 ... maxColumns {
        let rows = max(1, (count + columns - 1) / columns)
        guard rows <= maxRows else { continue }
        let width = (size.width - Self.columnGap * CGFloat(columns - 1)) / CGFloat(columns)
        let height = (size.height - Self.rowGap * CGFloat(rows - 1)) / CGFloat(rows)
        // Prefer tiles a little wider than tall, and arrangements without holes.
        let score = abs(log(max(width, 1) / max(height, 1) / 1.8)) + 0.35 * CGFloat(columns * rows - max(count, 1))
        if score < best.score { best = (columns, rows, score) }
      }
      columns = best.columns
      rows = best.rows
      pages = 1
      return
    }
    columns = maxColumns
    rows = rowsFitting(size.height - dotsHeight)
    pages = (count + columns * rows - 1) / (columns * rows)
  }

  /// Indices shown in one column of a page.
  public func indices(page: Int, column: Int, count: Int) -> Range<Int> {
    let start = min((page * columns + column) * rows, count)
    return start ..< min(start + rows, count)
  }
}
