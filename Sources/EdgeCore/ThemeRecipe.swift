import Foundation

// MARK: - OKLCH

/// A colour as perceived lightness (0...1), chroma (0 is grey) and hue in degrees. Equal steps look
/// equal, so accents of different hues can share one lightness.
struct OKLCH {
  var lightness: Double
  var chroma: Double
  var hue: Double

  init(_ lightness: Double, _ chroma: Double, _ hue: Double) {
    self.lightness = lightness
    self.chroma = chroma
    self.hue = hue
  }

  /// Alpha is ignored.
  init(_ c: ThemeColor) {
    func linear(_ v: Double) -> Double { v <= 0.04045 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4) }
    let r = linear(c.red), g = linear(c.green), b = linear(c.blue)
    let l = cbrt(0.4122214708 * r + 0.5363325363 * g + 0.0514459929 * b)
    let m = cbrt(0.2119034982 * r + 0.6806995451 * g + 0.1073969566 * b)
    let s = cbrt(0.0883024619 * r + 0.2817188376 * g + 0.6299787005 * b)
    let a = 1.9779984951 * l - 2.4285922050 * m + 0.4505937099 * s
    let bb = 0.0259040371 * l + 0.7827717662 * m - 0.8086757660 * s
    self.init(0.2104542553 * l + 0.7936177850 * m - 0.0040720468 * s, hypot(a, bb), atan2(bb, a) * 180 / .pi)
  }

  /// The sRGB colour, with the chroma reduced until it fits.
  var color: ThemeColor {
    var c = self
    while c.chroma > 0.001, !c.linearRGB.allSatisfy({ (-0.0005 ... 1.0005).contains($0) }) { c.chroma *= 0.97 }
    let rgb = c.linearRGB.map { v -> Double in
      let v = min(max(v, 0), 1)
      return v <= 0.0031308 ? v * 12.92 : 1.055 * pow(v, 1 / 2.4) - 0.055
    }
    return ThemeColor(rgb[0], rgb[1], rgb[2])
  }

  private var linearRGB: [Double] {
    let a = chroma * cos(hue * .pi / 180), b = chroma * sin(hue * .pi / 180)
    let l = pow(lightness + 0.3963377774 * a + 0.2158037573 * b, 3)
    let m = pow(lightness - 0.1055613458 * a - 0.0638541728 * b, 3)
    let s = pow(lightness - 0.0894841775 * a - 1.2914855480 * b, 3)
    return [
      4.0767416621 * l - 3.3077115913 * m + 0.2309699292 * s,
      -1.2684380046 * l + 2.6097574011 * m - 0.3413193965 * s,
      -0.0041960863 * l - 0.7034186147 * m + 1.7076147010 * s,
    ]
  }

  /// Degrees to turn this hue by to reach `other` the short way round.
  func turn(to other: Double) -> Double {
    let d = (other - hue).truncatingRemainder(dividingBy: 360)
    return d > 180 ? d - 360 : d < -180 ? d + 360 : d
  }
}

// MARK: - Recipe

extension DashboardTheme {
  /// Builds a theme from its handful of characteristic colours. `primary` is the CPU's colour and
  /// tints the border, the selection and the sleep panel; `secondary` is the GPU's. The other
  /// readings keep their usual hues (amber memory, red critical…), turned slightly towards
  /// `primary` so they belong together, and every accent is made to stand out on the cards.
  static func recipe(
    _ id: ID, light: Bool = false, background: UInt32, gradient: [UInt32], image: Bool = true,
    surface: UInt32, opacity: Double = 0.78, ink: UInt32, primary: UInt32, secondary: UInt32,
    vivid: Double = 1, radius: Double = 18, numbers: NumberStyle = .rounded
  ) -> DashboardTheme {
    let surface = ThemeColor(surface), ink = ThemeColor(ink), background = ThemeColor(background)
    let gradient = gradient.map { ThemeColor($0) }
    let cardOpacity = image ? opacity : 1
    let cards = [surface] + ([background] + gradient).map { surface.opacity(cardOpacity).over($0) }

    let key = OKLCH(ThemeColor(primary))
    func readable(_ color: OKLCH) -> ThemeColor {
      var c = color
      while c.lightness > 0.2, c.lightness < 0.97, cards.contains(where: { c.color.contrast(with: $0) < 3.4 }) {
        c.lightness += light ? -0.01 : 0.01
      }
      return c.color
    }
    /// A reading with a fixed meaning: its usual hue, up to 10° nearer the key colour's.
    func reading(_ hue: Double, _ dark: Double, _ lightTheme: Double, chroma: Double = 0.135) -> ThemeColor {
      var c = OKLCH(light ? lightTheme : dark, chroma * vivid, hue)
      if key.chroma > 0.03 { c.hue += min(max(c.turn(to: key.hue) * 0.12, -10), 10) }
      return readable(c)
    }
    var bright = key
    bright.lightness += light ? 0.07 : (0.96 - key.lightness) * 0.6
    bright.chroma *= 0.75
    var efficiency = key
    efficiency.hue += 38
    efficiency.chroma = max(key.chroma * 0.8, 0.04)
    // White text sits on the sleep panel in every theme.
    var sleep = OKLCH(0.48, min(key.chroma, 0.14), key.hue)
    while sleep.color.contrast(with: .white) < 5 { sleep.lightness -= 0.01 }

    return DashboardTheme(
      id: id,
      isLight: light,
      background: background,
      gradient: gradient,
      image: image ? id.rawValue : nil,
      surface: surface,
      cardOpacity: cardOpacity,
      cardBorder: light ? ink.opacity(0.10) : ThemeColor(primary).mixed(with: ink, 0.35).opacity(0.14),
      cornerRadius: radius,
      ink: ink,
      primaryOpacity: light ? 0.95 : 0.94,
      secondaryOpacity: light ? 0.76 : 0.68,
      tertiaryOpacity: light ? 0.66 : 0.58,
      onAccent: light ? .white : background,
      numberStyle: numbers,
      accents: Accents(
        cpu: readable(key), cpuBright: readable(bright), cpuEfficiency: readable(efficiency),
        gpu: readable(OKLCH(ThemeColor(secondary))),
        memory: reading(80, 0.83, 0.55),
        netIn: reading(250, 0.77, 0.54), netOut: reading(5, 0.76, 0.55), disk: reading(132, 0.82, 0.54),
        heat: reading(48, 0.76, 0.56, chroma: 0.15), battery: reading(150, 0.83, 0.54),
        warning: reading(84, 0.85, 0.56, chroma: 0.15), critical: reading(25, 0.71, 0.54, chroma: 0.18),
        sleep: sleep.color,
        claude: reading(42, 0.75, 0.54, chroma: 0.11), codex: reading(255, 0.81, 0.55, chroma: 0.09),
        grok: readable(OKLCH(light ? 0.45 : 0.86, 0.015, key.hue))),
      terminalForeground: surface.mixed(with: ink, light ? 0.96 : 0.9),
      terminalSelection: surface.mixed(with: ThemeColor(primary), light ? 0.28 : 0.34))
  }
}
