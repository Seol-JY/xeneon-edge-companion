import CoreGraphics
import Foundation

/// How a theme draws the edge of its widgets: the outline's corners, the lines along it, what it
/// casts on the background, how the surface catches light and small fittings. Everything stays
/// within the card's padding, so frames never change the layout.
public struct CardFrame: Equatable, Sendable {
  /// Corner sizes, named as on screen.
  public struct Corners: Equatable, Sendable {
    public enum Style: Sendable {
      case round
      /// A straight 45° cut.
      case cut
      /// A quarter circle taken out of the corner.
      case scoop
      /// A square taken out of the corner.
      case notch
    }

    public var style: Style
    public var topLeft: Double
    public var topRight: Double
    public var bottomRight: Double
    public var bottomLeft: Double

    public init(_ style: Style, topLeft: Double, topRight: Double, bottomRight: Double, bottomLeft: Double) {
      self.style = style
      self.topLeft = topLeft
      self.topRight = topRight
      self.bottomRight = bottomRight
      self.bottomLeft = bottomLeft
    }

    public static func all(_ style: Style, _ size: Double) -> Corners {
      Corners(style, topLeft: size, topRight: size, bottomRight: size, bottomLeft: size)
    }

    /// One size on the top left and bottom right, another on the other two.
    public static func diagonal(_ style: Style, _ a: Double, _ b: Double) -> Corners {
      Corners(style, topLeft: a, topRight: b, bottomRight: a, bottomLeft: b)
    }

    public var isUniform: Bool { topLeft == topRight && topRight == bottomRight && bottomRight == bottomLeft }
    public var largest: Double { max(topLeft, topRight, bottomRight, bottomLeft) }
  }

  /// A line's colour along the card.
  public enum Paint: Equatable, Sendable {
    case solid(ThemeColor)
    /// Top to bottom.
    case vertical([ThemeColor])
    /// Top left to bottom right.
    case diagonal([ThemeColor])
    /// Clockwise around the centre from the top; the first colour closes the circle.
    case around([ThemeColor])

    public var colors: [ThemeColor] {
      switch self {
      case let .solid(c): return [c]
      case let .vertical(c), let .diagonal(c), let .around(c): return c
      }
    }
  }

  /// A line following the outline, `inset` points inside it.
  public struct Line: Equatable, Sendable {
    public var width: Double
    public var inset: Double
    public var paint: Paint
    /// Lengths of strokes and gaps; empty for an unbroken line.
    public var dash: [Double]
    public var roundCaps: Bool

    public init(_ paint: Paint, width: Double = 1, inset: Double = 0, dash: [Double] = [], roundCaps: Bool = false) {
      self.width = width
      self.inset = inset
      self.paint = paint
      self.dash = dash
      self.roundCaps = roundCaps
    }
  }

  /// What the card casts on the background; never drawn under the card itself, which may be
  /// see-through. Without an offset and in a light colour it is a glow.
  public struct Shadow: Equatable, Sendable {
    public var color: ThemeColor
    public var radius: Double
    public var x: Double
    public var y: Double

    public init(_ color: ThemeColor, radius: Double, x: Double = 0, y: Double = 0) {
      self.color = color
      self.radius = radius
      self.x = x
      self.y = y
    }

    /// How far it reaches beyond the card.
    public var reach: Double { radius * 1.5 + max(abs(x), abs(y)) }
  }

  /// How the surface catches light, behind the widget's content.
  public enum Finish: Equatable, Sendable {
    /// Glass: the upper part is brighter, ending in a soft curve.
    case gloss(Double)
    /// Two slanted streaks, as on polished stone or glass.
    case streaks(ThemeColor)
    /// Light falling on the top edge, or rising from the bottom one.
    case light(ThemeColor, height: Double, fromBottom: Bool = false)
    /// A shadow along the inside of the edge: the card lies deeper than its frame.
    case recess(ThemeColor, radius: Double)
    /// Light along the inside of the edge.
    case innerGlow(ThemeColor, radius: Double)
  }

  /// Small fittings along the edge.
  public enum Ornament: Equatable, Sendable {
    /// Angles in the four corners, as on a head-up display.
    case brackets(ThemeColor, length: Double, width: Double)
    /// Slotted screw heads in the corners.
    case screws(ThemeColor)
    /// Domed rivets along the top and bottom edges, none in the middle, where page dots are.
    case rivets(ThemeColor, spacing: Double)
    /// Marks along the top and bottom edges, every fifth one longer.
    case ticks(ThemeColor, spacing: Double, length: Double)
    /// Contacts standing out of the top and bottom edges, like a chip's.
    case pins(ThemeColor, spacing: Double)
    /// Dots on the corners, and on the middle of each edge if `midpoints`.
    case nodes(ThemeColor, radius: Double, midpoints: Bool)
    /// Register marks crossing at the corners.
    case crosses(ThemeColor, length: Double)
    /// A short thick bar on the middle of the top edge.
    case tab(ThemeColor, length: Double, width: Double)
    /// The top right corner folded over.
    case fold(front: ThemeColor, size: Double)
    /// A block of colour in the bottom right corner, like an artist's seal.
    case seal(ThemeColor, size: Double)
    /// Coloured bars on the left edge and along the bottom.
    case blocks([ThemeColor], width: Double)
  }

  public var corners: Corners
  /// From the outside in.
  public var lines: [Line]
  public var shadows: [Shadow]
  public var finish: [Finish]
  public var ornaments: [Ornament]

  public init(_ corners: Corners, lines: [Line], shadows: [Shadow] = [], finish: [Finish] = [], ornaments: [Ornament] = []) {
    self.corners = corners
    self.lines = lines
    self.shadows = shadows
    self.finish = finish
    self.ornaments = ornaments
  }

  /// How far anything reaches into the card from its edges.
  public var depth: Double {
    let line = lines.map { $0.inset + $0.width }.max() ?? 0
    let ornament = ornaments.map { o -> Double in
      switch o {
      case let .brackets(_, _, width), let .tab(_, _, width), let .blocks(_, width): return width
      case .screws: return 14
      case .rivets: return 11
      case let .ticks(_, _, length), let .crosses(_, length): return length
      case let .nodes(_, radius, _): return radius
      case .pins: return 0
      // These sit in a corner, which content keeps clear of.
      case let .fold(_, size), let .seal(_, size): return size * 0.55
      }
    }.max() ?? 0
    return max(line, ornament)
  }

  /// The smallest padding that keeps rectangular content clear of the frame, in the corners too.
  public var clearance: Double {
    let line = lines.map { $0.inset + $0.width }.max() ?? 0, size = corners.largest, diagonal = 0.5.squareRoot()
    let corner = switch corners.style {
    case .round: line + max(size - line, 0) * (1 - diagonal)
    case .cut: line + max(size - line * (2 - 2.0.squareRoot()), 0) / 2
    case .scoop: size > 0 ? (size + line) * diagonal : line
    case .notch: size + line
    }
    return max(depth, corner)
  }

  /// What every widget's content keeps free; no frame needs more.
  public static let contentPadding = 18.0
}

// MARK: - Outline

extension CardFrame.Corners {
  /// The outline of a card filling `rect`, moved `inset` points inwards and keeping its distance in
  /// the corners too, for coordinates that run down. The app draws round corners with SwiftUI's
  /// smoother curves instead.
  public func path(in rect: CGRect, inset: Double = 0, scale: Double = 1) -> CGPath {
    let limit = min(rect.width, rect.height) / 2
    func size(_ v: Double) -> Double { min(v * scale, limit) }
    let r = rect.insetBy(dx: inset, dy: inset)
    let path = CGMutablePath()
    guard r.width > 0, r.height > 0 else { return path }
    // Each corner: its point, the direction along the edge arriving at it and along the one leaving.
    let around: [(outer: CGPoint, point: CGPoint, arriving: CGVector, leaving: CGVector, size: Double)] = [
      (CGPoint(x: rect.minX, y: rect.minY), CGPoint(x: r.minX, y: r.minY), CGVector(dx: 0, dy: -1), CGVector(dx: 1, dy: 0), size(topLeft)),
      (CGPoint(x: rect.maxX, y: rect.minY), CGPoint(x: r.maxX, y: r.minY), CGVector(dx: 1, dy: 0), CGVector(dx: 0, dy: 1), size(topRight)),
      (CGPoint(x: rect.maxX, y: rect.maxY), CGPoint(x: r.maxX, y: r.maxY), CGVector(dx: 0, dy: 1), CGVector(dx: -1, dy: 0), size(bottomRight)),
      (CGPoint(x: rect.minX, y: rect.maxY), CGPoint(x: r.minX, y: r.maxY), CGVector(dx: -1, dy: 0), CGVector(dx: 0, dy: -1), size(bottomLeft)),
    ]
    func add(_ p: CGPoint) { if path.isEmpty { path.move(to: p) } else { path.addLine(to: p) } }
    for c in around {
      /// A point `back` before the corner on the arriving edge and `on` past it on the leaving one.
      func at(_ back: Double, _ on: Double) -> CGPoint {
        CGPoint(x: c.point.x - c.arriving.dx * back + c.leaving.dx * on, y: c.point.y - c.arriving.dy * back + c.leaving.dy * on)
      }
      guard c.size > 0 else { add(c.point); continue }
      switch style {
      case .round:
        let radius = max(c.size - inset, 0)
        add(at(radius, 0))
        path.addArc(tangent1End: c.point, tangent2End: at(0, radius), radius: radius)
      case .cut:
        let cut = max(c.size - inset * (2 - 2.0.squareRoot()), 0)
        add(at(cut, 0))
        add(at(0, cut))
      case .notch:
        add(at(c.size, 0))
        add(at(c.size, c.size))
        add(at(0, c.size))
      case .scoop:
        // An arc about the outer corner, so it keeps its distance from the outline's own.
        let radius = c.size + inset, reach = (radius * radius - inset * inset).squareRoot() - inset
        let start = at(reach, 0), end = at(0, reach)
        add(start)
        path.addArc(center: c.outer, radius: radius, startAngle: atan2(start.y - c.outer.y, start.x - c.outer.x),
                    endAngle: atan2(end.y - c.outer.y, end.x - c.outer.x), clockwise: true)
      }
    }
    path.closeSubpath()
    return path
  }
}
