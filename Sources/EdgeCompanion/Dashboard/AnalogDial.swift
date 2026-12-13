import EdgeCore
import SwiftUI

/// The analog clock, in the dial picked in Settings.
struct AnalogDial: View {
  let style: AnalogStyle
  let time: ClockTime
  let showSeconds: Bool

  var body: some View {
    let colors = DialColors(ink: Color.white, surface: Theme.card, primary: Theme.textPrimary, secondary: Theme.textSecondary,
                            track: Theme.track, heat: Theme.heat, critical: Theme.critical, cpuBright: Color(red: 0.55, green: 0.95, blue: 0.85),
                            netIn: Theme.netIn, gpu: Theme.gpu)
    let style = style, time = time, showSeconds = showSeconds
    Canvas { ctx, size in
      let painter = DialPainter(ctx: ctx, center: CGPoint(x: size.width / 2, y: size.height / 2),
                                radius: min(size.width, size.height) / 2, colors: colors,
                                time: time, showSeconds: showSeconds)
      painter.draw(style)
    }
  }
}

private struct DialColors {
  let ink, surface, primary, secondary, track: Color
  let heat, critical, cpuBright, netIn, gpu: Color
}

/// Draws one dial. Distances and widths are fractions of the radius, angles degrees clockwise from 12.
private struct DialPainter {
  let ctx: GraphicsContext
  let center: CGPoint
  let radius: CGFloat
  let colors: DialColors
  let time: ClockTime
  let showSeconds: Bool

  /// Small dials leave out the minute marks and most numbers.
  private var isDetailed: Bool { radius >= 90 }

  func draw(_ style: AnalogStyle) {
    switch style {
    case .classic: classic()
    case .minimal: minimal()
    case .railway: railway()
    case .roman: roman()
    case .pilot: pilot()
    case .diver: diver()
    case .sunburst: sunburst()
    case .rings: rings()
    }
  }

  // MARK: Dials

  /// Numbers, fine marks and round-ended hands.
  private func classic() {
    disc(1, colors.ink.opacity(0.05))
    for tick in 0 ..< 60 {
      if tick.isMultiple(of: 5) { line(Double(tick) * 6, 0.86, 0.93, colors.secondary, 0.022) }
      else if isDetailed { line(Double(tick) * 6, 0.91, 0.93, colors.ink.opacity(0.25), 0.008) }
    }
    let font = Theme.number(radius * 0.17, weight: .semibold)
    for hour in 1 ... 12 where isDetailed || hour.isMultiple(of: 3) {
      text(String(hour), font, colors.secondary, at: Double(hour) * 30, 0.73)
    }
    line(time.hourAngle, 0, 0.48, colors.primary, 0.06)
    line(time.minuteAngle, 0, 0.74, colors.primary, 0.04)
    if showSeconds { line(time.secondAngle, -0.14, 0.84, colors.heat, 0.015) }
    disc(0.05, showSeconds ? colors.heat : colors.primary)
  }

  /// No face and no numbers: eleven dots, a bar at the top, and slim hands.
  private func minimal() {
    for hour in 1 ..< 12 {
      let isQuarter = hour.isMultiple(of: 3)
      dot(Double(hour) * 30, 0.92, isQuarter ? 0.026 : 0.014, isQuarter ? colors.primary : colors.secondary)
    }
    line(0, 0.82, 0.95, colors.heat, 0.03)
    line(time.hourAngle, 0, 0.5, colors.primary, 0.034)
    line(time.minuteAngle, 0, 0.8, colors.primary, 0.02)
    if showSeconds { dot(time.secondAngle, 0.68, 0.032, colors.heat) }
    disc(0.034, colors.primary)
  }

  /// A station clock: bold bars on a solid face in the text colour, the second hand a red disc.
  private func railway() {
    let mark = colors.surface
    disc(1, colors.primary)
    for tick in 0 ..< 60 {
      if tick.isMultiple(of: 5) { line(Double(tick) * 6, 0.70, 0.93, mark, 0.065, cap: .butt) }
      else if isDetailed { line(Double(tick) * 6, 0.86, 0.93, mark, 0.022, cap: .butt) }
    }
    hand(time.hourAngle, back: 0.22, length: 0.62, tail: 0.13, tip: 0.10, mark)
    hand(time.minuteAngle, back: 0.22, length: 0.90, tail: 0.10, tip: 0.07, mark)
    if showSeconds {
      line(time.secondAngle, -0.30, 0.60, colors.critical, 0.026, cap: .butt)
      dot(time.secondAngle, 0.60, 0.085, colors.critical)
    }
    disc(0.04, showSeconds ? colors.critical : mark)
  }

  /// Roman numerals facing the centre, a double minute track and tapered hands.
  private func roman() {
    disc(1, colors.ink.opacity(0.05))
    ring(0.975, colors.secondary, 0.012)
    ring(0.90, colors.secondary.opacity(0.6), 0.008)
    for tick in 0 ..< 60 where isDetailed || tick.isMultiple(of: 5) {
      line(Double(tick) * 6, 0.90, 0.975, colors.secondary, tick.isMultiple(of: 5) ? 0.026 : 0.008, cap: .butt)
    }
    // Clocks write four as IIII.
    let numerals = ["XII", "I", "II", "III", "IIII", "V", "VI", "VII", "VIII", "IX", "X", "XI"]
    let font = Font.system(size: radius * (isDetailed ? 0.17 : 0.22), weight: .semibold, design: .serif)
    for (hour, numeral) in numerals.enumerated() where isDetailed || hour.isMultiple(of: 3) {
      text(numeral, font, colors.primary, at: Double(hour) * 30, 0.75, turned: true)
    }
    ring(0.60, colors.secondary.opacity(0.35), 0.006)
    lance(time.hourAngle, length: 0.52, width: 0.10, colors.primary)
    lance(time.minuteAngle, length: 0.84, width: 0.075, colors.primary)
    if showSeconds { line(time.secondAngle, -0.18, 0.86, colors.heat, 0.012) }
    disc(0.05, showSeconds ? colors.heat : colors.primary)
  }

  /// A flight watch: minutes outside in large figures, hours on an inner ring, a triangle at the top.
  private func pilot() {
    disc(1, colors.ink.opacity(0.08))
    for tick in 1 ..< 60 {
      if tick.isMultiple(of: 5) { line(Double(tick) * 6, 0.88, 0.97, colors.primary, 0.03, cap: .butt) }
      else if isDetailed { line(Double(tick) * 6, 0.92, 0.97, colors.secondary, 0.01, cap: .butt) }
    }
    triangle(0, outer: 0.96, inner: 0.78, width: 0.19, colors.primary)
    let minutes = Theme.number(radius * 0.17, weight: .bold)
    for hour in 1 ..< 12 where isDetailed || hour.isMultiple(of: 3) {
      text(String(hour * 5), minutes, colors.primary, at: Double(hour) * 30, 0.75)
    }
    if isDetailed {
      ring(0.56, colors.secondary.opacity(0.6), 0.01)
      let hours = Theme.number(radius * 0.10, weight: .semibold)
      for hour in 1 ... 12 { text(String(hour), hours, colors.secondary, at: Double(hour) * 30, 0.47) }
    }
    sword(time.hourAngle, length: 0.55, width: 0.13, colors.primary)
    sword(time.minuteAngle, length: 0.88, width: 0.10, colors.primary)
    if showSeconds { line(time.secondAngle, -0.2, 0.9, colors.heat, 0.014) }
    disc(0.05, showSeconds ? colors.heat : colors.secondary)
  }

  /// A dive watch: a coloured bezel counting minutes, luminous dots and bars, a bright minute hand.
  private func diver() {
    disc(0.80, colors.ink.opacity(0.07))
    ring(0.90, colors.netIn.opacity(0.28), 0.19)
    ring(0.80, colors.secondary.opacity(0.5), 0.01)
    triangle(0, outer: 0.97, inner: 0.84, width: 0.15, colors.primary)
    let bezel = Theme.number(radius * 0.105, weight: .bold)
    for hour in 1 ..< 12 {
      if isDetailed, hour.isMultiple(of: 2) { text(String(hour * 5), bezel, colors.primary, at: Double(hour) * 30, 0.90, turned: true) }
      else { line(Double(hour) * 30, 0.86, 0.94, colors.primary, 0.025, cap: .butt) }
    }
    triangle(0, outer: 0.74, inner: 0.56, width: 0.17, colors.cpuBright)
    for hour in 1 ..< 12 {
      if hour.isMultiple(of: 3) { line(Double(hour) * 30, 0.56, 0.73, colors.cpuBright, 0.07, cap: .butt) }
      else { dot(Double(hour) * 30, 0.66, 0.05, colors.cpuBright) }
    }
    sword(time.hourAngle, length: 0.46, width: 0.14, colors.primary)
    sword(time.minuteAngle, length: 0.72, width: 0.12, colors.heat)
    if showSeconds {
      line(time.secondAngle, -0.18, 0.74, colors.primary, 0.012)
      dot(time.secondAngle, 0.52, 0.034, colors.primary)
    }
    disc(0.05, colors.primary)
  }

  /// A mid-century wall clock: coloured balls on spokes.
  private func sunburst() {
    let balls = [colors.heat, colors.cpuBright, colors.netIn, colors.gpu]
    for hour in 0 ..< 12 {
      let angle = Double(hour) * 30
      line(angle, 0.16, 0.86, colors.ink.opacity(0.22), 0.014)
      dot(angle, 0.90, hour.isMultiple(of: 3) ? 0.095 : 0.065, balls[hour % balls.count])
    }
    disc(0.17, colors.surface)
    ring(0.17, colors.secondary, 0.014)
    lance(time.hourAngle, length: 0.50, width: 0.13, colors.primary)
    lance(time.minuteAngle, length: 0.78, width: 0.10, colors.primary)
    if showSeconds { line(time.secondAngle, -0.16, 0.78, colors.critical, 0.014) }
    disc(0.055, showSeconds ? colors.critical : colors.primary)
  }

  /// No hands: hours, minutes and seconds each fill a ring from the top, hours innermost.
  private func rings() {
    for hour in 0 ..< 12 {
      let isQuarter = hour.isMultiple(of: 3)
      line(Double(hour) * 30, isQuarter ? 0.93 : 0.96, 0.98, colors.secondary, isQuarter ? 0.022 : 0.012)
    }
    let parts = [(time.hourAngle, colors.cpuBright), (time.minuteAngle, colors.netIn)] + (showSeconds ? [(time.secondAngle, colors.heat)] : [])
    let width: CGFloat = showSeconds ? 0.15 : 0.20
    for (i, part) in parts.enumerated() {
      let distance = 0.80 - CGFloat(parts.count - 1 - i) * (width + 0.05)
      ring(distance, colors.track, width)
      arc(to: part.0, distance, part.1, width)
      dot(part.0, distance, width * 0.24, colors.surface)
    }
  }

  // MARK: Parts

  private func point(_ degrees: Double, _ distance: CGFloat) -> CGPoint {
    let a = (degrees - 90) * .pi / 180
    return CGPoint(x: center.x + CGFloat(cos(a)) * distance * radius, y: center.y + CGFloat(sin(a)) * distance * radius)
  }

  /// A point `along` the hand at `degrees` and `across` to its right.
  private func point(_ degrees: Double, _ along: CGFloat, across: CGFloat) -> CGPoint {
    let p = point(degrees, along), side = point(degrees + 90, across)
    return CGPoint(x: p.x + side.x - center.x, y: p.y + side.y - center.y)
  }

  private func circle(_ at: CGPoint, _ size: CGFloat) -> Path {
    let r = size * radius
    return Path(ellipseIn: CGRect(x: at.x - r, y: at.y - r, width: r * 2, height: r * 2))
  }

  private func disc(_ size: CGFloat, _ color: Color) { ctx.fill(circle(center, size), with: .color(color)) }

  private func dot(_ degrees: Double, _ distance: CGFloat, _ size: CGFloat, _ color: Color) {
    ctx.fill(circle(point(degrees, distance), size), with: .color(color))
  }

  private func ring(_ distance: CGFloat, _ color: Color, _ width: CGFloat) {
    ctx.stroke(circle(center, distance), with: .color(color), lineWidth: max(1, width * radius))
  }

  private func arc(to degrees: Double, _ distance: CGFloat, _ color: Color, _ width: CGFloat) {
    var path = Path()
    // A hair past the start, so an empty ring still shows its round cap.
    path.addArc(center: center, radius: distance * radius, startAngle: .degrees(-90), endAngle: .degrees(max(degrees, 0.1) - 90), clockwise: false)
    ctx.stroke(path, with: .color(color), style: StrokeStyle(lineWidth: width * radius, lineCap: .round))
  }

  private func line(_ degrees: Double, _ from: CGFloat, _ to: CGFloat, _ color: Color, _ width: CGFloat, cap: CGLineCap = .round) {
    var path = Path()
    path.move(to: point(degrees, from))
    path.addLine(to: point(degrees, to))
    ctx.stroke(path, with: .color(color), style: StrokeStyle(lineWidth: max(1, width * radius), lineCap: cap))
  }

  /// `turned` text has its foot towards the centre.
  private func text(_ string: String, _ font: Font, _ color: Color, at degrees: Double, _ distance: CGFloat, turned: Bool = false) {
    let label = Text(string).font(font).foregroundColor(color)
    let p = point(degrees, distance)
    guard turned else { return ctx.draw(label, at: p) }
    var rotated = ctx
    rotated.translateBy(x: p.x, y: p.y)
    rotated.rotate(by: .degrees(degrees))
    rotated.draw(label, at: .zero)
  }

  private func polygon(_ degrees: Double, _ corners: [(along: CGFloat, across: CGFloat)]) -> Path {
    var path = Path()
    path.addLines(corners.map { point(degrees, $0.along, across: $0.across) })
    path.closeSubpath()
    return path
  }

  /// A triangle pointing at the centre.
  private func triangle(_ degrees: Double, outer: CGFloat, inner: CGFloat, width: CGFloat, _ color: Color) {
    ctx.fill(polygon(degrees, [(outer, -width / 2), (outer, width / 2), (inner, 0)]), with: .color(color))
  }

  /// A straight bar that narrows from `tail` to `tip`.
  private func hand(_ degrees: Double, back: CGFloat, length: CGFloat, tail: CGFloat, tip: CGFloat, _ color: Color) {
    ctx.fill(polygon(degrees, [(-back, -tail / 2), (length, -tip / 2), (length, tip / 2), (-back, tail / 2)]), with: .color(color))
  }

  /// Widest a third of the way out, pointed at both ends.
  private func lance(_ degrees: Double, length: CGFloat, width: CGFloat, _ color: Color) {
    ctx.fill(polygon(degrees, [(-0.12, 0), (length * 0.3, -width / 2), (length, 0), (length * 0.3, width / 2)]), with: .color(color))
  }

  /// Widens towards a short point, edged in the card's colour so it stands out over the marks.
  private func sword(_ degrees: Double, length: CGFloat, width: CGFloat, _ color: Color) {
    let shoulder = length - width
    let path = polygon(degrees, [(0, -width * 0.2), (shoulder, -width / 2), (length, 0), (shoulder, width / 2), (0, width * 0.2)])
    ctx.stroke(path, with: .color(colors.surface), style: StrokeStyle(lineWidth: max(1, 0.03 * radius), lineJoin: .round))
    ctx.fill(path, with: .color(color))
  }
}
