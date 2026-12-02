// Draws the dashboard themes' background images (Resources/Themes/*.jpg) at the Edge's 2560×720.
// The images are committed; run this only after changing a scene:
//   swiftc -O scripts/make-theme-backgrounds.swift -o .build/make-theme-backgrounds
//   .build/make-theme-backgrounds Resources/Themes
import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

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

// MARK: - Scenes
// Each takes a pixel (top-left origin) and returns its colour. Dark scenes stay dark enough for
// light text on translucent cards.

let w = Double(width), h = Double(height)

/// Northern lights: curtains hanging from wavy bands over a ridge.
func aurora(_ px: Int, _ py: Int) -> RGB {
  let x = Double(px) / h, y = Double(py) / h
  var c = ramp([rgb(0x030713), rgb(0x061425), rgb(0x0A2534)], y)
  c += RGB(0.85, 0.95, 1) * stars(px, py, cell: 26, density: 0.4, seed: 11) * 0.7 * (1 - y)
  for (i, band) in [(0.64, rgb(0x2BE6A0), 1.0), (0.46, rgb(0x25D6A8), 0.8), (0.34, rgb(0x1FA8D0), 0.7)].enumerated() {
    let seed = 43 + i * 7
    let bottom = band.0 + 0.30 * (fbm(x * 0.9, 0.5, octaves: 3, seed: seed) - 0.5) + 0.05 * sin(x * 5.1 + Double(i) * 2)
    let rise = bottom - y
    // Sharp lower edge, long fade upwards, vertical rays.
    let envelope = smoothstep(-0.02, 0.025, rise) * exp(-max(rise, 0) * 5.2)
    let rays = 0.45 + 0.75 * fbm(x * 16 + rise * 0.8, 3, octaves: 3, seed: seed + 3)
    let patches = 0.25 + 0.75 * smoothstep(0.30, 0.62, fbm(x * 1.1 + 4, 9, octaves: 2, seed: seed + 5))
    let tint = mix(band.1, rgb(0x9A63F5), clamp(rise * 2.2))
    c += tint * envelope * rays * patches * band.2 * 0.62
  }
  let far = 0.80 - 0.16 * fbm(x * 1.7, 1, octaves: 6, seed: 70)
  let near = 0.95 - 0.20 * fbm(x * 2.3 + 8, 2, octaves: 6, seed: 80)
  c = mix(c, rgb(0x07202B), smoothstep(far - 0.0015, far + 0.0015, y))
  c = mix(c, rgb(0x030B12), smoothstep(near - 0.0015, near + 0.0015, y))
  return c
}

/// Gas clouds from domain-warped noise, with stars.
func nebula(_ px: Int, _ py: Int) -> RGB {
  let x = Double(px) / h * 1.25, y = Double(py) / h * 1.25
  let wx = fbm(x + 1.7, y + 9.2, seed: 1), wy = fbm(x + 8.3, y + 2.8, seed: 2)
  let gas = fbm(x + 2.4 * wx, y + 2.4 * wy, octaves: 6, seed: 3)
  let dust = fbm(x * 1.6 - 1.8 * wy, y * 1.6 + 1.8 * wx, octaves: 6, seed: 4)
  var c = mix(rgb(0x07050F), rgb(0x2A1458), smoothstep(0.32, 0.66, gas))
  c = mix(c, rgb(0x8B2F9E), smoothstep(0.50, 0.80, gas) * 0.75)
  c += rgb(0x1D5FB8) * smoothstep(0.50, 0.78, wx) * 0.55
  c += rgb(0xF0719C) * pow(smoothstep(0.54, 0.80, gas * 0.7 + wy * 0.3), 2) * 0.6
  c *= 1 - 0.65 * smoothstep(0.48, 0.70, dust)
  c += RGB(0.95, 0.93, 1) * (stars(px, py, cell: 18, density: 0.35, seed: 21) * 0.55 + stars(px, py, cell: 150, density: 0.5, seed: 25) * 0.9)
  return c
}

/// A striped sun on the horizon of a perspective grid.
func synthwave(_ px: Int, _ py: Int) -> RGB {
  let x = (Double(px) - w / 2) / h, y = Double(py) / h
  let horizon = 0.60
  if y < horizon {
    var c = ramp([rgb(0x0D0420), rgb(0x24093F), rgb(0x561263), rgb(0xA32475)], y / horizon)
    c += RGB(1, 0.9, 1) * stars(px, py, cell: 30, density: 0.4, seed: 31) * 0.7 * (1 - y / horizon)
    let d = hypot(x, y - 0.40), radius = 0.31
    c += rgb(0xFF3D9A) * 0.30 * exp(-max(d - radius, 0) * 5)
    // Cuts through the sun, thicker towards the horizon.
    let down = (y - 0.36) / 0.24
    let stripe = (down * 6).truncatingRemainder(dividingBy: 1)
    let cut = down > 0 && stripe < 0.14 + 0.30 * down
    if !cut { c = mix(c, ramp([rgb(0xFFCF4A), rgb(0xFF7A4D), rgb(0xE8308C)], (y - 0.09) / 0.5) * 0.86, smoothstep(radius + 0.002, radius - 0.002, d)) }
    let ridge = horizon - 0.11 * fbm(abs(x) * 5 + 3, x < 0 ? 4 : 5, octaves: 5, seed: 33) * smoothstep(0.30, 0.9, abs(x)) * 1.5
    return mix(c, rgb(0x1B0733), smoothstep(ridge - 0.0015, ridge + 0.0015, y))
  }
  let depth = 0.06 / (y - horizon + 0.004)
  var c = mix(rgb(0x5A1268), rgb(0x10041F), smoothstep(0, 0.22, y - horizon))
  // Lines keep about the same width on screen by widening with the distance between pixels.
  func line(_ v: Double, _ pixel: Double) -> Double {
    let d = abs(v - v.rounded())
    return exp(-pow(d / (pixel * 1.1), 2)) * smoothstep(0.30, 0.08, pixel)
  }
  let across = line(x * depth * 24, hypot(depth, x * depth * depth / 0.06) * 24 / h)
  let along = line(depth * 8, depth * depth / 0.06 * 8 / h)
  c += rgb(0xFF3FD0) * clamp(across + along) * 0.62 * smoothstep(0, 0.06, y - horizon)
  c += rgb(0xFF6BC0) * exp(-(y - horizon) * 70) * 0.7
  return c
}

/// Rows of pines, each ridge darker than the one behind it.
func forest(_ px: Int, _ py: Int) -> RGB {
  let x = Double(px) / h, y = Double(py) / h
  var c = ramp([rgb(0x2C5247), rgb(0x4C7565), rgb(0x587F6C)], y * 1.6)
  c += rgb(0xE8D9A0) * 0.14 * exp(-pow(hypot(x - 2.5, (y - 0.16) * 1.3) / 0.55, 2))
  let layers = 6
  for i in 0 ..< layers {
    let t = Double(i) / Double(layers - 1)
    let base = 0.26 + 0.60 * t - (0.26 - 0.05 * t) * (fbm(x * (0.8 + 0.5 * t) + Double(i) * 5.3, 1, octaves: 4, seed: 90 + i) - 0.35)
    // Saw-toothed trees on top of the ridge line.
    let spacing = 0.011 + 0.024 * t
    var top = base
    for k in -1 ... 1 {
      let cell = Int(floor(x / spacing)) + k
      let centre = (Double(cell) + 0.2 + 0.6 * hash(cell, i, 95)) * spacing
      let tall = spacing * (1.0 + 2.8 * hash(cell, i, 96))
      top = min(top, base - tall + abs(x - centre) / spacing * tall * 1.9)
    }
    let ridge = ramp([rgb(0x456B5C), rgb(0x2C4F41), rgb(0x183328), rgb(0x0C1F17), rgb(0x050E0A)], t)
    let mist = smoothstep(0, 0.22, y - base) * (1 - t) * 0.45
    c = mix(c, mix(ridge, rgb(0x5F8875), mist), smoothstep(top - 0.0015, top + 0.0015, y))
  }
  return c * 0.80
}

/// Dunes lit from one side by a low sun.
func ember(_ px: Int, _ py: Int) -> RGB {
  let x = Double(px) / h, y = Double(py) / h
  var c = ramp([rgb(0x2A0F2B), rgb(0x67203A), rgb(0xB5472F), rgb(0xE98A45)], y / 0.52)
  let sun = hypot(x - 2.62, y - 0.36)
  c += rgb(0xFFB057) * 0.45 * exp(-sun * 3.4)
  c = mix(c, rgb(0xFFD38A), smoothstep(0.072, 0.068, sun) * 0.9)
  let layers = 5
  for i in 0 ..< layers {
    let t = Double(i) / Double(layers - 1)
    let f = 0.7 + 0.5 * t, o = Double(i) * 3.7
    func crest(_ x: Double) -> Double { 0.50 + 0.46 * t - 0.30 * (1 - 0.3 * t) * (fbm(x * f + o, 1, octaves: 2, seed: 112 + i) - 0.30) }
    let top = crest(x)
    guard y > top - 0.002 else { continue }
    // Slopes facing the sun catch its light, most of all along the crest; the rest is in shade.
    let slope = (crest(x + 0.02) - crest(x - 0.02)) / 0.04
    let facing = smoothstep(-0.22, 0.22, slope * tanh((2.62 - x) * -2.5)) * (0.45 + 0.55 * exp(-abs(x - 2.62) * 0.8))
    let lit = ramp([rgb(0xD0663A), rgb(0xA8432C), rgb(0x742A22), rgb(0x451917)], t)
    let shade = ramp([rgb(0x7A2C30), rgb(0x4C1B24), rgb(0x2C1017), rgb(0x16080A)], t)
    let ripples = 1 + 0.04 * sin((y - top) * 230 * (1 - 0.5 * t) + 6 * noise(x * 4, y * 7, 130 + i))
    var dune = mix(shade, lit, facing) * ripples
    dune = mix(dune, shade * 0.75, smoothstep(0, 0.22, y - top))
    c = mix(c, dune, smoothstep(top - 0.0015, top + 0.0015, y))
  }
  return c * 0.84
}

/// Contour lines of an imaginary map.
func graphite(_ px: Int, _ py: Int) -> RGB {
  let x = Double(px) / h, y = Double(py) / h
  func elevation(_ x: Double, _ y: Double) -> Double { fbm(x * 1.1 + 3, y * 1.1 + 5, octaves: 3, seed: 140) * 22 }
  let e = elevation(x, y)
  let dx = elevation(x + 1 / h, y) - e, dy = elevation(x, y + 1 / h) - e
  let perPixel = max(hypot(dx, dy), 0.0001)
  let index = e.rounded()
  let distance = abs(e - index) / perPixel
  let major = Int(index) % 5 == 0
  let line = smoothstep(major ? 1.5 : 1.1, 0.3, distance)
  var c = mix(rgb(0x1C1E22), rgb(0x0B0C0E), y * 0.8 + 0.2 * fbm(x, y, octaves: 2, seed: 141))
  c += RGB(0.80, 0.86, 0.95) * line * (major ? 0.26 : 0.12)
  return c
}

/// Pastel hills under a pale sky.
func daylight(_ px: Int, _ py: Int) -> RGB {
  let x = Double(px) / h, y = Double(py) / h
  var c = ramp([rgb(0xBCD7F0), rgb(0xDCE9F4), rgb(0xFBEBDD)], y / 0.62)
  c = mix(c, RGB(1, 0.98, 0.92), 0.8 * exp(-pow(hypot(x - 0.75, y - 0.24) / 0.22, 2)))
  let cloud = smoothstep(0.54, 0.78, fbm(x * 1.2, y * 4.2, octaves: 5, seed: 150)) * (1 - smoothstep(0.25, 0.5, y))
  c = mix(c, RGB(1, 1, 1), cloud * 0.75)
  let layers = 5
  for i in 0 ..< layers {
    let t = Double(i) / Double(layers - 1)
    let top = 0.44 + 0.42 * t - 0.26 * (1 - 0.4 * t) * (fbm(x * (0.9 + 0.3 * t) + Double(i) * 4.1, 1, octaves: i < 2 ? 5 : 2, seed: 160 + i) - 0.35)
    let hill = ramp([rgb(0xBFD0E4), rgb(0xA9C6D6), rgb(0xA6CDBF), rgb(0x9CC7A0), rgb(0x86B88C)], t)
    let mist = smoothstep(0, 0.28, y - top) * 0.45
    c = mix(c, mix(hill, rgb(0xEDF2F0), mist), smoothstep(top - 0.0015, top + 0.0015, y))
  }
  return c
}

// MARK: - Output

func render(_ scene: @escaping (Int, Int) -> RGB) -> CGImage {
  var pixels = [UInt8](repeating: 255, count: width * height * 4)
  pixels.withUnsafeMutableBufferPointer { buffer in
    let out = UncheckedSendable(buffer)
    let draw = UncheckedSendable(scene)
    DispatchQueue.concurrentPerform(iterations: height) { y in
      for x in 0 ..< width {
        let c = draw.value(x, y)
        // A touch of grain, so smooth gradients don't band.
        let grain = (hash(x, y, 999) - 0.5) * 2.4
        for k in 0 ..< 3 { out.value[(y * width + x) * 4 + k] = UInt8(min(max(c[k] * 255 + grain, 0), 255).rounded()) }
      }
    }
  }
  let space = CGColorSpace(name: CGColorSpace.sRGB)!
  return pixels.withUnsafeMutableBytes { bytes in
    CGContext(data: bytes.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
              space: space, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!.makeImage()!
  }
}

struct UncheckedSendable<T>: @unchecked Sendable {
  let value: T
  init(_ value: T) { self.value = value }
}

guard CommandLine.arguments.count == 2 else {
  print("usage: make-theme-backgrounds <output folder>")
  exit(1)
}
let folder = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)

let scenes: [(String, (Int, Int) -> RGB)] = [
  ("graphite", graphite), ("aurora", aurora), ("nebula", nebula), ("synthwave", synthwave),
  ("forest", forest), ("ember", ember), ("daylight", daylight),
]
for (name, scene) in scenes {
  let url = folder.appendingPathComponent("\(name).jpg")
  let image = render(scene)
  let destination = CGImageDestinationCreateWithURL(url as CFURL, UTType.jpeg.identifier as CFString, 1, nil)!
  CGImageDestinationAddImage(destination, image, [kCGImageDestinationLossyCompressionQuality: 0.88] as CFDictionary)
  guard CGImageDestinationFinalize(destination) else { fatalError("can't write \(url.path)") }
  print(url.lastPathComponent)
}
