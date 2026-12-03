import CoreGraphics
import Foundation

/// Polished stone: cloudy ground with veins of two weights.
func stone(_ ground: [UInt32], vein: UInt32, fine: UInt32, strength: Double, seed: Int) -> (Int, Int) -> RGB {
  let ground = ground.map(rgb), vein = rgb(vein), fine = rgb(fine)
  return { px, py in
    let x = Double(px) / h, y = Double(py) / h
    let u = x * 0.82 + y * 0.57, v = y * 0.82 - x * 0.57
    let wx = fbm(u * 1.1, v * 1.1, octaves: 5, seed: seed), wy = fbm(u * 1.1 + 8, v * 1.1 + 3, octaves: 5, seed: seed + 1)
    var c = ramp(ground, smoothstep(0.25, 0.75, fbm(u * 0.9 + wx * 1.4, v * 1.8 + wy * 1.4, octaves: 5, seed: seed + 2)))
    let major = 1 - abs(2 * noise(u * 0.8 + wx * 2.6, v * 1.7 + wy * 2.6, seed + 3) - 1)
    let minor = 1 - abs(2 * noise(u * 2.1 + wx * 4, v * 3.8 + wy * 4, seed + 4) - 1)
    let presence = smoothstep(0.35, 0.65, fbm(x * 1.2, y * 1.2, octaves: 2, seed: seed + 5))
    c = mix(c, vein, (pow(major, 34) * 0.85 + pow(major, 7) * 0.22) * strength * (0.4 + 0.6 * presence))
    return mix(c, fine, pow(minor, 26) * 0.5 * strength * presence)
  }
}

/// Long boards with flowing grain.
func wood(_ tones: [UInt32], boards: Double, contrast: Double, seam: Double, pores: Double, seed: Int) -> (Int, Int) -> RGB {
  let tones = tones.map(rgb)
  return { px, py in
    let x = Double(px) / h, y = Double(py) / h * boards
    let row = Int(floor(y)), v = y - floor(y)
    let shift = hash(row, 0, seed) * 40, lengthwise = x + shift
    // Rings cut at a shallow angle: long loops that close here and there.
    let bend = fbm(lengthwise * 0.55, v * 0.9 + shift, octaves: 3, seed: seed + 1)
    let rings = (v * 0.9 + bend * 2.6) * 8
    let ring = rings - floor(rings)
    let early = smoothstep(0, 0.75, ring) * smoothstep(1, 0.90, ring)
    let fibre = fbm(lengthwise * 5, v * 120 / boards + shift, octaves: 3, seed: seed + 2)
    let pore = smoothstep(0.66, 0.80, noise(lengthwise * 14, v * 420 / boards + shift, seed + 3))
    let tone = 0.22 + contrast * (early - 0.4) + 0.34 * fibre + 0.22 * (hash(row, 1, seed) - 0.4) + 0.18 * bend
    var c = ramp(tones, tone) * (1 - pores * pore)
    let joint = smoothstep(0, 0.010 * boards, v) * smoothstep(1, 1 - 0.006 * boards, v)
    c *= 1 - seam * (1 - joint)
    return c
  }
}

/// Metal with a horizontal brushed finish and soft reflections across it.
func brushed(_ tones: [UInt32], reflections: [(x: Double, width: Double, strength: Double)], seed: Int) -> (Int, Int) -> RGB {
  let tones = tones.map(rgb)
  return { px, py in
    let x = Double(px) / h, y = Double(py) / h
    let scratch = 0.5 * noise(x * 1.6, Double(py) * 0.9, seed) + 0.3 * noise(x * 5, Double(py) * 1.3, seed + 1) + 0.2 * hash(px / 60, py, seed + 2)
    var light = 0.16 + 0.10 * (1 - y)
    for r in reflections { light += r.strength * exp(-pow((x + (y - 0.5) * 0.30 - r.x) / r.width, 2)) }
    return ramp(tones, light) * (0.86 + 0.28 * scratch)
  }
}

/// A 2×2 twill under clear coat.
func carbonFiber(_ px: Int, _ py: Int) -> RGB {
  let tow = 20, i = px / tow, j = py / tow
  let u = (Double(px % tow) + 0.5) / Double(tow), v = (Double(py % tow) + 0.5) / Double(tow)
  let over = (i + j) % 4 < 2
  let across = over ? v : u, along = over ? u : v
  // Each bundle is a shallow arch that dips where the next one crosses it.
  let half = over ? (i + j) % 4 : ((i - j) % 4 + 4) % 4 % 2
  let arch = sin((along + Double(half)) / 2 * .pi)
  let strand = 0.84 + 0.16 * sin(across * 2 * .pi * 5)
  let x = Double(px) / h, y = Double(py) / h
  let gloss = exp(-pow((x * 0.75 + y * 0.9 - 1.2) / 0.50, 2)) + 0.55 * exp(-pow((x * 0.75 + y * 0.9 - 2.5) / 0.28, 2))
  let shade = (over ? 0.040 + 0.120 * arch : 0.022 + 0.045 * arch) * strand * smoothstep(0, 0.10, across) * smoothstep(1, 0.90, across)
  return RGB(0.94, 0.98, 1.04) * (0.014 + shade * (0.75 + 1.25 * gloss) + 0.018 * gloss)
}

/// Cloth hanging in soft folds. `sheen` is where the light catches, `spread` how far the folds wander.
func folds(_ tones: [UInt32], scale: Double, spread: Double, sheen: Double, gain: Double, diagonal: Double, seed: Int) -> (Int, Int) -> RGB {
  let tones = tones.map(rgb)
  func height(_ x: Double, _ y: Double) -> Double {
    let u = x * cos(diagonal) + y * sin(diagonal), v = y * cos(diagonal) - x * sin(diagonal)
    let w1 = fbm(u * 0.55, v * 0.45, octaves: 2, seed: seed), w2 = fbm(u * 0.8 + 6, v * 0.6, octaves: 2, seed: seed + 1)
    return 0.6 * sin((u + spread * w1) * scale) + 0.4 * sin((u * 1.7 + spread * 1.5 * w2 + 0.4 * v) * scale)
  }
  return { px, py in
    let x = Double(px) / h, y = Double(py) / h, e = 0.003
    let v = height(x, y)
    let nx = (height(x + e, y) - v) / e / scale, ny = (height(x, y + e) - v) / e / scale
    let facing = 0.5 + 0.42 * (nx * 0.85 + ny * 0.5)
    let rim = pow(clamp(facing), sheen)
    return ramp(tones, 0.10 + 0.22 * (v * 0.5 + 0.5) + 0.72 * rim) * gain
  }
}

/// Cast panels with tie holes.
func concrete(_ px: Int, _ py: Int) -> RGB {
  let x = Double(px) / h, y = Double(py) / h
  var tone = 0.215 + 0.070 * (fbm(x * 1.3, y * 1.3, octaves: 6, seed: 720) - 0.5) + 0.05 * (fbm(x * 9, y * 9, octaves: 4, seed: 721) - 0.5)
  tone += 0.022 * (hash(px, py, 722) - 0.5)
  tone -= 0.055 * smoothstep(0.50, 0.75, fbm(x * 7, y * 0.5, octaves: 4, seed: 723)) * (1 - y)
  let panel = 640.0, fx = Double(px).truncatingRemainder(dividingBy: panel), fy = Double(py).truncatingRemainder(dividingBy: 360)
  tone *= 1 + 0.10 * (hash(px / 640, py / 360, 724) - 0.5)
  let seam = min(min(fx, panel - fx), min(fy, 360 - fy))
  tone *= seam < 1.5 ? 0.45 : seam < 3 ? 1.12 : 1
  let hx = min(abs(fx - 110), abs(fx - 530)), hy = min(abs(fy - 80), abs(fy - 280))
  let d = hypot(hx, hy)
  tone *= d < 12 ? 0.42 + 0.02 * d : d < 14 ? 1.22 : 1
  let pit = voronoi(x * 26, y * 26, seed: 725)
  if hash(pit.cell.0, pit.cell.1, 727) < 0.20, pit.f1 < 0.02 + 0.07 * hash(pit.cell.0, pit.cell.1, 728) { tone *= 0.62 }
  let wash = 0.80 + 0.36 * exp(-pow((x - 1.0 - y * 0.5) / 0.75, 2))
  return RGB(1.0, 1.0, 0.985) * tone * wash
}

/// Green rings grown around many centres.
func malachite(_ px: Int, _ py: Int) -> RGB {
  let x = Double(px) / h, y = Double(py) / h
  let wx = fbm(x * 1.7, y * 1.7, octaves: 3, seed: 730), wy = fbm(x * 1.7 + 4, y * 1.7 + 9, octaves: 3, seed: 731)
  let v = voronoi(x * 1.55 + wx * 0.9, y * 1.55 + wy * 0.9, seed: 732)
  let d = v.f1 + 0.10 * hash(v.cell.0, v.cell.1, 734)
  let band = fbm(d * 17, hash(v.cell.0, v.cell.1, 735) * 30, octaves: 3, seed: 736), line = fbm(d * 60, 3, octaves: 2, seed: 737)
  var c = ramp([rgb(0x032A1D), rgb(0x0A4A34), rgb(0x178058), rgb(0x52B88A), rgb(0x0C5B40)], smoothstep(0.20, 0.82, band) * 0.95)
  c *= 0.78 + 0.40 * line
  c *= 0.55 + 0.45 * smoothstep(0, 0.07, v.f2 - v.f1)
  return c * 0.60
}

let materialScenes: [(String, Scene)] = [
  ("marble", Scene(stone([0xDCDCDB, 0xECECEA, 0xF7F7F5], vein: 0x8E9095, fine: 0xB59F78, strength: 0.75, seed: 700))),
  ("nero", Scene(stone([0x0A0A0C, 0x121215, 0x1B1B1F], vein: 0xC9A560, fine: 0x8B8C92, strength: 0.72, seed: 706))),
  ("walnut", Scene(wood([0x1E110A, 0x3C2315, 0x5E3A24, 0x7C5236], boards: 3, contrast: 0.36, seam: 0.75, pores: 0.18, seed: 740))),
  ("birch", Scene(wood([0xCDB48F, 0xDFCBA9, 0xECDCC0, 0xF4E8D2], boards: 4, contrast: 0.30, seam: 0.22, pores: 0.03, seed: 746))),
  ("steel", Scene(brushed([0x15181B, 0x2E343A, 0x5A636C, 0x98A3AD], reflections: [(0.7, 0.34, 0.40), (2.2, 0.55, 0.30), (3.2, 0.16, 0.22)], seed: 750))),
  ("copper", Scene(brushed([0x1C0D08, 0x4A2416, 0x8A4A2E, 0xD08A62], reflections: [(1.1, 0.45, 0.42), (2.75, 0.30, 0.32)], seed: 756))),
  ("carbonFiber", Scene(carbonFiber)),
  ("velvet", Scene(folds([0x0E0309, 0x2A0816, 0x5A1230, 0xA02A52], scale: 9.5, spread: 1.3, sheen: 3.2, gain: 0.80, diagonal: 0.10, seed: 760))),
  ("concrete", Scene(concrete)), ("malachite", Scene(malachite)),
]
