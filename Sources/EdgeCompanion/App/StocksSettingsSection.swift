import EdgeCore
import SwiftUI

struct StocksSection: View {
  @ObservedObject var store: SettingsStore
  @ObservedObject private var service = StockService.shared
  @State private var draft = ""

  var body: some View {
    Section(tr("주식 위젯", "Stocks widget")) {
      HStack {
        TextField(tr("종목", "Symbols"), text: $draft, prompt: Text("AAPL, ^GSPC, 005930.KS"))
          .onSubmit(apply)
        Button(tr("적용", "Apply"), action: apply)
          .disabled(StockSymbols.parse(draft) == store.settings.stockSymbols)
      }
      Text(tr("Yahoo Finance 종목 코드를 쉼표로 구분해 보여 줄 순서대로 적어요 (최대 \(StockSymbols.limit)개). 지수는 ^GSPC, 한국 주식은 005930.KS, 환율은 USDKRW=X, 암호화폐는 BTC-USD처럼 써요. 시세는 지연될 수 있어요.",
              "Yahoo Finance symbols separated by commas, in the order to show them (up to \(StockSymbols.limit)): AAPL, ^GSPC for an index, 005930.KS for other exchanges, EURUSD=X for currencies, BTC-USD for crypto. Prices may be delayed."))
        .font(.caption).foregroundStyle(.secondary)
        .fixedSize(horizontal: false, vertical: true)
      if !notFound.isEmpty {
        Text(tr("찾을 수 없는 종목: ", "Not found: ") + notFound.joined(separator: ", "))
          .font(.caption).foregroundStyle(.orange)
      }
    }
    .onAppear { draft = store.settings.stockSymbols.joined(separator: ", ") }
  }

  private var notFound: [String] {
    store.settings.stockSymbols.filter { service.problems[$0] == .notFound }
  }

  private func apply() {
    let symbols = StockSymbols.parse(draft)
    draft = symbols.joined(separator: ", ")
    guard symbols != store.settings.stockSymbols else { return }
    store.settings.stockSymbols = symbols
    service.check()
  }
}
