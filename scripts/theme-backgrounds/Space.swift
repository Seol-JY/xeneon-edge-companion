import CoreGraphics
import Foundation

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

func starfield(_ px: Int, _ py: Int, _ amount: Double = 1, seed: Int) -> RGB {
  let small = stars(px, py, cell: 17, density: 0.35, seed: seed) * 0.5, large = stars(px, py, cell: 120, density: 0.5, seed: seed + 5) * 0.9
  return (RGB(0.88, 0.92, 1) * small + RGB(1, 0.95, 0.88) * large) * amount
}

/// A tilted spiral with a warm core and blue arms.
func galaxy(_ px: Int, _ py: Int) -> RGB {
  let x = Double(px) / h - 2.15, y = Double(py) / h - 0.48
  let tilt = -0.32
  let u = x * cos(tilt) - y * sin(tilt), v = (x * sin(tilt) + y * cos(tilt)) / 0.46
  let r = hypot(u, v), a = atan2(v, u)
  var c = rgb(0x05050D) + starfield(px, py, seed: 400)
  let wind = a * 2 - log(r + 0.03) * 5.2 + 1.5 * (fbm(u * 3, v * 3, octaves: 4, seed: 402) - 0.5)
  let arm = pow(0.5 + 0.5 * cos(wind), 1.8)
  let lane = pow(0.5 + 0.5 * cos(wind + 1.15), 6)
  let disc = exp(-r * 2.1) * smoothstep(1.7, 0.7, r)
  let clumps = fbm(u * 9, v * 9, octaves: 5, seed: 403)
  // Held back near the core, which is bright enough to drown text on a card.
  let light = disc * (0.14 + arm * (0.35 + clumps)) * (0.55 + 0.45 * smoothstep(0.04, 0.35, r))
  c += mix(rgb(0xFFD9A8), rgb(0x7C93F0), smoothstep(0.05, 0.62, r)) * light
  c += rgb(0xE77CA8) * disc * arm * smoothstep(0.62, 0.80, clumps) * 1.1
  c *= 1 - 0.55 * lane * smoothstep(1.1, 0.3, r) * smoothstep(0.06, 0.16, r)
  c += rgb(0xFFE7C6) * (0.26 * exp(-r * 13) + 0.16 * exp(-r * 5))
  c += RGB(0.85, 0.9, 1) * stars(px, py, cell: 6, density: 0.5 * disc * arm * 2, seed: 405) * 0.5
  return c
}

/// The corona around a covered sun.
func eclipse(_ px: Int, _ py: Int) -> RGB {
  let x = Double(px) / h - 1.95, y = Double(py) / h - 0.5
  let r = hypot(x, y), a = atan2(y, x), radius = 0.235
  var c = rgb(0x050506) + starfield(px, py, 0.6, seed: 410)
  let out = max(r - radius, 0)
  let ca = cos(a), sa = sin(a)
  let rays = fbm(ca * 5 + 9, sa * 5 + out * 0.7, octaves: 5, seed: 411), fine = fbm(ca * 22, sa * 22 + out, octaves: 4, seed: 412)
  let reach = 2.2 + 4.2 * (1 - rays) + 1.4 * abs(sa)
  let streaks = 0.30 + 0.55 * rays + 0.35 * fine
  c += rgb(0xFFD8A6) * (exp(-out * reach * 1.6) * streaks * 0.62)
  c += rgb(0xFFF6E6) * exp(-out * 46) * 0.95
  let prominence = smoothstep(0.60, 0.76, fbm(ca * 8, sa * 8, octaves: 3, seed: 413))
  c += rgb(0xFF6A4A) * (exp(-out * 80) * prominence * 1.2)
  c = mix(c, rgb(0x040405), cover(-radius, -r, 0.0016))
  // The diamond ring.
  let bead = hypot(x - radius * cos(-0.72), y - radius * sin(-0.72))
  return c + rgb(0xFFF3DC) * (exp(-bead * 60) * 1.4 + exp(-bead * 11) * 0.32)
}

/// A sphere seen from afar. Returns nil outside it, else its normal (x right, y down, z to the viewer).
func sphere(_ px: Int, _ py: Int, _ cx: Double, _ cy: Double, _ radius: Double) -> (n: SIMD3<Double>, edge: Double)? {
  let x = (Double(px) / h - cx) / radius, y = (Double(py) / h - cy) / radius
  let d2 = x * x + y * y
  guard d2 < 1 else { return nil }
  return (SIMD3(x, y, sqrt(1 - d2)), smoothstep(1, 1 - 0.0045 / radius, sqrt(d2)))
}

func dot3(_ a: SIMD3<Double>, _ b: SIMD3<Double>) -> Double { (a * b).sum() }
func unit3(_ a: SIMD3<Double>) -> SIMD3<Double> { a / sqrt(dot3(a, a)) }

/// Height of a cratered plain.
func craters(_ x: Double, _ y: Double, seed: Int) -> Double {
  var e = 0.10 * fbm(x * 3, y * 3, octaves: 6, seed: seed)
  for (i, s) in [2.2, 5.0, 11.0, 23.0].enumerated() {
    let cx = Int(floor(x * s)), cy = Int(floor(y * s))
    for j in cy - 1 ... cy + 1 {
      for k in cx - 1 ... cx + 1 where hash(k, j, seed + 10 * i) < 0.55 {
        let r = 0.16 + 0.34 * hash(k, j, seed + 10 * i + 1)
        let d = hypot(x * s - Double(k) - hash(k, j, seed + 10 * i + 2), y * s - Double(j) - hash(k, j, seed + 10 * i + 3)) / r
        if d < 1.6 { e += (d < 1 ? (d * d - 1) * 0.55 + 0.16 : 0.16 * exp(-(d - 1) * 5)) * r / s * 0.85 }
      }
    }
  }
  return e
}

/// The Moon's limb filling the lower part of the picture.
func lunar(_ px: Int, _ py: Int) -> RGB {
  let cx = 1.9, cy = 2.12, radius = 1.92
  var c = rgb(0x08090A) + starfield(px, py, 0.7, seed: 420)
  guard let s = sphere(px, py, cx, cy, radius) else { return c }
  let u = s.n.x * 2.6 / (0.35 + s.n.z), v = s.n.y * 2.6 / (0.35 + s.n.z)
  let e = 0.0035
  let height = craters(u, v, seed: 421)
  let bump = SIMD3(height - craters(u + e, v, seed: 421), height - craters(u, v + e, seed: 421), 0) / e
  let n = unit3(s.n + bump * 0.85)
  let light = max(dot3(n, unit3(SIMD3(-0.80, -0.42, 0.34))), 0)
  let maria = smoothstep(0.46, 0.62, fbm(u * 0.9 + 3, v * 0.9, octaves: 4, seed: 429))
  let ground = mix(rgb(0xBDBBB4), rgb(0x77777A), maria * 0.8)
  c = mix(c, ground * (0.015 + 0.80 * pow(light, 0.85)) * 0.80, s.edge)
  return c
}

func mars(_ px: Int, _ py: Int) -> RGB {
  let cx = 2.55, cy = 0.62, radius = 0.56
  let x = Double(px) / h, y = Double(py) / h
  let out = hypot(x - cx, y - cy) - radius
  var c = rgb(0x0B0504) + rgb(0x4A1B10) * 0.5 * fbm(x * 0.8, y * 0.8, octaves: 5, seed: 430) * exp(-abs(y - 0.5 - 0.2 * x + 0.35) * 2) + starfield(px, py, 0.8, seed: 431)
  c += rgb(0xF0895A) * 0.26 * exp(-max(out, 0) * 14) * smoothstep(0.9, -0.5, (x - cx) / radius)
  guard let s = sphere(px, py, cx, cy, radius) else { return c }
  let u = atan2(s.n.x, s.n.z) * 1.4, v = asin(s.n.y) * 1.4
  let warp = fbm(u * 1.5, v * 1.5, octaves: 4, seed: 432)
  let albedo = fbm(u * 1.6 + 1.4 * warp, v * 2.2 + warp, octaves: 6, seed: 433)
  let e = 0.01
  let relief = (fbm(u * 5, v * 5, octaves: 5, seed: 434) - fbm(u * 5 + e * 5, v * 5 + e * 2, octaves: 5, seed: 434)) * 2.2
  var ground = ramp([rgb(0x5E2416), rgb(0x9E4526), rgb(0xD47643), rgb(0xE8A26E)], smoothstep(0.26, 0.72, albedo))
  ground = mix(ground, rgb(0xF4E6DC), smoothstep(0.90, 0.95, -s.n.y + 0.06 * warp))
  let light = max(dot3(s.n, unit3(SIMD3(-0.75, -0.32, 0.50))) + relief, 0)
  return mix(c, ground * (0.02 + 0.92 * light) * 0.92, s.edge)
}

func saturn(_ px: Int, _ py: Int) -> RGB {
  let cx = 2.3, cy = 0.50, radius = 0.265, tilt = -0.28
  let dx = Double(px) / h - cx, dy = Double(py) / h - cy
  let x = dx * cos(tilt) - dy * sin(tilt), y = dx * sin(tilt) + dy * cos(tilt)
  var c = rgb(0x0A0806) + starfield(px, py, 0.8, seed: 440)
  let light = unit3(SIMD3(-0.72, -0.30, 0.55))
  let r2 = hypot(x, y) / radius
  if r2 < 1 {
    let n = SIMD3(x / radius, y / radius, sqrt(1 - r2 * r2))
    let latitude = n.y * 0.95 + n.z * 0.28
    let band = fbm(latitude * 9, 1.5, octaves: 5, seed: 441) + 0.06 * fbm(x * 12, latitude * 50, octaves: 3, seed: 442)
    let cloud = ramp([rgb(0x8F6E42), rgb(0xCBA66C), rgb(0xEBD2A0), rgb(0xD9B77E)], smoothstep(0.25, 0.72, band))
    c = mix(c, cloud * (0.02 + 0.92 * max(dot3(n, light), 0)), smoothstep(1, 0.988, r2))
    // The rings' shadow.
    let shadow = abs(y - 0.045) < 0.014 ? 0.35 : 0
    c *= 1 - shadow
  }
  let flat = 0.30, rr = hypot(x, y / flat) / radius
  if rr > 1.2, rr < 2.35, y > 0 || r2 > 1 {
    let grain = fbm(rr * 42, 0.5, octaves: 4, seed: 443)
    var density = (0.35 + 0.65 * grain) * smoothstep(1.2, 1.5, rr) * smoothstep(2.35, 2.30, rr)
    density *= 1 - 0.92 * smoothstep(0.030, 0.018, abs(rr - 1.98))
    // The planet's shadow falls across the far side.
    let behind = y < 0.02 && x > 0 ? smoothstep(radius * 1.02, radius * 0.94, abs(y / flat * 0.55 + x * 0.10 + 0.02)) * smoothstep(0.1, 0.3, x) * 0.75 : 0
    c = mix(c, mix(rgb(0x9C8460), rgb(0xE9D6B0), grain) * 0.72 * (1 - behind), density * 0.90)
  }
  return c
}

/// The night side of the Earth with sunrise along its edge.
func orbit(_ px: Int, _ py: Int) -> RGB {
  let cx = 1.75, cy = 3.05, radius = 2.55
  let x = Double(px) / h, y = Double(py) / h
  let out = hypot(x - cx, y - cy) - radius, sunAngle = exp(-pow((x - 2.55) / 0.85, 2))
  var c = rgb(0x03060D) + starfield(px, py, 0.8, seed: 450) * (1 - 0.6 * sunAngle)
  if out > 0 {
    let air = exp(-out * 26) * (0.30 + 0.75 * sunAngle), line = exp(-out * 110) * (0.25 + 0.8 * sunAngle)
    c += rgb(0x3C8FE8) * air
    c += rgb(0xC8E8FF) * line
  } else if let s = sphere(px, py, cx, cy, radius) {
    let u = s.n.x * 3.2 / (0.3 + s.n.z), v = s.n.y * 3.2 / (0.3 + s.n.z)
    let land = smoothstep(0.50, 0.54, fbm(u * 0.9 + 2, v * 0.9, octaves: 6, seed: 451))
    var ground = mix(rgb(0x06162B), rgb(0x0A1C22), land)
    let cloud = smoothstep(0.48, 0.75, fbm(u * 1.5 + fbm(u, v, octaves: 3, seed: 452), v * 2.6, octaves: 6, seed: 453))
    ground = mix(ground, rgb(0x35597C), cloud * (0.35 + 0.35 * sunAngle))
    let towns = smoothstep(0.56, 0.74, fbm(u * 5, v * 5, octaves: 4, seed: 454)) * pow(noise(u * 60, v * 60, 455), 3) * land * (1 - cloud)
    ground += rgb(0xFFC27A) * towns * 1.5
    let air = exp(out * 20) * (0.22 + 0.65 * sunAngle), line = exp(out * 130) * 0.5 * sunAngle
    ground += rgb(0x4FA4F0) * air
    ground += rgb(0xDDF1FF) * line
    c = mix(c, ground, s.edge)
  }
  let sun = hypot(x - 2.55, y - (cy - sqrt(radius * radius - pow(2.55 - cx, 2))))
  return c + rgb(0xFFF2DC) * (exp(-sun * 34) * 1.1 + exp(-sun * 7) * 0.22)
}

/// A shell of gas flung out by a dead star.
func supernova(_ px: Int, _ py: Int) -> RGB {
  let x = Double(px) / h - 2.0, y = (Double(py) / h - 0.5) * 1.12
  let wx = fbm(x * 2.4 + 4, y * 2.4, octaves: 4, seed: 460) - 0.5, wy = fbm(x * 2.4, y * 2.4 + 7, octaves: 4, seed: 461) - 0.5
  let r = hypot(x + wx * 0.34, (y + wy * 0.34) * 1.0)
  var c = rgb(0x08050A) + starfield(px, py, seed: 462)
  let threads = pow(ridged(x * 4.6 + wx * 2.5, y * 4.6 + wy * 2.5, octaves: 5, seed: 463), 4)
  let shell = exp(-pow((r - 0.40) / 0.10, 2)), inner = smoothstep(0.46, 0.05, r), halo = exp(-pow(max(r - 0.35, 0) / 0.30, 2))
  let colour = ramp([rgb(0x8FD8F5), rgb(0x5C7FD8), rgb(0xD24E7A), rgb(0xFF8A56), rgb(0x8E2F2A)], r / 0.62)
  let gas = shell * (0.16 + 1.9 * threads), veil = halo * (0.12 + 0.75 * threads)
  c += colour * (gas + veil)
  c += rgb(0x4C86C8) * (inner * 0.22 * (0.5 + fbm(x * 5, y * 5, octaves: 4, seed: 464)))
  let centre = hypot(x, y)
  return c * 0.92 + rgb(0xEAF6FF) * (exp(-centre * 90) + 0.22 * exp(-centre * 14))
}

/// Granules on the Sun's limb, with flares leaving it.
func solar(_ px: Int, _ py: Int) -> RGB {
  let cx = 2.2, cy = 2.28, radius = 1.92
  let x = Double(px) / h, y = Double(py) / h
  let a = atan2(y - cy, x - cx), out = hypot(x - cx, y - cy) - radius
  guard let s = sphere(px, py, cx, cy, radius) else {
    // Streamers follow the radius; noise along them keeps their edges alive.
    let sway = 0.10 * (fbm(a * 12, out * 5, octaves: 3, seed: 470) - 0.5)
    let streamer = fbm((a + sway) * 24, out * 1.6, octaves: 5, seed: 471)
    var c = rgb(0x0E0501) + rgb(0x7A2606) * 0.30 * exp(-out * 2.2)
    let haze = exp(-out * 7) * 0.42, jets = smoothstep(0.42, 0.75, streamer) * exp(-out * 3.4) * 0.62
    c += rgb(0xD2540F) * haze
    c += rgb(0xFF8C30) * jets
    return c + rgb(0xFFC878) * (exp(-out * 70) * 0.55)
  }
  let u = s.n.x * 4.4 / (0.45 + s.n.z), v = s.n.y * 4.4 / (0.45 + s.n.z)
  let warp = fbm(u * 2, v * 2, octaves: 4, seed: 473)
  let cells = fbm(u * 15 + warp * 3, v * 15 + warp * 3, octaves: 4, seed: 474)
  let threads = ridged(u * 5 + warp * 4, v * 5 + warp * 4, octaves: 4, seed: 475)
  let active = fbm(u * 1.1 + warp, v * 1.1, octaves: 5, seed: 476)
  var c = ramp([rgb(0x5E1803), rgb(0xA83A08), rgb(0xE27418), rgb(0xFFBE58)], 0.10 + 0.50 * smoothstep(0.3, 0.75, active) + 0.50 * (cells - 0.35) + 0.22 * pow(threads, 3))
  c *= 0.56
  c += rgb(0xFFA848) * (exp(out * 34) * 0.40)
  return mix(rgb(0xB85010), c, s.edge)
}

/// Far galaxies between the stars.
func deepSpace(_ px: Int, _ py: Int) -> RGB {
  let x = Double(px) / h, y = Double(py) / h
  var c = rgb(0x020307) + rgb(0x1B2C50) * 0.55 * pow(fbm(x * 0.9 + 2, y * 1.2, octaves: 5, seed: 480), 2) + starfield(px, py, 0.9, seed: 481)
  let s = 4.0, cx = Int(floor(x * s)), cy = Int(floor(y * s))
  for j in cy - 1 ... cy + 1 {
    for i in cx - 1 ... cx + 1 where hash(i, j, 485) < 0.6 {
      let dx = x - (Double(i) + hash(i, j, 486)) / s, dy = y - (Double(j) + hash(i, j, 487)) / s, turn = hash(i, j, 488) * 3.14
      let size = 0.006 + 0.034 * pow(hash(i, j, 489), 3)
      let u = (dx * cos(turn) - dy * sin(turn)) / size, v = (dx * sin(turn) + dy * cos(turn)) / size / (0.25 + 0.7 * hash(i, j, 490))
      let r = hypot(u, v)
      guard r < 7 else { continue }
      let arms = 0.65 + 0.35 * cos(atan2(v, u) * 2 - log(r + 0.1) * 4)
      c += mix(rgb(0xF5C99A), rgb(0x8FB0F2), hash(i, j, 491)) * (exp(-r * 1.1) * arms * 0.55 + exp(-r * 5) * 0.5)
    }
  }
  return c
}

let spaceScenes: [(String, Scene)] = [
  ("nebula", Scene(nebula)), ("galaxy", Scene(galaxy)), ("eclipse", Scene(eclipse)), ("lunar", Scene(lunar)), ("mars", Scene(mars)),
  ("saturn", Scene(saturn)), ("orbit", Scene(orbit)), ("supernova", Scene(supernova)), ("solar", Scene(solar)), ("deepSpace", Scene(deepSpace)),
]
