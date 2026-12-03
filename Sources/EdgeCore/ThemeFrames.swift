import Foundation

/// The frame each theme puts around its widgets. A family shares a manner, and each theme its own
/// take on it: soft light for skies, machined edges for technology, inlays and screws for materials.
extension DashboardTheme {
  public var frame: CardFrame {
    let r = cornerRadius
    let a = accents
    let white = ThemeColor.white, black = ThemeColor.black
    typealias F = CardFrame

    /// The plain frame: one faint line.
    func hairline(_ shadow: Double = 0) -> F {
      F(.all(.round, r), lines: [.init(.solid(cardBorder))], shadows: shadow > 0 ? [.init(black.opacity(shadow), radius: 8, y: 3)] : [])
    }
    /// Lit from above, as anything standing proud of a surface.
    func raised(_ width: Double, _ light: ThemeColor, _ body: ThemeColor, _ dark: ThemeColor) -> F.Line {
      .init(.vertical([light, body, dark]), width: width)
    }
    /// Neon tubing: a pale core, its colour beside it and light around it.
    func glow(_ color: ThemeColor, _ strength: Double, _ radius: Double = 9) -> F.Shadow { .init(color.opacity(strength), radius: radius) }

    switch id {
    // MARK: Essentials — thin, exact, and no effect without a reason.
    case .midnight: return hairline()
    case .graphite: return F(.all(.round, r), lines: [.init(.vertical([ink.opacity(0.20), ink.opacity(0.05)]))], shadows: [.init(black.opacity(0.35), radius: 8, y: 3)])
    case .daylight: return F(.all(.round, r), lines: [.init(.vertical([white.opacity(0.9), ink.opacity(0.10)]))], shadows: [.init(ink.opacity(0.16), radius: 9, y: 3)])
    case .slate: return F(.all(.round, r), lines: [.init(.vertical([a.cpu.opacity(0.34), a.cpu.opacity(0.08)]))], shadows: [.init(black.opacity(0.35), radius: 8, y: 3)])
    case .navy: return F(.all(.round, r), lines: [.init(.solid(a.cpu.opacity(0.20))), .init(.solid(a.cpu.opacity(0.10)), inset: 4)])
    case .onyx: return F(.all(.round, r), lines: [.init(.solid(ink.opacity(0.26)))])
    case .espresso: return F(.all(.round, r), lines: [.init(.vertical([a.cpu.opacity(0.45), a.cpu.opacity(0.12)]), width: 1.5)], shadows: [.init(black.opacity(0.45), radius: 9, y: 4)])
    case .burgundy: return F(.all(.scoop, 14), lines: [.init(.solid(a.cpu.opacity(0.42))), .init(.solid(a.cpu.opacity(0.16)), inset: 5)])
    case .porcelain:
      return F(.all(.round, r), lines: [.init(.solid(white)), .init(.solid(a.cpu.opacity(0.28)), inset: 5)], shadows: [.init(ink.opacity(0.20), radius: 10, y: 4)])
    case .linen:
      return F(.all(.round, r), lines: [.init(.solid(ink.opacity(0.12))), .init(.solid(a.cpu.opacity(0.42)), width: 1.5, inset: 6, dash: [7, 5], roundCaps: true)],
               shadows: [.init(ink.opacity(0.16), radius: 8, y: 3)])

    // MARK: Nature — leaf-like corners, wet gloss, frost and strata.
    case .aurora:
      return F(.all(.round, r), lines: [.init(.around([a.cpu.opacity(0.75), a.gpu.opacity(0.65), a.cpuEfficiency.opacity(0.25), a.cpu.opacity(0.18)]), width: 1.5)],
               shadows: [glow(a.cpu, 0.28, 10)], finish: [.light(a.cpu.opacity(0.10), height: 0.45)])
    case .forest:
      return F(.diagonal(.round, 44, 8), lines: [.init(.vertical([a.cpu.opacity(0.50), a.cpu.opacity(0.12)]), width: 1.5)], shadows: [.init(black.opacity(0.45), radius: 9, y: 4)])
    case .ember:
      return F(.all(.round, r), lines: [.init(.vertical([a.cpu.opacity(0.14), a.heat.opacity(0.75)]), width: 1.5)],
               shadows: [.init(a.heat.opacity(0.30), radius: 9, y: 3)], finish: [.light(a.heat.opacity(0.14), height: 0.4, fromBottom: true)])
    case .ocean:
      return F(.diagonal(.round, 12, 40), lines: [.init(.vertical([ThemeColor(0xCDF3FF, 0.55), a.cpu.opacity(0.12)]), width: 1.5)], shadows: [.init(black.opacity(0.4), radius: 9, y: 4)], finish: [.gloss(0.05)])
    case .glacier:
      return F(.all(.cut, 18), lines: [.init(.diagonal([white, a.cpu.opacity(0.35), white, a.cpu.opacity(0.45)]), width: 2)],
               shadows: [.init(ThemeColor(0x1C5A7D, 0.28), radius: 9, y: 4)], finish: [.streaks(a.cpu.opacity(0.06))])
    case .canyon:
      return F(.all(.round, 10), lines: [.init(.solid(a.cpu.opacity(0.60)), width: 2), .init(.solid(ThemeColor(0xA84E28, 0.65)), width: 2, inset: 2), .init(.solid(ThemeColor(0x5E2614, 0.75)), width: 2, inset: 4)],
               shadows: [.init(black.opacity(0.5), radius: 9, y: 4)])
    case .autumn:
      return F(.diagonal(.round, 8, 44), lines: [.init(.diagonal([a.cpu.opacity(0.75), ThemeColor(0xB0401E, 0.60), a.cpu.opacity(0.35)]), width: 2)], shadows: [.init(black.opacity(0.45), radius: 9, y: 4)])
    case .meadow:
      return F(.diagonal(.round, 44, 10), lines: [.init(.vertical([white, a.cpu.opacity(0.50)]), width: 2)], shadows: [.init(ThemeColor(0x2F5218, 0.22), radius: 9, y: 4)])
    case .lagoon:
      return F(.all(.round, 30), lines: [.init(.vertical([ThemeColor(0xD6FFF7, 0.65), a.cpu.opacity(0.18), a.cpu.opacity(0.40)]), width: 1.5)],
               shadows: [glow(a.cpu, 0.22)], finish: [.gloss(0.07), .innerGlow(a.cpu.opacity(0.22), radius: 14)])
    case .lavender:
      return F(.diagonal(.round, 10, 36), lines: [.init(.vertical([ThemeColor(0xF2B8A8, 0.60), a.cpu.opacity(0.30)]), width: 1.5), .init(.solid(a.cpu.opacity(0.14)), inset: 5)],
               shadows: [.init(black.opacity(0.4), radius: 9, y: 4)])

    // MARK: Sky — hardly a line; light from where the sun or moon is.
    case .dawn:
      return F(.all(.round, 24), lines: [.init(.vertical([a.gpu.opacity(0.18), a.cpu.opacity(0.65)]))], shadows: [.init(a.cpu.opacity(0.22), radius: 10, y: 3)],
               finish: [.light(a.cpu.opacity(0.13), height: 0.5, fromBottom: true)])
    case .azure: return F(.all(.round, 26), lines: [.init(.solid(white), width: 1.5)], shadows: [.init(ThemeColor(0x1B5C9E, 0.28), radius: 12, y: 5)])
    case .overcast: return F(.all(.round, 22), lines: [.init(.solid(white.opacity(0.8)))], shadows: [.init(ink.opacity(0.22), radius: 12, y: 4)])
    case .goldenHour:
      return F(.all(.round, 24), lines: [.init(.diagonal([a.cpu.opacity(0.20), a.cpu.opacity(0.35), a.cpu.opacity(0.90)]), width: 1.5)], shadows: [.init(a.cpu.opacity(0.28), radius: 10, x: 2, y: 2)],
               finish: [.light(a.cpu.opacity(0.11), height: 0.5, fromBottom: true)])
    case .dusk:
      return F(.all(.round, 24), lines: [.init(.vertical([a.cpu.opacity(0.45), a.gpu.opacity(0.60)]))], shadows: [.init(a.gpu.opacity(0.18), radius: 10, y: 3)],
               finish: [.light(a.gpu.opacity(0.12), height: 0.45, fromBottom: true)])
    case .moonlight:
      return F(.all(.round, 22), lines: [.init(.vertical([a.cpu.opacity(0.60), a.cpu.opacity(0.06)]))], shadows: [.init(black.opacity(0.5), radius: 11, y: 4)], finish: [.light(a.cpu.opacity(0.09), height: 0.35)])
    case .starlight:
      return F(.all(.round, 20), lines: [.init(.around([a.cpu.opacity(0.55), a.gpu.opacity(0.35), a.cpu.opacity(0.08), a.cpu.opacity(0.10)]))], shadows: [glow(a.cpu, 0.14)],
               ornaments: [.nodes(ThemeColor(0xF1F3FD, 0.85), radius: 1.5, midpoints: false)])
    case .storm:
      return F(.diagonal(.cut, 0, 20), lines: [.init(.diagonal([ThemeColor(0xE2DDFF, 0.75), a.cpu.opacity(0.14), a.cpu.opacity(0.50)]), width: 1.5)], shadows: [.init(black.opacity(0.55), radius: 11, y: 5), glow(a.cpu, 0.12, 7)])
    case .rain:
      return F(.all(.round, 18), lines: [.init(.vertical([ThemeColor(0xDFF3F7, 0.50), a.cpu.opacity(0.10), ThemeColor(0xDFF3F7, 0.30)]), width: 1.5)], shadows: [.init(black.opacity(0.45), radius: 8, y: 3)],
               finish: [.gloss(0.05), .streaks(white.opacity(0.025))])
    case .snowfall:
      // Snow lies on the top edge.
      return F(.all(.round, 20), lines: [.init(.vertical([ThemeColor(0xF6FBFF, 0.95), ThemeColor(0xF6FBFF, 0.10), ThemeColor(0xF6FBFF, 0.08)]), width: 3)], shadows: [.init(black.opacity(0.4), radius: 9, y: 4)],
               finish: [.light(white.opacity(0.10), height: 0.16)])

    // MARK: Space — lit from one side, the other edge lost in the dark.
    case .nebula:
      return F(.all(.round, r), lines: [.init(.around([a.gpu.opacity(0.70), a.netOut.opacity(0.45), a.cpuEfficiency.opacity(0.15), a.cpu.opacity(0.45)]), width: 1.5)], shadows: [glow(a.gpu, 0.26, 10)])
    case .galaxy:
      return F(.all(.round, 22), lines: [.init(.diagonal([a.cpu.opacity(0.70), a.gpu.opacity(0.35), a.gpu.opacity(0.06)]))], shadows: [glow(a.gpu, 0.16)], finish: [.innerGlow(a.gpu.opacity(0.13), radius: 16)])
    case .eclipse:
      return F(.all(.round, r), lines: [.init(.around([ThemeColor(0xFFF3DC, 0.55), ThemeColor(0xFFF8EA, 0.95), a.cpu.opacity(0.25), a.cpu.opacity(0.20)]), width: 1.5)], shadows: [glow(a.cpu, 0.34, 10)])
    case .lunar:
      return F(.all(.round, 10), lines: [.init(.diagonal([a.cpu.opacity(0.65), a.cpu.opacity(0.16), black.opacity(0.4)]), width: 2)], shadows: [.init(black.opacity(0.7), radius: 5, x: 4, y: 4)])
    case .mars:
      return F(.all(.round, 18), lines: [.init(.diagonal([a.cpu.opacity(0.80), a.cpu.opacity(0.14), a.cpu.opacity(0.05)]), width: 1.5)], shadows: [.init(a.cpu.opacity(0.24), radius: 9, x: -2)])
    case .saturn:
      return F(.all(.round, r), lines: [.init(.solid(a.cpu.opacity(0.45))), .init(.solid(a.cpu.opacity(0.28)), width: 2, inset: 2.5), .init(.solid(a.cpu.opacity(0.16)), inset: 6)])
    case .orbit:
      return F(.all(.round, 24), lines: [.init(.vertical([ThemeColor(0xDDF1FF, 0.90), a.cpu.opacity(0.35), a.cpu.opacity(0.06)]), width: 1.5)], shadows: [.init(a.cpu.opacity(0.32), radius: 9, y: -2)], finish: [.light(a.cpu.opacity(0.12), height: 0.30)])
    case .supernova:
      return F(.all(.round, 18), lines: [.init(.around([a.cpu.opacity(0.80), a.netOut.opacity(0.60), a.gpu.opacity(0.55), a.cpu.opacity(0.30)]), width: 1.5)], shadows: [glow(a.cpu, 0.30, 10)])
    case .solar:
      return F(.all(.round, 18), lines: [.init(.vertical([ThemeColor(0xFFE2A0, 0.90), a.cpu.opacity(0.40)]), width: 2)], shadows: [glow(ThemeColor(0xFF8A2C), 0.42, 11)], finish: [.innerGlow(ThemeColor(0xFF8A2C, 0.26), radius: 14)])
    case .deepSpace: return F(.all(.round, r), lines: [.init(.around([a.cpu.opacity(0.36), a.cpu.opacity(0.04), a.cpu.opacity(0.14), a.cpu.opacity(0.04)]))])

    // MARK: Technology — instruments and equipment.
    case .circuit:
      return F(.all(.cut, 14), lines: [.init(.solid(ThemeColor(0x2E8466, 0.90)), width: 2)], shadows: [.init(black.opacity(0.4), radius: 6, y: 3)],
               ornaments: [.nodes(ThemeColor(0xD9B469), radius: 4, midpoints: true)])
    case .blueprint:
      return F(.all(.round, 0), lines: [.init(.solid(ThemeColor(0xCFE4FF, 0.55)), width: 1.5), .init(.solid(ThemeColor(0xCFE4FF, 0.22)), inset: 5)],
               ornaments: [.crosses(ThemeColor(0xCFE4FF, 0.75), length: 7)])
    case .oscilloscope:
      return F(.all(.round, 14), lines: [raised(3, ThemeColor(0x4B6A58), ThemeColor(0x21352A), ThemeColor(0x0D1812)), .init(.solid(a.cpu.opacity(0.28)), inset: 4)],
               finish: [.recess(black.opacity(0.55), radius: 12), .gloss(0.035)])
    case .amberTerminal:
      return F(.all(.round, 22), lines: [raised(4, ThemeColor(0x6B5433), ThemeColor(0x3A2C19), ThemeColor(0x1A130A)), .init(.solid(a.cpu.opacity(0.30)), inset: 5)],
               finish: [.recess(black.opacity(0.60), radius: 14), .innerGlow(a.cpu.opacity(0.10), radius: 18)])
    case .dataCenter:
      return F(.all(.round, 5), lines: [raised(2, ThemeColor(0x4A6280), ThemeColor(0x243549), ThemeColor(0x0C131D))], shadows: [.init(black.opacity(0.5), radius: 7, y: 3)],
               ornaments: [.screws(ThemeColor(0x7E95B0)), .tab(a.cpu.opacity(0.95), length: 54, width: 3)])
    case .fiber:
      return F(.all(.round, 14), lines: [.init(.diagonal([a.cpu.opacity(0.80), a.gpu.opacity(0.75), a.cpu.opacity(0.10)]), width: 1.5)], shadows: [glow(a.cpu, 0.20)],
               ornaments: [.nodes(ThemeColor(0xE4EBFF, 0.95), radius: 2, midpoints: false)])
    case .silicon:
      return F(.all(.round, 3), lines: [.init(.solid(ThemeColor(0x8E7A4E, 0.90)), width: 2), .init(.solid(a.cpu.opacity(0.22)), inset: 5)], ornaments: [.pins(ThemeColor(0xC2A866, 0.65), spacing: 48)])
    case .radar:
      return F(.all(.round, 12), lines: [.init(.around([a.cpu.opacity(0.85), a.cpu.opacity(0.45), a.cpu.opacity(0.10), a.cpu.opacity(0.14)]), width: 1.5)], shadows: [glow(a.cpu, 0.16)],
               ornaments: [.ticks(a.cpu.opacity(0.45), spacing: 16, length: 5)])
    case .network:
      return F(.all(.cut, 20), lines: [.init(.solid(a.cpu.opacity(0.34)))], shadows: [glow(a.gpu, 0.12)], ornaments: [.nodes(a.gpu, radius: 3, midpoints: false)])
    case .binary:
      return F(.all(.round, 4), lines: [.init(.solid(a.cpu.opacity(0.40)), width: 1.5, dash: [14, 6, 4, 6])], shadows: [glow(a.cpu, 0.16)], ornaments: [.brackets(a.cpu.opacity(0.90), length: 18, width: 2)])

    // MARK: Futuristic — light tubes, energy fields and cut metal.
    case .synthwave:
      return F(.all(.round, r), lines: [.init(.vertical([a.cpu, a.gpu]), width: 2)], shadows: [glow(a.gpu, 0.50, 11)], finish: [.innerGlow(a.gpu.opacity(0.26), radius: 14)])
    case .neonCity:
      return F(.diagonal(.cut, 22, 0), lines: [.init(.diagonal([a.cpu, a.cpu.opacity(0.55), a.gpu]), width: 2)], shadows: [glow(a.gpu, 0.30), glow(a.cpu, 0.26)], finish: [.innerGlow(a.cpu.opacity(0.18), radius: 12)])
    case .hologram:
      return F(.all(.round, r), lines: [.init(.around([ThemeColor(0x8FF5E8), ThemeColor(0x9DB6FF), ThemeColor(0xF0A0F0), ThemeColor(0xFFD8A0), ThemeColor(0x9CF5B0)].map { $0.opacity(0.75) }), width: 2)],
               shadows: [glow(a.gpu, 0.20)], finish: [.streaks(a.cpu.opacity(0.05)), .gloss(0.04)])
    case .hyperspace:
      return F(.all(.round, 10), lines: [.init(.around([a.cpu.opacity(0.12), ThemeColor(0xF2F7FF, 0.90), a.cpu.opacity(0.12), ThemeColor(0xF2F7FF, 0.90)]), width: 1.5)], shadows: [glow(a.cpu, 0.22)])
    case .reactor:
      return F(.all(.notch, 12), lines: [.init(.solid(a.cpu.opacity(0.45)), width: 1.5)], shadows: [glow(a.cpu, 0.24)], finish: [.innerGlow(a.cpu.opacity(0.17), radius: 14)],
               ornaments: [.tab(a.gpu, length: 70, width: 3)])
    case .quantum:
      return F(.all(.round, 26), lines: [.init(.around([a.cpu.opacity(0.85), a.gpu.opacity(0.85), a.cpu.opacity(0.85), a.gpu.opacity(0.85)]), width: 2, dash: [2, 7], roundCaps: true), .init(.solid(a.cpu.opacity(0.22)), inset: 5)], shadows: [glow(a.cpu, 0.18)])
    case .lattice:
      return F(.all(.cut, 24), lines: [.init(.solid(a.cpu.opacity(0.60)), width: 1.5), .init(.solid(a.cpu.opacity(0.16)), width: 2, inset: 4)], shadows: [glow(a.cpu, 0.14)])
    case .wireframe:
      return F(.all(.round, 0), lines: [.init(.solid(a.cpu.opacity(0.42)))], ornaments: [.brackets(a.cpu, length: 22, width: 2), .crosses(a.cpu.opacity(0.35), length: 6)])
    case .chrome:
      return F(.all(.round, r), lines: [.init(.vertical([ThemeColor(0xF4F8FC), ThemeColor(0x6E7C8E), ThemeColor(0x1C232C), ThemeColor(0xAEBCCB), ThemeColor(0x3A4452)]), width: 4), .init(.solid(black.opacity(0.55)), inset: 4)],
               shadows: [.init(black.opacity(0.6), radius: 9, y: 4)], finish: [.gloss(0.05)])
    case .plasma:
      return F(.all(.round, 22), lines: [.init(.around([ThemeColor(0xF4D8FF), a.cpu, a.gpu, a.cpu]), width: 1.5)], shadows: [glow(a.cpu, 0.48, 11)], finish: [.innerGlow(a.cpu.opacity(0.24), radius: 16)])

    // MARK: Materials — bevels, inlays, screws and stitching.
    case .marble:
      return F(.all(.round, 8), lines: [raised(3, white, ThemeColor(0xE4E4E2), ThemeColor(0xB9B9B8)), .init(.solid(ThemeColor(0xB89A5C, 0.85)), inset: 7)],
               shadows: [.init(ink.opacity(0.28), radius: 9, y: 4)], finish: [.streaks(ink.opacity(0.018))])
    case .nero:
      return F(.all(.scoop, 14), lines: [.init(.diagonal([ThemeColor(0xF2DCA4), ThemeColor(0xA98544), ThemeColor(0xE6C880), ThemeColor(0x8A6A32)]), width: 1.5), .init(.solid(a.cpu.opacity(0.28)), inset: 5)],
               shadows: [.init(black.opacity(0.6), radius: 9, y: 4)], finish: [.streaks(white.opacity(0.022))])
    case .walnut:
      return F(.all(.round, 10), lines: [raised(5, ThemeColor(0x9A6A46), ThemeColor(0x5E3A24), ThemeColor(0x2C190E)), .init(.solid(black.opacity(0.50)), inset: 5), .init(.solid(a.cpu.opacity(0.22)), inset: 6)],
               shadows: [.init(black.opacity(0.6), radius: 9, y: 4)], finish: [.recess(black.opacity(0.40), radius: 10)])
    case .birch:
      return F(.all(.round, 10), lines: [raised(5, ThemeColor(0xFBF1DE), ThemeColor(0xDFC8A2), ThemeColor(0xB4966A)), .init(.solid(ThemeColor(0x8A6A3E, 0.45)), inset: 5)],
               shadows: [.init(ThemeColor(0x5A4020, 0.36), radius: 9, y: 4)], finish: [.recess(ThemeColor(0x5A4020, 0.14), radius: 8)])
    case .steel:
      return F(.all(.round, 6), lines: [raised(3, ThemeColor(0xC6D0D9), ThemeColor(0x66717C), ThemeColor(0x2A3036)), .init(.solid(black.opacity(0.50)), inset: 3)],
               shadows: [.init(black.opacity(0.55), radius: 8, y: 4)], ornaments: [.screws(ThemeColor(0xA3AFBA))])
    case .copper:
      return F(.all(.round, 8), lines: [raised(3, ThemeColor(0xF2B592), ThemeColor(0xA65C3A), ThemeColor(0x4A2416)), .init(.solid(black.opacity(0.45)), inset: 3)],
               shadows: [.init(black.opacity(0.55), radius: 8, y: 4)], ornaments: [.rivets(ThemeColor(0xD98E66), spacing: 150)])
    case .carbonFiber:
      return F(.all(.cut, 12), lines: [raised(2, ThemeColor(0x5C6268), ThemeColor(0x2A2D31), ThemeColor(0x101214)), .init(.solid(a.cpu.opacity(0.85)), inset: 4)], shadows: [.init(black.opacity(0.6), radius: 8, y: 4)], finish: [.gloss(0.035)])
    case .velvet:
      return F(.all(.round, r), lines: [.init(.vertical([a.gpu.opacity(0.85), a.gpu.opacity(0.35)]), width: 1.5), .init(.solid(a.gpu.opacity(0.55)), width: 1.5, inset: 6, dash: [6, 5], roundCaps: true)],
               shadows: [.init(black.opacity(0.55), radius: 10, y: 4)], finish: [.recess(black.opacity(0.35), radius: 14)])
    case .concrete:
      return F(.all(.round, 2), lines: [raised(2, ThemeColor(0x6C7075), ThemeColor(0x3C4044), ThemeColor(0x15171A))], shadows: [.init(black.opacity(0.65), radius: 3, x: 4, y: 4)],
               ornaments: [.tab(a.cpu, length: 44, width: 4)])
    case .malachite:
      return F(.all(.scoop, 18), lines: [.init(.vertical([ThemeColor(0xF0D898), ThemeColor(0xA88842), ThemeColor(0xD8B96C)]), width: 2)], shadows: [.init(black.opacity(0.55), radius: 9, y: 4)], finish: [.gloss(0.05)])

    // MARK: Abstract — each from its own craft.
    case .silk:
      return F(.all(.round, 28), lines: [.init(.diagonal([a.cpu.opacity(0.70), a.cpu.opacity(0.10), a.cpu.opacity(0.45), a.cpu.opacity(0.08)]), width: 1.5)], shadows: [.init(black.opacity(0.45), radius: 11, y: 4)], finish: [.streaks(a.cpu.opacity(0.045))])
    case .prism:
      return F(.diagonal(.cut, 0, 20), lines: [.init(.diagonal([0xFF4D5E, 0xFF9A3D, 0xF5E04D, 0x52E08A, 0x45B4FF, 0x6A6BFF, 0xB45CFF].map { ThemeColor($0, 0.85) }), width: 1.5)], shadows: [glow(white, 0.08)], finish: [.streaks(white.opacity(0.022))])
    case .mosaic:
      return F(.all(.round, 6), lines: [.init(.around([ThemeColor(0x2F8C93), ThemeColor(0xB06A45), ThemeColor(0x1A5A70), ThemeColor(0x4F958E), ThemeColor(0xA88450), ThemeColor(0x24607F)].map { $0.opacity(0.75) }), width: 5, dash: [26, 2])], shadows: [.init(black.opacity(0.45), radius: 7, y: 3)])
    case .papercut:
      // Three sheets, each a step lower than the one above.
      return F(.all(.round, 26), lines: [.init(.solid(white.opacity(0.9)))],
               shadows: [.init(ThemeColor(0x6E3A28, 0.34), radius: 9, y: 6), .init(ThemeColor(0xB5D0CC), radius: 0, x: 5, y: 6), .init(ThemeColor(0xEEBFA6), radius: 0, x: 2.5, y: 3)])
    case .bauhaus:
      return F(.all(.round, 0), lines: [.init(.solid(ink.opacity(0.75)), width: 2)], ornaments: [.blocks([ThemeColor(0xC8402F), ThemeColor(0xF2B632), ThemeColor(0x2F62B0)], width: 6)])
    case .inkWash:
      return F(.diagonal(.round, 3, 9), lines: [.init(.around([ink.opacity(0.75), ink.opacity(0.22), ink.opacity(0.60), ink.opacity(0.10), ink.opacity(0.45)]), width: 2)], shadows: [.init(ink.opacity(0.14), radius: 8, y: 3)], ornaments: [.seal(a.cpu, size: 12)])
    case .bloom:
      return F(.all(.round, 34), lines: [.init(.diagonal([a.cpu.opacity(0.60), a.gpu.opacity(0.45)]))], shadows: [glow(a.cpu, 0.24, 11)], finish: [.light(a.cpu.opacity(0.08), height: 0.6), .light(a.gpu.opacity(0.10), height: 0.6, fromBottom: true)])
    case .zen:
      return F(.all(.scoop, 14), lines: [.init(.solid(ink.opacity(0.32))), .init(.solid(ink.opacity(0.18)), inset: 3), .init(.solid(ink.opacity(0.09)), inset: 6)], shadows: [.init(ink.opacity(0.14), radius: 8, y: 3)])
    case .origami:
      return F(.init(.cut, topLeft: 0, topRight: 30, bottomRight: 0, bottomLeft: 0), lines: [.init(.diagonal([a.cpu.opacity(0.45), a.cpu.opacity(0.10)]))], shadows: [.init(black.opacity(0.55), radius: 7, x: 3, y: 4)],
               ornaments: [.fold(front: surface.mixed(with: a.cpu, 0.45), size: 30)])
    case .halftone:
      // Printed slightly out of register.
      return F(.all(.round, 6), lines: [.init(.solid(ink.opacity(0.85)), width: 2)], shadows: [.init(a.gpu.opacity(0.65), radius: 0, x: -2, y: -2), .init(a.cpu.opacity(0.70), radius: 0, x: 3, y: 3)])
    }
  }
}
