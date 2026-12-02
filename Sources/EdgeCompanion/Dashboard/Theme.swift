import EdgeCore
import SwiftUI

/// Visual tokens for the Edge dashboard, from the theme picked in Settings → Color. Reading one in
/// a view's body is enough for the view to follow theme changes (see `ThemeStore`). The panel is
/// 1x, so strokes and type are sized in whole points.
enum Theme {
  private static var palette: ThemePalette { ThemeStore.shared.palette }

  /// The colour behind the widgets; `ThemeBackground` draws the theme's full background.
  static var background: Color { palette.background }
  /// Card fill, see-through in themes with a background image.
  static var card: Color { palette.card }
  /// The card's colour made opaque, for anything drawn over other content.
  static var surface: Color { palette.surface }
  static var cardBorder: Color { palette.cardBorder }
  /// White on dark themes, near black on light ones. Use `ink.opacity(…)`, not white, for tiles,
  /// buttons and placeholders.
  static var ink: Color { palette.ink }
  /// The opposite of `ink`, for dimming what is behind text.
  static var scrim: Color { isLight ? .white : .black }
  static var track: Color { palette.track }
  static var textPrimary: Color { palette.textPrimary }
  static var textSecondary: Color { palette.textSecondary }
  static var textTertiary: Color { palette.textTertiary }
  /// Text on a button filled with an accent or `textPrimary`.
  static var onAccent: Color { palette.onAccent }

  static var cpu: Color { palette.cpu }
  static var cpuBright: Color { palette.cpuBright }
  static var cpuEfficiency: Color { palette.cpuEfficiency }
  static var gpu: Color { palette.gpu }
  static var memory: Color { palette.memory }
  static var netIn: Color { palette.netIn }
  static var netOut: Color { palette.netOut }
  static var disk: Color { palette.disk }
  static var heat: Color { palette.heat }
  static var battery: Color { palette.battery }
  static var warning: Color { palette.warning }
  static var critical: Color { palette.critical }
  static var sleep: Color { palette.sleep }
  static var claude: Color { palette.claude }
  static var codex: Color { palette.codex }
  static var grok: Color { palette.grok }

  static var isLight: Bool { palette.theme.isLight }
  static var colorScheme: ColorScheme { isLight ? .light : .dark }
  static var cornerRadius: CGFloat { palette.theme.cornerRadius }

  // The layout doesn't change with the theme.
  static let gap: CGFloat = 12
  static let padding: CGFloat = 14

  /// Figures with fixed-width digits so changing values don't shift the layout.
  static func number(_ size: CGFloat, weight: Font.Weight = .semibold) -> Font {
    .system(size: size, weight: weight, design: palette.theme.numberStyle == .rounded ? .rounded : .default).monospacedDigit()
  }

  /// Labels and other text, in the bundled Pretendard (Resources/Fonts) for Latin and Hangul alike.
  static func text(_ size: CGFloat, weight: Font.Weight = .regular) -> Font {
    let face = switch weight {
    case .bold, .heavy, .black: "Bold"
    case .semibold: "SemiBold"
    case .medium: "Medium"
    default: "Regular"
    }
    return .custom("Pretendard-\(face)", fixedSize: size)
  }
}

/// Card chrome shared by every widget. No title: each widget's content says what it is.
struct WidgetCard<Content: View, Backdrop: View>: View {
  private let content: Content
  private let backdrop: Backdrop

  init(@ViewBuilder content: () -> Content) where Backdrop == EmptyView {
    self.content = content()
    self.backdrop = EmptyView()
  }

  /// `backdrop` fills the card behind the content, clipped to its rounded shape.
  init(@ViewBuilder backdrop: () -> Backdrop, @ViewBuilder content: () -> Content) {
    self.content = content()
    self.backdrop = backdrop()
  }

  var body: some View {
    content
      .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
      .padding(18)
      .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
      .background(
        ZStack {
          Theme.card
          backdrop
        }
        .clipShape(RoundedRectangle(cornerRadius: Theme.cornerRadius, style: .continuous))
      )
      .overlay(
        RoundedRectangle(cornerRadius: Theme.cornerRadius, style: .continuous)
          .strokeBorder(Theme.cardBorder, lineWidth: 1)
      )
  }
}

/// Horizontal usage bar.
struct UsageBar: View {
  var value: Double
  var tint: Color
  var height: CGFloat = 8

  var body: some View {
    GeometryReader { geo in
      ZStack(alignment: .leading) {
        Capsule().fill(Theme.track)
        Capsule().fill(tint)
          .frame(width: max(height, geo.size.width * min(max(value, 0), 1)))
          .opacity(value > 0.001 ? 1 : 0)
      }
    }
    .frame(height: height)
    // Only new readings jump; a page sliding past still carries the bar along.
    .animation(nil, value: value)
  }
}

/// Circular gauge drawn with a single trimmed stroke.
struct RingGauge: View {
  var value: Double
  var tint: Color
  var lineWidth: CGFloat = 12
  /// Colours laid around the full circle from the top; the filled arc shows as much as it reaches.
  var gradient: [Color]? = nil

  var body: some View {
    ZStack {
      Circle().stroke(Theme.track, lineWidth: lineWidth)
      Circle()
        .trim(from: 0, to: min(max(value, 0), 1))
        .stroke(style, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
        .rotationEffect(.degrees(-90))
    }
    .padding(lineWidth / 2)
    .animation(nil, value: value)
  }

  private var style: AnyShapeStyle {
    guard let gradient else { return AnyShapeStyle(tint) }
    // The circle is rotated -90°, so the gradient's 0° is already at the top. Starting it a little
    // before 0° keeps the rounded start cap on the first colour instead of wrapping to the last.
    return AnyShapeStyle(AngularGradient(colors: gradient, center: .center, startAngle: .degrees(-14), endAngle: .degrees(346)))
  }
}

/// Filled sparkline drawn in a Canvas (cheap to redraw once a second).
struct Sparkline: View {
  var values: [Double]
  var tint: Color
  /// Fixed upper bound; nil scales to the data.
  var maxValue: Double?
  /// Dashed reference lines as fractions of the height (1 = top), so a quiet graph still reads as a chart.
  var guides: [Double] = []
  /// Small label at the top-right, naming what the top line stands for.
  var topLabel: String?

  var body: some View {
    // Read here rather than in the canvas, so a theme change redraws it.
    let ink = Theme.ink
    let labelFont = Theme.number(10.5, weight: .medium)
    Canvas { ctx, size in
      for g in guides {
        let y = size.height - CGFloat(g) * (size.height - 2) - 1
        var line = Path()
        line.move(to: CGPoint(x: 0, y: y))
        line.addLine(to: CGPoint(x: size.width, y: y))
        ctx.stroke(line, with: .color(ink.opacity(0.08)), style: StrokeStyle(lineWidth: 1, dash: [3, 4]))
      }
      if let topLabel {
        ctx.draw(Text(topLabel).font(labelFont).foregroundColor(ink.opacity(0.35)),
                 at: CGPoint(x: size.width - 2, y: 2), anchor: .topTrailing)
      }
      guard values.count > 1 else { return }
      let top = max(maxValue ?? (values.max() ?? 1), 0.0001)
      let step = size.width / CGFloat(values.count - 1)
      var line = Path()
      for (i, v) in values.enumerated() {
        let p = CGPoint(x: CGFloat(i) * step, y: size.height - CGFloat(min(v / top, 1)) * (size.height - 2) - 1)
        if i == 0 { line.move(to: p) } else { line.addLine(to: p) }
      }
      var fill = line
      fill.addLine(to: CGPoint(x: size.width, y: size.height))
      fill.addLine(to: CGPoint(x: 0, y: size.height))
      fill.closeSubpath()
      ctx.fill(fill, with: .linearGradient(Gradient(colors: [tint.opacity(0.35), tint.opacity(0.02)]), startPoint: .zero, endPoint: CGPoint(x: 0, y: size.height)))
      ctx.stroke(line, with: .color(tint), lineWidth: 1.5)
    }
  }
}

enum Format {
  static func bytes(_ v: Double, perSecond: Bool = false) -> String {
    let units = ["B", "KB", "MB", "GB", "TB"]
    var value = max(v, 0)
    var i = 0
    while value >= 1000, i < units.count - 1 {
      value /= 1000
      i += 1
    }
    let s = value >= 100 || i == 0 ? String(format: "%.0f", value) : String(format: "%.1f", value)
    return "\(s) \(units[i])\(perSecond ? "/s" : "")"
  }

  static func percent(_ v: Double) -> String { "\(Int((v * 100).rounded()))%" }

  static func duration(_ seconds: TimeInterval) -> String {
    let s = Int(seconds)
    let d = s / 86400
    let h = (s % 86400) / 3600
    let m = (s % 3600) / 60
    if d > 0 { return "\(d)d \(h)h" }
    if h > 0 { return "\(h)h \(m)m" }
    return "\(m)m"
  }
}
