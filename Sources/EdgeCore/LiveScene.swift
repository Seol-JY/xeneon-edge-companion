import CoreGraphics
import Foundation
import Metal

/// How a theme's moving background is drawn: by the function of the theme's name in
/// Resources/Themes/Live.metal.
public struct LiveScene: Equatable, Sendable {
  /// Slow scenes look the same with fewer frames.
  public var framesPerSecond = 30
  /// Drawn at this share of the Edge's resolution; soft scenes lose nothing at half of it.
  public var scale = 1.0
  /// The picture the function starts from, if it doesn't draw everything itself.
  public var base = Base.none

  public enum Base: Sendable {
    case none
    /// The theme's image.
    case image
    /// Drawn once by the function called after the theme and "Still".
    case still
  }

  /// The Edge's own size, which every scene is composed for.
  public static let width = 2560, height = 720

  public var pixelWidth: Int { Int(Double(Self.width) * scale) }
  public var pixelHeight: Int { Int(Double(Self.height) * scale) }

  /// The scenes start over after this many seconds, as a shader's time gets too coarse to move
  /// smoothly. The last few of them fade into the beginning.
  public static let loop = 3600.0, fade = 4.0

  /// The moments to draw `seconds` after the start, the later ones over the first.
  public static func moments(at seconds: Double) -> [(time: Double, opacity: Double)] {
    let time = seconds.truncatingRemainder(dividingBy: loop)
    let left = loop - time
    return left < fade ? [(time, 1), (time - loop, 1 - left / fade)] : [(time, 1)]
  }
}

extension DashboardTheme {
  /// Nil for a background that stands still.
  public var live: LiveScene? {
    switch id {
    // Only what moves fast needs 30: every frame costs the GPU, the app and the window server.
    case .circuit, .fiber: return LiveScene(base: .image)
    case .autumn, .neonCity: return LiveScene(framesPerSecond: 20, base: .image)
    case .forest, .dataCenter, .starlight, .inkWash, .nebula, .supernova: return LiveScene(framesPerSecond: 15, base: .image)
    case .rain, .radar: return LiveScene(base: .still)
    case .snowfall, .network: return LiveScene(framesPerSecond: 20, base: .still)
    case .oscilloscope, .synthwave, .hyperspace: return LiveScene()
    case .ocean, .storm, .amberTerminal, .binary, .reactor, .quantum, .plasma: return LiveScene(framesPerSecond: 20)
    case .aurora, .moonlight, .galaxy, .eclipse, .orbit, .solar, .lattice, .prism, .halftone: return LiveScene(framesPerSecond: 15)
    case .lagoon: return LiveScene(framesPerSecond: 20, scale: 0.5)
    case .azure, .hologram, .chrome, .silk, .bloom: return LiveScene(framesPerSecond: 15, scale: 0.5)
    default: return nil
    }
  }
}

/// Draws the moving backgrounds. The shaders are compiled when first needed, as building them
/// beforehand takes Xcode's Metal toolchain.
/// Nothing in it changes after `init`, so any thread may use it.
public final class LiveRenderer: @unchecked Sendable {
  public enum Failure: Error { case noFunction(String), noTexture }

  /// Matches `Frame` in Live.metal.
  private struct Frame {
    var time: Float
    var opacity: Float
  }

  public static let pixelFormat = MTLPixelFormat.bgra8Unorm

  public let device: MTLDevice
  public let queue: MTLCommandQueue
  let library: MTLLibrary
  /// What noise is made from: each texel holds a random number and those of its three neighbours.
  private let grid: MTLTexture
  private let blank: MTLTexture

  public init(device: MTLDevice, source: String) throws {
    self.device = device
    let options = MTLCompileOptions()
    // The newest that macOS 14 knows; otherwise it would depend on what the program was built for.
    options.languageVersion = .version3_1
    library = try device.makeLibrary(source: source, options: options)
    guard let queue = device.makeCommandQueue(),
          let grid = Self.makeGrid(device), let blank = Self.makeTexture(device, width: 1, height: 1)
    else { throw Failure.noTexture }
    self.queue = queue
    self.grid = grid
    self.blank = blank
  }

  /// A scene ready to be drawn.
  public struct Loaded: @unchecked Sendable {
    let pipeline: MTLRenderPipelineState
    let base: MTLTexture?
  }

  /// `image` is the theme's, asked for only by scenes that start from it.
  public func load(_ theme: DashboardTheme, image: () -> CGImage?) throws -> Loaded {
    let pipeline = try pipeline(theme.id.rawValue)
    switch theme.live?.base ?? .none {
    case .none: return Loaded(pipeline: pipeline, base: nil)
    case .image:
      guard let texture = image().flatMap(texture) else { throw Failure.noTexture }
      return Loaded(pipeline: pipeline, base: texture)
    case .still:
      let still = Loaded(pipeline: try self.pipeline(theme.id.rawValue + "Still"), base: nil)
      guard let texture = Self.makeTexture(device, width: LiveScene.width, height: LiveScene.height, usage: [.shaderRead, .renderTarget]),
            let commands = queue.makeCommandBuffer()
      else { throw Failure.noTexture }
      draw(still, at: 0, into: texture, with: commands)
      commands.commit()
      return Loaded(pipeline: pipeline, base: texture)
    }
  }

  func pipeline(_ name: String) throws -> MTLRenderPipelineState {
    let descriptor = MTLRenderPipelineDescriptor()
    descriptor.vertexFunction = library.makeFunction(name: "screen")
    guard let function = library.makeFunction(name: name) else { throw Failure.noFunction(name) }
    descriptor.fragmentFunction = function
    let target = descriptor.colorAttachments[0]!
    target.pixelFormat = Self.pixelFormat
    target.isBlendingEnabled = true
    target.sourceRGBBlendFactor = .sourceAlpha
    target.destinationRGBBlendFactor = .oneMinusSourceAlpha
    target.sourceAlphaBlendFactor = .one
    target.destinationAlphaBlendFactor = .oneMinusSourceAlpha
    return try device.makeRenderPipelineState(descriptor: descriptor)
  }

  /// The theme's image with smaller, blurrier copies of itself.
  private func texture(of image: CGImage) -> MTLTexture? {
    let width = image.width, height = image.height
    guard let texture = Self.makeTexture(device, width: width, height: height, mipmapped: true),
          let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.noneSkipFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue),
          let commands = queue.makeCommandBuffer(), let blit = commands.makeBlitCommandEncoder()
    else { return nil }
    context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
    guard let data = context.data else { return nil }
    texture.replace(region: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0, withBytes: data, bytesPerRow: width * 4)
    blit.generateMipmaps(for: texture)
    blit.endEncoding()
    commands.commit()
    return texture
  }

  /// Fills `target` with the scene as it is `seconds` after its start.
  public func draw(_ scene: Loaded, at seconds: Double, into target: MTLTexture, with commands: MTLCommandBuffer) {
    encode(scene, at: seconds, into: target, with: commands) { encoder, moment in
      var frame = Frame(time: Float(moment.time), opacity: Float(moment.opacity))
      encoder.setFragmentBytes(&frame, length: MemoryLayout<Frame>.size, index: 0)
    }
  }

  /// `prepare` sets what the scene's function is told about each moment drawn.
  func encode(_ scene: Loaded, at seconds: Double, into target: MTLTexture, with commands: MTLCommandBuffer,
              prepare: (MTLRenderCommandEncoder, (time: Double, opacity: Double)) -> Void) {
    let pass = MTLRenderPassDescriptor()
    pass.colorAttachments[0].texture = target
    pass.colorAttachments[0].loadAction = .dontCare
    pass.colorAttachments[0].storeAction = .store
    guard let encoder = commands.makeRenderCommandEncoder(descriptor: pass) else { return }
    encoder.setRenderPipelineState(scene.pipeline)
    encoder.setFragmentTexture(scene.base ?? blank, index: 0)
    encoder.setFragmentTexture(grid, index: 1)
    for moment in LiveScene.moments(at: seconds) {
      prepare(encoder, moment)
      encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
    }
    encoder.endEncoding()
  }

  private static func makeTexture(_ device: MTLDevice, width: Int, height: Int, format: MTLPixelFormat = pixelFormat, usage: MTLTextureUsage = .shaderRead,
                                  mipmapped: Bool = false) -> MTLTexture? {
    let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: format, width: width, height: height, mipmapped: mipmapped)
    descriptor.usage = usage
    return device.makeTexture(descriptor: descriptor)
  }

  private static func makeGrid(_ device: MTLDevice) -> MTLTexture? {
    let size = 256
    guard let texture = makeTexture(device, width: size, height: size, format: .rgba16Unorm) else { return nil }
    var state: UInt64 = 7
    let random = (0 ..< size * size).map { _ -> UInt16 in
      state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
      return UInt16(truncatingIfNeeded: state >> 48)
    }
    var texels: [UInt16] = []
    texels.reserveCapacity(size * size * 4)
    for y in 0 ..< size {
      for x in 0 ..< size {
        let right = (x + 1) % size, below = (y + 1) % size
        texels += [random[y * size + x], random[y * size + right], random[below * size + x], random[below * size + right]]
      }
    }
    texture.replace(region: MTLRegionMake2D(0, 0, size, size), mipmapLevel: 0, withBytes: texels, bytesPerRow: size * 8)
    return texture
  }
}
