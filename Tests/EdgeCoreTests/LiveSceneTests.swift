import CoreGraphics
import Foundation
import ImageIO
import Metal
import Testing
@testable import EdgeCore

@Suite struct LiveSceneTests {
  @Test func scenesFadeIntoTheirBeginning() {
    #expect(LiveScene.moments(at: 10).map(\.time) == [10])
    #expect(LiveScene.moments(at: LiveScene.loop + 10).map(\.time) == [10])
    let last = LiveScene.moments(at: LiveScene.loop - 1)
    #expect(last.map(\.time) == [LiveScene.loop - 1, -1])
    #expect(last.map(\.opacity) == [1, 1 - 1 / LiveScene.fade])
  }

  @Test func liveThemesHaveAnImageToFallBackOn() {
    for theme in DashboardTheme.all where theme.live != nil { #expect(theme.image != nil, "\(theme.id)") }
  }
}

/// Draws every scene with the Mac's GPU.
@Suite(.enabled(if: MTLCreateSystemDefaultDevice() != nil)) struct LiveDrawingTests {
  private static let themes = DashboardTheme.all.filter { $0.live != nil }
  private static let folder = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
    .appendingPathComponent("../../Resources/Themes").standardizedFileURL
  private static let renderer = Result {
    try LiveRenderer(device: MTLCreateSystemDefaultDevice()!, source: String(contentsOf: folder.appendingPathComponent("Live.metal"), encoding: .utf8))
  }

  @Test func everyFunctionBelongsToALiveTheme() throws {
    var expected: Set = ["screen"]
    for theme in Self.themes {
      expected.insert(theme.id.rawValue)
      if theme.live?.base == .still { expected.insert(theme.id.rawValue + "Still") }
    }
    #expect(try Set(Self.renderer.get().library.functionNames) == expected)
  }

  @Test(arguments: themes) func movesAndKeepsTextReadable(_ t: DashboardTheme) throws {
    let renderer = try Self.renderer.get(), live = try #require(t.live)
    let scene = try renderer.load(t) {
      CGImageSourceCreateWithURL(Self.folder.appendingPathComponent("\(t.image ?? "").jpg") as CFURL, nil)
        .flatMap { CGImageSourceCreateImageAtIndex($0, 0, nil) }
    }
    let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: LiveRenderer.pixelFormat, width: live.pixelWidth, height: live.pixelHeight, mipmapped: false)
    descriptor.usage = .renderTarget
    descriptor.storageMode = .shared
    let target = try #require(renderer.device.makeTexture(descriptor: descriptor))
    var first: [UInt8]?
    // A spread of moments, the brightest one of a stroke of lightning and the fade at the end.
    for second in stride(from: 0, to: 400, by: 23.7).map({ $0 }) + [17.6, LiveScene.loop - 2] {
      let commands = try #require(renderer.queue.makeCommandBuffer())
      renderer.draw(scene, at: second, into: target, with: commands)
      commands.commit()
      commands.waitUntilCompleted()
      var pixels = [UInt8](repeating: 0, count: target.width * target.height * 4)
      target.getBytes(&pixels, bytesPerRow: target.width * 4, from: MTLRegionMake2D(0, 0, target.width, target.height), mipmapLevel: 0)
      if let first { #expect(pixels != first, "stands still at \(second) s") } else { first = pixels }
      let image = pixels.withUnsafeMutableBytes {
        CGContext(data: $0.baseAddress, width: target.width, height: target.height, bitsPerComponent: 8, bytesPerRow: target.width * 4,
                  space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)?.makeImage()
      }
      t.expectReadable(over: try #require(image), "\(second) s")
    }
  }
}
