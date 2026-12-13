import CoreGraphics
import Foundation

/// Widget footprint in grid cells: 1–7 columns by 1–2 rows.
public struct WidgetSize: Hashable, Codable, Sendable {
  public let columns: Int
  public let rows: Int

  public init(columns: Int, rows: Int) {
    self.columns = min(max(columns, 1), GridLayout.columns)
    self.rows = min(max(rows, 1), GridLayout.rows)
  }

  public static let small = WidgetSize(columns: 1, rows: 1)
  public static let wide = WidgetSize(columns: 2, rows: 1)
  public static let tall = WidgetSize(columns: 1, rows: 2)
  public static let large = WidgetSize(columns: 2, rows: 2)

  public var cells: Int { columns * rows }

  /// The four sizes earlier versions knew, by the names they saved.
  private static let named: [(name: String, size: WidgetSize)] = [("small", .small), ("wide", .wide), ("tall", .tall), ("large", .large)]

  public init(from decoder: Decoder) throws {
    let text = try decoder.singleValueContainer().decode(String.self)
    if let known = Self.named.first(where: { $0.name == text }) {
      self = known.size
      return
    }
    let parts = text.split(separator: "x").compactMap { Int($0) }
    guard parts.count == 2 else {
      throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "widget size \(text)"))
    }
    self.init(columns: parts[0], rows: parts[1])
  }

  /// Saved as "3x2". A size earlier versions had keeps its old name, so going back to one of them
  /// still shows those widgets at their size.
  public func encode(to encoder: Encoder) throws {
    var container = encoder.singleValueContainer()
    try container.encode(Self.named.first { $0.size == self }?.name ?? "\(columns)x\(rows)")
  }
}

/// The cell of a widget's top-left corner, counted from 0.
public struct GridSpot: Hashable, Codable, Sendable {
  public var column: Int
  public var row: Int

  public init(column: Int, row: Int) {
    self.column = column
    self.row = row
  }
}

/// A dashboard page is a fixed grid of 7 columns by 2 rows: on the Edge's 2560 × 720 panel that is
/// whole-point cells of 352 × 340. Every widget has a spot of its own, with free cells wherever
/// the user leaves them.
public enum GridLayout {
  public static let columns = 7
  public static let rows = 2

  public struct Placement: Equatable, Sendable {
    /// The widget's place in the page's list.
    public var index: Int
    public var spot: GridSpot
    public var size: WidgetSize

    public init(index: Int, spot: GridSpot, size: WidgetSize) {
      self.index = index
      self.spot = spot
      self.size = size
    }

    func covers(_ column: Int, _ row: Int) -> Bool {
      (spot.column ..< spot.column + size.columns).contains(column) && (spot.row ..< spot.row + size.rows).contains(row)
    }

    func overlaps(_ other: Placement) -> Bool {
      spot.column < other.spot.column + other.size.columns && other.spot.column < spot.column + size.columns
        && spot.row < other.spot.row + other.size.rows && other.spot.row < spot.row + size.rows
    }
  }

  /// Equal cells covering a page. Shared by the dashboard and its scaled preview in Settings.
  public struct Cells: Sendable {
    public let cell: CGSize
    public let gap: CGFloat

    public init(in size: CGSize, gap: CGFloat) {
      self.gap = gap
      cell = CGSize(width: max(0, (size.width - gap * CGFloat(GridLayout.columns - 1)) / CGFloat(GridLayout.columns)),
                    height: max(0, (size.height - gap * CGFloat(GridLayout.rows - 1)) / CGFloat(GridLayout.rows)))
    }

    public func frame(_ spot: GridSpot, _ size: WidgetSize) -> CGRect {
      CGRect(x: CGFloat(spot.column) * (cell.width + gap), y: CGFloat(spot.row) * (cell.height + gap),
             width: cell.width * CGFloat(size.columns) + gap * CGFloat(size.columns - 1),
             height: cell.height * CGFloat(size.rows) + gap * CGFloat(size.rows - 1))
    }

    /// The cell under a point.
    public func spot(at point: CGPoint) -> GridSpot {
      GridSpot(column: min(max(Int(point.x / (cell.width + gap)), 0), GridLayout.columns - 1),
               row: min(max(Int(point.y / (cell.height + gap)), 0), GridLayout.rows - 1))
    }

    /// Where a widget of `size` lands when its top-left corner is dropped at a point.
    public func spot(nearest origin: CGPoint, for size: WidgetSize) -> GridSpot {
      GridLayout.clamped(GridSpot(column: Int((origin.x / (cell.width + gap)).rounded()),
                                  row: Int((origin.y / (cell.height + gap)).rounded())), for: size)
    }
  }

  /// Every spot where a widget of `size` is inside the grid, top-to-bottom, then left-to-right.
  public static func spots(for size: WidgetSize) -> [GridSpot] {
    guard size.columns <= columns, size.rows <= rows else { return [] }
    return (0 ... columns - size.columns).flatMap { c in (0 ... rows - size.rows).map { GridSpot(column: c, row: $0) } }
  }

  /// The nearest spot that keeps a widget of `size` inside the grid.
  public static func clamped(_ spot: GridSpot, for size: WidgetSize) -> GridSpot {
    GridSpot(column: min(max(spot.column, 0), columns - size.columns), row: min(max(spot.row, 0), rows - size.rows))
  }

  /// Where the widgets of a page are, in list order. A saved spot is kept when it is inside the grid
  /// and free; a widget without one takes the first free spot. Widgets left without room are in
  /// `overflow` and not placed, which the editor never lets happen.
  public static func place(_ sizes: [WidgetSize], at spots: [GridSpot?]) -> (placements: [Placement], overflow: [Int]) {
    var placed: [Placement] = []
    var waiting: [Int] = []
    for (index, size) in sizes.enumerated() {
      guard let spot = spots.indices.contains(index) ? spots[index] : nil, clamped(spot, for: size) == spot else {
        waiting.append(index)
        continue
      }
      let candidate = Placement(index: index, spot: spot, size: size)
      if placed.contains(where: candidate.overlaps) { waiting.append(index) } else { placed.append(candidate) }
    }
    var overflow: [Int] = []
    for index in waiting {
      if let spot = firstFree(sizes[index], among: placed) {
        placed.append(Placement(index: index, spot: spot, size: sizes[index]))
      } else {
        overflow.append(index)
      }
    }
    return (placed.sorted { $0.index < $1.index }, overflow)
  }

  /// The first spot a widget of `size` fits without touching the others; `near` picks the closest instead.
  public static func firstFree(_ size: WidgetSize, among placements: [Placement], near: GridSpot? = nil) -> GridSpot? {
    candidates(for: size, near: near).first { spot in
      let candidate = Placement(index: -1, spot: spot, size: size)
      return !placements.contains(where: candidate.overlaps)
    }
  }

  /// Adds a widget: at `spot` if given, otherwise at the first free one. Others move only when
  /// nothing is free as it is. Nil when the page has no room.
  public static func adding(_ size: WidgetSize, index: Int, at spot: GridSpot? = nil, to placements: [Placement]) -> [Placement]? {
    if let free = firstFree(size, among: placements, near: spot) {
      return (placements + [Placement(index: index, spot: free, size: size)]).sorted { $0.index < $1.index }
    }
    return candidates(for: size, near: spot).lazy.compactMap { settle(Placement(index: index, spot: $0, size: size), among: placements) }.first
  }

  /// Moves a widget to a spot. Widgets in the way step aside to the nearest free cells; on a full
  /// page those are the ones just left, so the two swap. Nil when they have nowhere to go.
  public static func moving(_ index: Int, of placements: [Placement], to spot: GridSpot) -> [Placement]? {
    guard let current = placements.first(where: { $0.index == index }) else { return nil }
    let target = Placement(index: index, spot: clamped(spot, for: current.size), size: current.size)
    return settle(target, among: placements.filter { $0.index != index })
  }

  /// Resizes a widget where it is, growing right and down; it shifts only as far as the grid's edge
  /// requires, and the others step aside as for a move. Nil when the page has no room.
  public static func resizing(_ index: Int, of placements: [Placement], to size: WidgetSize) -> [Placement]? {
    guard let current = placements.first(where: { $0.index == index }) else { return nil }
    let others = placements.filter { $0.index != index }
    return candidates(for: size, near: clamped(current.spot, for: size)).lazy
      .compactMap { settle(Placement(index: index, spot: $0, size: size), among: others) }.first
  }

  /// `widget` at its spot, with the others that it covers moved to the free spot nearest to where
  /// each was. The larger ones choose first, as they have the fewest places to go.
  private static func settle(_ widget: Placement, among others: [Placement]) -> [Placement]? {
    guard clamped(widget.spot, for: widget.size) == widget.spot else { return nil }
    var result = others.filter { !$0.overlaps(widget) } + [widget]
    let displaced = others.filter { $0.overlaps(widget) }.sorted { ($0.size.cells, $1.index) > ($1.size.cells, $0.index) }
    for other in displaced {
      guard let spot = firstFree(other.size, among: result, near: other.spot) else { return nil }
      result.append(Placement(index: other.index, spot: spot, size: other.size))
    }
    return result.sorted { $0.index < $1.index }
  }

  /// Spots for a size, nearest to `near` first; equally near ones keep their reading order.
  private static func candidates(for size: WidgetSize, near: GridSpot?) -> [GridSpot] {
    let all = spots(for: size)
    guard let near else { return all }
    return all.enumerated().sorted {
      let a = abs($0.element.column - near.column) + abs($0.element.row - near.row)
      let b = abs($1.element.column - near.column) + abs($1.element.row - near.row)
      return (a, $0.offset) < (b, $1.offset)
    }.map(\.element)
  }
}

/// Pages saved before the fixed grid: widgets packed column by column into as many equal columns as
/// they needed, stretched across the page, with a terminal column of a width in points and "empty
/// space" tiles to hold gaps open. Each widget moves to the cells nearest to where it was on screen.
public enum LegacyGrid {
  public struct Item: Sendable {
    public var size: WidgetSize
    public var isTerminal: Bool
    /// Held a gap open; it leaves the gap behind and is not placed.
    public var isSpacer: Bool

    public init(size: WidgetSize, isTerminal: Bool = false, isSpacer: Bool = false) {
      self.size = size
      self.isTerminal = isTerminal
      self.isSpacer = isSpacer
    }
  }

  /// One list of placements per resulting page; `index` is the item's place in `items`. Widgets
  /// that find no room on the page continue on further ones.
  public static func pages(_ items: [Item], terminalWidth: Double, pageWidth: Double = 2532, gap: Double = 12) -> [[GridLayout.Placement]] {
    // The old packing: the first free cell going down each column, the grid growing to the right.
    var occupied: [[Bool]] = []
    var old: [(index: Int, column: Int, row: Int, columns: Int, rows: Int)] = []
    for (index, item) in items.enumerated() {
      let w = item.isTerminal ? 1 : item.size.columns, h = item.isTerminal ? 2 : item.size.rows
      var column = 0
      search: while true {
        for row in 0 ... 2 - h where (0 ..< w).allSatisfy({ dc in (0 ..< h).allSatisfy { dr in column + dc >= occupied.count || !occupied[column + dc][row + dr] } }) {
          while occupied.count < column + w { occupied.append([false, false]) }
          for dc in 0 ..< w { for dr in 0 ..< h { occupied[column + dc][row + dr] = true } }
          old.append((index, column, row, w, h))
          break search
        }
        column += 1
      }
    }
    guard !occupied.isEmpty else { return [] }

    // The old column widths: the terminal's in points, the rest sharing what is left.
    let count = occupied.count
    let available = max(0, pageWidth - gap * Double(count - 1))
    var widths = Array(repeating: available / Double(count), count: count)
    if let terminal = old.first(where: { items[$0.index].isTerminal })?.column {
      let minimum = min(180, available / Double(count))
      let width = min(max(0, terminalWidth), max(0, available - minimum * Double(count - 1)))
      widths = Array(repeating: count > 1 ? (available - width) / Double(count - 1) : 0, count: count)
      widths[terminal] = width
    }
    var origins: [Double] = [], x = 0.0
    for width in widths {
      origins.append(x)
      x += width + gap
    }

    let pitch = (pageWidth + gap) / Double(GridLayout.columns)
    var pages: [[GridLayout.Placement]] = [[]]
    for entry in old.sorted(by: { ($0.column, $0.row) < ($1.column, $1.row) }) where !items[entry.index].isSpacer {
      let width = widths[entry.column ..< entry.column + entry.columns].reduce(0, +) + gap * Double(entry.columns - 1)
      let span = max(items[entry.index].isTerminal ? 2 : 1, Int(((width + gap) / pitch).rounded()))
      let size = WidgetSize(columns: span, rows: entry.rows)
      let wanted = GridLayout.clamped(GridSpot(column: Int((origins[entry.column] / pitch).rounded()), row: entry.row), for: size)
      var page = 0
      while true {
        if page == pages.count { pages.append([]) }
        // Past the first page there is no old position to keep.
        if let spot = GridLayout.firstFree(size, among: pages[page], near: page == 0 ? wanted : nil) {
          pages[page].append(GridLayout.Placement(index: entry.index, spot: spot, size: size))
          break
        }
        page += 1
      }
    }
    return pages.filter { !$0.isEmpty }
  }
}
