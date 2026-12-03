import Foundation

/// An sRGB colour with alpha, independent of SwiftUI so themes can be tested.
public struct ThemeColor: Hashable, Sendable {
  public let red: Double
  public let green: Double
  public let blue: Double
  public let alpha: Double

  public init(_ red: Double, _ green: Double, _ blue: Double, _ alpha: Double = 1) {
    self.red = red
    self.green = green
    self.blue = blue
    self.alpha = alpha
  }

  /// `0xRRGGBB`.
  public init(_ hex: UInt32, _ alpha: Double = 1) {
    self.init(Double(hex >> 16 & 0xFF) / 255, Double(hex >> 8 & 0xFF) / 255, Double(hex & 0xFF) / 255, alpha)
  }

  public static let white = ThemeColor(1, 1, 1)
  public static let black = ThemeColor(0, 0, 0)

  /// Multiplies the alpha, like SwiftUI's `Color.opacity`.
  public func opacity(_ value: Double) -> ThemeColor { ThemeColor(red, green, blue, alpha * value) }

  /// The opaque colour seen when this one is drawn over an opaque `backdrop`.
  public func over(_ backdrop: ThemeColor) -> ThemeColor {
    func blend(_ a: Double, _ b: Double) -> Double { a * alpha + b * (1 - alpha) }
    return ThemeColor(blend(red, backdrop.red), blend(green, backdrop.green), blend(blue, backdrop.blue))
  }

  /// `amount` of the way from this colour to `other`.
  public func mixed(with other: ThemeColor, _ amount: Double) -> ThemeColor {
    ThemeColor(other.red, other.green, other.blue, amount).over(self)
  }

  /// WCAG relative luminance (alpha ignored).
  public var luminance: Double {
    func linear(_ c: Double) -> Double { c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4) }
    return 0.2126 * linear(red) + 0.7152 * linear(green) + 0.0722 * linear(blue)
  }

  /// WCAG contrast ratio, 1–21.
  public func contrast(with other: ThemeColor) -> Double {
    let a = luminance, b = other.luminance
    return (max(a, b) + 0.05) / (min(a, b) + 0.05)
  }
}

/// Everything about the dashboard's look that a theme decides: what is behind the widgets, the
/// cards they sit on, their text and accent colours, the figures' typeface and the terminal.
/// Sizes that affect the layout (padding, gaps) are the same in every theme.
public struct DashboardTheme: Equatable, Sendable, Identifiable {
  /// Stored in the settings and the names of the background images; don't rename. Listed in the
  /// order they are shown, family by family.
  public enum ID: String, Codable, CaseIterable, Identifiable, Sendable {
    // Essentials
    case midnight, graphite, daylight, slate, navy, onyx, espresso, burgundy, porcelain, linen
    // Nature
    case aurora, forest, ember, ocean, glacier, canyon, autumn, meadow, lagoon, lavender
    // Sky
    case dawn, azure, overcast, goldenHour, dusk, moonlight, starlight, storm, rain, snowfall
    // Space
    case nebula, galaxy, eclipse, lunar, mars, saturn, orbit, supernova, solar, deepSpace
    // Technology
    case circuit, blueprint, oscilloscope, amberTerminal, dataCenter, fiber, silicon, radar, network, binary
    // Futuristic
    case synthwave, neonCity, hologram, hyperspace, reactor, quantum, lattice, wireframe, chrome, plasma
    // Materials
    case marble, nero, walnut, birch, steel, copper, carbonFiber, velvet, concrete, malachite
    // Abstract
    case silk, prism, mosaic, papercut, bauhaus, inkWash, bloom, zen, origami, halftone
    public var id: String { rawValue }
  }

  public enum NumberStyle: Sendable { case rounded, standard }

  /// Colours for each kind of reading.
  public struct Accents: Equatable, Sendable {
    public var cpu: ThemeColor
    /// The end of the CPU ring's gradient.
    public var cpuBright: ThemeColor
    public var cpuEfficiency: ThemeColor
    public var gpu: ThemeColor
    public var memory: ThemeColor
    public var netIn: ThemeColor
    public var netOut: ThemeColor
    public var disk: ThemeColor
    public var heat: ThemeColor
    public var battery: ThemeColor
    public var warning: ThemeColor
    public var critical: ThemeColor
    /// The sleep widget's panel.
    public var sleep: ThemeColor
    public var claude: ThemeColor
    public var codex: ThemeColor
    public var grok: ThemeColor

    /// Every accent drawn as text or graphs on a card.
    public var onCard: [ThemeColor] {
      [cpu, cpuBright, cpuEfficiency, gpu, memory, netIn, netOut, disk, heat, battery, warning, critical, claude, codex, grok]
    }
  }

  public let id: ID
  /// A light theme also switches system controls, blurs and web pages to their light appearance.
  public var isLight = false

  // Behind the widgets
  public var background: ThemeColor
  /// Top to bottom over `background`; also what shows if the image can't be loaded.
  public var gradient: [ThemeColor] = []
  /// Name of a JPEG in Resources/Themes, filling the dashboard.
  public var image: String?

  // Cards
  /// The card's opaque colour, used as is for the terminal and sheets.
  public var surface: ThemeColor
  /// Below 1 lets the background show through the cards.
  public var cardOpacity = 1.0
  public var cardBorder: ThemeColor
  public var cornerRadius = 18.0

  // Text and controls
  /// White on dark themes; tiles, tracks and buttons are faint washes of it.
  public var ink: ThemeColor
  public var primaryOpacity = 0.93
  public var secondaryOpacity = 0.55
  public var tertiaryOpacity = 0.45
  /// Text on a button filled with an accent or the primary text colour.
  public var onAccent: ThemeColor
  public var numberStyle: NumberStyle = .rounded

  public var accents: Accents

  // Terminal
  public var terminalForeground: ThemeColor
  public var terminalSelection: ThemeColor
  /// Keeps the terminal's stock ANSI colours instead of deriving them from the accents.
  public var usesStockANSIColors = false

  public var textPrimary: ThemeColor { ink.opacity(primaryOpacity) }
  public var textSecondary: ThemeColor { ink.opacity(secondaryOpacity) }
  public var textTertiary: ThemeColor { ink.opacity(tertiaryOpacity) }

  /// The 16 ANSI colours: greys between the card and the text, hues from the accents, and bright
  /// hues nudged towards the text so they stand out on light and dark alike. Nil keeps the stock ones.
  public var ansiColors: [ThemeColor]? {
    guard !usesStockANSIColors else { return nil }
    func grey(_ amount: Double) -> ThemeColor { surface.mixed(with: ink, amount) }
    let hues = [accents.critical, accents.battery, accents.warning, accents.netIn, accents.gpu, accents.cpuEfficiency]
    let bright = hues.map { $0.mixed(with: ink, 0.3) }
    return isLight
      ? [grey(0.95)] + hues + [grey(0.6)] + [grey(0.7)] + bright + [grey(0.85)]
      : [grey(0.14)] + hues + [grey(0.8)] + [grey(0.45)] + bright + [grey(1)]
  }
}

// MARK: - Themes with every colour picked by hand
// The rest are in ThemeCatalog.swift.

extension DashboardTheme {
  /// The default, and the look from before themes.
  static let midnight = DashboardTheme(
    id: .midnight,
    background: ThemeColor(0.035, 0.039, 0.051),
    surface: ThemeColor(0.075, 0.083, 0.102),
    cardBorder: .white.opacity(0.06),
    ink: .white,
    onAccent: ThemeColor(0.035, 0.039, 0.051),
    accents: Accents(
      cpu: ThemeColor(0.20, 0.82, 0.75), cpuBright: ThemeColor(0.55, 0.95, 0.85), cpuEfficiency: ThemeColor(0.36, 0.70, 0.95),
      gpu: ThemeColor(0.65, 0.55, 0.98), memory: ThemeColor(0.96, 0.72, 0.29),
      netIn: ThemeColor(0.38, 0.65, 0.98), netOut: ThemeColor(0.98, 0.45, 0.55), disk: ThemeColor(0.55, 0.85, 0.45),
      heat: ThemeColor(0.99, 0.50, 0.30), battery: ThemeColor(0.40, 0.87, 0.50),
      warning: ThemeColor(0.99, 0.75, 0.25), critical: ThemeColor(0.98, 0.35, 0.35), sleep: ThemeColor(0.36, 0.40, 0.90),
      claude: ThemeColor(0.87, 0.50, 0.36), codex: ThemeColor(0.55, 0.74, 0.99), grok: ThemeColor(0.80, 0.83, 0.90)),
    terminalForeground: ThemeColor(0.9, 0.9, 0.9),
    terminalSelection: ThemeColor(0, 166.0 / 255, 178.0 / 255),
    usesStockANSIColors: true)

  /// Muted colours over grey contour lines.
  static let graphite = DashboardTheme(
    id: .graphite,
    background: ThemeColor(0x0E0F11),
    gradient: [ThemeColor(0x1A1C1F), ThemeColor(0x0C0D0F)],
    image: "graphite",
    surface: ThemeColor(0x1B1D20),
    cardOpacity: 0.8,
    cardBorder: .white.opacity(0.08),
    cornerRadius: 14,
    ink: ThemeColor(0xF2F3F5),
    secondaryOpacity: 0.6,
    tertiaryOpacity: 0.5,
    onAccent: ThemeColor(0x0E0F11),
    numberStyle: .standard,
    accents: Accents(
      cpu: ThemeColor(0x8FB8DE), cpuBright: ThemeColor(0xCFE2F4), cpuEfficiency: ThemeColor(0xB4C2D0),
      gpu: ThemeColor(0xB3AFD6), memory: ThemeColor(0xD8B778),
      netIn: ThemeColor(0x86AEE0), netOut: ThemeColor(0xD99A8B), disk: ThemeColor(0xA7C4A0),
      heat: ThemeColor(0xE08A5B), battery: ThemeColor(0xA3C9A8),
      warning: ThemeColor(0xE3B65C), critical: ThemeColor(0xE5645E), sleep: ThemeColor(0x56627A),
      claude: ThemeColor(0xD08A70), codex: ThemeColor(0x9DB9DD), grok: ThemeColor(0xC5CAD3)),
    terminalForeground: ThemeColor(0xDADCE0),
    terminalSelection: ThemeColor(0x4A5563))

  /// Northern lights over a mountain ridge.
  static let aurora = DashboardTheme(
    id: .aurora,
    background: ThemeColor(0x050B14),
    gradient: [ThemeColor(0x06101F), ThemeColor(0x0B3A3C), ThemeColor(0x050B14)],
    image: "aurora",
    surface: ThemeColor(0x0B1824),
    cardOpacity: 0.68,
    cardBorder: ThemeColor(0x7FF0D0, 0.13),
    ink: ThemeColor(0xEAFBF6),
    secondaryOpacity: 0.64,
    tertiaryOpacity: 0.54,
    onAccent: ThemeColor(0x050B14),
    accents: Accents(
      cpu: ThemeColor(0x4BE3B5), cpuBright: ThemeColor(0xA5F8DC), cpuEfficiency: ThemeColor(0x59C3F2),
      gpu: ThemeColor(0xB794FF), memory: ThemeColor(0xF2C66D),
      netIn: ThemeColor(0x5CB8FF), netOut: ThemeColor(0xF58BC0), disk: ThemeColor(0x8CE36B),
      heat: ThemeColor(0xFF9A62), battery: ThemeColor(0x62E88F),
      warning: ThemeColor(0xFFC857), critical: ThemeColor(0xFF6B6B), sleep: ThemeColor(0x2F6F9E),
      claude: ThemeColor(0xF0946F), codex: ThemeColor(0x8CC4FF), grok: ThemeColor(0xCFE0E4)),
    terminalForeground: ThemeColor(0xDCF0EB),
    terminalSelection: ThemeColor(0x1F5A63))

  /// Violet gas clouds and stars.
  static let nebula = DashboardTheme(
    id: .nebula,
    background: ThemeColor(0x0A0714),
    gradient: [ThemeColor(0x0A0714), ThemeColor(0x2B1650), ThemeColor(0x0C0A22)],
    image: "nebula",
    surface: ThemeColor(0x17102A),
    cardOpacity: 0.68,
    cardBorder: ThemeColor(0xC9A7FF, 0.15),
    cornerRadius: 22,
    ink: ThemeColor(0xF4EFFF),
    secondaryOpacity: 0.64,
    tertiaryOpacity: 0.54,
    onAccent: ThemeColor(0x0A0714),
    accents: Accents(
      cpu: ThemeColor(0x7FD7FF), cpuBright: ThemeColor(0xC4EEFF), cpuEfficiency: ThemeColor(0x98A9FF),
      gpu: ThemeColor(0xC793FF), memory: ThemeColor(0xFFB870),
      netIn: ThemeColor(0x79B6FF), netOut: ThemeColor(0xFF86B8), disk: ThemeColor(0x7FE0C0),
      heat: ThemeColor(0xFF8F6B), battery: ThemeColor(0x7CE5A0),
      warning: ThemeColor(0xFFCB66), critical: ThemeColor(0xFF6680), sleep: ThemeColor(0x6C4DE0),
      claude: ThemeColor(0xF2997A), codex: ThemeColor(0x9CC2FF), grok: ThemeColor(0xD6D2E6)),
    terminalForeground: ThemeColor(0xE6DFF5),
    terminalSelection: ThemeColor(0x4A3480))

  /// A striped sun setting over a neon grid.
  static let synthwave = DashboardTheme(
    id: .synthwave,
    background: ThemeColor(0x12061F),
    gradient: [ThemeColor(0x12061F), ThemeColor(0x5A1463), ThemeColor(0x16062A)],
    image: "synthwave",
    surface: ThemeColor(0x1D0B33),
    cardOpacity: 0.76,
    cardBorder: ThemeColor(0xFF4FD8, 0.32),
    cornerRadius: 12,
    ink: ThemeColor(0xFFF0FB),
    secondaryOpacity: 0.66,
    tertiaryOpacity: 0.56,
    onAccent: ThemeColor(0x12061F),
    accents: Accents(
      cpu: ThemeColor(0x2DE2E6), cpuBright: ThemeColor(0xFF7BE5), cpuEfficiency: ThemeColor(0x95A0FF),
      gpu: ThemeColor(0xFF6BE0), memory: ThemeColor(0xFFD319),
      netIn: ThemeColor(0x5CBEFF), netOut: ThemeColor(0xFF6BB0), disk: ThemeColor(0x7CFF9B),
      heat: ThemeColor(0xFF8A3D), battery: ThemeColor(0x5CF2A0),
      warning: ThemeColor(0xFFC53D), critical: ThemeColor(0xFF5A70), sleep: ThemeColor(0x7A2BD6),
      claude: ThemeColor(0xFF9A6B), codex: ThemeColor(0x8FC8FF), grok: ThemeColor(0xE5D3F0)),
    terminalForeground: ThemeColor(0xF6E4F3),
    terminalSelection: ThemeColor(0x6B2280))

  /// Pine ridges fading into mist.
  static let forest = DashboardTheme(
    id: .forest,
    background: ThemeColor(0x07100C),
    gradient: [ThemeColor(0x1E3A30), ThemeColor(0x0F2219), ThemeColor(0x07100C)],
    image: "forest",
    surface: ThemeColor(0x10201A),
    cardOpacity: 0.72,
    cardBorder: ThemeColor(0xBFE8C8, 0.11),
    ink: ThemeColor(0xEEF6EC),
    secondaryOpacity: 0.64,
    tertiaryOpacity: 0.54,
    onAccent: ThemeColor(0x07100C),
    accents: Accents(
      cpu: ThemeColor(0x7BCF8E), cpuBright: ThemeColor(0xC9F2C6), cpuEfficiency: ThemeColor(0x6FC3BF),
      gpu: ThemeColor(0xC0B0E8), memory: ThemeColor(0xE0B45C),
      netIn: ThemeColor(0x7DB9E0), netOut: ThemeColor(0xE59A8C), disk: ThemeColor(0xA8CF62),
      heat: ThemeColor(0xEC8B54), battery: ThemeColor(0x8ADB84),
      warning: ThemeColor(0xF0C05A), critical: ThemeColor(0xF0736A), sleep: ThemeColor(0x3B6B64),
      claude: ThemeColor(0xE09272), codex: ThemeColor(0x9CC6E6), grok: ThemeColor(0xCBD8CE)),
    terminalForeground: ThemeColor(0xDCE8DA),
    terminalSelection: ThemeColor(0x2E5A45))

  /// Dunes at dusk.
  static let ember = DashboardTheme(
    id: .ember,
    background: ThemeColor(0x140A08),
    gradient: [ThemeColor(0x3A1420), ThemeColor(0x7A2E1C), ThemeColor(0x140A08)],
    image: "ember",
    surface: ThemeColor(0x25130F),
    cardOpacity: 0.76,
    cardBorder: ThemeColor(0xFFB48A, 0.14),
    ink: ThemeColor(0xFFF3EA),
    secondaryOpacity: 0.66,
    tertiaryOpacity: 0.56,
    onAccent: ThemeColor(0x140A08),
    accents: Accents(
      cpu: ThemeColor(0xFFA257), cpuBright: ThemeColor(0xFFD9A8), cpuEfficiency: ThemeColor(0xE8C66E),
      gpu: ThemeColor(0xEC97C1), memory: ThemeColor(0xFFCB5C),
      netIn: ThemeColor(0x8FC1E8), netOut: ThemeColor(0xFF8674), disk: ThemeColor(0xC3CE6A),
      heat: ThemeColor(0xFF7F4C), battery: ThemeColor(0xB5D56A),
      warning: ThemeColor(0xFFC24D), critical: ThemeColor(0xFF6357), sleep: ThemeColor(0x8A3F5C),
      claude: ThemeColor(0xF59B78), codex: ThemeColor(0xA8C8EC), grok: ThemeColor(0xE0D2C8)),
    terminalForeground: ThemeColor(0xF3E2D6),
    terminalSelection: ThemeColor(0x73382A))

  /// The light theme: white cards over pale hills.
  static let daylight = DashboardTheme(
    id: .daylight,
    isLight: true,
    background: ThemeColor(0xE4EBF3),
    gradient: [ThemeColor(0xCFE0F2), ThemeColor(0xF3EDE6)],
    image: "daylight",
    surface: ThemeColor(0xFBFCFE),
    cardOpacity: 0.84,
    cardBorder: ThemeColor(0x101826, 0.09),
    ink: ThemeColor(0x101826),
    primaryOpacity: 0.94,
    secondaryOpacity: 0.72,
    tertiaryOpacity: 0.62,
    onAccent: .white,
    accents: Accents(
      cpu: ThemeColor(0x0B8478), cpuBright: ThemeColor(0x1B9C8F), cpuEfficiency: ThemeColor(0x1F74C0),
      gpu: ThemeColor(0x6D4BD8), memory: ThemeColor(0xA86400),
      netIn: ThemeColor(0x1D6FE0), netOut: ThemeColor(0xCC3358), disk: ThemeColor(0x3A8228),
      heat: ThemeColor(0xC94F18), battery: ThemeColor(0x1F8544),
      warning: ThemeColor(0xA56A00), critical: ThemeColor(0xCF2E2E), sleep: ThemeColor(0x4B55D6),
      claude: ThemeColor(0xB4552F), codex: ThemeColor(0x2D6FC4), grok: ThemeColor(0x4A5568)),
    terminalForeground: ThemeColor(0x1B2433),
    terminalSelection: ThemeColor(0xB9D4F5))
}
