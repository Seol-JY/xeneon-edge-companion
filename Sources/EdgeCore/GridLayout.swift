import Foundation

/// Widget footprint in grid cells: 1–8 columns by 1–2 rows.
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

  /// Stored as "columns×rows" ("3x2"); earlier versions stored one of four names.
  public init(from decoder: Decoder) throws {
    let c = try decoder.singleValueContainer()
    let raw = try c.decode(String.self)
    switch raw {
    case "small": self = .small
    case "wide": self = .wide
    case "tall": self = .tall
    case "large": self = .large
    default:
      let parts = raw.split(separator: "x", omittingEmptySubsequences: false).map { Int($0) }
      guard parts.count == 2, let columns = parts[0], let rows = parts[1] else {
        throw DecodingError.dataCorruptedError(in: c, debugDescription: "unknown widget size \(raw)")
      }
      self.init(columns: columns, rows: rows)
    }
  }

  public func encode(to encoder: Encoder) throws {
    var c = encoder.singleValueContainer()
    try c.encode("\(columns)x\(rows)")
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

/// Places widgets on a page's fixed grid of 8 columns by 2 rows. Each widget has a spot of its own,
/// with free cells anywhere between them; one without a spot yet takes the first free one, going
/// top-to-bottom, then left-to-right.
public enum GridLayout {
  public static let columns = 8
  public static let rows = 2

  /// How the Edge stands. Upright, a page is 2 columns by 8 rows: the 8 × 2 grid mirrored across
  /// its diagonal, so every page keeps its widgets, their cells and the free cells between them.
  public enum Orientation: Sendable {
    case landscape, portrait

    /// Portrait when the page is taller than it is wide.
    public init(_ size: CGSize) { self = size.height > size.width ? .portrait : .landscape }

    public var columns: Int { self == .landscape ? GridLayout.columns : GridLayout.rows }
    public var rows: Int { self == .landscape ? GridLayout.rows : GridLayout.columns }
  }

  public struct Placement: Equatable, Sendable {
    public var index: Int
    public var column: Int
    public var row: Int
    public var columns: Int
    public var rows: Int

    public var spot: GridSpot { GridSpot(column: column, row: row) }
    /// For a placement shown upright, rows past 2 count as 2: the tallest shape widgets lay themselves out for.
    public var size: WidgetSize { WidgetSize(columns: columns, rows: rows) }

    /// Where the widget shows on a grid standing in `orientation`; upright, columns and rows trade
    /// places. Saved placements are always landscape, and the same call turns a shown one back.
    public func oriented(_ orientation: Orientation) -> Placement {
      orientation == .landscape ? self : Placement(index: index, column: row, row: column, columns: rows, rows: columns)
    }

    /// One bit per cell covered.
    fileprivate var cells: Int { GridLayout.cells(at: spot, size) }

    fileprivate func moved(to spot: GridSpot) -> Placement {
      Placement(index: index, column: spot.column, row: spot.row, columns: columns, rows: rows)
    }
  }

  /// Equal cells covering a page of `size`. Shared by the dashboard and its scaled editor preview.
  public struct Cells: Sendable {
    public let width: CGFloat
    public let height: CGFloat
    private let gap: CGFloat

    public init(in size: CGSize, gap: CGFloat, orientation: Orientation = .landscape) {
      self.gap = gap
      width = max(0, (size.width - gap * CGFloat(orientation.columns - 1)) / CGFloat(orientation.columns))
      height = max(0, (size.height - gap * CGFloat(orientation.rows - 1)) / CGFloat(orientation.rows))
    }

    public func frame(column: Int, row: Int, columns: Int = 1, rows: Int = 1) -> CGRect {
      CGRect(x: (width + gap) * CGFloat(column), y: (height + gap) * CGFloat(row),
             width: width * CGFloat(columns) + gap * CGFloat(columns - 1),
             height: height * CGFloat(rows) + gap * CGFloat(rows - 1))
    }

    public func frame(_ p: Placement) -> CGRect {
      frame(column: p.column, row: p.row, columns: p.columns, rows: p.rows)
    }
  }

  // MARK: Spots

  private static func cells(at spot: GridSpot, _ size: WidgetSize) -> Int {
    var cells = 0
    for c in 0 ..< size.columns { for r in 0 ..< size.rows { cells |= 1 << ((spot.column + c) * rows + spot.row + r) } }
    return cells
  }

  /// Every spot where a widget of `size` is inside the grid, top-to-bottom, then left-to-right.
  private static func spots(for size: WidgetSize) -> [GridSpot] {
    (0 ... columns - size.columns).flatMap { c in (0 ... rows - size.rows).map { GridSpot(column: c, row: $0) } }
  }

  /// Spots by distance from a point in cells, which may lie between cells; equally near ones keep their order.
  private static func nearest(_ spots: [GridSpot], toColumn column: Double, row: Double) -> [GridSpot] {
    func distance(_ s: GridSpot) -> Double {
      let dx = Double(s.column) - column, dy = Double(s.row) - row
      return dx * dx + dy * dy
    }
    return spots.enumerated().sorted { (distance($0.element), $0.offset) < (distance($1.element), $1.offset) }.map(\.element)
  }

  /// Where the widgets of a page are, in list order. Nil only when they can't all fit on one page.
  /// A spot outside the grid, or on one taken by an earlier widget, counts as none.
  public static func place(_ sizes: [WidgetSize], at spots: [GridSpot?]) -> [Placement]? {
    var placed: [Placement] = []
    var waiting: [Int] = []
    var occupied = 0
    for (index, size) in sizes.enumerated() {
      guard let spot = spots[index], spot.column >= 0, spot.row >= 0, spot.column + size.columns <= columns, spot.row + size.rows <= rows,
            occupied & cells(at: spot, size) == 0 else {
        waiting.append(index)
        continue
      }
      occupied |= cells(at: spot, size)
      placed.append(Placement(index: index, column: spot.column, row: spot.row, columns: size.columns, rows: size.rows))
    }
    if waiting.isEmpty { return placed }
    if placed.isEmpty { return pack(sizes) }
    for index in waiting {
      guard let more = adding(sizes[index], index: index, to: placed) else { return nil }
      placed = more
    }
    return placed
  }

  // MARK: Changes

  // The others keep their spots. Only those in the way move, as few and as little as possible.

  /// Adds a widget at the first free spot, or where it disturbs the others least. Nil when the page has no room.
  public static func adding(_ size: WidgetSize, index: Int, to placements: [Placement]) -> [Placement]? {
    leastDisturbing(spots(for: size).map { Placement(index: index, column: $0.column, row: $0.row, columns: size.columns, rows: size.rows) },
                    among: placements)
  }

  /// Moves a widget as close as possible to a spot, given as the column and row of its top-left
  /// corner; between cells they are fractions.
  public static func moving(_ index: Int, of placements: [Placement], toColumn column: Double, row: Double) -> [Placement] {
    guard let widget = placements.first(where: { $0.index == index }) else { return placements }
    let others = placements.filter { $0.index != index }
    for spot in nearest(spots(for: widget.size), toColumn: column, row: row) {
      if let room = makeRoom(for: widget.moved(to: spot), among: others, vacated: widget.cells) { return room.placements }
    }
    return placements
  }

  /// Moves a widget to the next spot in a direction that the others can make room for; nil when there is none.
  public static func stepping(_ index: Int, of placements: [Placement], columns dx: Int, rows dy: Int) -> [Placement]? {
    guard let widget = placements.first(where: { $0.index == index }), (dx, dy) != (0, 0) else { return nil }
    let others = placements.filter { $0.index != index }
    var spot = widget.spot
    while true {
      spot.column += dx
      spot.row += dy
      guard spot.column >= 0, spot.row >= 0, spot.column + widget.columns <= columns, spot.row + widget.rows <= rows else { return nil }
      if let room = makeRoom(for: widget.moved(to: spot), among: others, vacated: widget.cells) { return room.placements }
    }
  }

  /// Resizes a widget in place. It grows to the right and down, or back over free cells when that
  /// leaves the others alone, and moves away only if it must. Nil when the page has no room.
  public static func resizing(_ index: Int, of placements: [Placement], to size: WidgetSize) -> [Placement]? {
    guard let widget = placements.first(where: { $0.index == index }) else { return nil }
    let others = placements.filter { $0.index != index }
    func placement(_ spot: GridSpot) -> Placement {
      Placement(index: index, column: spot.column, row: spot.row, columns: size.columns, rows: size.rows)
    }
    let all = nearest(spots(for: size), toColumn: Double(widget.column), row: Double(widget.row))
    let kept = all.filter {
      ($0.column == widget.column || $0.column < widget.column && $0.column + size.columns >= widget.column + widget.columns)
        && ($0.row == widget.row || $0.row < widget.row && $0.row + size.rows >= widget.row + widget.rows)
    }
    if let result = leastDisturbing(kept.map(placement), among: others) { return result }
    for spot in all {
      if let room = makeRoom(for: placement(spot), among: others) { return room.placements }
    }
    return nil
  }

  /// The first of the candidates the others have to move least for.
  private static func leastDisturbing(_ candidates: [Placement], among others: [Placement]) -> [Placement]? {
    var best: (placements: [Placement], cost: Int)?
    for candidate in candidates {
      guard let room = makeRoom(for: candidate, among: others) else { continue }
      if room.cost == 0 { return room.placements }
      if room.cost < best?.cost ?? .max { best = room }
    }
    return best?.placements
  }

  /// `others` rearranged around `widget`: first as few of them moved as possible, then as short a way
  /// as possible, preferably into the cells `widget` just `vacated`. Nil when they don't fit.
  private static func makeRoom(for widget: Placement, among others: [Placement], vacated: Int = 0) -> (placements: [Placement], cost: Int)? {
    func ordered(_ list: [Placement]) -> [Placement] { (list + [widget]).sorted { $0.index < $1.index } }
    if others.allSatisfy({ $0.cells & widget.cells == 0 }) { return (ordered(others), 0) }

    // Places the others one by one, keeping the cheapest way to each set of occupied cells. A set's
    // count of cells says how many are placed, so the steps share one table.
    var cost = [Int](repeating: .max, count: 1 << (columns * rows))
    var choice = [Int](repeating: 0, count: cost.count)
    cost[widget.cells] = 0
    var reached = [widget.cells]
    let options = others.map { other in
      spots(for: other.size).map { spot -> (placement: Placement, cells: Int, cost: Int) in
        let moved = other.moved(to: spot), dx = spot.column - other.column, dy = spot.row - other.row
        let stays = dx == 0 && dy == 0
        return (moved, moved.cells, stays ? 0 : 10_000 + 8 * (dx * dx + dy * dy) + (moved.cells & ~vacated == 0 ? 0 : 2) + (dy == 0 ? 0 : 1))
      }
    }
    for other in options {
      var next: [Int] = []
      for occupied in reached {
        for (i, option) in other.enumerated() where occupied & option.cells == 0 {
          let cells = occupied | option.cells, total = cost[occupied] + option.cost
          if cost[cells] == .max { next.append(cells) }
          if total < cost[cells] {
            cost[cells] = total
            choice[cells] = i
          }
        }
      }
      reached = next
    }
    guard let end = reached.min(by: { cost[$0] < cost[$1] }) else { return nil }
    var cells = end
    var placements: [Placement] = []
    for other in options.reversed() {
      let option = other[choice[cells]]
      placements.append(option.placement)
      cells &= ~option.cells
    }
    return (ordered(placements), cost[end])
  }

  // MARK: Packing

  /// Each widget takes the first free spot. Only when that would leave a later widget without room
  /// do earlier ones move on to their next spot, so the result is nil only if no arrangement fits.
  public static func pack(_ sizes: [WidgetSize]) -> [Placement]? {
    guard sizes.reduce(0, { $0 + $1.columns * $1.rows }) <= columns * rows else { return nil }
    var placements: [Placement] = []
    /// States (next widget and occupied cells, one bit each) already known to leave no room for the rest.
    var deadEnds = Set<Int>()

    func place(_ index: Int, _ occupied: Int) -> Bool {
      guard index < sizes.count else { return true }
      let state = index << (columns * rows) | occupied
      guard !deadEnds.contains(state) else { return false }
      let size = sizes[index]
      for spot in spots(for: size) {
        let taken = cells(at: spot, size)
        guard occupied & taken == 0 else { continue }
        placements.append(Placement(index: index, column: spot.column, row: spot.row, columns: size.columns, rows: size.rows))
        if place(index + 1, occupied | taken) { return true }
        placements.removeLast()
      }
      deadEnds.insert(state)
      return false
    }
    return place(0, 0) ? placements : nil
  }

  /// Splits a list into consecutive runs that each fit one page.
  public static func paginate(_ sizes: [WidgetSize]) -> [Range<Int>] {
    var pages: [Range<Int>] = []
    var start = 0
    for i in sizes.indices where pack(Array(sizes[start ... i])) == nil {
      pages.append(start ..< i)
      start = i
    }
    if start < sizes.count { pages.append(start ..< sizes.count) }
    return pages
  }
}
