import CoreGraphics
import Foundation
import ImageIO
import Metal
import Testing
@testable import EdgeCore

@Suite struct WeatherSceneTests {
  private static let berlin = (latitude: 52.52, longitude: 13.41)

  private func date(_ text: String) throws -> Date { try #require(ISO8601DateFormatter().date(from: text)) }

  @Test func followsTheSun() throws {
    func sun(_ text: String, _ latitude: Double, _ longitude: Double) throws -> SunPosition {
      SunPosition(at: try date(text), latitude: latitude, longitude: longitude)
    }
    // Solar noon in Berlin: 90° − latitude ± the tilt of the Earth's axis.
    let june = try sun("2026-06-21T11:08:00Z", Self.berlin.latitude, Self.berlin.longitude)
    #expect(abs(june.elevation - 60.9) < 0.2)
    #expect(abs(june.hourAngle) < 1)
    let december = try sun("2026-12-21T11:04:00Z", Self.berlin.latitude, Self.berlin.longitude)
    #expect(abs(december.elevation - 14.1) < 0.2)
    #expect(try sun("2026-12-21T23:00:00Z", Self.berlin.latitude, Self.berlin.longitude).elevation < -50)
    // The other side of the date line.
    #expect(try sun("2026-03-20T00:00:00Z", 0, -179).elevation > 80)
    #expect(try sun("2026-03-20T00:00:00Z", 0, 179).elevation > 80)
  }

  @Test func sunIsAtTheHorizonWhenItRisesAndSets() throws {
    // Berlin, Sydney and New York, from the Astronomical Almanac's formula.
    for (latitude, longitude, rise, set) in [(52.52, 13.41, "2026-10-05T05:14:10Z", "2026-10-05T16:34:30Z"),
                                             (-33.87, 151.21, "2026-10-04T19:27:30Z", "2026-10-05T08:00:40Z"),
                                             (40.71, -74.01, "2026-10-05T10:56:50Z", "2026-10-05T22:31:30Z")] {
      let sunrise = SunPosition(at: try date(rise), latitude: latitude, longitude: longitude)
      let sunset = SunPosition(at: try date(set), latitude: latitude, longitude: longitude)
      #expect(abs(sunrise.elevation + 0.833) < 0.3)
      #expect(abs(sunset.elevation + 0.833) < 0.3)
      #expect(sunrise.hourAngle < 0)
      #expect(sunset.hourAngle > 0)
    }
  }

  @Test func sunAndMoonCrossTheSky() throws {
    func progress(_ text: String) throws -> Double {
      WeatherScene(.clear, wind: nil, latitude: Self.berlin.latitude, longitude: Self.berlin.longitude, at: try date(text)).progress
    }
    #expect(try progress("2026-06-21T06:00:00Z") < 0.4)
    #expect(try abs(progress("2026-06-21T11:08:00Z") - 0.5) < 0.02)
    #expect(try progress("2026-06-21T18:00:00Z") > 0.8)
    // The night before and after midnight.
    #expect(try progress("2026-12-21T18:00:00Z") < 0.3)
    #expect(try progress("2026-12-22T05:00:00Z") > 0.7)
  }

  @Test func followsTheMoon() throws {
    #expect(abs(WeatherScene.lunarMonth(at: try date("2024-01-25T17:54:00Z")) - 0.5) < 0.03)
    #expect(abs(WeatherScene.lunarMonth(at: try date("2024-05-15T11:48:00Z")) - 0.25) < 0.03)
  }

  @Test func conditionsDecideWhatFalls() throws {
    let now = try date("2026-06-21T11:00:00Z")
    func scene(_ c: WeatherCondition?, wind: Double? = nil) -> WeatherScene {
      WeatherScene(c, wind: wind, latitude: Self.berlin.latitude, longitude: Self.berlin.longitude, at: now)
    }
    #expect(WeatherCondition.allCases.filter { scene($0).rain > 0 } == [.drizzle, .rain, .heavyRain, .sleet, .thunderstorm])
    #expect(WeatherCondition.allCases.filter { scene($0).snow > 0 } == [.sleet, .snow])
    #expect(WeatherCondition.allCases.filter { scene($0).hasLightning } == [.thunderstorm])
    #expect(WeatherCondition.allCases.filter { scene($0).clouds == 0 } == [.clear])
    #expect(scene(.drizzle).rain < scene(.rain).rain)
    #expect(scene(.rain).rain < scene(.heavyRain).rain)
    #expect(scene(nil) == scene(.clear))
    #expect(scene(.clear, wind: 500).wind == 1)
    #expect(scene(.clear, wind: 30).wind == 0.5)
  }
}

/// Draws the sky in every condition with the Mac's GPU.
@Suite(.enabled(if: MTLCreateSystemDefaultDevice() != nil)) struct WeatherDrawingTests {
  private static let folder = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
    .appendingPathComponent("../../Resources/Themes").standardizedFileURL
  private static let renderer = Result {
    try LiveRenderer(device: MTLCreateSystemDefaultDevice()!, source: LiveRenderer.source(in: folder))
  }

  /// Night, dawn, a low sun and noon in Berlin.
  private static let hours = ["2026-06-20T23:00:00Z", "2026-06-21T02:20:00Z", "2026-06-21T03:20:00Z", "2026-06-21T11:00:00Z"]

  @Test(arguments: WeatherCondition.allCases) func movesAndKeepsTextReadable(_ condition: WeatherCondition) throws {
    let renderer = try Self.renderer.get(), sky = try renderer.loadWeather()
    let width = 640, height = 340
    let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: LiveRenderer.pixelFormat, width: width, height: height, mipmapped: false)
    descriptor.usage = .renderTarget
    descriptor.storageMode = .shared
    let target = try #require(renderer.device.makeTexture(descriptor: descriptor))
    for hour in Self.hours {
      let scene = WeatherScene(condition, wind: 25, latitude: 52.52, longitude: 13.41, at: try #require(ISO8601DateFormatter().date(from: hour)))
      var first: [UInt8]?
      // Close together, for strokes of lightning, and the fade at the end.
      for second in stride(from: 0, to: 40, by: 0.7).map({ $0 }) + [LiveScene.loop - 2] {
        let commands = try #require(renderer.queue.makeCommandBuffer())
        renderer.draw(sky, scene, size: CGSize(width: width, height: height), at: second, into: target, with: commands)
        commands.commit()
        commands.waitUntilCompleted()
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        target.getBytes(&pixels, bytesPerRow: width * 4, from: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0)
        // Compared outside #expect, which would take minutes to describe the difference.
        if let first {
          let moved = pixels != first
          #expect(moved, "stands still at \(hour), \(second) s")
        } else { first = pixels }
        let brightest = Self.letters(pixels, width: width, height: height).max { $0.luminance < $1.luminance } ?? .black
        for (color, least) in [(WeatherInk.primary, 4.5), (WeatherInk.secondary, 3.5), (WeatherInk.tertiary, 2.8), (WeatherInk.rain, 3), (WeatherInk.warm, 2.5)] {
          let contrast = color.over(brightest).contrast(with: brightest)
          #expect(contrast >= least, "\(color) at \(hour), \(second) s")
        }
      }
    }
  }

  /// Averages of 20 × 20 pixels, about a letter each, where the widget may write.
  private static func letters(_ pixels: [UInt8], width: Int, height: Int) -> [ThemeColor] {
    let opening = WeatherLayout.opening(card: CGSize(width: width, height: height)).insetBy(dx: -WeatherLayout.clearance, dy: -WeatherLayout.clearance)
    return stride(from: 0, to: height, by: 20).flatMap { top in
      stride(from: 0, to: width, by: 20).compactMap { left in
        if opening.intersects(CGRect(x: left, y: top, width: 20, height: 20)) { return nil }
        var sum = (0, 0, 0)
        for y in top ..< top + 20 {
          for x in left ..< left + 20 {
            let i = (y * width + x) * 4
            sum = (sum.0 + Int(pixels[i + 2]), sum.1 + Int(pixels[i + 1]), sum.2 + Int(pixels[i]))
          }
        }
        return ThemeColor(Double(sum.0) / 102_000, Double(sum.1) / 102_000, Double(sum.2) / 102_000)
      }
    }
  }
}
