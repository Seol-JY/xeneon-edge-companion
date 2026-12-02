import Foundation
import Testing
@testable import EdgeCore

@Suite struct StocksTests {
  // MARK: Symbols

  @Test func symbolsAreSplitUppercasedAndDeduplicated() {
    #expect(StockSymbols.parse("aapl, ^gspc  005930.KS\nBTC-USD;AAPL,, eurusd=x") == ["AAPL", "^GSPC", "005930.KS", "BTC-USD", "EURUSD=X"])
  }

  @Test func invalidSymbolsAreDropped() {
    #expect(StockSymbols.parse("A/B ../x ? ^ 삼성전자 M&M.NS") == ["M&M.NS"])
    #expect(StockSymbols.parse(String(repeating: "A", count: 21)).isEmpty)
    #expect(StockSymbols.parse("").isEmpty)
  }

  @Test func symbolCountIsLimited() {
    #expect(StockSymbols.parse((0 ..< 40).map { "S\($0)" }.joined(separator: " ")).count == StockSymbols.limit)
  }

  @Test func urlEscapesSymbols() {
    #expect(StockChartParser.url(for: "^GSPC")?.absoluteString == "https://query1.finance.yahoo.com/v8/finance/chart/%5EGSPC?interval=5m&range=1d")
    #expect(StockChartParser.url(for: "M&M.NS")?.absoluteString.contains("M%26M%2ENS?") == true)
  }

  // MARK: Reply

  private func parse(_ json: String, symbol: String = "AAPL") -> StockChartParser.Outcome {
    StockChartParser.parse(Data(json.utf8), symbol: symbol)
  }

  private func quote(_ json: String, symbol: String = "AAPL") -> StockQuote? {
    if case let .quote(q) = parse(json, symbol: symbol) { return q }
    return nil
  }

  private let apple = """
    {"chart":{"result":[{"meta":{"currency":"USD","symbol":"AAPL","regularMarketPrice":352.07,
    "regularMarketChangePercent":0.251,"longName":"Apple Inc.","chartPreviousClose":351.19,"previousClose":351.19,"priceHint":2,
    "currentTradingPeriod":{"regular":{"start":1000,"end":2000}},"tradingPeriods":[[{"start":1000,"end":2000}]]},
    "timestamp":[1000,1250,1500],"indicators":{"quote":[{"close":[351.19,null,352.19]}]}}],"error":null}}
    """

  @Test func readsAQuote() throws {
    let q = try #require(quote(apple))
    #expect(q.title == "AAPL")
    #expect(q.subtitle == "Apple Inc.")
    #expect(q.reference == 351.19)
    #expect(q.priceText == "352.07")
    #expect(q.changeText == "+0.88")
    #expect(q.percentText == "+0.25%")
    #expect(q.points.map(\.price) == [351.19, 352.19])
  }

  @Test func chartFillsOnlyTheElapsedPartOfTheDay() throws {
    let chart = try #require(quote(apple)?.chart)
    #expect(chart.line == [CGPoint(x: 0, y: 0), CGPoint(x: 0.5, y: 1)])
    #expect(chart.reference == 0)
  }

  @Test func unknownSymbolIsNotFound() {
    #expect(parse(#"{"chart":{"result":null,"error":{"code":"Not Found","description":"No data found, symbol may be delisted"}}}"#) == .notFound)
  }

  @Test func otherRepliesAreUnrecognized() {
    #expect(parse("Too Many Requests") == .unrecognized)
    #expect(parse(#"{"chart":{"result":null,"error":{"code":"Internal"}}}"#) == .unrecognized)
    #expect(parse(#"{"chart":{"result":[{"meta":{"symbol":"X"}}]}}"#) == .unrecognized)
  }

  @Test func priceAloneIsEnough() throws {
    let q = try #require(quote(#"{"chart":{"result":[{"meta":{"regularMarketPrice":10}}]}}"#))
    #expect(q.changePercent == 0)
    #expect(q.changeText == "0.00")
    #expect(q.chart == nil)
    #expect(!q.isLive(at: Date()))
  }

  @Test func indicesAreTitledByNameAndWonHasNoDecimals() throws {
    let index = try #require(quote(#"{"chart":{"result":[{"meta":{"regularMarketPrice":7419.47,"longName":"S&P 500"}}]}}"#, symbol: "^GSPC"))
    #expect(index.title == "S&P 500")
    #expect(index.subtitle == "^GSPC")
    #expect(index.priceText == "7,419.47")
    let samsung = try #require(quote(#"{"chart":{"result":[{"meta":{"regularMarketPrice":195500,"currency":"KRW","previousClose":193200,"priceHint":2}}]}}"#, symbol: "005930.KS"))
    #expect(samsung.priceText == "195,500")
    #expect(samsung.changeText == "+2,300")
  }

  @Test func referenceFollowsTheReportedChange() {
    // Stocks: the reported percentage is the change since the previous close, only rounded.
    #expect(StockChartParser.change(price: 195_500, previousClose: 193_200, reported: 1.19).reference == 193_200)
    // Crypto: it covers 24 hours, not the time since the previous close.
    let crypto = StockChartParser.change(price: 59659.57, previousClose: 59632.45, reported: -1.258)
    #expect(crypto.percent == -1.258)
    #expect(abs(crypto.reference - 60419.65) < 1)
    // Without a reported percentage it is computed.
    #expect(abs(StockChartParser.change(price: 110, previousClose: 100, reported: nil).percent - 10) < 0.0001)
  }

  @Test func fallingPricesUseAMinusSign() throws {
    let q = try #require(quote(#"{"chart":{"result":[{"meta":{"regularMarketPrice":90,"previousClose":100}}]}}"#))
    #expect(q.percentText == "−10.00%")
    #expect(q.changeText == "−10.00")
  }

  // MARK: Polling

  @Test func liveUntilTwentyMinutesAfterTheClose() throws {
    let q = try #require(quote(apple))
    #expect(!q.isLive(at: Date(timeIntervalSince1970: 999)))
    #expect(q.isLive(at: Date(timeIntervalSince1970: 1500)))
    #expect(q.isLive(at: Date(timeIntervalSince1970: 3200)))
    #expect(!q.isLive(at: Date(timeIntervalSince1970: 3201)))
  }

  @Test func pollsSlowerWhenClosedAndAfterFailures() {
    #expect(StockPolling.delay(isLive: true, notFound: false, failures: 0) == 50)
    #expect(StockPolling.delay(isLive: false, notFound: false, failures: 0) == 890)
    #expect(StockPolling.delay(isLive: true, notFound: false, failures: 1) == 50)
    #expect(StockPolling.delay(isLive: true, notFound: false, failures: 3) == 230)
    #expect(StockPolling.delay(isLive: true, notFound: false, failures: 50) == 890)
    #expect(StockPolling.delay(isLive: true, notFound: true, failures: 0) == 3600)
  }

  // MARK: Layout

  /// Content room of a widget on the Edge (306 × 340 pt cells, 12 pt gaps, 18 pt padding).
  private func layout(_ count: Int, _ columns: Int, _ rows: Int) -> StockLayout {
    StockLayout(count: count,
                size: CGSize(width: 306 * columns + 12 * (columns - 1) - 36, height: 340 * rows + 12 * (rows - 1) - 36),
                maxColumns: columns, dotsHeight: 22)
  }

  @Test func smallWidgetListsThenPages() {
    #expect(layout(1, 1, 1).rows == 1)
    #expect(layout(6, 1, 1).rows == 6)
    #expect(layout(6, 1, 1).pages == 1)
    #expect(layout(7, 1, 1).rows == 5)
    #expect(layout(7, 1, 1).pages == 2)
  }

  @Test func wideWidgetsUseColumnsWithoutWastingSpace() {
    let five = layout(5, 4, 2)
    #expect(five.columns == 3 && five.rows == 2)
    let four = layout(4, 2, 2)
    #expect(four.columns * four.rows == 4)
  }

  @Test func everySymbolIsShownOnce() {
    for columns in 1 ... 8 {
      for rows in 1 ... 2 {
        for count in 0 ... StockSymbols.limit {
          let l = layout(count, columns, rows)
          let shown = (0 ..< l.pages).flatMap { p in (0 ..< l.columns).flatMap { Array(l.indices(page: p, column: $0, count: count)) } }
          #expect(shown == Array(0 ..< count))
        }
      }
    }
  }
}
