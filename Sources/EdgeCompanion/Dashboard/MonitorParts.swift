import EdgeCore
import SwiftUI

// Building blocks of the machine monitors. Gauges and charts have one colour per thing measured;
// amber and red are kept for limits and always come with a symbol or a line.

// MARK: - Card

/// A monitor's card: its name, the state of its alarms, and the content. A tap while it alarms
/// acknowledges it.
struct MonitorCard<Content: View>: View {
  let slot: WidgetSlot
  var detail: String?
  @ViewBuilder var content: (CGSize) -> Content

  static var headerHeight: CGFloat { 24 }

  var body: some View {
    let center = AlarmCenter.shared
    let active = center.active(slot)
    WidgetCard {
      VStack(alignment: .leading, spacing: 10) {
        HStack(spacing: 8) {
          Image(systemName: slot.kind.symbol).font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.textTertiary)
          // Beside an alarm on a narrow card the symbol has to do when the name doesn't fit.
          ViewThatFits(in: .horizontal) {
            Text(slot.kind.title).font(Theme.text(14, weight: .semibold)).foregroundStyle(Theme.textSecondary).fixedSize()
            Color.clear.frame(width: 1, height: 1)
          }
          if let detail, slot.size.columns > 1 {
            Text(detail).font(Theme.number(12.5, weight: .medium)).foregroundStyle(Theme.textTertiary).lineLimit(1)
          }
          Spacer(minLength: 4)
          if !slot.watchedMetrics.isEmpty { AlarmBadge(slot: slot, active: active).layoutPriority(1) }
        }
        .frame(height: Self.headerHeight)
        GeometryReader { geo in
          content(geo.size).frame(width: geo.size.width, height: geo.size.height, alignment: .topLeading)
        }
      }
    }
    .contentShape(Rectangle())
    .simultaneousGesture(TapGesture().onEnded { center.acknowledge(slot.id) }, including: active.isEmpty ? .subviews : .all)
  }
}

/// What a monitor alarms about: a check mark, or the worst reading past its limit.
private struct AlarmBadge: View {
  let slot: WidgetSlot
  let active: [AlarmMetric]

  var body: some View {
    if let metric = active.first {
      let center = AlarmCenter.shared
      let level = center.level(slot.id, metric)
      let color = level.color
      HStack(spacing: 5) {
        Image(systemName: center.summary(slot.id)?.isAcknowledged == true ? "bell.slash.fill" : level.symbol)
          .font(.system(size: 11.5, weight: .bold)).foregroundStyle(color)
        Text("\(metric.shortTitle) \(metric.reading(slot.options).map(metric.format) ?? "")")
          .font(Theme.number(12.5, weight: .semibold)).foregroundStyle(Theme.textPrimary)
        if active.count > 1 {
          Text("+\(active.count - 1)").font(Theme.number(12, weight: .medium)).foregroundStyle(Theme.textSecondary)
        }
      }
      .lineLimit(1)
      .fixedSize()
      .padding(.horizontal, 9)
      .frame(height: 23)
      .background(Capsule().fill(color.opacity(0.18)))
      .overlay(Capsule().strokeBorder(color.opacity(0.7), lineWidth: 1))
    } else {
      Image(systemName: AlarmLevel.normal.symbol)
        .font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.battery.opacity(0.8))
        .accessibilityLabel(AlarmLevel.normal.title)
    }
  }
}

extension AlarmLevel {
  var color: Color {
    switch self {
    case .normal: return Theme.battery
    case .warning: return Theme.warning
    case .critical: return Theme.critical
    }
  }
}

// MARK: - Limits on a scale

/// Where a metric's limits lie on a gauge or chart, as fractions of its scale.
struct LimitMarks: Equatable {
  var warning: Double
  var critical: Double
  var isBelow: Bool

  /// Nil when the widget has no limit for the metric switched on.
  init?(_ slot: WidgetSlot, _ metric: AlarmMetric, scale: ClosedRange<Double>) {
    let limit = slot.options.alarms[metric]
    guard slot.options.alarms.isOn, limit.isOn, scale.upperBound > scale.lowerBound else { return nil }
    let length = scale.upperBound - scale.lowerBound
    warning = (limit.warning - scale.lowerBound) / length
    critical = (limit.critical - scale.lowerBound) / length
    isBelow = metric.rule.isBelow
  }

  /// The stretches of the scale, between 0 and 1, where the reading is a warning or critical.
  var zones: [(level: AlarmLevel, range: ClosedRange<Double>)] {
    func clamp(_ v: Double) -> Double { min(max(v, 0), 1) }
    let w = clamp(warning), c = clamp(critical)
    let all: [(AlarmLevel, ClosedRange<Double>)] = isBelow
      ? [(.critical, 0 ... c), (.warning, c ... max(c, w))]
      : [(.warning, w ... max(w, c)), (.critical, c ... 1)]
    return all.filter { $0.1.upperBound > $0.1.lowerBound }.map { (level: $0.0, range: $0.1) }
  }
}

// MARK: - Dial

/// A gauge open at the bottom, with its limits as coloured stretches along the outside.
struct Dial: View {
  /// 0...1 along the scale; nil without a reading.
  let value: Double?
  let text: String
  var unit = ""
  let label: String
  var detail: String?
  let tint: Color
  var marks: LimitMarks?
  var level: AlarmLevel = .normal

  private static let start = 140.0
  private static let sweep = 260.0

  var body: some View {
    GeometryReader { geo in
      let d = min(geo.size.width, geo.size.height)
      ZStack {
        if level != .normal { Circle().fill(level.color.opacity(0.16)).frame(width: d * 0.68, height: d * 0.68) }
        face(diameter: d)
        VStack(spacing: 0) {
          HStack(alignment: .firstTextBaseline, spacing: 1) {
            Text(text).font(Theme.number(d * 0.235, weight: .bold)).foregroundStyle(Theme.textPrimary)
            if !unit.isEmpty { Text(unit).font(Theme.number(d * 0.115, weight: .semibold)).foregroundStyle(Theme.textSecondary) }
          }
          .lineLimit(1)
          .minimumScaleFactor(0.6)
          if let detail {
            Text(detail).font(Theme.number(min(max(d * 0.088, 11), 15), weight: .medium)).foregroundStyle(Theme.textTertiary).lineLimit(1).minimumScaleFactor(0.7)
          }
        }
        .frame(width: d * 0.62)
        HStack(spacing: 3) {
          if level != .normal { Image(systemName: level.symbol).font(.system(size: min(max(d * 0.08, 10), 14), weight: .bold)).foregroundStyle(level.color) }
          Text(label).font(Theme.text(min(max(d * 0.1, 12), 16), weight: .semibold)).foregroundStyle(Theme.textSecondary).lineLimit(1)
        }
        .fixedSize()
        .offset(y: d * 0.40)
      }
      .frame(width: geo.size.width, height: geo.size.height)
    }
    .accessibilityElement(children: .ignore)
    .accessibilityLabel(label)
    .accessibilityValue(text + unit)
  }

  private func face(diameter d: CGFloat) -> some View {
    let color = level == .normal ? tint : level.color
    let width = max(d * 0.085, 7)
    return Canvas { ctx, size in
      let center = CGPoint(x: size.width / 2, y: size.height / 2)
      let radius = d / 2 - width / 2 - 5
      func arc(_ from: Double, _ to: Double, radius: CGFloat) -> Path {
        Path { $0.addArc(center: center, radius: radius, startAngle: .degrees(Self.start + Self.sweep * from),
                         endAngle: .degrees(Self.start + Self.sweep * to), clockwise: false) }
      }
      let round = StrokeStyle(lineWidth: width, lineCap: .round)
      ctx.stroke(arc(0, 1, radius: radius), with: .color(Theme.track), style: round)
      for zone in marks?.zones ?? [] {
        ctx.stroke(arc(zone.range.lowerBound, zone.range.upperBound, radius: d / 2 - 1.5),
                   with: .color(zone.level.color), style: StrokeStyle(lineWidth: 3))
      }
      // Tenths of the scale, on the inside.
      for i in 0 ... 10 {
        let angle = (Self.start + Self.sweep * Double(i) / 10) * .pi / 180
        let outer = radius - width / 2 - 3, inner = outer - (i % 5 == 0 ? 5 : 3)
        var tick = Path()
        tick.move(to: CGPoint(x: center.x + cos(angle) * outer, y: center.y + sin(angle) * outer))
        tick.addLine(to: CGPoint(x: center.x + cos(angle) * inner, y: center.y + sin(angle) * inner))
        ctx.stroke(tick, with: .color(.white.opacity(i % 5 == 0 ? 0.32 : 0.16)), lineWidth: 1)
      }
      guard let value else { return }
      let v = min(max(value, 0), 1)
      if v > 0.004 {
        let gradient = Gradient(colors: [color.opacity(0.45), color])
        ctx.stroke(arc(0, v, radius: radius),
                   with: .conicGradient(gradient, center: center, angle: .degrees(Self.start - 8), options: []), style: round)
      }
      // The reading itself, as a dot at the end of the arc.
      let angle = (Self.start + Self.sweep * v) * .pi / 180
      let tip = CGPoint(x: center.x + cos(angle) * radius, y: center.y + sin(angle) * radius)
      let r = width * 0.26
      ctx.fill(Path(ellipseIn: CGRect(x: tip.x - r, y: tip.y - r, width: r * 2, height: r * 2)), with: .color(.white))
    }
  }
}

// MARK: - Trend chart

struct TrendSeries: Identifiable {
  var id: String { label }
  let label: String
  /// The current reading, beside the label.
  var value: String
  let color: Color
  /// Oldest first; the newest is at the right edge, so a short history leaves the left empty.
  let values: [Double?]

  init(_ label: String, _ value: String, _ color: Color, _ values: [Double?]) {
    self.label = label
    self.value = value
    self.color = color
    self.values = values
  }

  init(_ label: String, _ value: String, _ color: Color, _ values: [Double]) {
    self.init(label, value, color, values.map { Optional($0) })
  }
}

/// Lines over time on one scale, with labelled grid lines and the limits as dashed ones.
struct TrendChart: View {
  let series: [TrendSeries]
  let scale: ClosedRange<Double>
  /// Names a value on the axis.
  let axis: (Double) -> String
  var marks: LimitMarks?
  var capacity = 120
  /// Samples' distance in seconds, for the time the chart spans.
  var interval = 2.0
  var showsLegend = true

  var body: some View {
    VStack(alignment: .leading, spacing: 6) {
      if showsLegend { ChartLegend(series: series) }
      plot
    }
  }

  private var plot: some View {
    let font = Theme.number(10.5, weight: .medium)
    let label = Theme.textTertiary
    let span = Self.span(Double(capacity) * interval)
    return Canvas { ctx, size in
      let top: CGFloat = 6, bottom = size.height - 15
      guard bottom - top > 10 else { return }
      let length = max(scale.upperBound - scale.lowerBound, 0.0001)
      func y(_ v: Double) -> CGFloat { bottom - CGFloat(min(max((v - scale.lowerBound) / length, 0), 1)) * (bottom - top) }
      let steps = bottom > 90 ? 4 : 2
      // The axis has its own column, so no line ever runs through a number.
      let labels = [steps, steps / 2, 0].map { i in
        let v = scale.lowerBound + length * Double(i) / Double(steps)
        return (text: ctx.resolve(Text(axis(v)).font(font).foregroundColor(label)), y: y(v))
      }
      let left = (labels.map { $0.text.measure(in: size).width }.max() ?? 0).rounded(.up) + 7
      for l in labels { ctx.draw(l.text, at: CGPoint(x: left - 7, y: l.y), anchor: .trailing) }
      func horizontal(_ y: CGFloat) -> Path {
        Path { $0.move(to: CGPoint(x: left, y: y)); $0.addLine(to: CGPoint(x: size.width, y: y)) }
      }
      for i in 0 ... steps {
        let v = scale.lowerBound + length * Double(i) / Double(steps)
        ctx.stroke(horizontal(y(v).rounded() + 0.5), with: .color(.white.opacity(i == 0 ? 0.18 : 0.07)), lineWidth: 1)
      }
      if let marks {
        for (fraction, color) in [(marks.warning, Theme.warning), (marks.critical, Theme.critical)] where fraction > 0 && fraction < 1 {
          ctx.stroke(horizontal(y(scale.lowerBound + length * fraction)), with: .color(color.opacity(0.65)), style: StrokeStyle(lineWidth: 1, dash: [5, 4]))
        }
      }
      let step = (size.width - left) / CGFloat(max(capacity - 1, 1))
      for (index, s) in series.enumerated() {
        var line = Path(), fill = Path()
        var run: [CGPoint] = []
        func finish() {
          guard let first = run.first, let last = run.last else { return }
          if run.count == 1 {
            line.addEllipse(in: CGRect(x: first.x - 0.5, y: first.y - 0.5, width: 1, height: 1))
          } else {
            line.addLines(run)
            fill.addLines(run + [CGPoint(x: last.x, y: y(max(scale.lowerBound, 0))), CGPoint(x: first.x, y: y(max(scale.lowerBound, 0)))])
            fill.closeSubpath()
          }
          run = []
        }
        let values = s.values.suffix(capacity)
        for (i, value) in values.enumerated() {
          if let value {
            run.append(CGPoint(x: size.width - CGFloat(values.count - 1 - i) * step, y: y(value)))
          } else {
            finish()
          }
        }
        finish()
        // Only the first series is filled: several fills hide each other.
        if index == 0 {
          ctx.fill(fill, with: .linearGradient(Gradient(colors: [s.color.opacity(0.28), s.color.opacity(0.03)]),
                                               startPoint: .zero, endPoint: CGPoint(x: 0, y: bottom)))
        }
        ctx.stroke(line, with: .color(s.color), style: StrokeStyle(lineWidth: 1.75, lineJoin: .round))
      }
      ctx.draw(Text("−" + span).font(font).foregroundColor(label), at: CGPoint(x: left, y: size.height), anchor: .bottomLeading)
      ctx.draw(Text(tr("지금", "now")).font(font).foregroundColor(label), at: CGPoint(x: size.width - 1, y: size.height), anchor: .bottomTrailing)
    }
  }

  private static func span(_ seconds: Double) -> String {
    seconds >= 120 ? "\(Int((seconds / 60).rounded())) " + tr("분", "min") : "\(Int(seconds)) " + tr("초", "s")
  }
}

/// Which line is which, with the current readings.
struct ChartLegend: View {
  let series: [TrendSeries]

  var body: some View {
    ViewThatFits(in: .horizontal) {
      row(spacing: 14, showsValues: true)
      row(spacing: 9, showsValues: true)
      row(spacing: 12, showsValues: false)
    }
    .frame(maxWidth: .infinity, alignment: .leading)
  }

  private func row(spacing: CGFloat, showsValues: Bool) -> some View {
    HStack(spacing: spacing) {
      ForEach(series) { s in
        HStack(spacing: 5) {
          Capsule().fill(s.color).frame(width: 12, height: 3)
          Text(s.label).font(Theme.text(12.5, weight: .medium)).foregroundStyle(Theme.textTertiary)
          if showsValues { Text(s.value).font(Theme.number(12.5, weight: .semibold)).foregroundStyle(Theme.textPrimary) }
        }
        .fixedSize()
      }
    }
  }
}

// MARK: - Meter

/// A labelled bar with its limits as marks.
struct Meter: View {
  let label: String
  let text: String
  var detail: String?
  /// 0...1; nil without a reading.
  let value: Double?
  let tint: Color
  var marks: LimitMarks?
  var level: AlarmLevel = .normal
  var height: CGFloat = 7

  var body: some View {
    VStack(alignment: .leading, spacing: 4) {
      HStack(alignment: .firstTextBaseline, spacing: 6) {
        if level != .normal { Image(systemName: level.symbol).font(.system(size: 11, weight: .bold)).foregroundStyle(level.color) }
        Text(label).font(Theme.text(13, weight: .medium)).foregroundStyle(Theme.textSecondary).lineLimit(1)
        Spacer(minLength: 4)
        if let detail { Text(detail).font(Theme.number(12.5, weight: .medium)).foregroundStyle(Theme.textTertiary).lineLimit(1) }
        Text(text).font(Theme.number(13.5, weight: .semibold)).foregroundStyle(Theme.textPrimary).lineLimit(1).layoutPriority(1)
      }
      bar.frame(height: height + 4)
    }
  }

  private var bar: some View {
    let color = level == .normal ? tint : level.color
    return Canvas { ctx, size in
      let rect = CGRect(x: 0, y: 2, width: size.width, height: height)
      ctx.fill(Path(roundedRect: rect, cornerRadius: height / 2), with: .color(Theme.track))
      if let value, value > 0.001 {
        let w = max(size.width * min(value, 1), height)
        ctx.fill(Path(roundedRect: CGRect(x: 0, y: 2, width: w, height: height), cornerRadius: height / 2),
                 with: .linearGradient(Gradient(colors: [color.opacity(0.65), color]), startPoint: .zero, endPoint: CGPoint(x: w, y: 0)))
      }
      if let marks {
        for (fraction, c) in [(marks.warning, Theme.warning), (marks.critical, Theme.critical)] where fraction > 0 && fraction < 1 {
          // Set off from the bar, which may have the same colour.
          let x = (size.width * fraction).rounded()
          ctx.fill(Path(CGRect(x: x - 2.5, y: 0, width: 5, height: size.height)), with: .color(Theme.card))
          ctx.fill(Path(CGRect(x: x - 1, y: 0, width: 2, height: size.height)), with: .color(c))
        }
      }
    }
  }
}

// MARK: - Figures

/// A figure with a small caption.
struct Figure: View {
  let label: String
  let value: String
  var unit = ""
  var dot: Color?
  var level: AlarmLevel = .normal
  var size: CGFloat = 20

  var body: some View {
    VStack(alignment: .leading, spacing: 2) {
      HStack(alignment: .firstTextBaseline, spacing: 3) {
        if level != .normal { Image(systemName: level.symbol).font(.system(size: size * 0.6, weight: .bold)).foregroundStyle(level.color) }
        Text(value).font(Theme.number(size)).foregroundStyle(Theme.textPrimary)
        if !unit.isEmpty { Text(unit).font(Theme.number(size * 0.62, weight: .medium)).foregroundStyle(Theme.textSecondary) }
      }
      .lineLimit(1)
      .minimumScaleFactor(0.7)
      HStack(spacing: 5) {
        if let dot { Circle().fill(dot).frame(width: 7, height: 7) }
        Text(label).font(Theme.text(12.5, weight: .medium)).foregroundStyle(Theme.textTertiary).lineLimit(1).minimumScaleFactor(0.8)
      }
    }
    .frame(maxWidth: .infinity, alignment: .leading)
  }
}

/// A faint tile grouping what belongs together on a large card.
struct Panel<Content: View>: View {
  var title: String?
  @ViewBuilder var content: Content

  var body: some View {
    VStack(alignment: .leading, spacing: 8) {
      if let title { Text(title).font(Theme.text(13, weight: .semibold)).foregroundStyle(Theme.textSecondary).lineLimit(1) }
      content
    }
    .padding(12)
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.white.opacity(0.035)))
  }
}

/// The apps using the most of something, each with a bar against the first.
struct AppBars: View {
  let apps: [AppActivity]
  let limit: Int
  let tint: Color
  let amount: (AppActivity) -> Double
  let text: (AppActivity) -> String

  var body: some View {
    let top = max(apps.first.map(amount) ?? 0, 0.000_001)
    VStack(alignment: .leading, spacing: 5) {
      if apps.isEmpty { Text(tr("측정 중…", "Measuring…")).font(Theme.text(13)).foregroundStyle(Theme.textTertiary) }
      ForEach(apps.prefix(limit)) { app in
        Meter(label: app.name, text: text(app), value: amount(app) / top, tint: tint, height: 4)
      }
    }
  }

  /// Rows of `AppBars` that fit a height.
  static func rows(in height: CGFloat) -> Int { max(Int((height + 5) / 35), 1) }
}

// MARK: - Watching

private struct RetainMetrics: ViewModifier {
  let kinds: [MetricKind]
  func body(content: Content) -> some View {
    content
      .onAppear { kinds.forEach(TelemetryHub.shared.retain) }
      .onDisappear { kinds.forEach(TelemetryHub.shared.release) }
  }
}

private struct WatchPing: ViewModifier {
  let target: PingTarget
  func body(content: Content) -> some View {
    content
      .onAppear { PingProbe.of(target)?.retain() }
      .onDisappear { PingProbe.of(target)?.release() }
      .onChange(of: target) { old, new in
        PingProbe.of(new)?.retain()
        PingProbe.of(old)?.release()
      }
  }
}

extension View {
  func retaining(_ kinds: [MetricKind]) -> some View { modifier(RetainMetrics(kinds: kinds)) }
  func watchingPing(_ target: PingTarget) -> some View { modifier(WatchPing(target: target)) }
}

// MARK: - Text

extension Format {
  static func milliseconds(_ v: Double) -> String {
    String(format: v < 1 ? "%.2f ms" : v < 10 ? "%.1f ms" : "%.0f ms", v)
  }

  static func watts(_ v: Double) -> String { String(format: abs(v) < 10 ? "%.1f W" : "%.0f W", v) }

  /// For axes, whose values are round.
  static func axisWatts(_ v: Double) -> String { String(format: "%.3g W", v) }

  static func gigahertz(_ megahertz: Double) -> String { String(format: "%.2f", megahertz / 1000) }

  /// 12 345 → "12.3k".
  static func count(_ v: Double) -> String {
    v >= 1_000_000 ? String(format: "%.1fM", v / 1_000_000) : v >= 10_000 ? String(format: "%.0fk", v / 1000) : v >= 1000 ? String(format: "%.1fk", v / 1000) : String(format: "%.0f", v)
  }

  static func linkSpeed(_ bitsPerSecond: Double) -> String {
    bitsPerSecond >= 1e9 ? String(format: bitsPerSecond.truncatingRemainder(dividingBy: 1e9) == 0 ? "%.0f Gbit/s" : "%.1f Gbit/s", bitsPerSecond / 1e9)
      : String(format: "%.0f Mbit/s", bitsPerSecond / 1e6)
  }
}
