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

/// Places widgets on a page's fixed grid of 8 columns by 2 rows, filling column by column so the
/// reading order matches the list order (top-to-bottom, then left-to-right).
public enum GridLayout {
  public static let columns = 8
  public static let rows = 2

  public struct Placement: Equatable, Sendable {
    public var index: Int
    public var column: Int
    public var row: Int
    public var columns: Int
    public var rows: Int
  }

  /// Equal cells covering a page of `size`. Shared by the dashboard and its scaled editor preview.
  public struct Cells: Sendable {
    public let width: CGFloat
    public let height: CGFloat
    private let gap: CGFloat

    public init(in size: CGSize, gap: CGFloat) {
      self.gap = gap
      width = max(0, (size.width - gap * CGFloat(GridLayout.columns - 1)) / CGFloat(GridLayout.columns))
      height = max(0, (size.height - gap * CGFloat(GridLayout.rows - 1)) / CGFloat(GridLayout.rows))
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

  /// Each widget takes the first free spot. Only when that would leave a later widget without room
  /// do earlier ones move on to their next spot, so the result is nil only if no arrangement fits;
  /// reordering, shrinking or removing widgets therefore never makes a page overflow.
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
      for c in 0 ... columns - size.columns {
        for r in 0 ... rows - size.rows {
          var cells = 0
          for dc in 0 ..< size.columns { for dr in 0 ..< size.rows { cells |= 1 << ((c + dc) * rows + r + dr) } }
          guard occupied & cells == 0 else { continue }
          placements.append(Placement(index: index, column: c, row: r, columns: size.columns, rows: size.rows))
          if place(index + 1, occupied | cells) { return true }
          placements.removeLast()
        }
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

  /// Where a group of widgets goes when added to a page holding `existing`: all on that page when
  /// they fit on it together, otherwise together on new pages. An empty page takes the first run.
  public static func spread(_ sizes: [WidgetSize], onto existing: [WidgetSize]) -> (here: Range<Int>, newPages: [Range<Int>]) {
    if pack(existing + sizes) != nil { return (sizes.indices, []) }
    let runs = paginate(sizes)
    return existing.isEmpty ? (runs[0], Array(runs.dropFirst())) : (0 ..< 0, runs)
  }
}
