import CoreGraphics
import Foundation

/// A plain backdrop for vector scenes: a vertical gradient with slow unevenness.
func backdrop(_ stops: [UInt32], uneven: Double = 0.25, seed: Int) -> (Int, Int) -> RGB {
  let stops = stops.map(rgb)
  return { px, py in
    let x = Double(px) / h, y = Double(py) / h
    return ramp(stops, y) * (1 - uneven / 2 + uneven * fbm(x * 1.1, y * 1.1, octaves: 3, seed: seed))
  }
}

/// Copper traces with 45° bends running between vias and chips.
func circuitTraces(_ g: CGContext) {
  var dice = Dice(501)
  let pitch = 20.0, columns = Int(w / pitch) + 1, rows = Int(h / pitch) + 1
  var used = [Bool](repeating: false, count: (columns + 1) * (rows + 1))
  func index(_ i: Int, _ j: Int) -> Int { j * (columns + 1) + i }
  func free(_ i: Int, _ j: Int) -> Bool { i >= 0 && j >= 0 && i <= columns && j <= rows && !used[index(i, j)] }
  func at(_ i: Int, _ j: Int) -> CGPoint { CGPoint(x: Double(i) * pitch, y: Double(j) * pitch) }
  // Chips first, so the traces run round them.
  for (ci, cj, cw, ch) in [(16, 10, 10, 10), (46, 20, 14, 8), (74, 6, 8, 8), (98, 18, 12, 12), (116, 5, 6, 6)] {
    for j in cj - 1 ... cj + ch + 1 { for i in ci - 1 ... ci + cw + 1 where free(i, j) { used[index(i, j)] = true } }
    let frame = CGRect(x: Double(ci) * pitch, y: Double(cj) * pitch, width: Double(cw) * pitch, height: Double(ch) * pitch)
    for k in 0 ... cw where k % 1 == 0 {
      g.box(frame.minX + Double(k) * pitch - 3, frame.minY - 12, 6, 12, cg(0xC9A65E, 0.5))
      g.box(frame.minX + Double(k) * pitch - 3, frame.maxY, 6, 12, cg(0xC9A65E, 0.5))
    }
    for k in 0 ... ch {
      g.box(frame.minX - 12, frame.minY + Double(k) * pitch - 3, 12, 6, cg(0xC9A65E, 0.5))
      g.box(frame.maxX, frame.minY + Double(k) * pitch - 3, 12, 6, cg(0xC9A65E, 0.5))
    }
    g.setFillColor(cg(0x07130F))
    g.addPath(CGPath(roundedRect: frame.insetBy(dx: -4, dy: -4), cornerWidth: 5, cornerHeight: 5, transform: nil))
    g.fillPath()
    g.setStrokeColor(cg(0x2F6B55, 0.7))
    g.setLineWidth(1.5)
    g.stroke(frame.insetBy(dx: 6, dy: 6))
    g.dot(frame.minX + 20, frame.minY + 20, 4, cg(0x2F6B55, 0.8))
  }
  let steps = [(1, 0), (1, 1), (0, 1), (-1, 1), (-1, 0), (-1, -1), (0, -1), (1, -1)]
  for _ in 0 ..< 1500 {
    var i = dice.int(0, columns), j = dice.int(0, rows)
    guard free(i, j) else { continue }
    var heading = dice.int(0, 7)
    var points = [at(i, j)]
    used[index(i, j)] = true
    for _ in 0 ..< dice.int(6, 40) {
      let options = dice.chance(0.80) ? [heading] : [(heading + 1) % 8, (heading + 7) % 8]
      guard let next = options.first(where: { free(i + steps[$0].0, j + steps[$0].1) }) ?? [(heading + 1) % 8, (heading + 7) % 8].first(where: { free(i + steps[$0].0, j + steps[$0].1) }) else { break }
      heading = next
      i += steps[heading].0
      j += steps[heading].1
      used[index(i, j)] = true
      points.append(at(i, j))
    }
    guard points.count > 3 else { continue }
    g.line(points, cg(0x1E5E49, 0.9), 4)
    g.line(points, cg(0x2E8466, 0.55), 1.5)
    for end in [points.first!, points.last!] {
      g.dot(end.x, end.y, 6, cg(0xB8985A, 0.75))
      g.dot(end.x, end.y, 2.6, cg(0x04110D))
    }
  }
}

func circuitSignals(_ g: CGContext) {
  var dice = Dice(502)
  for _ in 0 ..< 34 {
    let x = (dice.range(0, w) / 20).rounded() * 20, y = (dice.range(0, h) / 20).rounded() * 20
    g.dot(x, y, 3, cg(0x7DFFC8, dice.range(0.3, 0.8)))
  }
}

/// A drafting sheet: fine grid, a gear train, sections and dimension lines.
func blueprintDrawing(_ g: CGContext) {
  func ink(_ a: Double) -> CGColor { cg(0xCFE4FF, a) }
  for i in 0 ... Int(w / 24) { g.line([CGPoint(x: Double(i) * 24, y: 0), CGPoint(x: Double(i) * 24, y: h)], ink(i % 5 == 0 ? 0.11 : 0.045), 1) }
  for j in 0 ... Int(h / 24) { g.line([CGPoint(x: 0, y: Double(j) * 24), CGPoint(x: w, y: Double(j) * 24)], ink(j % 5 == 0 ? 0.11 : 0.045), 1) }
  func gear(_ x: Double, _ y: Double, _ radius: Double, _ teeth: Int, _ turn: Double) {
    var points: [CGPoint] = []
    for k in 0 ... teeth * 4 {
      let a = (Double(k) - 0.5) / Double(teeth * 4) * 2 * .pi + turn, r = k % 4 < 2 ? radius + 9 : radius - 9
      points.append(CGPoint(x: x + cos(a) * r, y: y + sin(a) * r))
    }
    g.line(points, ink(0.42), 2)
    g.ring(x, y, radius * 0.72, ink(0.25), 1.5)
    g.ring(x, y, radius * 0.24, ink(0.40), 2)
    for k in 0 ..< 6 {
      let a = Double(k) * .pi / 3 + turn
      g.ring(x + cos(a) * radius * 0.48, y + sin(a) * radius * 0.48, radius * 0.13, ink(0.30), 1.5)
    }
    g.setLineDash(phase: 0, lengths: [18, 5, 4, 5])
    g.line([CGPoint(x: x - radius - 40, y: y), CGPoint(x: x + radius + 40, y: y)], ink(0.22), 1)
    g.line([CGPoint(x: x, y: y - radius - 40), CGPoint(x: x, y: y + radius + 40)], ink(0.22), 1)
    g.ring(x, y, radius, ink(0.18), 1)
    g.setLineDash(phase: 0, lengths: [])
  }
  gear(420, 350, 190, 38, 0)
  gear(730, 460, 120, 24, 0.10)
  gear(905, 300, 92, 18, 0.05)
  func dimension(_ a: CGPoint, _ b: CGPoint) {
    g.line([a, b], ink(0.35), 1.2)
    let angle = atan2(b.y - a.y, b.x - a.x)
    for (p, s) in [(a, 1.0), (b, -1.0)] {
      for k in [-0.3, 0.3] { g.line([p, CGPoint(x: p.x + cos(angle + k) * 14 * s, y: p.y + sin(angle + k) * 14 * s)], ink(0.35), 1.2) }
    }
  }
  dimension(CGPoint(x: 221, y: 600), CGPoint(x: 619, y: 600))
  dimension(CGPoint(x: 1060, y: 208), CGPoint(x: 1060, y: 392))
  // A stepped shaft in section.
  var x = 1260.0
  for (length, half) in [(90.0, 34.0), (150, 58), (60, 92), (240, 70), (120, 46), (90, 28)] {
    let frame = CGRect(x: x, y: 360 - half, width: length, height: half * 2)
    g.saveGState()
    g.clip(to: frame)
    for k in stride(from: -200.0, to: 400, by: 13) { g.line([CGPoint(x: x + k, y: 360 + half), CGPoint(x: x + k + half * 2, y: 360 - half)], ink(0.12), 1) }
    g.restoreGState()
    g.setStrokeColor(ink(0.42))
    g.setLineWidth(2)
    g.stroke(frame)
    x += length
  }
  g.setLineDash(phase: 0, lengths: [18, 5, 4, 5])
  g.line([CGPoint(x: 1210, y: 360), CGPoint(x: 2060, y: 360)], ink(0.3), 1)
  g.setLineDash(phase: 0, lengths: [])
  dimension(CGPoint(x: 1260, y: 520), CGPoint(x: 2010, y: 520))
  dimension(CGPoint(x: 1500, y: 220), CGPoint(x: 1560, y: 220))
  // A bolt circle.
  for r in [150.0, 118, 52] { g.ring(2270, 340, r, ink(r == 118 ? 0.2 : 0.42), r == 118 ? 1 : 2) }
  for k in 0 ..< 8 { g.ring(2270 + cos(Double(k) * .pi / 4) * 118, 340 + sin(Double(k) * .pi / 4) * 118, 15, ink(0.38), 1.8) }
  g.setStrokeColor(ink(0.25))
  g.setLineWidth(2)
  g.stroke(CGRect(x: 20, y: 20, width: w - 40, height: h - 40))
}

/// Waveforms on a graticule.
func scopeGrid(_ g: CGContext) {
  for i in 0 ... 32 { g.line([CGPoint(x: Double(i) * 80, y: 0), CGPoint(x: Double(i) * 80, y: h)], cg(0x3C8F62, 0.20), 1) }
  for j in 0 ... 9 { g.line([CGPoint(x: 0, y: Double(j) * 80), CGPoint(x: w, y: Double(j) * 80)], cg(0x3C8F62, 0.20), 1) }
  for i in 0 ... 160 { g.line([CGPoint(x: Double(i) * 16, y: 355), CGPoint(x: Double(i) * 16, y: 365)], cg(0x3C8F62, 0.35), 1) }
}

func scopeTraces(_ g: CGContext) {
  func trace(_ colour: UInt32, _ alpha: Double, _ width: Double, _ f: (Double) -> Double) {
    g.line(stride(from: -4.0, through: w + 4, by: 3).map { CGPoint(x: $0, y: f($0)) }, cg(colour, alpha), width)
  }
  trace(0x5CF09A, 0.60, 2.6) { 360 + 190 * sin($0 / 96) * (0.35 + 0.65 * pow(sin($0 / 815), 2)) }
  trace(0x5CF09A, 0.16, 1.6) { 360 + 190 * sin($0 / 96 + 0.35) * (0.35 + 0.65 * pow(sin($0 / 815 + 0.1), 2)) }
  trace(0x58D4E0, 0.42, 2) { 210 + 60 * sin($0 / 41) * exp(-($0.truncatingRemainder(dividingBy: 640)) / 190) }
  trace(0xD9E36A, 0.30, 2) { 575 + (sin($0 / 70) + sin($0 / 70 * 3) / 3 + sin($0 / 70 * 5) / 5 + sin($0 / 70 * 7) / 7) * 46 }
}

/// Darkens every third line, like a tube screen, and the corners.
func tube(_ stops: [UInt32], seed: Int) -> (Int, Int) -> RGB {
  let base = backdrop(stops, uneven: 0.15, seed: seed)
  return { px, py in
    let x = Double(px) / w - 0.5, y = Double(py) / h - 0.5
    return base(px, py) * (py % 3 == 0 ? 0.80 : 1.06) * (1.25 - 1.5 * (x * x + y * y * 0.8))
  }
}

/// Lines of a listing on an amber monitor, as blocks rather than real text.
func amberListing(_ g: CGContext) {
  var dice = Dice(510)
  for column in 0 ..< 3 {
    var indent = 0
    for row in 0 ..< 32 {
      let left = 60.0 + Double(column) * 850, y = 18 + Double(row) * 22
      g.box(left, y, 22, 9, cg(0xFFAA33, 0.16))
      guard !dice.chance(0.14) else { indent = max(indent - 1, 0); continue }
      indent = min(max(indent + dice.int(-1, 1), 0), 4)
      var x = left + 46 + Double(indent) * 28
      for _ in 0 ..< dice.int(2, 7) {
        let length = Double(dice.int(2, 9)) * 11
        guard x + length < left + 760 else { break }
        g.box(x, y, length, 9, cg(0xFFAE3C, [0.20, 0.30, 0.48][dice.int(0, 2)]))
        x += length + 13
      }
    }
  }
}

/// An aisle of racks seen from the front, with their status lights.
func racks(_ g: CGContext) {
  for r in 0 ..< 13 {
    let x = 14.0 + Double(r) * 196
    g.box(x, 0, 180, h, cg(0x0C131D))
    g.box(x, 0, 2, h, cg(0x27384E, 0.8))
    g.box(x + 178, 0, 2, h, cg(0x03060A))
    for u in 0 ..< 23 {
      let y = 8 + Double(u) * 31
      g.box(x + 10, y, 160, 26, cg(hash(r, u, 520) < 0.12 ? 0x070B11 : 0x131D2A))
      g.box(x + 10, y, 160, 1, cg(0x2C3E55, 0.8))
      if hash(r, u, 521) < 0.6 { for k in 0 ..< 14 { g.box(x + 66 + Double(k) * 7, y + 8, 4, 10, cg(0x070B11)) } }
    }
  }
}

func rackLights(_ g: CGContext) {
  for r in 0 ..< 13 {
    let x = 14.0 + Double(r) * 196
    for u in 0 ..< 23 where hash(r, u, 520) >= 0.12 {
      let y = 21 + Double(u) * 31
      for k in 0 ..< 5 where hash(r * 8 + k, u, 522) < 0.62 {
        let pick = hash(r * 8 + k, u, 523)
        g.dot(x + 20 + Double(k) * 8, y, 2.6, cg(pick < 0.62 ? 0x5CBCFF : pick < 0.93 ? 0x5CF0B4 : 0xFFB04C, 0.5 + 0.5 * hash(r, u * 8 + k, 524)))
      }
    }
    g.box(x - 12, 0, 6, h, cg(0x3C92E8, 0.50))
  }
}

/// Strands of light fanning out of a bundle.
func fiberStrands(_ g: CGContext) {
  var dice = Dice(530)
  let colours: [UInt32] = [0x4F7CFF, 0x6EA8FF, 0x9A6CFF, 0xE06AD0, 0x4FD0F0]
  for _ in 0 ..< 150 {
    let spread = dice.range(-1, 1), colour = colours[dice.int(0, 4)]
    let start = CGPoint(x: -40, y: 560 + spread * 46), end = CGPoint(x: dice.range(1300, 2620), y: 330 + spread * 430 + dice.range(-40, 40))
    let p1 = CGPoint(x: 620, y: 600 + spread * 60), p2 = CGPoint(x: end.x * 0.66, y: 220 + spread * 210)
    let points = (0 ... 80).map { i -> CGPoint in
      let t = Double(i) / 80, s = 1 - t
      return CGPoint(x: s * s * s * start.x + 3 * s * s * t * p1.x + 3 * s * t * t * p2.x + t * t * t * end.x,
                     y: s * s * s * start.y + 3 * s * s * t * p1.y + 3 * s * t * t * p2.y + t * t * t * end.y)
    }
    g.line(points, cg(colour, dice.range(0.06, 0.24)), dice.range(1, 2.4))
    g.dot(end.x, end.y, dice.range(1.8, 4.6), cg(colour, 0.85))
    g.dot(end.x, end.y, 1.4, cg(0xFFFFFF, 0.7))
  }
}

/// The floorplan of a chip under a microscope.
func dieShot(_ g: CGContext) {
  var dice = Dice(541)
  let colours: [UInt32] = [0x4A3A63, 0x35506A, 0x6A4660, 0x3B5F58, 0x6B5A3E, 0x2E3550, 0x573E70]
  func block(_ r: CGRect, _ depth: Int) {
    if depth > 0, max(r.width, r.height) > 70, !(depth < 4 && dice.chance(0.16)) {
      let cut = dice.range(0.3, 0.7), gap = Double(depth) * 0.9 + 1
      if r.width > r.height * dice.range(0.7, 1.4) {
        block(CGRect(x: r.minX, y: r.minY, width: r.width * cut - gap, height: r.height), depth - 1)
        block(CGRect(x: r.minX + r.width * cut + gap, y: r.minY, width: r.width * (1 - cut) - gap, height: r.height), depth - 1)
      } else {
        block(CGRect(x: r.minX, y: r.minY, width: r.width, height: r.height * cut - gap), depth - 1)
        block(CGRect(x: r.minX, y: r.minY + r.height * cut + gap, width: r.width, height: r.height * (1 - cut) - gap), depth - 1)
      }
      return
    }
    let colour = rgb(colours[dice.int(0, colours.count - 1)]) * dice.range(0.55, 1.0)
    g.box(r.minX, r.minY, r.width, r.height, cg(colour))
    // Memory arrays are ruled in both directions, logic only in one.
    let pitch = [5.0, 7, 10][dice.int(0, 2)], across = dice.chance(0.6)
    for x in stride(from: r.minX + pitch, to: r.maxX, by: pitch) { g.box(x, r.minY, 1, r.height, cg(colour * 1.35, 0.55)) }
    if across { for y in stride(from: r.minY + pitch * 2, to: r.maxY, by: pitch * 2) { g.box(r.minX, y, r.width, 2, cg(colour * 0.55, 0.8)) } }
    g.setStrokeColor(cg(colour * 1.5, 0.5))
    g.setLineWidth(1)
    g.stroke(r.insetBy(dx: 0.5, dy: 0.5))
  }
  block(CGRect(x: 26, y: 26, width: w - 52, height: h - 52), 8)
  for x in stride(from: 8.0, to: w, by: 22) { for y in [5.0, h - 17] { g.box(x, y, 12, 12, cg(0x8E7A4E, 0.7)) } }
}

/// Range rings, a sweep and a few contacts.
func radarSweep(_ px: Int, _ py: Int) -> RGB {
  let x = Double(px) / h - 1.78, y = Double(py) / h - 0.5
  let r = hypot(x, y), a = atan2(y, x)
  var c = ramp([rgb(0x072221), rgb(0x041413), rgb(0x030D0D)], r / 1.6)
  var behind = (-0.62 - a).truncatingRemainder(dividingBy: 2 * .pi)
  if behind < 0 { behind += 2 * .pi }
  c += rgb(0x36C9A8) * exp(-behind * 1.9) * 0.40 * smoothstep(1.75, 0.2, r)
  let land = fbm(x * 1.5 + 6, y * 1.5 + 3, octaves: 6, seed: 550)
  c += rgb(0x2E9C86) * exp(-pow((land - 0.53) / 0.004, 2)) * 0.45
  c += rgb(0x0E4A42) * smoothstep(0.53, 0.56, land) * 0.45
  return c
}

func radarMarks(_ g: CGContext) {
  let cx = 1.78 * h, cy = h / 2
  for k in 1 ... 8 { g.ring(cx, cy, Double(k) * 165, cg(0x4FE0C4, k % 2 == 0 ? 0.26 : 0.14), k % 2 == 0 ? 1.6 : 1) }
  for k in 0 ..< 72 {
    let a = Double(k) * .pi / 36, inner = k % 6 == 0 ? 0.0 : 318.0
    g.line([CGPoint(x: cx + cos(a) * inner, y: cy + sin(a) * inner), CGPoint(x: cx + cos(a) * (k % 6 == 0 ? 1500 : 330), y: cy + sin(a) * (k % 6 == 0 ? 1500 : 330))], cg(0x4FE0C4, k % 6 == 0 ? 0.10 : 0.28), 1)
  }
  g.line([CGPoint(x: cx, y: cy), CGPoint(x: cx + cos(-0.62) * 1500, y: cy + sin(-0.62) * 1500)], cg(0x8CFFE6, 0.6), 2)
  var dice = Dice(551)
  for _ in 0 ..< 22 {
    let a = dice.range(-3.1, 3.1), r = dice.range(110, 1150)
    let x = cx + cos(a) * r, y = cy + sin(a) * r
    g.dot(x, y, dice.range(2.5, 5), cg(0xA8FFE0, dice.range(0.35, 0.95)))
    if dice.chance(0.4) { g.setStrokeColor(cg(0xB4E86C, 0.5)); g.setLineWidth(1.2); g.stroke(CGRect(x: x - 11, y: y - 11, width: 22, height: 22)) }
  }
}

/// Nodes joined to their neighbours.
func networkGraph(_ g: CGContext) {
  var dice = Dice(560)
  var nodes: [(x: Double, y: Double, size: Double)] = []
  while nodes.count < 230 {
    let x = dice.range(-60, w + 60), y = dice.range(-60, h + 60)
    if nodes.allSatisfy({ hypot($0.x - x, $0.y - y) > 52 }) { nodes.append((x, y, pow(dice.unit(), 4))) }
  }
  for (i, a) in nodes.enumerated() {
    for b in nodes[(i + 1)...] {
      let d = hypot(a.x - b.x, a.y - b.y), reach = 125 + 90 * (a.size + b.size)
      if d < reach { g.line([CGPoint(x: a.x, y: a.y), CGPoint(x: b.x, y: b.y)], cg(0x6FB4E8, 0.36 * (1 - d / reach) + 0.04), 1.2) }
    }
    g.dot(a.x, a.y, 2 + 6 * a.size, cg(a.size > 0.35 ? 0xB79CFF : 0x8AD6F5, 0.45 + 0.45 * a.size))
    if a.size > 0.35 { g.ring(a.x, a.y, 10 + 9 * a.size, cg(0xB79CFF, 0.35), 1.2) }
  }
}

/// Columns of drifting ones and zeros.
func binaryRain(_ g: CGContext) {
  var dice = Dice(570)
  for column in 0 ..< Int(w / 26) {
    let x = 13 + Double(column) * 26
    for _ in 0 ..< 2 {
      let head = dice.int(-4, 34), length = dice.int(7, 24), strength = dice.range(0.22, 0.75)
      for k in 0 ..< length {
        let y = Double(head - k) * 26 + 12
        guard y > -20, y < h + 20 else { continue }
        let fade = strength * pow(1 - Double(k) / Double(length), 1.3)
        let colour = cg(k == 0 ? 0xC8F2FF : 0x3FB8EC, k == 0 ? min(strength * 1.25, 1) : fade * 0.75)
        if dice.chance(0.5) {
          g.setStrokeColor(colour)
          g.setLineWidth(2)
          g.strokeEllipse(in: CGRect(x: x - 4.5, y: y - 7, width: 9, height: 14))
        } else {
          g.line([CGPoint(x: x - 3.5, y: y - 4), CGPoint(x: x + 0.5, y: y - 7), CGPoint(x: x + 0.5, y: y + 7)], colour, 2)
        }
      }
    }
  }
}

let technologyScenes: [(String, Scene)] = [
  ("circuit", Scene(backdrop([0x0A2A21, 0x071C16, 0x04120E], seed: 500), blur: 12, over: circuitTraces, glow: circuitSignals)),
  ("blueprint", Scene(backdrop([0x123460, 0x0D2A50, 0x0A203F], seed: 505), over: blueprintDrawing)),
  ("oscilloscope", Scene(tube([0x0A2016, 0x07160F, 0x040C08], seed: 506), blur: 9, over: scopeGrid, glow: scopeTraces)),
  ("amberTerminal", Scene(tube([0x1C1206, 0x150D05, 0x0E0803], seed: 511), blur: 8, glow: amberListing)),
  ("dataCenter", Scene(backdrop([0x05080D, 0x05080D], seed: 525), blur: 7, over: racks, glow: rackLights)),
  ("fiber", Scene(backdrop([0x0B0E26, 0x080A1C, 0x050611], seed: 531), blur: 12, glow: fiberStrands)),
  ("silicon", Scene(backdrop([0x0B0910, 0x0B0910], seed: 542), over: dieShot)),
  ("radar", Scene(radarSweep, blur: 7, glow: radarMarks)),
  ("network", Scene(backdrop([0x101A2E, 0x0B1220, 0x070A12], uneven: 0.6, seed: 561), blur: 9, glow: networkGraph)),
  ("binary", Scene(backdrop([0x071728, 0x050F1C, 0x030810], seed: 571), blur: 8, glow: binaryRain)),
]
