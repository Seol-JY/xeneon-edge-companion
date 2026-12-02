import CoreGraphics
import Foundation

// Each scene takes a pixel (top-left origin) and returns its colour. Dark scenes stay dark enough for
// light text on translucent cards, light ones light enough for dark text.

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

let essentialScenes: [(String, Scene)] = [("graphite", Scene(graphite)), ("daylight", Scene(daylight))]
