import CoreGraphics
import Foundation

/// Bands of refracted daylight crossing a dark wall.
func prism(_ px: Int, _ py: Int) -> RGB {
  let x = Double(px) / h, y = Double(py) / h
  var c = ramp([rgb(0x13121A), rgb(0x0B0B10), rgb(0x070709)], y) * (0.8 + 0.4 * fbm(x, y, octaves: 3, seed: 800))
  let spectrum = [rgb(0xFF4D5E), rgb(0xFF9A3D), rgb(0xF5E04D), rgb(0x52E08A), rgb(0x45B4FF), rgb(0x6A6BFF), rgb(0xB45CFF)]
  for (i, band) in [(0.35, 0.95, 0.34, 0.30), (1.15, 1.12, 0.12, 0.42), (1.72, 0.80, 0.46, 0.26), (2.45, 1.02, 0.16, 0.40), (3.05, 0.88, 0.36, 0.30)].enumerated() {
    let (at, angle, size, strength) = band
    // Each band bends a little and widens on its way down.
    let across = (x - at) * sin(angle) + (y - 0.5) * cos(angle) + 0.035 * sin(y * 3 + Double(i) * 2)
    let t = across / (size * (0.75 + 0.5 * y)) + 0.5
    guard t > -0.1, t < 1.1 else { continue }
    let soft = smoothstep(-0.1, 0.14, t) * smoothstep(1.1, 0.86, t)
    let glass = 0.60 + 0.55 * fbm(t * 5 + Double(i) * 7, y * 1.2 + x * 0.3, octaves: 3, seed: 801)
    c += ramp(spectrum, t) * (soft * glass * strength)
  }
  return c
}

/// Glass tesserae in sea colours with a few warm ones.
func mosaic(_ px: Int, _ py: Int) -> RGB {
  let x = Double(px) / h, y = Double(py) / h, s = 15.0
  let v = voronoi(x * s, y * s, seed: 810)
  let cx = Double(v.cell.0) / s, cy = Double(v.cell.1) / s
  let flow = fbm(cx * 0.9 + 0.8 * fbm(cx, cy, octaves: 2, seed: 812), cy * 1.4, octaves: 3, seed: 813), pick = hash(v.cell.0, v.cell.1, 814)
  var tile = ramp([rgb(0x0D2C40), rgb(0x1A5A70), rgb(0x2F8C93), rgb(0x7CC0B4), rgb(0x24607F)], smoothstep(0.25, 0.75, flow) + 0.22 * (pick - 0.5))
  if pick > 0.955 { tile = rgb(0xE08A5A) } else if pick > 0.935 { tile = rgb(0xE6C078) }
  tile *= 0.80 + 0.30 * hash(v.cell.0, v.cell.1, 815) + 0.14 * noise(x * 60, y * 60, 816)
  let gap = v.f2 - v.f1
  tile *= 0.88 + 0.20 * smoothstep(0.30, 0.08, gap)
  return mix(rgb(0x08141B), tile * 0.58, smoothstep(0.045, 0.085, gap))
}

/// Sheets of coloured paper, each casting a shadow on the next.
func papercut(_ px: Int, _ py: Int) -> RGB {
  let x = Double(px) / h, y = Double(py) / h
  let sheets: [UInt32] = [0xFBF3EA, 0xF8E6D8, 0xF4D3BF, 0xEEBFA6, 0xE7CBB9, 0xCFDCD6, 0xB5D0CC]
  var c = rgb(sheets[0]) * 0.99
  for i in 1 ..< sheets.count {
    let t = Double(i) / Double(sheets.count - 1), o = Double(i) * 3.1
    func edge(_ x: Double) -> Double { 0.02 + 0.82 * t + 0.13 * sin(x * (1.5 + 0.35 * sin(o)) + o * 1.7) + 0.06 * sin(x * 3.1 + o) }
    let top = edge(x)
    let shadow = smoothstep(top - 0.055, top + 0.010, y + 0.004)
    c *= 1 - 0.17 * shadow * (y < top ? 1 : 0)
    let paper = rgb(sheets[i]) * (0.985 + 0.03 * noise(Double(px) * 0.5, Double(py) * 0.5, 820 + i))
    c = mix(c, paper, cover(top, y))
    c += RGB(0.06, 0.06, 0.06) * exp(-pow((y - top - 0.002) / 0.0018, 2))
  }
  return c
}

/// Quarter circles, discs and stripes on a grid.
func bauhausTiles(_ g: CGContext) {
  var dice = Dice(833)
  let size = 120.0, colours: [UInt32] = [0x9C7A2A, 0x2C4F86, 0x8E3A30, 0x8D897E, 0x2A2D3A, 0x35384A, 0x1F2230]
  for j in 0 ..< 6 {
    for i in 0 ..< 22 {
      let x = Double(i) * size - 20, y = Double(j) * size
      var a = colours[dice.int(0, 6)]
      let b = colours[dice.int(4, 6)]
      if a == b { a = colours[dice.int(0, 3)] }
      let ink = cg(rgb(a) * 0.82)
      g.saveGState()
      g.clip(to: CGRect(x: x, y: y, width: size, height: size))
      g.box(x, y, size, size, cg(b))
      let corner = [(0.0, 0.0), (size, 0), (0, size), (size, size)][dice.int(0, 3)]
      switch dice.int(0, 6) {
      case 0, 1: g.dot(x + corner.0, y + corner.1, size, ink)
      case 2:
        g.dot(x + corner.0, y + corner.1, size, ink)
        g.dot(x + corner.0, y + corner.1, size * 0.5, cg(b))
      case 3: g.dot(x + size / 2, y + size / 2, size * 0.36, ink)
      case 4: for k in 0 ..< 4 { g.box(x, y + Double(k) * 30, size, 15, ink) }
      case 5:
        g.setFillColor(ink)
        g.beginPath()
        g.addLines(between: [CGPoint(x: x, y: y), CGPoint(x: x + size, y: y), CGPoint(x: x + corner.0, y: y + size)])
        g.fillPath()
      default: break
      }
      g.restoreGState()
    }
  }
}

/// Mountains in diluted ink on rice paper, with a red sun.
func inkWash(_ px: Int, _ py: Int) -> RGB {
  let x = Double(px) / h, y = Double(py) / h
  var c = rgb(0xEFECE4) * (0.965 + 0.05 * fbm(x * 30, y * 12, octaves: 3, seed: 840))
  let sun = hypot(x - 2.72, y - 0.27) + 0.004 * (fbm(x * 30, y * 30, octaves: 2, seed: 841) - 0.5)
  c = mix(c, rgb(0xC9564A), cover(-0.095, -sun, 0.003) * 0.80)
  for i in 0 ..< 5 {
    let t = Double(i) / 4, o = Double(i) * 7.7
    let top = 0.30 + 0.56 * t - 0.46 * (1 - 0.35 * t) * (ridged(x * (0.55 + 0.2 * t) + o, 1, octaves: 6, seed: 842 + i) - 0.46)
    guard y > top - 0.004 else { continue }
    let wash = (0.16 + 0.34 * t) * exp(-(y - top) * (7.5 - 3 * t)) * (0.60 + 0.70 * fbm(x * 5 + o, y * 2.2, octaves: 5, seed: 850 + i))
    let edge = 0.10 * exp(-pow((y - top - 0.003) / 0.004, 2))
    c = mix(c, rgb(0x2E3A40), clamp(wash + edge * (0.4 + t)) * cover(top, y, 0.003))
  }
  return c
}

/// Soft clouds of colour.
func bloom(_ px: Int, _ py: Int) -> RGB {
  let x = Double(px) / h, y = Double(py) / h
  let wx = fbm(x * 0.7, y * 0.7, octaves: 2, seed: 860) - 0.5, wy = fbm(x * 0.7 + 4, y * 0.7, octaves: 2, seed: 861) - 0.5
  var c = rgb(0x24163A), total = 0.6
  for (bx, by, size, colour) in [(0.25, 0.15, 0.62, 0xF0708E), (0.95, 0.95, 0.60, 0x6A4FC8), (1.55, 0.15, 0.55, 0x3A4FB0), (2.05, 0.90, 0.60, 0xF09A78),
                                 (2.65, 0.20, 0.58, 0xB04FA0), (3.35, 0.80, 0.62, 0x3F63C8)] as [(Double, Double, Double, UInt32)] {
    let weight = exp(-pow(hypot(x + wx * 1.4 - bx, y + wy * 1.4 - by) / size, 2)) * 2.2
    c += rgb(colour) * weight
    total += weight
  }
  return c / total * 0.50
}

/// Raked sand around three stones.
let zenStones: [(x: Double, y: Double, r: Double)] = [(0.82, 0.56, 0.115), (1.06, 0.68, 0.060), (2.74, 0.42, 0.145)]

func zen(_ px: Int, _ py: Int) -> RGB {
  let x = Double(px) / h, y = Double(py) / h
  var field = 9.0
  for s in zenStones { field = min(field, hypot(x - s.x, y - s.y) - s.r) }
  let straight = y + 0.012 * sin(x * 2.2), pitch = 0.024
  let groove = sin((field < 0.21 ? field : straight) / pitch * 2 * .pi)
  let sand = rgb(0xE9E1D3) * (0.97 + 0.05 * hash(px, py, 870) + 0.04 * (fbm(x * 2, y * 2, octaves: 3, seed: 871) - 0.5))
  var c = sand * (0.955 + 0.050 * groove)
  if abs(field - 0.21) < 0.004 { c *= 0.95 }
  for s in zenStones {
    let shadow = hypot(x - s.x - s.r * 0.16, (y - s.y - s.r * 0.20)) / s.r
    c *= 1 - 0.30 * smoothstep(1.14, 0.86, shadow)
  }
  for (i, s) in zenStones.enumerated() {
    let a = atan2(y - s.y, x - s.x), d = hypot(x - s.x, y - s.y) / (s.r * (0.88 + 0.12 * noise(cos(a) * 1.4 + 4, sin(a) * 1.4 + Double(i) * 5, 872)))
    guard d < 1 else { continue }
    let z = sqrt(1 - d * d), light = clamp(0.40 - 0.45 * cos(a) * d - 0.45 * sin(a) * d + 0.35 * z)
    let rock = mix(rgb(0x6E6B64), rgb(0xB5B0A5), light) * (0.86 + 0.28 * fbm(x * 24, y * 24, octaves: 4, seed: 873))
    c = mix(c, rock, smoothstep(1, 0.975, d))
  }
  return c
}

/// Folded facets.
func origamiFacets(_ g: CGContext) {
  let size = 128.0, columns = 24, rows = 9
  func vertex(_ i: Int, _ j: Int) -> (CGPoint, Double) {
    let x = (Double(i) + (j % 2 == 0 ? 0 : 0.5) + 0.62 * (hash(i, j, 880) - 0.5)) * size - 120, y = (Double(j) + 0.62 * (hash(i, j, 881) - 0.5)) * size * 0.88 - 60
    return (CGPoint(x: x, y: y), hash(i, j, 882) * 78)
  }
  func facet(_ a: (CGPoint, Double), _ b: (CGPoint, Double), _ c: (CGPoint, Double)) {
    let u = SIMD3(b.0.x - a.0.x, b.0.y - a.0.y, b.1 - a.1), v = SIMD3(c.0.x - a.0.x, c.0.y - a.0.y, c.1 - a.1)
    var n = SIMD3(u.y * v.z - u.z * v.y, u.z * v.x - u.x * v.z, u.x * v.y - u.y * v.x)
    n = unit3(n.z < 0 ? -n : n)
    let light = clamp(dot3(n, unit3(SIMD3(-0.62, -0.55, 0.56))))
    let x = (a.0.x + b.0.x + c.0.x) / 3 / w, y = (a.0.y + b.0.y + c.0.y) / 3 / h
    var colour = mix(mix(rgb(0x17293A), rgb(0x2C3A64), x), rgb(0x6A4558), clamp(x * 1.5 - 0.75) * (1 - y * 0.6))
    colour = colour * (0.40 + 1.05 * light)
    g.setFillColor(cg(colour))
    g.setStrokeColor(cg(colour * 1.18))
    g.setLineWidth(1)
    g.beginPath()
    g.addLines(between: [a.0, b.0, c.0])
    g.closePath()
    g.drawPath(using: .fillStroke)
  }
  for j in 0 ..< rows {
    for i in 0 ..< columns {
      let a = vertex(i, j), b = vertex(i + 1, j), c = vertex(i, j + 1), d = vertex(i + 1, j + 1)
      if j % 2 == 0 { facet(a, b, c); facet(b, d, c) } else { facet(a, d, c); facet(a, b, d) }
    }
  }
}

/// Printer's dots swelling with a slow wave.
func halftone(_ px: Int, _ py: Int) -> RGB {
  let angle = 0.40, pitch = 17.0
  let u = (Double(px) * cos(angle) + Double(py) * sin(angle)) / pitch, v = (Double(py) * cos(angle) - Double(px) * sin(angle)) / pitch
  let cu = floor(u) + 0.5, cv = floor(v) + 0.5
  let x = (cu * cos(angle) - cv * sin(angle)) * pitch / h, y = (cu * sin(angle) + cv * cos(angle)) * pitch / h
  let wave = 0.5 + 0.5 * sin(x * 1.9 + 2.6 * fbm(x * 0.7, y * 0.9, octaves: 2, seed: 890) + y * 2.4)
  let radius = 0.06 + 0.42 * smoothstep(0.08, 1, wave)
  let dot = smoothstep(radius + 0.045, radius - 0.045, hypot(u - cu, v - cv))
  let colour = ramp([rgb(0x2E7C86), rgb(0x5C4A9C), rgb(0xB8487E), rgb(0xE0805E)], x / 3.6 + 0.25 * (y - 0.5))
  return mix(ramp([rgb(0x14101C), rgb(0x0B0910)], y), colour * 0.52, dot)
}

let abstractScenes: [(String, Scene)] = [
  ("silk", Scene(folds([0x070B1A, 0x14235A, 0x2E4C9C, 0x7C98D8], scale: 4.2, spread: 2.2, sheen: 2.2, gain: 0.66, diagonal: 0.62, seed: 805))),
  ("prism", Scene(prism)), ("mosaic", Scene(mosaic)), ("papercut", Scene(papercut)),
  ("bauhaus", Scene(backdrop([0x12131A, 0x12131A], seed: 830), over: bauhausTiles)),
  ("inkWash", Scene(inkWash)), ("bloom", Scene(bloom)), ("zen", Scene(zen)),
  ("origami", Scene(backdrop([0x0B1016, 0x0B1016], seed: 883), over: origamiFacets)), ("halftone", Scene(halftone)),
]
