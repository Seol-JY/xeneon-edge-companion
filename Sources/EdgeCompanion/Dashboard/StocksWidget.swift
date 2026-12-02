import EdgeCore
import SwiftUI

/// Prices, the day's change and the day's line for the symbols set in Settings.
struct StocksWidget: View {
  let id: UUID
  let size: WidgetSize
  @ObservedObject private var store = SettingsStore.shared
  @ObservedObject private var service = StockService.shared

  var body: some View {
    StocksBoard(id: id, maxColumns: size.columns, symbols: store.settings.stockSymbols, service: service)
      .onAppear { service.retain() }
      .onDisappear { service.release() }
  }
}

/// A few symbols show as tiles with a large line, more as compact rows, and more than fit as pages.
struct StocksBoard: View {
  let id: UUID
  let maxColumns: Int
  let symbols: [String]
  @ObservedObject var service: StockService

  /// WidgetCard's padding on both sides, and what PagedCard reserves for its dots.
  private static let padding: CGFloat = 36
  private static let dotsHeight: CGFloat = 22
  /// Rows at least this high have room for a line of their own.
  private static let tileHeight: CGFloat = 90

  var body: some View {
    if symbols.isEmpty {
      WidgetCard {
        Text(tr("설정 → 대시보드에서 종목을 추가하세요", "Add symbols in Settings → Dashboard"))
          .font(Theme.text(14.5, weight: .semibold))
          .foregroundStyle(Theme.textSecondary)
          .frame(maxWidth: .infinity, maxHeight: .infinity)
          .multilineTextAlignment(.center)
      }
    } else {
      GeometryReader { geo in
        let room = CGSize(width: max(0, geo.size.width - Self.padding), height: max(0, geo.size.height - Self.padding))
        let layout = StockLayout(count: symbols.count, size: room, maxColumns: maxColumns, dotsHeight: Self.dotsHeight)
        let height = room.height - (layout.pages > 1 ? Self.dotsHeight : 0)
        let rowHeight = floor((height - StockLayout.rowGap * CGFloat(layout.rows - 1)) / CGFloat(layout.rows))
        PagedCard(id: id, count: layout.pages) { page in
          HStack(alignment: .top, spacing: StockLayout.columnGap) {
            ForEach(0 ..< layout.columns, id: \.self) { column in
              VStack(spacing: StockLayout.rowGap) {
                ForEach(layout.indices(page: page, column: column, count: symbols.count), id: \.self) { index in
                  cell(symbols[index], height: rowHeight)
                }
              }
              .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            }
          }
        }
      }
    }
  }

  @ViewBuilder
  private func cell(_ symbol: String, height: CGFloat) -> some View {
    let item = StockItem(symbol: symbol, quote: service.quotes[symbol], problem: service.problems[symbol], stale: service.isStale(symbol))
    Group {
      if height >= Self.tileHeight { StockTile(item: item, height: height) } else { StockRow(item: item) }
    }
    .frame(height: height)
    .accessibilityElement(children: .ignore)
    .accessibilityLabel(item.accessibilityText)
  }
}

private struct StockItem {
  let symbol: String
  let quote: StockQuote?
  let problem: StockService.Problem?
  let stale: Bool

  var title: String { quote?.title ?? symbol }

  var subtitle: String {
    if let quote { return quote.subtitle ?? "" }
    switch problem {
    case .notFound: return tr("찾을 수 없는 종목", "Symbol not found")
    case .failed: return tr("불러오지 못했어요", "Couldn't load")
    case nil: return tr("불러오는 중…", "Loading…")
    }
  }

  var tint: Color {
    guard let quote else { return Theme.textTertiary }
    switch Self.direction(quote) {
    case 1: return Theme.battery
    case -1: return Theme.critical
    default: return Theme.textSecondary
    }
  }

  /// An arrow as well as a colour, so direction never rests on telling red from green.
  var arrow: String? {
    guard let quote else { return nil }
    switch Self.direction(quote) {
    case 1: return "arrowtriangle.up.fill"
    case -1: return "arrowtriangle.down.fill"
    default: return nil
    }
  }

  /// Follows the text shown, so a change that rounds to 0.00% is neutral.
  private static func direction(_ quote: StockQuote) -> Int {
    quote.percentText.hasPrefix("+") ? 1 : quote.percentText.hasPrefix("−") ? -1 : 0
  }

  var accessibilityText: String {
    guard let quote else { return "\(symbol), \(subtitle)" }
    return "\(quote.name ?? symbol), \(quote.priceText), \(quote.percentText)"
  }
}

private struct StockNames: View {
  let item: StockItem
  let titleSize: CGFloat
  let subtitleSize: CGFloat

  var body: some View {
    VStack(alignment: .leading, spacing: 2) {
      HStack(spacing: 6) {
        Text(item.title).font(Theme.text(titleSize, weight: .bold)).foregroundStyle(Theme.textPrimary).lineLimit(1)
          .minimumScaleFactor(0.8)
        if item.stale, item.quote != nil {
          Circle().fill(Theme.warning).frame(width: 5, height: 5)
        }
      }
      Text(item.subtitle).font(Theme.text(subtitleSize)).foregroundStyle(Theme.textTertiary).lineLimit(1)
    }
  }
}

private struct StockChange: View {
  let item: StockItem
  let size: CGFloat
  var withAmount = false

  var body: some View {
    if let quote = item.quote {
      HStack(spacing: 4) {
        if let arrow = item.arrow { Image(systemName: arrow).font(.system(size: size * 0.62)) }
        Text(withAmount ? "\(quote.changeText)  \(quote.percentText)" : quote.percentText)
          .font(Theme.number(size, weight: .semibold))
          .lineLimit(1)
      }
      .foregroundStyle(item.tint)
    }
  }
}

/// Names, a small line and the price on one line.
private struct StockRow: View {
  let item: StockItem

  var body: some View {
    HStack(spacing: 10) {
      StockNames(item: item, titleSize: 15, subtitleSize: 11.5)
        .frame(maxWidth: .infinity, alignment: .leading)
      if let quote = item.quote {
        StockLine(chart: quote.chart, tint: item.tint)
          .frame(width: 62, height: 28)
        VStack(alignment: .trailing, spacing: 2) {
          Text(quote.priceText).font(Theme.number(15.5)).foregroundStyle(Theme.textPrimary).lineLimit(1).minimumScaleFactor(0.7)
          StockChange(item: item, size: 12)
        }
        .frame(width: 84, alignment: .trailing)
      }
    }
    .frame(maxHeight: .infinity)
  }
}

/// Names and price above a line as wide as the tile.
private struct StockTile: View {
  let item: StockItem
  let height: CGFloat

  var body: some View {
    let large = height >= 190
    VStack(alignment: .leading, spacing: large ? 14 : 6) {
      HStack(alignment: .top, spacing: 10) {
        StockNames(item: item, titleSize: large ? 20 : 16, subtitleSize: large ? 13.5 : 12)
        Spacer(minLength: 0)
        if let quote = item.quote {
          VStack(alignment: .trailing, spacing: 2) {
            Text(quote.priceText).font(Theme.number(large ? 26 : 18, weight: .bold)).foregroundStyle(Theme.textPrimary)
              .lineLimit(1).minimumScaleFactor(0.7)
            StockChange(item: item, size: large ? 14.5 : 12.5, withAmount: large)
          }
          .layoutPriority(1)
        }
      }
      StockLine(chart: item.quote?.chart, tint: item.tint)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        // Sets the line apart from the next tile's title.
        .padding(.bottom, 8)
    }
  }
}

/// The day's prices against a dashed line at the price the change is measured from.
private struct StockLine: View {
  let chart: StockQuote.Chart?
  let tint: Color

  var body: some View {
    Canvas { context, size in
      guard let chart else { return }
      // Keeps the strokes inside the canvas at the extremes.
      func y(_ value: CGFloat) -> CGFloat { 1 + (1 - value) * (size.height - 2) }
      var reference = Path()
      reference.move(to: CGPoint(x: 0, y: y(chart.reference)))
      reference.addLine(to: CGPoint(x: size.width, y: y(chart.reference)))
      context.stroke(reference, with: .color(.white.opacity(0.2)), style: StrokeStyle(lineWidth: 1, dash: [3, 4]))

      let points = chart.line.map { CGPoint(x: $0.x * size.width, y: y($0.y)) }
      guard let first = points.first, let last = points.last else { return }
      var line = Path()
      line.addLines(points)
      var fill = line
      fill.addLine(to: CGPoint(x: last.x, y: size.height))
      fill.addLine(to: CGPoint(x: first.x, y: size.height))
      fill.closeSubpath()
      context.fill(fill, with: .linearGradient(Gradient(colors: [tint.opacity(0.28), tint.opacity(0.02)]), startPoint: .zero, endPoint: CGPoint(x: 0, y: size.height)))
      context.stroke(line, with: .color(tint), style: StrokeStyle(lineWidth: size.height > 60 ? 2 : 1.5, lineCap: .round, lineJoin: .round))
    }
  }
}
