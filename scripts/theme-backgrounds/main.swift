// Draws the dashboard themes' background images (Resources/Themes/*.jpg) at the Edge's 2560×720.
// The images are committed; run this only after changing a scene, naming just the changed ones:
//   swiftc -O -wmo scripts/theme-backgrounds/*.swift -o .build/theme-backgrounds
//   .build/theme-backgrounds Resources/Themes [theme …]
import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

struct UncheckedSendable<T>: @unchecked Sendable {
  let value: T
  init(_ value: T) { self.value = value }
}

/// What `render` mixes for each pixel; the layers are RGBA bytes.
struct Layers {
  let pixel: (Int, Int) -> RGB
  let over: [UInt8]?
  let sharp: [UInt8]?
  let soft: [UInt8]?
}

func render(_ scene: Scene) -> CGImage {
  let over = scene.over.map { bytes(layer($0)) }
  var sharp: [UInt8]?, soft: [UInt8]?
  if let glow = scene.glow {
    // On black, so blurring spreads light rather than transparency.
    let image = layer { g in
      g.box(0, 0, w, h, cg(0x000000))
      g.setBlendMode(.plusLighter)
      glow(g)
    }
    sharp = bytes(image)
    soft = bytes(blurred(image, scene.blur))
  }
  var pixels = [UInt8](repeating: 255, count: width * height * 4)
  pixels.withUnsafeMutableBufferPointer { buffer in
    let out = UncheckedSendable(buffer)
    let draw = UncheckedSendable(Layers(pixel: scene.pixel, over: over, sharp: sharp, soft: soft))
    DispatchQueue.concurrentPerform(iterations: height) { y in
      let layers = draw.value
      func color(_ data: [UInt8], _ i: Int) -> RGB { RGB(Double(data[i]), Double(data[i + 1]), Double(data[i + 2])) / 255 }
      for x in 0 ..< width {
        var c = layers.pixel(x, y)
        let i = (y * width + x) * 4
        if let over = layers.over { c = c * (1 - Double(over[i + 3]) / 255) + color(over, i) }
        if let sharp = layers.sharp, let soft = layers.soft { c += color(sharp, i) * 0.8 + color(soft, i) * 0.9 }
        // A touch of grain, so smooth gradients don't band.
        let grain = (hash(x, y, 999) - 0.5) * 2.4
        for k in 0 ..< 3 { out.value[i + k] = UInt8(min(max(c[k] * 255 + grain, 0), 255).rounded()) }
      }
    }
  }
  let space = CGColorSpace(name: CGColorSpace.sRGB)!
  return pixels.withUnsafeMutableBytes { bytes in
    CGContext(data: bytes.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
              space: space, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!.makeImage()!
  }
}

func jpeg(_ image: CGImage, quality: Double) -> Data {
  let data = NSMutableData()
  let destination = CGImageDestinationCreateWithData(data, UTType.jpeg.identifier as CFString, 1, nil)!
  CGImageDestinationAddImage(destination, image, [kCGImageDestinationLossyCompressionQuality: quality] as CFDictionary)
  guard CGImageDestinationFinalize(destination) else { fatalError("can't encode a JPEG") }
  return data as Data
}

guard CommandLine.arguments.count >= 2 else {
  print("usage: theme-backgrounds <output folder> [theme …]")
  exit(1)
}
let folder = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
let wanted = Set(CommandLine.arguments.dropFirst(2))
try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)

let scenes = essentialScenes + natureScenes + skyScenes + spaceScenes + technologyScenes + futuristicScenes + materialScenes + abstractScenes
for name in wanted.subtracting(scenes.map(\.0)).sorted() { print("no scene called \(name)") }
for (name, scene) in scenes where wanted.isEmpty || wanted.contains(name) {
  let url = folder.appendingPathComponent("\(name).jpg")
  let image = render(scene)
  // Smooth pictures need the higher quality so they don't band; busy ones hide the lower one.
  var data = jpeg(image, quality: 0.88)
  if data.count > 340_000 { data = jpeg(image, quality: 0.78) }
  try data.write(to: url)
  print(url.lastPathComponent)
}
