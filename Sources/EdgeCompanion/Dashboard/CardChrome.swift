import EdgeCore
import SwiftUI

/// The outline of the theme's cards.
struct CardShape: InsettableShape {
  let corners: CardFrame.Corners
  /// Below 1 in the previews in Settings.
  var scale: CGFloat = 1
  private var inset: CGFloat = 0

  init(_ corners: CardFrame.Corners, scale: CGFloat = 1) {
    self.corners = corners
    self.scale = scale
  }

  func path(in rect: CGRect) -> Path {
    guard corners.style == .round else { return Path(corners.path(in: rect, inset: inset, scale: scale)) }
    func radius(_ v: Double) -> CGFloat { max(v * scale - inset, 0) }
    return UnevenRoundedRectangle(topLeadingRadius: radius(corners.topLeft), bottomLeadingRadius: radius(corners.bottomLeft),
                                  bottomTrailingRadius: radius(corners.bottomRight), topTrailingRadius: radius(corners.topRight), style: .continuous)
      .path(in: rect.insetBy(dx: inset, dy: inset))
  }

  func inset(by amount: CGFloat) -> CardShape {
    var shape = self
    shape.inset += amount
    return shape
  }
}

private struct CardOpacityKey: EnvironmentKey {
  static let defaultValue: Double? = nil
}

extension EnvironmentValues {
  /// How opaque the user made this card's background, 0 to 1; nil leaves it to the theme.
  var cardOpacity: Double? {
    get { self[CardOpacityKey.self] }
    set { self[CardOpacityKey.self] = newValue }
  }
}

/// The theme's fill for a card and how it catches light, with an optional `backdrop` between them.
struct CardSurface<Backdrop: View>: View {
  /// How opaque the card is while the user leaves that to the theme; nil for as much as the theme says.
  var ownOpacity: Double?
  @ViewBuilder var backdrop: Backdrop
  @Environment(\.cardOpacity) private var opacity

  var body: some View {
    ZStack {
      Theme.cardShape.fill(Theme.surface.opacity(opacity ?? ownOpacity ?? Theme.cardOpacity))
      backdrop.clipShape(Theme.cardShape)
      CardFinish(frame: Theme.cardFrame).equatable()
    }
  }
}

extension CardSurface where Backdrop == EmptyView {
  init(ownOpacity: Double? = nil) { self.init(ownOpacity: ownOpacity) { EmptyView() } }
}

/// Keeps a widget readable once the user makes its card clearer than the theme does.
struct TextHalo: ViewModifier {
  @Environment(\.cardOpacity) private var opacity

  func body(content: Content) -> some View {
    let cleared = Theme.cardOpacity - (opacity ?? Theme.cardOpacity)
    if cleared > 0.04 {
      // Twice: the fainter the text, the weaker its shadow.
      let color = Theme.scrim.opacity(min(0.35 + cleared, 0.9))
      content.shadow(color: color, radius: 1.5).shadow(color: color, radius: 4)
    } else {
      content
    }
  }
}

// The three drawings below change only with the theme and the card's size. They are compared by
// value, so a widget's new readings never redraw them.

/// What the card casts around itself. `PageGrid` puts it below all the widgets.
struct CardShadow: View, Equatable {
  let frame: CardFrame
  var scale: CGFloat = 1

  var body: some View {
    if !frame.shadows.isEmpty {
      let reach = ((frame.shadows.map(\.reach).max() ?? 0) * scale).rounded(.up)
      Canvas { ctx, size in
        let card = CardShape(frame.corners, scale: scale).path(in: CGRect(origin: .zero, size: size).insetBy(dx: reach, dy: reach))
        ctx.clip(to: card, options: .inverse)
        for s in frame.shadows {
          if s.radius == 0 {
            ctx.fill(card.offsetBy(dx: s.x * scale, dy: s.y * scale), with: .color(Color(s.color)))
          } else {
            var layer = ctx
            layer.addFilter(.shadow(color: Color(s.color), radius: s.radius * scale, x: s.x * scale, y: s.y * scale, options: .shadowOnly))
            layer.fill(card, with: .color(.black))
          }
        }
      }
      .padding(-reach)
      .allowsHitTesting(false)
    }
  }
}

/// The light on the card's surface, behind its content.
struct CardFinish: View, Equatable {
  let frame: CardFrame
  var scale: CGFloat = 1

  var body: some View {
    if !frame.finish.isEmpty {
      Canvas { ctx, size in
        let rect = CGRect(origin: .zero, size: size)
        let card = CardShape(frame.corners, scale: scale).path(in: rect)
        ctx.clip(to: card)
        for finish in frame.finish { draw(finish, in: ctx, rect: rect, card: card) }
      }
      .allowsHitTesting(false)
    }
  }

  private func draw(_ finish: CardFrame.Finish, in ctx: GraphicsContext, rect: CGRect, card: Path) {
    let w = rect.width, h = rect.height
    switch finish {
    case let .gloss(strength):
      var path = Path()
      path.move(to: .zero)
      path.addLine(to: CGPoint(x: w, y: 0))
      path.addLine(to: CGPoint(x: w, y: h * 0.30))
      path.addQuadCurve(to: CGPoint(x: 0, y: h * 0.30), control: CGPoint(x: w / 2, y: h * 0.52))
      path.closeSubpath()
      ctx.fill(path, with: .linearGradient(Gradient(colors: [.white.opacity(strength * 1.6), .white.opacity(strength * 0.5)]),
                                           startPoint: .zero, endPoint: CGPoint(x: 0, y: h * 0.41)))
    case let .streaks(color):
      // Measured by the height, so wide cards don't get wider streaks.
      for (start, width) in [(0.30, 0.34), (0.74, 0.10)] {
        let x = h * start, lean = h * 0.45
        var path = Path()
        path.move(to: CGPoint(x: x + lean, y: 0))
        path.addLine(to: CGPoint(x: x + lean + h * width, y: 0))
        path.addLine(to: CGPoint(x: x + h * width - lean, y: h))
        path.addLine(to: CGPoint(x: x - lean, y: h))
        path.closeSubpath()
        ctx.fill(path, with: .color(Color(color)))
      }
    case let .light(color, height, fromBottom):
      let start = CGPoint(x: 0, y: fromBottom ? h : 0), end = CGPoint(x: 0, y: fromBottom ? h * (1 - height) : h * height)
      let gradient = Gradient(colors: [Color(color), Color(color).opacity(0.35), Color(color).opacity(0)])
      ctx.fill(card, with: .linearGradient(gradient, startPoint: start, endPoint: end))
    case let .recess(color, radius): shadeInside(color, radius * scale, dy: radius * scale * 0.3, in: ctx, rect: rect, card: card)
    case let .innerGlow(color, radius): shadeInside(color, radius * scale, dy: 0, in: ctx, rect: rect, card: card)
    }
  }

  /// What everything around the card would cast onto it.
  private func shadeInside(_ color: ThemeColor, _ radius: CGFloat, dy: CGFloat, in ctx: GraphicsContext, rect: CGRect, card: Path) {
    var ring = Path(rect.insetBy(dx: -3 * radius, dy: -3 * radius))
    ring.addPath(card)
    var layer = ctx
    layer.addFilter(.shadow(color: Color(color), radius: radius, x: 0, y: dy, options: .shadowOnly))
    layer.fill(ring, with: .color(.black), style: FillStyle(eoFill: true))
  }
}

/// The lines and fittings along the card's edge, over its content.
struct CardEdge: View, Equatable {
  let frame: CardFrame
  var scale: CGFloat = 1

  var body: some View {
    // Room for fittings that stand out of the card.
    let margin: CGFloat = frame.ornaments.isEmpty ? 0 : 8
    Canvas { ctx, size in
      let rect = CGRect(origin: .zero, size: size).insetBy(dx: margin, dy: margin)
      for line in frame.lines { draw(line, in: ctx, rect: rect) }
      for ornament in frame.ornaments { draw(ornament, in: ctx, rect: rect) }
    }
    .padding(-margin)
    .allowsHitTesting(false)
  }

  private func draw(_ line: CardFrame.Line, in ctx: GraphicsContext, rect: CGRect) {
    let width = thickness(line.width)
    let path = CardShape(frame.corners, scale: scale).inset(by: line.inset * scale + width / 2).path(in: rect)
    let style = StrokeStyle(lineWidth: width, lineCap: line.roundCaps ? .round : .butt, dash: line.dash.map { $0 * scale })
    ctx.stroke(path, with: shading(line.paint, in: rect), style: style)
  }

  /// A hairline would vanish at the previews' scale.
  private func thickness(_ width: Double) -> CGFloat { max(width * scale, min(width, 0.8)) }

  private func shading(_ paint: CardFrame.Paint, in rect: CGRect) -> GraphicsContext.Shading {
    func gradient(_ colors: [ThemeColor]) -> Gradient { Gradient(colors: colors.map { Color($0) }) }
    switch paint {
    case let .solid(color): return .color(Color(color))
    case let .vertical(colors):
      return .linearGradient(gradient(colors), startPoint: CGPoint(x: rect.midX, y: rect.minY), endPoint: CGPoint(x: rect.midX, y: rect.maxY))
    case let .diagonal(colors):
      return .linearGradient(gradient(colors), startPoint: rect.origin, endPoint: CGPoint(x: rect.maxX, y: rect.maxY))
    case let .around(colors):
      return .conicGradient(gradient(colors + colors.prefix(1)), center: CGPoint(x: rect.midX, y: rect.midY), angle: .degrees(-90))
    }
  }

  // MARK: Fittings

  private struct Corner {
    let point: CGPoint
    /// The way into the card, ±1 each.
    let dx: CGFloat, dy: CGFloat
    let size: CGFloat

    func into(_ d: CGFloat) -> CGPoint { CGPoint(x: point.x + dx * d, y: point.y + dy * d) }
  }

  private func cardCorners(_ r: CGRect) -> [Corner] {
    let c = frame.corners
    return [Corner(point: CGPoint(x: r.minX, y: r.minY), dx: 1, dy: 1, size: c.topLeft * scale),
            Corner(point: CGPoint(x: r.maxX, y: r.minY), dx: -1, dy: 1, size: c.topRight * scale),
            Corner(point: CGPoint(x: r.maxX, y: r.maxY), dx: -1, dy: -1, size: c.bottomRight * scale),
            Corner(point: CGPoint(x: r.minX, y: r.maxY), dx: 1, dy: -1, size: c.bottomLeft * scale)]
  }

  private func draw(_ ornament: CardFrame.Ornament, in ctx: GraphicsContext, rect: CGRect) {
    switch ornament {
    case let .brackets(color, length, width): brackets(color, length * scale, thickness(width), in: ctx, rect: rect)
    case let .screws(color): screws(color, in: ctx, rect: rect)
    case let .rivets(color, spacing):
      let inset = 8 * scale, length = rect.width - inset * 2
      // An odd number of gaps, so none is in the middle.
      let gaps = Int((length / (spacing * scale)).rounded()) | 1
      for x in (0 ... gaps).map({ rect.minX + inset + length * CGFloat($0) / CGFloat(gaps) }) {
        stud(CGPoint(x: x, y: rect.minY + inset), 2.5 * scale, color, in: ctx)
        stud(CGPoint(x: x, y: rect.maxY - inset), 2.5 * scale, color, in: ctx)
      }
    case let .ticks(color, spacing, length):
      let half = Int((rect.width / 2 - (frame.corners.largest + 6) * scale) / (spacing * scale))
      guard half > 0 else { break }
      let w = max(scale, 0.5)
      for i in -half ... half {
        let l = length * scale * (i % 5 == 0 ? 1 : 0.5), x = (rect.midX + CGFloat(i) * spacing * scale).rounded()
        bar(CGRect(x: x, y: rect.minY, width: w, height: l), color, in: ctx)
        bar(CGRect(x: x, y: rect.maxY - l, width: w, height: l), color, in: ctx)
      }
    case let .pins(color, spacing):
      let out = 4 * scale, width = 10 * scale, ends = 28 * scale
      let length = rect.width - ends * 2, gaps = max(Int((length / (spacing * scale)).rounded()), 1)
      for i in 0 ... gaps {
        let x = (rect.minX + ends + length * CGFloat(i) / CGFloat(gaps) - width / 2).rounded()
        bar(CGRect(x: x, y: rect.minY - out, width: width, height: out), color, in: ctx)
        bar(CGRect(x: x, y: rect.maxY, width: width, height: out), color, in: ctx)
      }
    case let .nodes(color, radius, midpoints): nodes(color, radius * scale, midpoints, in: ctx, rect: rect)
    case let .crosses(color, length):
      let l = length * scale, w = max(scale, 0.5)
      for c in cardCorners(rect) {
        bar(CGRect(x: c.point.x - l, y: c.point.y - w / 2, width: l * 2, height: w), color, in: ctx)
        bar(CGRect(x: c.point.x - w / 2, y: c.point.y - l, width: w, height: l * 2), color, in: ctx)
      }
    case let .tab(color, length, width):
      let l = min(length * scale, rect.width / 3)
      bar(CGRect(x: rect.midX - l / 2, y: rect.minY, width: l, height: thickness(width)), color, in: ctx)
    case let .fold(front, size): fold(front, size * scale, in: ctx, rect: rect)
    case let .seal(color, size):
      let d = size * scale
      let square = CGRect(x: rect.maxX - d - 5 * scale, y: rect.maxY - d - 5 * scale, width: d, height: d)
      ctx.fill(Path(roundedRect: square, cornerRadius: 1.5 * scale), with: .color(Color(color)))
      ctx.stroke(Path(square.insetBy(dx: d * 0.28, dy: d * 0.28)), with: .color(.white.opacity(0.8)), lineWidth: scale)
    case let .blocks(colors, width):
      guard colors.count == 3 else { break }
      let w = thickness(width)
      bar(CGRect(x: rect.minX, y: rect.minY, width: w, height: rect.height * 0.55), colors[0], in: ctx)
      bar(CGRect(x: rect.minX, y: rect.maxY - w, width: rect.width * 0.30, height: w), colors[1], in: ctx)
      bar(CGRect(x: rect.maxX - w, y: rect.maxY - rect.height * 0.22, width: w, height: rect.height * 0.22), colors[2], in: ctx)
    }
  }

  private func bar(_ rect: CGRect, _ color: ThemeColor, in ctx: GraphicsContext) {
    ctx.fill(Path(rect), with: .color(Color(color)))
  }

  private func circle(_ center: CGPoint, _ radius: CGFloat) -> Path {
    Path(ellipseIn: CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2))
  }

  /// The outline drawn again, bolder, but only near the corners.
  private func brackets(_ color: ThemeColor, _ length: CGFloat, _ width: CGFloat, in ctx: GraphicsContext, rect: CGRect) {
    var ends = Path()
    for c in cardCorners(rect) {
      let far = c.into(length)
      ends.addRect(CGRect(x: min(c.point.x, far.x), y: min(c.point.y, far.y), width: length, height: length))
    }
    var layer = ctx
    layer.clip(to: ends)
    layer.stroke(CardShape(frame.corners, scale: scale).inset(by: width / 2).path(in: rect), with: .color(Color(color)), lineWidth: width)
  }

  private func screws(_ color: ThemeColor, in ctx: GraphicsContext, rect: CGRect) {
    // Screws never end up with their slots lined up.
    for (c, angle) in zip(cardCorners(rect), [0.6, 2.1, 1.2, 2.8]) {
      let center = c.into(10 * scale), dx = cos(angle) * 3 * scale, dy = sin(angle) * 3 * scale
      stud(center, 4 * scale, color, in: ctx)
      var slot = Path()
      slot.move(to: CGPoint(x: center.x - dx, y: center.y - dy))
      slot.addLine(to: CGPoint(x: center.x + dx, y: center.y + dy))
      ctx.stroke(slot, with: .color(.black.opacity(0.65)), lineWidth: 1.2 * scale)
    }
  }

  /// A round metal head, lit from the top left.
  private func stud(_ center: CGPoint, _ radius: CGFloat, _ color: ThemeColor, in ctx: GraphicsContext) {
    let gradient = Gradient(colors: [Color(color.mixed(with: .white, 0.45)), Color(color), Color(color.mixed(with: .black, 0.45))])
    let light = CGPoint(x: center.x - radius * 0.35, y: center.y - radius * 0.35)
    var layer = ctx
    layer.addFilter(.shadow(color: .black.opacity(0.6), radius: scale, x: 0, y: scale))
    layer.fill(circle(center, radius), with: .radialGradient(gradient, center: light, startRadius: 0, endRadius: radius * 1.4))
  }

  private func nodes(_ color: ThemeColor, _ radius: CGFloat, _ midpoints: Bool, in ctx: GraphicsContext, rect: CGRect) {
    // Where the outline crosses each corner's diagonal.
    let depth: CGFloat = switch frame.corners.style {
    case .round: 1 - 0.5.squareRoot()
    case .cut: 0.5
    case .scoop: 0.5.squareRoot()
    case .notch: 1
    }
    var points = cardCorners(rect).map { $0.into($0.size * depth) }
    if midpoints {
      points += [CGPoint(x: rect.midX, y: rect.minY), CGPoint(x: rect.midX, y: rect.maxY),
                 CGPoint(x: rect.minX, y: rect.midY), CGPoint(x: rect.maxX, y: rect.midY)]
    }
    for p in points {
      ctx.fill(circle(p, radius + 2 * scale), with: .color(Color(color).opacity(0.25)))
      ctx.fill(circle(p, radius), with: .color(Color(color)))
    }
  }

  private func fold(_ front: ThemeColor, _ size: CGFloat, in ctx: GraphicsContext, rect: CGRect) {
    let x = rect.maxX - size, y = rect.minY + size
    var flap = Path()
    flap.move(to: CGPoint(x: x, y: rect.minY))
    flap.addLine(to: CGPoint(x: x, y: y))
    flap.addLine(to: CGPoint(x: rect.maxX, y: y))
    flap.closeSubpath()
    var layer = ctx
    layer.clip(to: CardShape(frame.corners, scale: scale).path(in: rect))
    layer.addFilter(.shadow(color: .black.opacity(0.45), radius: 3 * scale, x: -scale, y: scale))
    layer.fill(flap, with: .linearGradient(Gradient(colors: [Color(front), Color(front.mixed(with: .black, 0.25))]),
                                           startPoint: CGPoint(x: x + size / 2, y: y - size / 2), endPoint: CGPoint(x: x, y: y)))
  }
}

/// A view that fills a card, cut to its outline. Web pages and video are native layers, which
/// SwiftUI's own clip may not reach.
class CardMaskedView: NSView {
  var corners = CardFrame.Corners.all(.round, 0) {
    didSet { if corners != oldValue { updateMask() } }
  }

  override init(frame: NSRect) {
    super.init(frame: frame)
    wantsLayer = true
    layer?.masksToBounds = true
  }

  required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

  override func layout() {
    super.layout()
    updateMask()
  }

  private func updateMask() {
    guard let layer else { return }
    if corners.style == .round, corners.isUniform {
      layer.mask = nil
      layer.cornerCurve = .continuous
      layer.cornerRadius = corners.topLeft
      return
    }
    layer.cornerRadius = 0
    let mask = layer.mask as? CAShapeLayer ?? CAShapeLayer()
    var path = CardShape(corners).path(in: bounds)
    if !isFlipped { path = path.applying(CGAffineTransform(a: 1, b: 0, c: 0, d: -1, tx: 0, ty: bounds.height)) }
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    mask.frame = bounds
    mask.path = path.cgPath
    layer.mask = mask
    CATransaction.commit()
  }
}
