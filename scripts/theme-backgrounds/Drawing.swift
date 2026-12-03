// Colour, noise and vector helpers shared by the scenes.
import CoreGraphics
import CoreImage
import Foundation

let width = 2560, height = 720

// MARK: - Colour and noise

typealias RGB = SIMD3<Double>

func rgb(_ hex: UInt32) -> RGB {
  RGB(Double(hex >> 16 & 0xFF), Double(hex >> 8 & 0xFF), Double(hex & 0xFF)) / 255
}

func mix(_ a: RGB, _ b: RGB, _ t: Double) -> RGB { a + (b - a) * clamp(t) }
func clamp(_ v: Double) -> Double { min(max(v, 0), 1) }
func smoothstep(_ a: Double, _ b: Double, _ v: Double) -> Double {
  let t = clamp((v - a) / (b - a))
  return t * t * (3 - 2 * t)
}

/// Colour at `t` along evenly spaced stops.
func ramp(_ stops: [RGB], _ t: Double) -> RGB {
  let x = clamp(t) * Double(stops.count - 1)
  let i = min(Int(x), stops.count - 2)
  return mix(stops[i], stops[i + 1], x - Double(i))
}

/// The same value in 0..<1 for the same cell, so every run draws the same image.
func hash(_ x: Int, _ y: Int, _ seed: Int = 0) -> Double {
  var h = UInt64(bitPattern: Int64(x)) &* 0x9E37_79B9_7F4A_7C15
  h ^= UInt64(bitPattern: Int64(y)) &* 0xC2B2_AE3D_27D4_EB4F
  h ^= UInt64(bitPattern: Int64(seed)) &* 0x1656_67B1_9E37_79F9
  h ^= h >> 29
  h = h &* 0xBF58_476D_1CE4_E5B9
  h ^= h >> 32
  return Double(h & 0xFF_FFFF) / Double(0x100_0000)
}

func noise(_ x: Double, _ y: Double, _ seed: Int = 0) -> Double {
  let x0 = floor(x), y0 = floor(y)
  let fx = x - x0, fy = y - y0
  let u = fx * fx * fx * (fx * (fx * 6 - 15) + 10), v = fy * fy * fy * (fy * (fy * 6 - 15) + 10)
  let xi = Int(x0), yi = Int(y0)
  let top = hash(xi, yi, seed) * (1 - u) + hash(xi + 1, yi, seed) * u
  let bottom = hash(xi, yi + 1, seed) * (1 - u) + hash(xi + 1, yi + 1, seed) * u
  return top * (1 - v) + bottom * v
}

/// Layered noise, roughly 0...1.
func fbm(_ x: Double, _ y: Double, octaves: Int = 5, seed: Int = 0) -> Double {
  var sum = 0.0, amplitude = 0.5, total = 0.0, fx = x, fy = y
  for o in 0 ..< octaves {
    sum += amplitude * noise(fx, fy, seed + o * 101)
    total += amplitude
    amplitude *= 0.5
    fx = fx * 2.03 + 17.1
    fy = fy * 2.03 + 9.2
  }
  return sum / total
}

/// Brightness of the star field at a pixel: about one star per `cell`² pixels times `density`.
func stars(_ x: Int, _ y: Int, cell: Int, density: Double, seed: Int) -> Double {
  var light = 0.0
  let cx = x / cell, cy = y / cell
  for j in cy - 1 ... cy + 1 {
    for i in cx - 1 ... cx + 1 where hash(i, j, seed) < density {
      let sx = (Double(i) + hash(i, j, seed + 1)) * Double(cell), sy = (Double(j) + hash(i, j, seed + 2)) * Double(cell)
      let magnitude = pow(hash(i, j, seed + 3), 5)
      let d2 = pow(Double(x) - sx, 2) + pow(Double(y) - sy, 2)
      light += (0.25 + 0.75 * magnitude) * exp(-d2 / (0.5 + 1.6 * magnitude))
    }
  }
  return light
}

let w = Double(width), h = Double(height)

/// 0...1, highest in thin winding lines: veins, filaments, cracks.
func ridged(_ x: Double, _ y: Double, octaves: Int = 5, seed: Int = 0) -> Double {
  var sum = 0.0, amplitude = 0.5, total = 0.0, fx = x, fy = y
  for o in 0 ..< octaves {
    sum += amplitude * (1 - abs(2 * noise(fx, fy, seed + o * 101) - 1))
    total += amplitude
    amplitude *= 0.5
    fx = fx * 2.07 + 11.3
    fy = fy * 2.07 + 5.7
  }
  return sum / total
}

/// 1 on one side of `edge` and 0 on the other, about a pixel and a half wide.
func cover(_ edge: Double, _ v: Double, _ soft: Double = 0.0015) -> Double { smoothstep(edge - soft, edge + soft, v) }

/// Distances to the nearest and second nearest points of a jittered grid, and the nearest one's cell.
func voronoi(_ x: Double, _ y: Double, seed: Int) -> (f1: Double, f2: Double, cell: (Int, Int)) {
  let cx = Int(floor(x)), cy = Int(floor(y))
  var f1 = 9.0, f2 = 9.0, cell = (0, 0)
  for j in cy - 1 ... cy + 1 {
    for i in cx - 1 ... cx + 1 {
      let d = hypot(x - Double(i) - 0.1 - 0.8 * hash(i, j, seed), y - Double(j) - 0.1 - 0.8 * hash(i, j, seed + 1))
      if d < f1 { f2 = f1; f1 = d; cell = (i, j) } else if d < f2 { f2 = d }
    }
  }
  return (f1, f2, cell)
}

/// Repeatable random numbers for the vector layers.
struct Dice: RandomNumberGenerator {
  var state: UInt64
  init(_ seed: UInt64) { state = seed }
  mutating func next() -> UInt64 {
    state &+= 0x9E37_79B9_7F4A_7C15
    var z = state
    z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
    z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
    return z ^ (z >> 31)
  }
  mutating func unit() -> Double { Double(next() >> 11) / Double(1 << 53) }
  mutating func range(_ a: Double, _ b: Double) -> Double { a + (b - a) * unit() }
  mutating func int(_ a: Int, _ b: Int) -> Int { a + Int(next() % UInt64(b - a + 1)) }
  mutating func chance(_ p: Double) -> Bool { unit() < p }
}

// MARK: - Scenes

/// A colour for every pixel, with vector layers on top: `over` is painted as is, `glow` is light
/// added to the picture, sharp and blurred by `blur` pixels. Both draw from the top left.
struct Scene {
  var pixel: (Int, Int) -> RGB
  var blur = 10.0
  var over: ((CGContext) -> Void)?
  var glow: ((CGContext) -> Void)?

  init(_ pixel: @escaping (Int, Int) -> RGB, blur: Double = 10, over: ((CGContext) -> Void)? = nil, glow: ((CGContext) -> Void)? = nil) {
    self.pixel = pixel
    self.blur = blur
    self.over = over
    self.glow = glow
  }
}

func cg(_ hex: UInt32, _ alpha: Double = 1) -> CGColor {
  let c = rgb(hex)
  return CGColor(srgbRed: c.x, green: c.y, blue: c.z, alpha: alpha)
}

func cg(_ c: RGB, _ alpha: Double = 1) -> CGColor { CGColor(srgbRed: clamp(c.x), green: clamp(c.y), blue: clamp(c.z), alpha: alpha) }

func layer(_ draw: (CGContext) -> Void) -> CGImage {
  let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                          space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
  context.translateBy(x: 0, y: h)
  context.scaleBy(x: 1, y: -1)
  draw(context)
  return context.makeImage()!
}

/// Premultiplied RGBA bytes, top row first.
func bytes(_ image: CGImage) -> [UInt8] {
  var data = [UInt8](repeating: 0, count: width * height * 4)
  data.withUnsafeMutableBytes { buffer in
    let context = CGContext(data: buffer.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
  }
  return data
}

func blurred(_ image: CGImage, _ radius: Double) -> CGImage {
  let frame = CGRect(x: 0, y: 0, width: width, height: height)
  let output = CIImage(cgImage: image).clampedToExtent().applyingGaussianBlur(sigma: radius).cropped(to: frame)
  return CIContext(options: [.workingColorSpace: NSNull()]).createCGImage(output, from: frame)!
}

extension CGContext {
  func line(_ points: [CGPoint], _ color: CGColor, _ width: Double) {
    guard points.count > 1 else { return }
    setStrokeColor(color)
    setLineWidth(width)
    setLineJoin(.round)
    setLineCap(.round)
    beginPath()
    addLines(between: points)
    strokePath()
  }

  func dot(_ x: Double, _ y: Double, _ radius: Double, _ color: CGColor) {
    setFillColor(color)
    fillEllipse(in: CGRect(x: x - radius, y: y - radius, width: radius * 2, height: radius * 2))
  }

  func ring(_ x: Double, _ y: Double, _ radius: Double, _ color: CGColor, _ width: Double, from: Double = 0, to: Double = 2 * .pi) {
    setStrokeColor(color)
    setLineWidth(width)
    setLineCap(.butt)
    beginPath()
    addArc(center: CGPoint(x: x, y: y), radius: radius, startAngle: from, endAngle: to, clockwise: false)
    strokePath()
  }

  func box(_ x: Double, _ y: Double, _ width: Double, _ height: Double, _ color: CGColor) {
    setFillColor(color)
    fill(CGRect(x: x, y: y, width: width, height: height))
  }
}
