import Foundation
import Metal

/// What the weather widget draws behind its content: the sky over a place at some moment. The
/// function `weather` in Resources/Themes/Weather.metal draws it.
public struct WeatherScene: Equatable, Sendable {
  /// The sun's height above the horizon, in degrees.
  public var elevation: Double
  /// Where the sun or, at night, the moon is on its way across: 0 rising, 1 setting.
  public var progress: Double
  /// The part of the lunar month gone by; 0.5 is a full moon.
  public var moon: Double
  /// How fast clouds drift and how far rain is blown aside, 0 to 1.
  public var wind: Double

  // Amounts, 0 to 1.
  /// How much of the sky is covered.
  public var clouds = 0.0
  /// How dark the clouds are.
  public var gloom = 0.0
  public var fog = 0.0
  public var rain = 0.0
  public var snow = 0.0
  public var hasLightning = false

  /// `wind` is in km/h. An unknown condition gets a clear sky.
  public init(_ condition: WeatherCondition?, wind: Double?, latitude: Double, longitude: Double, at date: Date) {
    let sun = SunPosition(at: date, latitude: latitude, longitude: longitude)
    elevation = sun.elevation
    let angle = sun.isUp ? sun.hourAngle : sun.hourAngle + (sun.hourAngle < 0 ? 180 : -180)
    progress = min(max(0.5 + angle / 180, 0), 1)
    moon = Self.lunarMonth(at: date)
    self.wind = min(max((wind ?? 0) / 60, 0), 1)
    switch condition {
    case .clear, nil: break
    case .partlyCloudy: clouds = 0.45
    case .cloudy: (clouds, gloom) = (1, 0.25)
    case .fog: (clouds, gloom, fog) = (0.8, 0.15, 1)
    case .drizzle: (clouds, gloom, rain) = (0.9, 0.35, 0.3)
    case .rain: (clouds, gloom, rain) = (1, 0.5, 0.6)
    case .heavyRain: (clouds, gloom, rain) = (1, 0.75, 1)
    case .sleet: (clouds, gloom, rain, snow) = (1, 0.45, 0.4, 0.45)
    case .snow: (clouds, gloom, snow) = (0.95, 0.35, 1)
    case .thunderstorm: (clouds, gloom, rain, hasLightning) = (1, 0.9, 0.8, true)
    }
  }

  /// The part of the lunar month gone by since new moon, from its mean length, so up to about half a
  /// day off.
  static func lunarMonth(at date: Date) -> Double {
    let month = 29.530588853
    let newMoon = 947182440.0   // 2000-01-06 18:14 UTC
    let age = ((date.timeIntervalSince1970 - newMoon) / 86400 / month)
    return age - age.rounded(.down)
  }

  /// Top to bottom, in place of the drawing until it is ready or if it can't be made.
  public var plainSky: [ThemeColor] {
    if clouds > 0.6 { return elevation > -4 ? [ThemeColor(0x2E3A48), ThemeColor(0x4A5866)] : [ThemeColor(0x0D1322), ThemeColor(0x1C2437)] }
    return elevation > -4 ? [ThemeColor(0x103F78), ThemeColor(0x3774AC)] : [ThemeColor(0x040713), ThemeColor(0x151F3C)]
  }

  /// As few as look right: rain is fast, snow slower, and clouds and haze barely move.
  public var framesPerSecond: Int { rain > 0 ? 30 : snow > 0 ? 20 : 10 }
}

/// How a weather widget is laid out, and so where its sky has room for a bright sun or moon.
public enum WeatherLayout: Sendable {
  case compact
  /// One row high, two or more columns wide.
  case wide
  /// Two rows high.
  case tall

  /// `content` is the card without its padding.
  public init(content: CGSize) {
    self = content.height >= 480 ? .tall : content.width >= 560 ? .wide : .compact
  }

  /// Where the middle of the sun or moon can be, with nothing written within `clearance` of it.
  public static func opening(card: CGSize) -> CGRect {
    switch WeatherLayout(content: CGSize(width: card.width - 36, height: card.height - 36)) {
    case .wide: return CGRect(x: 110, y: card.height * 0.61, width: 70, height: 6)
    case .tall where card.width >= 596: return CGRect(x: 270, y: 80, width: card.width - 460, height: 30)
    case .compact, .tall: return CGRect(x: card.width - 52, y: 84, width: 10, height: 8)
    }
  }

  public static let clearance = 30.0
}

/// Colours for what stands on the sky, the same in every theme.
public enum WeatherInk {
  public static let primary = ThemeColor.white.opacity(0.98)
  public static let secondary = ThemeColor.white.opacity(0.86)
  public static let tertiary = ThemeColor.white.opacity(0.72)
  public static let track = ThemeColor.white.opacity(0.22)
  /// Chances of rain and lows.
  public static let rain = ThemeColor(0xB4E0FF)
  /// Highs.
  public static let warm = ThemeColor(0xFFC48A)
}

/// The sun's yearly motion (NOAA's equations).
struct SolarMotion {
  /// Radians north of the equator.
  let declination: Double
  /// Minutes a sundial is ahead of mean solar time.
  let equation: Double

  init(at date: Date) {
    let century = (date.timeIntervalSince1970 / 86400 + 2440587.5 - 2451545) / 36525
    func rad(_ d: Double) -> Double { d * .pi / 180 }
    let meanLongitude = rad((280.46646 + century * (36000.76983 + century * 0.0003032)).truncatingRemainder(dividingBy: 360))
    let anomaly = rad(357.52911 + century * (35999.05029 - 0.0001537 * century))
    let eccentricity = 0.016708634 - century * (0.000042037 + 0.0000001267 * century)
    let center = sin(anomaly) * (1.914602 - century * (0.004817 + 0.000014 * century))
      + sin(2 * anomaly) * (0.019993 - 0.000101 * century) + sin(3 * anomaly) * 0.000289
    let node = rad(125.04 - 1934.136 * century)
    let apparent = meanLongitude + rad(center - 0.00569 - 0.00478 * sin(node))
    let tilt = rad(23.4392911 - 0.0130042 * century + 0.00256 * cos(node))
    declination = asin(sin(tilt) * sin(apparent))
    let y = pow(tan(tilt / 2), 2)
    equation = 4 * 180 / .pi * (y * sin(2 * meanLongitude) - 2 * eccentricity * sin(anomaly)
      + 4 * eccentricity * y * sin(anomaly) * cos(2 * meanLongitude)
      - 0.5 * y * y * sin(4 * meanLongitude) - 1.25 * eccentricity * eccentricity * sin(2 * anomaly))
  }
}

/// Where the sun stands over a place, to a fraction of a degree.
struct SunPosition {
  let elevation: Double
  /// Degrees past the place's solar noon, −180 to 180.
  let hourAngle: Double
  /// Degrees from its highest point to the horizon; 0 where it doesn't rise, 180 where it doesn't set.
  let halfDay: Double
  var isUp: Bool { elevation > -0.833 }

  init(at date: Date, latitude: Double, longitude: Double) {
    let sun = SolarMotion(at: date)
    let minutes = (date.timeIntervalSince1970 / 60).truncatingRemainder(dividingBy: 1440)
    let turned = (minutes + sun.equation + 4 * longitude) / 4
    hourAngle = turned - 180 - ((turned / 360).rounded(.down) * 360)
    let latitude = latitude * .pi / 180
    let sine = sin(latitude) * sin(sun.declination) + cos(latitude) * cos(sun.declination) * cos(hourAngle * .pi / 180)
    elevation = asin(min(max(sine, -1), 1)) * 180 / .pi
    let horizon = (sin(-0.833 * .pi / 180) - sin(latitude) * sin(sun.declination)) / (cos(latitude) * cos(sun.declination))
    halfDay = acos(min(max(horizon, -1), 1)) * 180 / .pi
  }
}

extension LiveRenderer {
  /// Matches `Weather` in Weather.metal.
  struct WeatherUniforms {
    var size: SIMD2<Float>
    var body: SIMD2<Float>
    var time: Float
    var opacity: Float
    var elevation: Float
    var progress: Float
    var moon: Float
    var wind: Float
    var clouds: Float
    var gloom: Float
    var fog: Float
    var rain: Float
    var snow: Float
    var lightning: Float

    init(_ scene: WeatherScene, size: SIMD2<Float>, body: SIMD2<Float>, moment: (time: Double, opacity: Double)) {
      self.size = size
      self.body = body
      time = Float(moment.time)
      opacity = Float(moment.opacity)
      elevation = Float(scene.elevation)
      progress = Float(scene.progress)
      moon = Float(scene.moon)
      wind = Float(scene.wind)
      clouds = Float(scene.clouds)
      gloom = Float(scene.gloom)
      fog = Float(scene.fog)
      rain = Float(scene.rain)
      snow = Float(scene.snow)
      lightning = scene.hasLightning ? 1 : 0
    }
  }

  /// The files of shaders in `folder`, as one.
  public static func source(in folder: URL) throws -> String {
    try ["Live", "Weather", "Sky"].map { try String(contentsOf: folder.appendingPathComponent($0 + ".metal"), encoding: .utf8) }.joined(separator: "\n")
  }

  public func loadWeather() throws -> Loaded { Loaded(pipeline: try pipeline("weather"), base: nil) }

  /// Fills `target` with the sky `seconds` after the start, for a card of `size` points.
  public func draw(_ sky: Loaded, _ scene: WeatherScene, size: CGSize, at seconds: Double, into target: MTLTexture, with commands: MTLCommandBuffer) {
    encode(sky, at: seconds, into: target, with: commands) { encoder, moment in
      let opening = WeatherLayout.opening(card: size), aside = 2 * scene.progress - 1
      let body = SIMD2(Float(opening.minX + opening.width * scene.progress), Float(opening.minY + opening.height * aside * aside))
      var uniforms = WeatherUniforms(scene, size: SIMD2(Float(size.width), Float(size.height)), body: body, moment: moment)
      encoder.setFragmentBytes(&uniforms, length: MemoryLayout<WeatherUniforms>.stride, index: 0)
    }
  }
}
