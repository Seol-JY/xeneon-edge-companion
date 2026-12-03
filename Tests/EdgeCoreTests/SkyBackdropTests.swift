import CoreGraphics
import Foundation
import Metal
import Testing
@testable import EdgeCore

private let berlin = (latitude: 52.52, longitude: 13.41)

private func sky(_ condition: WeatherCondition?, _ date: Date, wind: Double? = 25) -> SkyBackdrop {
  SkyBackdrop(condition, wind: wind, latitude: berlin.latitude, longitude: berlin.longitude, at: date)
}

private func date(_ text: String) throws -> Date { try #require(ISO8601DateFormatter().date(from: text)) }

@Suite struct SkyBackdropTests {
  @Test func sunCrossesFromSunriseToSunset() throws {
    // From the Astronomical Almanac's formula.
    for (rise, set) in [("2026-06-21T02:43:10Z", "2026-06-21T19:33:20Z"), ("2026-12-21T07:15:00Z", "2026-12-21T14:54:00Z"),
                        ("2026-03-20T05:09:20Z", "2026-03-20T17:19:30Z")] {
      let sunrise = sky(.clear, try date(rise)), sunset = sky(.clear, try date(set))
      #expect(abs(sunrise.sun) < 0.02, "\(rise)")
      #expect(abs(sunset.sun - 1) < 0.02, "\(set)")
      #expect(abs(sunrise.moon - 1) < 0.02, "\(rise)")
      #expect(abs(sunset.moon) < 0.02, "\(set)")
    }
  }

  /// The light must not jump, at sunset least of all. Only what can't be seen starts over.
  @Test func movesSmoothlyThroughTheDay() throws {
    for (latitude, longitude) in [(52.52, 13.41), (-33.87, 151.21), (78.22, 15.65), (0.0, -179.0)] {
      for day in ["2026-06-21T00:00:00Z", "2026-12-21T00:00:00Z"] {
        let start = try date(day)
        var last: SkyBackdrop?
        for minute in 0 ... 1440 {
          let now = SkyBackdrop(.clear, wind: 0, latitude: latitude, longitude: longitude, at: start.addingTimeInterval(Double(minute) * 60))
          if let last {
            #expect(abs(now.weather.elevation - last.weather.elevation) < 0.3)
            if now.weather.elevation > -7 { #expect(abs(now.sun - last.sun) < 0.01 || latitude > 70, "minute \(minute) at \(latitude)") }
            if now.weather.elevation < -4 { #expect(abs(now.moon - last.moon) < 0.01 || latitude > 70, "minute \(minute) at \(latitude)") }
          }
          last = now
        }
      }
    }
  }

  @Test func newWeatherComesGradually() throws {
    let noon = try date("2026-06-21T11:00:00Z")
    let clear = sky(.clear, noon), storm = sky(.thunderstorm, noon)
    #expect(clear.mixed(with: storm, 0) == clear)
    #expect(clear.mixed(with: storm, 1) == storm)
    let half = clear.mixed(with: storm, 0.5)
    #expect(half.weather.clouds == 0.5 && half.weather.rain == 0.4 && half.weather.hasLightning)
    #expect(!clear.mixed(with: storm, 0.4).weather.hasLightning)
    // The moon starts over around noon without sliding back across the sky.
    var before = clear, after = clear
    (before.moon, after.moon) = (1.4, -0.4)
    #expect(before.mixed(with: after, 0.5).moon == -0.4)
  }

  @Test func everyThemeLetsTheSkyThrough() {
    for theme in DashboardTheme.all {
      #expect(theme.overSky.cardOpacity < (theme.isLight ? 0.9 : 0.8), "\(theme.id)")
    }
  }
}

/// Draws the sky behind every theme with the Mac's GPU.
@Suite(.enabled(if: MTLCreateSystemDefaultDevice() != nil)) struct SkyDrawingTests {
  private static let folder = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
    .appendingPathComponent("../../Resources/Themes").standardizedFileURL
  private static let renderer = Result {
    try LiveRenderer(device: MTLCreateSystemDefaultDevice()!, source: LiveRenderer.source(in: folder))
  }

  /// Night, dawn, a low sun and noon in Berlin.
  private static let hours = ["2026-06-20T23:00:00Z", "2026-06-21T02:20:00Z", "2026-06-21T03:20:00Z", "2026-06-21T11:00:00Z"]

  private static func draw(_ sky: SkyBackdrop, isLight: Bool, at second: Double) throws -> [UInt8] {
    let renderer = try renderer.get(), loaded = try renderer.loadSky()
    let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: LiveRenderer.pixelFormat, width: LiveScene.width, height: LiveScene.height, mipmapped: false)
    descriptor.usage = .renderTarget
    descriptor.storageMode = .shared
    let target = try #require(renderer.device.makeTexture(descriptor: descriptor)), commands = try #require(renderer.queue.makeCommandBuffer())
    renderer.draw(loaded, sky, isLight: isLight, at: second, into: target, with: commands)
    commands.commit()
    commands.waitUntilCompleted()
    var pixels = [UInt8](repeating: 0, count: target.width * target.height * 4)
    target.getBytes(&pixels, bytesPerRow: target.width * 4, from: MTLRegionMake2D(0, 0, target.width, target.height), mipmapLevel: 0)
    return pixels
  }

  /// Checks every light or dark theme over the drawing, at its brightest and darkest letters.
  private static func expectReadable(over pixels: [UInt8], isLight: Bool, _ comment: String) throws {
    var pixels = pixels
    let image = pixels.withUnsafeMutableBytes {
      CGContext(data: $0.baseAddress, width: LiveScene.width, height: LiveScene.height, bitsPerComponent: 8, bytesPerRow: LiveScene.width * 4,
                space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)?.makeImage()
    }
    // Contrast depends on little else, and all 4608 letters on 80 themes would take minutes.
    let letters = DashboardTheme.letters(try #require(image)).sorted { $0.luminance < $1.luminance }
    let extremes = Array(letters.prefix(20) + letters.suffix(20))
    for theme in DashboardTheme.all where theme.isLight == isLight {
      theme.overSky.expectReadable(over: extremes, "\(theme.id), \(comment)")
    }
  }

  @Test(arguments: WeatherCondition.allCases) func movesAndKeepsEveryThemeReadable(_ condition: WeatherCondition) throws {
    for hour in Self.hours {
      let scene = sky(condition, try date(hour))
      for isLight in [false, true] {
        var first: [UInt8]?
        // Some seconds apart, one just after a stroke of lightning, and the fade at the end.
        for second in [3, 14.2, 31, LiveScene.loop - 2] {
          let pixels = try Self.draw(scene, isLight: isLight, at: second)
          // Compared outside #expect, which would take minutes to describe the difference.
          if let first {
            let moved = pixels != first
            #expect(moved, "stands still at \(hour), \(second) s")
          } else { first = pixels }
          try Self.expectReadable(over: pixels, isLight: isLight, "\(condition) at \(hour), \(second) s")
        }
      }
    }
  }

  /// A few strokes of lightning, moment by moment.
  @Test func lightningKeepsTextReadable() throws {
    for hour in [Self.hours[0], Self.hours[3]] {
      let scene = sky(.thunderstorm, try date(hour))
      for second in stride(from: 0, to: 45, by: 0.3) {
        try Self.expectReadable(over: try Self.draw(scene, isLight: false, at: second), isLight: false, "lightning at \(hour), \(second) s")
      }
    }
  }
}
