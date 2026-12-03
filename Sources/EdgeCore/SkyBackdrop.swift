import Foundation
import Metal

/// The sky behind the whole dashboard, in place of a theme's own background: the weather at a place,
/// with the sun and moon where they are at the time. The function `sky` in Resources/Themes/Sky.metal
/// draws it.
public struct SkyBackdrop: Equatable, Sendable {
  public var weather: WeatherScene
  /// Where the sun and the moon are on their way across: 0 rising, 1 setting. Further out they are
  /// below the horizon, on the side they are nearest to.
  public var sun: Double
  public var moon: Double

  /// `wind` is in km/h. An unknown condition gets a clear sky.
  public init(_ condition: WeatherCondition?, wind: Double?, latitude: Double, longitude: Double, at date: Date) {
    weather = WeatherScene(condition, wind: wind, latitude: latitude, longitude: longitude, at: date)
    let sun = SunPosition(at: date, latitude: latitude, longitude: longitude)
    // Near the poles the sun may not cross the horizon at all.
    let half = min(max(sun.halfDay, 30), 150)
    self.sun = 0.5 + sun.hourAngle / (2 * half)
    // Like the weather widget's, the moon takes the night from end to end.
    let opposite = sun.hourAngle + (sun.hourAngle < 0 ? 180 : -180)
    moon = 0.5 + opposite / (2 * (180 - half))
  }

  /// `amount` of the way to `other`, so that new weather doesn't come all at once.
  public func mixed(with other: SkyBackdrop, _ amount: Double) -> SkyBackdrop {
    guard amount > 0 else { return self }
    guard amount < 1 else { return other }
    func mix(_ a: Double, _ b: Double) -> Double { a + (b - a) * amount }
    // At noon the moon goes from one end of its way to the other, and at midnight the sun does,
    // while they can't be seen.
    func cross(_ a: Double, _ b: Double) -> Double { abs(b - a) > 0.5 ? b : mix(a, b) }
    var sky = other
    sky.sun = cross(sun, other.sun)
    sky.moon = cross(moon, other.moon)
    sky.weather.elevation = mix(weather.elevation, other.weather.elevation)
    sky.weather.wind = mix(weather.wind, other.weather.wind)
    sky.weather.clouds = mix(weather.clouds, other.weather.clouds)
    sky.weather.gloom = mix(weather.gloom, other.weather.gloom)
    sky.weather.fog = mix(weather.fog, other.weather.fog)
    sky.weather.rain = mix(weather.rain, other.weather.rain)
    sky.weather.snow = mix(weather.snow, other.weather.snow)
    sky.weather.hasLightning = (amount < 0.5 ? self : other).weather.hasLightning
    return sky
  }

  /// Top to bottom, in place of the drawing until it is ready or if it can't be made.
  public func plain(isLight: Bool) -> [ThemeColor] {
    guard isLight, weather.elevation > -4 else { return weather.plainSky }
    return weather.clouds > 0.6 ? [ThemeColor(0x9FAEBD), ThemeColor(0xC9D3DC)] : [ThemeColor(0x5B9BD5), ThemeColor(0xC3DDF0)]
  }
}

extension DashboardTheme {
  /// The theme as it is over the sky. Its cards let more of it through than of the theme's own
  /// background, as far as text and accents stay readable over the hardest sky there is.
  public var overSky: DashboardTheme {
    // A sun behind dark cards (see `toned` in Sky.metal), a black night behind light ones.
    let hardest = isLight ? ThemeColor.black : ThemeColor(0.69, 0.69, 0.69)
    var theme = self
    theme.cardOpacity = min(cardOpacity, isLight ? 0.84 : 0.7)
    while theme.cardOpacity < 1, !theme.isReadable(over: hardest) { theme.cardOpacity = min(theme.cardOpacity + 0.01, 1) }
    return theme
  }

  private func isReadable(over backdrop: ThemeColor) -> Bool {
    let card = surface.opacity(cardOpacity).over(backdrop)
    func stands(_ color: ThemeColor, _ least: Double) -> Bool { color.over(card).contrast(with: card) >= least }
    return stands(textPrimary, 7) && stands(textSecondary, 4.5) && stands(textTertiary, 3) && accents.onCard.allSatisfy { stands($0, 2.5) }
  }
}

extension LiveRenderer {
  /// Matches `Backdrop` in Sky.metal.
  private struct BackdropUniforms {
    var sun: Float
    var moon: Float
    var bright: Float
  }

  public func loadSky() throws -> Loaded { Loaded(pipeline: try pipeline("sky"), base: nil) }

  /// Fills `target` with the sky `seconds` after the start. Behind a light theme's cards daylight is
  /// as bright as it is; behind dark ones it is held back.
  public func draw(_ loaded: Loaded, _ sky: SkyBackdrop, isLight: Bool, at seconds: Double, into target: MTLTexture, with commands: MTLCommandBuffer) {
    encode(loaded, at: seconds, into: target, with: commands) { encoder, moment in
      let size = SIMD2(Float(LiveScene.width), Float(LiveScene.height))
      var weather = WeatherUniforms(sky.weather, size: size, body: .zero, moment: moment)
      encoder.setFragmentBytes(&weather, length: MemoryLayout<WeatherUniforms>.stride, index: 0)
      var backdrop = BackdropUniforms(sun: Float(sky.sun), moon: Float(sky.moon), bright: isLight ? 1 : 0)
      encoder.setFragmentBytes(&backdrop, length: MemoryLayout<BackdropUniforms>.stride, index: 1)
    }
  }
}
