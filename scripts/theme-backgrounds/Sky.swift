import CoreGraphics
import Foundation

/// Clouds lit from below or above over a vertical gradient. `lit` and `shade` colour them, `sun` is
/// the light's place and `stretch` flattens them into streaks.
func cloudscape(_ sky: [UInt32], lit: UInt32, shade: UInt32, sun: (x: Double, y: Double), amount: Double, stretch: Double = 2.6,
                glow: UInt32, strength: Double = 0.4, gain: Double = 1, seed: Int) -> (Int, Int) -> RGB {
  let stops = sky.map(rgb), lit = rgb(lit), shade = rgb(shade), glow = rgb(glow)
  return { px, py in
    let x = Double(px) / h, y = Double(py) / h
    var c = ramp(stops, y)
    let near = hypot((x - sun.x) * 0.6, y - sun.y)
    c += glow * strength * exp(-near * 3.2)
    let wx = fbm(x * 0.9, y * stretch * 0.7, octaves: 3, seed: seed)
    func density(_ x: Double, _ y: Double) -> Double { fbm(x * 0.95 + 0.8 * wx, y * stretch + 0.5 * wx, octaves: 6, seed: seed + 7) }
    let d = density(x, y)
    let cloud = smoothstep(0.62 - 0.22 * amount, 0.84 - 0.16 * amount, d)
    // Less cloud towards the sun means that side is lit.
    let dx = (sun.x - x), dy = (sun.y - y), length = max(hypot(dx, dy), 0.05)
    let toward = density(x + dx / length * 0.035, y + dy / length * 0.035)
    let light = clamp(0.45 + (d - toward) * 7) * (0.55 + 0.45 * exp(-near * 0.9))
    c = mix(c, mix(shade, lit, light), cloud * 0.9)
    return c * gain
  }
}

/// Moonlit banks of cloud around a full moon.
func moonlight(_ px: Int, _ py: Int) -> RGB {
  let x = Double(px) / h, y = Double(py) / h
  let mx = 2.55, my = 0.30, radius = 0.115
  let d = hypot(x - mx, y - my)
  var c = ramp([rgb(0x0B1420), rgb(0x14202F), rgb(0x0A111B)], y)
  c += RGB(0.9, 0.95, 1) * stars(px, py, cell: 34, density: 0.35, seed: 301) * 0.5
  c += rgb(0x9DB6D6) * 0.34 * exp(-max(d - radius, 0) * 4.6)
  let sea = fbm((x - mx) * 9 + 4, (y - my) * 9 + 2, octaves: 4, seed: 302)
  c = mix(c, rgb(0xDCE4EC) * (0.74 + 0.36 * sea), cover(-radius, -d, 0.002) * 0.92)
  let wx = fbm(x * 0.8, y * 2, octaves: 3, seed: 303)
  let cloud = smoothstep(0.47, 0.74, fbm(x * 0.8 + wx, y * 3.0 + 0.5 * wx, octaves: 6, seed: 304) + 0.16 * (y - 0.45))
  let edge = cloud * (1 - cloud) * 4
  c = mix(c, rgb(0x16202E), cloud * 0.88)
  c += rgb(0x9FB7D4) * edge * 0.32 * exp(-d * 1.5)
  return c
}

/// The Milky Way standing over a dark ridge.
func starlight(_ px: Int, _ py: Int) -> RGB {
  let x = Double(px) / h, y = Double(py) / h
  var c = ramp([rgb(0x04060F), rgb(0x0A1026), rgb(0x1B2147), rgb(0x2E2C55)], y)
  let along = (x - 1.9) * 0.82 + (y - 0.3) * 0.57, across = (y - 0.3) * 0.82 - (x - 1.9) * 0.57 + 0.16 * (fbm(x * 1.2, y * 1.2, octaves: 3, seed: 310) - 0.5)
  let band = exp(-pow(across / 0.23, 2)) * exp(-pow(along / 1.9, 2))
  let gas = fbm(x * 2.6, y * 2.6, octaves: 6, seed: 311)
  let dust = smoothstep(0.44, 0.64, fbm(along * 1.8, across * 6, octaves: 5, seed: 312)) * exp(-pow(across / 0.10, 2))
  c += mix(rgb(0x5C6FC0), rgb(0xD9B5C8), clamp(exp(-pow(across / 0.10, 2)))) * band * (0.15 + 0.85 * gas) * 0.62 * (1 - 0.75 * dust)
  let glitter = stars(px, py, cell: 9, density: 0.10 + 0.55 * band, seed: 313) * 0.50 + stars(px, py, cell: 28, density: 0.45, seed: 316) * 0.8
  c += RGB(0.92, 0.94, 1) * glitter * (1 - 0.5 * dust)
  let far = 0.86 - 0.17 * ridged(x * 0.9, 1, octaves: 6, seed: 318)
  let near = 1.00 - 0.15 * fbm(x * 1.9 + 8, 2, octaves: 6, seed: 319)
  c = mix(c, rgb(0x12152C), cover(far, y))
  return mix(c, rgb(0x05060E), cover(near, y))
}

func lightning(_ g: CGContext) {
  var dice = Dice(5)
  func bolt(_ start: CGPoint, _ angle: Double, _ length: Double, _ width: Double, _ alpha: Double, _ depth: Int) {
    var points = [start], p = start, a = angle
    let steps = Int(length / 11)
    for i in 0 ..< steps {
      a = angle + dice.range(-0.75, 0.75)
      p = CGPoint(x: p.x + cos(a) * 11, y: p.y + sin(a) * 11)
      points.append(p)
      if depth < 3, dice.chance(0.09) { bolt(p, angle + dice.range(0.35, 0.9) * (dice.chance(0.5) ? 1 : -1), (length - Double(i) * 11) * 0.5, width * 0.5, alpha * 0.55, depth + 1) }
    }
    g.line(points, cg(0xCFC9FF, alpha), width)
  }
  bolt(CGPoint(x: 1800, y: -10), 1.62, 820, 3.2, 0.95, 0)
  bolt(CGPoint(x: 520, y: -10), 1.45, 560, 1.8, 0.40, 1)
}

/// Street lights through a wet window.
func rainGlass(_ px: Int, _ py: Int) -> RGB {
  let x = Double(px) / h, y = Double(py) / h
  var c = ramp([rgb(0x0B171E), rgb(0x14272F), rgb(0x1B323A), rgb(0x0C171C)], y)
  c *= 0.8 + 0.45 * fbm(x * 1.3, y * 2, octaves: 4, seed: 320)
  return c
}

func rainLights(_ g: CGContext) {
  var dice = Dice(44)
  let colours: [UInt32] = [0xF2A65A, 0xE8C27A, 0x6FB7C9, 0xD86A55, 0x8FC7B8]
  for _ in 0 ..< 90 {
    let r = dice.range(14, 46), y = h * (0.46 + 0.2 * (dice.unit() + dice.unit() - 1)), x = dice.range(0, w)
    let colour = colours[dice.int(0, 4)], a = dice.range(0.08, 0.26)
    g.dot(x, y, r, cg(colour, a))
    g.ring(x, y, r - 1, cg(colour, a * 0.6), 2)
  }
}

func rainStreaks(_ g: CGContext) {
  var dice = Dice(45)
  for _ in 0 ..< 1500 {
    let x = dice.range(0, w), y = dice.range(0, h), r = 0.8 + 3.4 * pow(dice.unit(), 4)
    g.dot(x, y, r, cg(0x071015, 0.5))
    g.dot(x - r * 0.15, y + r * 0.2, r * 0.72, cg(0xA7C9D2, 0.28))
    g.dot(x - r * 0.3, y - r * 0.35, r * 0.25, cg(0xF0FAFC, 0.6))
  }
  for _ in 0 ..< 46 {
    var x = dice.range(0, w), y = dice.range(-100, h * 0.8)
    var points = [CGPoint(x: x, y: y)]
    for _ in 0 ..< dice.int(10, 46) {
      x += dice.range(-1.3, 1.3)
      y += 8
      points.append(CGPoint(x: x, y: y))
    }
    g.line(points, cg(0x9FC6D0, 0.12), dice.range(2, 4))
    g.dot(x, y, 4.6, cg(0xB9D9E0, 0.45))
    g.dot(x - 1.2, y - 1.6, 1.3, cg(0xFFFFFF, 0.75))
  }
}

/// A pine wood in falling snow.
func snowfall(_ px: Int, _ py: Int) -> RGB {
  let x = Double(px) / h, y = Double(py) / h
  var c = ramp([rgb(0x22313F), rgb(0x40566A), rgb(0x64809A)], y * 1.3)
  let layers = 5
  for i in 0 ..< layers {
    let t = Double(i) / Double(layers - 1), spacing = 0.018 + 0.085 * t * t
    let base = 0.44 + 0.50 * t - 0.16 * (1 - 0.4 * t) * (fbm(x * 0.8 + Double(i) * 3.7, 1, octaves: 3, seed: 330 + i) - 0.4)
    var top = base
    for k in -2 ... 2 {
      let cell = Int(floor(x / spacing)) + k
      let centre = (Double(cell) + 0.2 + 0.6 * hash(cell, i, 335)) * spacing, tall = spacing * (1.5 + 2.4 * hash(cell, i, 336))
      // Boughs: the outline steps outwards tier by tier.
      let down = abs(x - centre) / spacing * tall * 2.0, tier = tall * 0.13
      top = min(top, base - tall + down - 0.45 * tier * (down / tier).truncatingRemainder(dividingBy: 1))
    }
    let pine = ramp([rgb(0x54708A), rgb(0x3B5268), rgb(0x273A4B), rgb(0x162430), rgb(0x0B131B)], t)
    let mist = smoothstep(0, 0.16, y - base) * (1 - t) * 0.65
    // Snow lies along the upper edge of the boughs.
    let lying = exp(-(y - top) * (260 - 130 * t)) * (0.30 + 0.25 * t)
    c = mix(c, mix(mix(pine, rgb(0xC3D8E6), lying), rgb(0x7A97AE), mist), cover(top, y))
  }
  return c * 0.82
}

func snowflakes(_ g: CGContext) {
  var dice = Dice(50)
  for _ in 0 ..< 1500 {
    let near = pow(dice.unit(), 6)
    g.dot(dice.range(0, w), dice.range(0, h), 0.8 + 5.5 * near, cg(0xEAF4FB, 0.20 + 0.5 * (1 - near) * dice.unit()))
  }
}

let skyScenes: [(String, Scene)] = [
  ("dawn", Scene(cloudscape([0x241D42, 0x54386A, 0xA85C74, 0xE89478], lit: 0xF0A58C, shade: 0x5A3A5E, sun: (1.2, 1.02), amount: 0.75,
                            stretch: 3.4, glow: 0xFFB088, strength: 0.35, gain: 0.72, seed: 340))),
  ("azure", Scene(cloudscape([0x8FC3EE, 0xB7D9F3, 0xE2F0F9], lit: 0xFFFFFF, shade: 0xD3E3F0, sun: (2.9, -0.1), amount: 0.75,
                             stretch: 2.2, glow: 0xFFFFFF, strength: 0.12, seed: 350))),
  ("overcast", Scene(cloudscape([0xCBD2D9, 0xD9DEE3, 0xE6E9EB], lit: 0xF4F6F7, shade: 0xC2C9D0, sun: (1.8, -0.4), amount: 1.5,
                                stretch: 2.4, glow: 0xFFFFFF, strength: 0.08, seed: 360))),
  ("goldenHour", Scene(cloudscape([0x39405E, 0x8A6250, 0xD48E3E, 0xF5B95A], lit: 0xFFC873, shade: 0x6A4640, sun: (2.5, 0.80), amount: 0.8,
                                  stretch: 4.2, glow: 0xFFD27A, strength: 0.5, gain: 0.68, seed: 370))),
  ("dusk", Scene(cloudscape([0x121936, 0x2C2C5E, 0x643F78, 0xA85678], lit: 0xD06E8C, shade: 0x2A2450, sun: (0.7, 1.1), amount: 0.8,
                            stretch: 4.6, glow: 0xF080A0, strength: 0.25, gain: 0.78, seed: 380))),
  ("moonlight", Scene(moonlight)), ("starlight", Scene(starlight)),
  ("storm", Scene(cloudscape([0x141823, 0x262B3A, 0x3B3F55, 0x20222E], lit: 0x585D78, shade: 0x12151E, sun: (2.48, 0.25), amount: 1.5,
                             stretch: 2.0, glow: 0x8F88D8, strength: 0.30, gain: 0.9, seed: 390), blur: 16, glow: lightning)),
  ("rain", Scene(rainGlass, blur: 7, over: rainStreaks, glow: rainLights)),
  ("snowfall", Scene(snowfall, over: snowflakes)),
]
