import CoreGraphics
import Foundation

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

/// Towers with lit windows over wet streets.
let neonHorizon = 560.0

func neonTowers(_ g: CGContext) {
  for row in 0 ..< 3 {
    var dice = Dice(UInt64(600 + row))
    let body = [0x2A1C4C, 0x171031, 0x0A081B][row] as UInt32
    var x = -40.0
    while x < w + 40 {
      let width = dice.range(46, 130) * (0.8 + 0.25 * Double(row)), tall = dice.range(130, 430) * (1 - 0.22 * Double(row)) * (0.75 + 0.35 * sin(x / 420 + Double(row)))
      let top = neonHorizon - tall
      g.box(x, top, width, tall, cg(body))
      if dice.chance(0.4) { g.box(x + width * 0.22, top - 26, width * 0.56, 26, cg(body)) }
      if dice.chance(0.3) { g.box(x + width * 0.5, top - 74, 2.5, 74, cg(body)) }
      let tint: UInt32 = dice.chance(0.5) ? 0x55D8EE : dice.chance(0.5) ? 0xFF8AD0 : 0xFFD08A
      for wy in stride(from: top + 12, to: neonHorizon - 10, by: 12) {
        for wx in stride(from: x + 8, to: x + width - 8, by: 10) where dice.chance(0.23) { g.box(wx, wy, 5, 5, cg(tint, dice.range(0.10, 0.22 + 0.22 * Double(row)))) }
      }
      x += width + dice.range(-6, 22)
    }
  }
}

func neonSigns(_ g: CGContext) {
  var dice = Dice(610)
  let colours: [UInt32] = [0x38E1F0, 0xFF4FB8, 0xA45CFF, 0xFF8A4C]
  for _ in 0 ..< 34 {
    let colour = colours[dice.int(0, 3)], x = dice.range(0, w), y = dice.range(300, 520), a = dice.range(0.35, 0.8)
    if dice.chance(0.6) { g.box(x, y - dice.range(30, 100), 5, dice.range(40, 90), cg(colour, a)) } else { g.box(x, y, dice.range(26, 80), 5, cg(colour, a)) }
    // Its reflection, drawn out on the wet road.
    for k in 0 ..< 12 { g.box(x + dice.range(-7, 7), neonHorizon + 4 + Double(k) * 13, dice.range(10, 46), 2.5, cg(colour, a * 0.34 * (1 - Double(k) / 12))) }
  }
}

func neonSky(_ px: Int, _ py: Int) -> RGB {
  let x = Double(px) / h, y = Double(py) / h, line = neonHorizon / h
  if y < line {
    let haze = fbm(x * 0.8, y * 2, octaves: 4, seed: 611)
    return ramp([rgb(0x0B0A1E), rgb(0x1C1440), rgb(0x55206A), rgb(0xA8367E)], pow(y / line, 1.3)) * (0.62 + 0.45 * haze)
  }
  let d = (y - line) / (1 - line)
  return ramp([rgb(0x3A1B52), rgb(0x150F2C), rgb(0x080714)], d) * (0.6 + 0.8 * fbm(x * 3, y * 40, octaves: 3, seed: 612))
}

/// Creased foil catching every colour.
func hologram(_ px: Int, _ py: Int) -> RGB {
  let x = Double(px) / h, y = Double(py) / h
  let wx = fbm(x * 0.8, y * 0.8 + 3, octaves: 3, seed: 620), wy = fbm(x * 0.8 + 7, y * 0.8, octaves: 3, seed: 621)
  let film = fbm(x * 0.9 + 2.2 * wx, y * 0.9 + 2.2 * wy, octaves: 3, seed: 622) * 4.2 + x * 0.35
  let p = film * 2 * .pi
  let colour = RGB(0.52 + 0.42 * cos(p), 0.56 + 0.36 * cos(p + 2.2), 0.76 + 0.24 * cos(p + 4.0))
  let crease = pow(ridged(x * 1.1 + wx, y * 1.1 + wy, octaves: 3, seed: 623), 3)
  return colour * (0.14 + 0.34 * crease) + rgb(0x0B0D16) * 0.7
}

/// Stars stretched by speed.
func hyperspace(_ px: Int, _ py: Int) -> RGB {
  let x = Double(px) / h - 1.78, y = Double(py) / h - 0.5
  let r = hypot(x, y) + 0.0001, a = atan2(y, x)
  var c = mix(rgb(0x0E2350), rgb(0x02040C), smoothstep(0, 0.9, r))
  for (i, sectors) in [420.0, 900, 1500].enumerated() {
    let position = (a + .pi) / (2 * .pi) * sectors, cell = Int(floor(position)), across = abs(position - floor(position) - 0.5) * 2
    let lane = hash(cell, i, 630)
    guard lane < 0.5 else { continue }
    let start = 0.06 + 1.5 * pow(hash(cell, i, 631), 1.2), length = (0.08 + 0.75 * hash(cell, i, 632)) * (0.3 + start)
    let t = (r - start) / length
    guard t > 0, t < 1 else { continue }
    let thin = smoothstep(1, 0.1, across * max(1, r * 2 * .pi / sectors * h / 2.6))
    c += mix(rgb(0x6FA4FF), rgb(0xF2F7FF), t) * thin * t * (0.25 + 0.75 * hash(cell, i, 633)) * 0.85
  }
  return c + rgb(0xBFD8FF) * (0.75 * exp(-r * 18) + 0.20 * exp(-r * 4.5))
}

/// Containment rings around a bright core.
func reactorRings(_ g: CGContext) {
  var dice = Dice(640)
  let cx = 1.78 * h, cy = h / 2
  for k in 0 ..< 26 {
    let r = 46 + Double(k) * 48 + dice.range(-8, 8), bright = dice.range(0.14, 0.5) * exp(-r / 1100)
    var a = dice.range(0, 6)
    for _ in 0 ..< dice.int(1, 4) {
      let sweep = dice.range(0.4, 2.1)
      g.ring(cx, cy, r, cg(0x4FE3F5, bright), [1.5, 2.5, 5, 10][dice.int(0, 3)], from: a, to: a + sweep)
      a += sweep + dice.range(0.15, 0.9)
    }
    if k % 4 == 1 {
      let ticks = 60 + k * 8
      for t in 0 ..< ticks {
        let angle = Double(t) / Double(ticks) * 2 * .pi
        g.line([CGPoint(x: cx + cos(angle) * (r + 12), y: cy + sin(angle) * (r + 12)), CGPoint(x: cx + cos(angle) * (r + (t % 5 == 0 ? 26 : 19)), y: cy + sin(angle) * (r + (t % 5 == 0 ? 26 : 19)))], cg(0x4FE3F5, 0.22), 1.2)
      }
    }
    if k % 5 == 3 { g.ring(cx, cy, r + 20, cg(0xFF9D5C, 0.45), 4, from: a, to: a + 0.35) }
  }
  g.dot(cx, cy, 26, cg(0xD8FBFF, 0.9))
  g.ring(cx, cy, 44, cg(0x9AF2FF, 0.7), 5)
}

func reactorCore(_ px: Int, _ py: Int) -> RGB {
  let x = Double(px) / h - 1.78, y = Double(py) / h - 0.5, r = hypot(x, y)
  let spokes = 0.75 + 0.25 * smoothstep(0.02, 0.05, abs(sin(atan2(y, x) * 6)))
  return rgb(0x03090E) + rgb(0x1A86A0) * (0.55 * exp(-r * 3.2) + 0.12 * exp(-r * 0.9)) * spokes
}

/// Interference between three sources.
func quantum(_ px: Int, _ py: Int) -> RGB {
  let x = Double(px) / h, y = Double(py) / h
  var re = 0.0, im = 0.0
  for (sx, sy, k) in [(0.72, 0.62, 58.0), (1.95, 0.15, 58), (2.95, 0.74, 58)] {
    let r = hypot(x - sx, y - sy), a = 1 / (0.5 + r * 0.9)
    re += a * cos(r * k)
    im += a * sin(r * k)
  }
  let power = (re * re + im * im) / 5.5
  let colour = mix(rgb(0x6B4DF2), rgb(0x3FD8C8), 0.5 + 0.5 * sin(x * 2.1 + y * 1.3 + 0.8))
  return rgb(0x06050F) + rgb(0x14103A) * 0.6 + colour * pow(clamp(power), 1.5) * 0.62
}

/// A honeycomb with a few cells switched on.
func lattice(_ px: Int, _ py: Int) -> RGB {
  let size = 46.0, sx = Double(px) / size, sy = Double(py) / size
  // The nearest of two offset rectangular grids is the hexagon's centre.
  let s3 = 3.0.squareRoot()
  func near(_ ox: Double, _ oy: Double) -> (Double, Double, Int, Int) {
    let i = ((sx - ox) / s3).rounded(), j = ((sy - oy) / 3).rounded()
    return (sx - ox - i * s3, sy - oy - j * 3, Int(i) * 2 + (ox > 0 ? 1 : 0), Int(j) * 2 + (ox > 0 ? 1 : 0))
  }
  let a = near(0, 0), b = near(s3 / 2, 1.5)
  let c = hypot(a.0, a.1) < hypot(b.0, b.1) ? a : b
  let edge = s3 / 2 - max(abs(c.0), abs(c.0) / 2 + abs(c.1) * s3 / 2)
  let wave = fbm(Double(c.2) * 0.10, Double(c.3) * 0.13, octaves: 3, seed: 650), flicker = hash(c.2, c.3, 651)
  let on = smoothstep(0.50, 0.72, wave) * (0.25 + 0.75 * flicker)
  var colour = mix(rgb(0x0E171C), rgb(0x18262D), flicker * 0.7) * (0.8 + 0.3 * (c.1 / 2 * -1 + 0.5))
  colour += rgb(0x35B7C4) * on * 0.44 * (0.45 + 0.55 * smoothstep(0.75, 0, edge))
  if flicker > 0.982 { colour += rgb(0xF2A63E) * 0.42 }
  let rim = smoothstep(0.02, 0.05, edge)
  let light = smoothstep(0.12, 0.05, edge) * rim
  return mix(rgb(0x05080A), colour, rim) + rgb(0x8FE6EC) * light * (0.06 + 0.34 * on)
}

/// A surveyed landscape drawn as a mesh.
func terrainMesh(_ g: CGContext) {
  let columns = 150, rows = 46
  func point(_ i: Int, _ j: Int) -> (CGPoint, Double) {
    let depth = 1 + pow(Double(j) / Double(rows), 1.5) * 7.5, u = (Double(i) / Double(columns) - 0.5) * 34
    let height = pow(ridged(u * 0.16 + 4, depth * 0.42, octaves: 4, seed: 660), 2.4) * (0.35 + 0.65 * smoothstep(1.5, 5.5, depth))
    return (CGPoint(x: w / 2 + u / depth * 560, y: 235 + (1 - height * 2.2) * 600 / depth), height)
  }
  for j in stride(from: rows, through: 0, by: -1) {
    let line = (0 ... columns).map { point($0, j) }
    let fade = pow(1 - Double(j) / Double(rows + 6), 0.8)
    // Hide the lines behind this ridge.
    g.setFillColor(cg(0x060C0D))
    g.beginPath()
    g.addLines(between: line.map(\.0) + [CGPoint(x: line.last!.0.x, y: h + 50), CGPoint(x: line.first!.0.x, y: h + 50)])
    g.fillPath()
    for i in 0 ..< columns {
      let colour = mix(rgb(0x2E8E86), rgb(0x9CFFD8), line[i].1 * 1.5)
      g.line([line[i].0, line[i + 1].0], cg(colour, 0.20 + 0.50 * fade), 1.3)
      if j > 0 { g.line([line[i].0, point(i, j - 1).0], cg(colour, 0.10 + 0.28 * fade), 1) }
    }
  }
}

func wireframeSky(_ px: Int, _ py: Int) -> RGB {
  let x = Double(px) / h, y = Double(py) / h
  return ramp([rgb(0x060A0E), rgb(0x0B1A20), rgb(0x1B4A48)], y / 0.42) + RGB(0.8, 1, 0.95) * stars(px, py, cell: 36, density: 0.3, seed: 661) * 0.5
    + rgb(0x8AB0FF) * 0.16 * exp(-pow(hypot((x - 2.6) * 0.8, y - 0.34) / 0.35, 2))
}

/// Liquid metal reflecting a studio.
func chrome(_ px: Int, _ py: Int) -> RGB {
  let x = Double(px) / h, y = Double(py) / h
  func height(_ x: Double, _ y: Double) -> Double {
    let w1 = fbm(x * 0.55, y * 0.6, octaves: 2, seed: 670), w2 = fbm(x * 0.5 + 6, y * 0.8, octaves: 2, seed: 671)
    return 0.62 * sin((x * 0.55 + y * 0.9 + 2.4 * w1) * 4.2) + 0.38 * sin((y * 1.3 - x * 0.3 + 2.8 * w2) * 5.6)
  }
  let e = 0.003, v = height(x, y)
  let nx = (height(x + e, y) - v) / e, ny = (height(x, y + e) - v) / e
  let studio = ramp([rgb(0x07090D), rgb(0x12171F), rgb(0x3A4452), rgb(0xB4C2D2), rgb(0x2A313C), rgb(0x0D1015), rgb(0x222933), rgb(0x7E8CA0), rgb(0x10141A)],
                    0.5 + 0.075 * (ny * 0.85 + nx * 0.45))
  return studio * 0.62 + rgb(0x7C6FB0) * (0.025 * clamp(nx * 0.4))
}

/// Filaments reaching out inside a globe.
func plasma(_ px: Int, _ py: Int) -> RGB {
  let x = Double(px) / h, y = Double(py) / h
  let wx = fbm(x * 1.2, y * 1.2, octaves: 4, seed: 680) - 0.5, wy = fbm(x * 1.2 + 5, y * 1.2 + 2, octaves: 4, seed: 681) - 0.5
  var c = rgb(0x0A0412) + rgb(0x4A1670) * 0.55 * fbm(x * 0.9 + wx, y * 0.9, octaves: 4, seed: 682)
  for (i, tint) in [rgb(0xC05CFF), rgb(0x5CA8FF), rgb(0xFF6FC0)].enumerated() {
    let f = 0.85 + 0.35 * Double(i)
    let v = noise((x + 1.5 * wx) * f + Double(i) * 9, (y + 1.5 * wy) * f + 3, 684 + i)
    let d = abs(v - 0.5)
    let light = exp(-d * 210) * 0.75 + exp(-d * 34) * 0.26, patches = 0.35 + 0.9 * fbm(x * 2, y * 2, octaves: 3, seed: 688 + i)
    c += tint * (light * patches)
  }
  return c
}

let futuristicScenes: [(String, Scene)] = [
  ("synthwave", Scene(synthwave)),
  ("neonCity", Scene(neonSky, blur: 13, over: neonTowers, glow: neonSigns)),
  ("hologram", Scene(hologram)), ("hyperspace", Scene(hyperspace)),
  ("reactor", Scene(reactorCore, blur: 11, glow: reactorRings)),
  ("quantum", Scene(quantum)), ("lattice", Scene(lattice)),
  ("wireframe", Scene(wireframeSky, over: terrainMesh)),
  ("chrome", Scene(chrome)), ("plasma", Scene(plasma)),
]
