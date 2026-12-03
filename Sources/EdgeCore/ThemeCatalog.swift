import Foundation

/// The built-in themes, in families of ten.
extension DashboardTheme {
  public enum Family: String, CaseIterable, Identifiable, Sendable {
    case essentials, nature, sky, space, technology, futuristic, materials, abstract
    public var id: String { rawValue }

    public var themes: [DashboardTheme] {
      switch self {
      case .essentials: return DashboardTheme.essentials
      case .nature: return DashboardTheme.nature
      case .sky: return DashboardTheme.sky
      case .space: return DashboardTheme.space
      case .technology: return DashboardTheme.technology
      case .futuristic: return DashboardTheme.futuristic
      case .materials: return DashboardTheme.materials
      case .abstract: return DashboardTheme.abstract
      }
    }
  }

  public static let all: [DashboardTheme] = Family.allCases.flatMap(\.themes)

  private static let byID = Dictionary(all.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })

  public static func theme(_ id: ID) -> DashboardTheme { byID[id] ?? midnight }

  public static func family(of id: ID) -> Family {
    Family.allCases.first { $0.themes.contains { $0.id == id } } ?? .essentials
  }

  // MARK: Essentials
  // Quiet, mostly without an image.

  private static let essentials: [DashboardTheme] = [
    midnight,
    graphite,
    daylight,
    recipe(.slate, background: 0x11161C, gradient: [0x1B232C, 0x10151B], image: false, surface: 0x1C242D,
           ink: 0xEEF2F6, primary: 0x8DB4D6, secondary: 0xB5A9DC, vivid: 0.75, radius: 14, numbers: .standard),
    recipe(.navy, background: 0x08111F, gradient: [0x10223C, 0x070E1A], image: false, surface: 0x11203A,
           ink: 0xEEF3FB, primary: 0x6FA8F5, secondary: 0xA99BF0, vivid: 0.9, radius: 16, numbers: .standard),
    recipe(.onyx, background: 0x000000, gradient: [0x000000], image: false, surface: 0x0D0D0E,
           ink: 0xF5F5F5, primary: 0xE4E4E7, secondary: 0xA9B4C6, vivid: 0.7, radius: 12, numbers: .standard),
    recipe(.espresso, background: 0x120D0A, gradient: [0x221813, 0x100B08], image: false, surface: 0x231A15,
           ink: 0xF7EFE8, primary: 0xD9A679, secondary: 0xC79FB5, vivid: 0.75),
    recipe(.burgundy, background: 0x14070B, gradient: [0x2B0E18, 0x110609], image: false, surface: 0x26101A,
           ink: 0xFAEFF1, primary: 0xE58A9E, secondary: 0xC3A2E6, vivid: 0.8),
    recipe(.porcelain, light: true, background: 0xE9ECF0, gradient: [0xF1F3F6, 0xE2E6EB], image: false, surface: 0xFFFFFF,
           ink: 0x14181F, primary: 0x2F6FB7, secondary: 0x6C55B8, vivid: 0.95, radius: 16, numbers: .standard),
    recipe(.linen, light: true, background: 0xE8DFD2, gradient: [0xF0E9DE, 0xE3D8C8], image: false, surface: 0xFBF8F2,
           ink: 0x2A2118, primary: 0x9A5B2C, secondary: 0x7A557F, vivid: 0.85),
  ]

  // MARK: Nature

  private static let nature: [DashboardTheme] = [
    aurora,
    forest,
    ember,
    recipe(.ocean, background: 0x04101A, gradient: [0x0B2436, 0x0A3247, 0x04101A], surface: 0x0A1E2C,
           ink: 0xECF7FB, primary: 0x58C4E8, secondary: 0xA6A6F2),
    recipe(.glacier, light: true, background: 0xDCE9F0, gradient: [0xC3DBE9, 0xEAF2F5], surface: 0xF9FCFE, opacity: 0.84,
           ink: 0x0E2230, primary: 0x11749B, secondary: 0x5D5FC0),
    recipe(.canyon, background: 0x1A0C07, gradient: [0x4A2114, 0x6E3019, 0x1A0C07], surface: 0x28140D, opacity: 0.8,
           ink: 0xFFF2E8, primary: 0xF09A63, secondary: 0xD99BC0, vivid: 0.9),
    recipe(.autumn, background: 0x150D06, gradient: [0x4A3018, 0x33200F, 0x150D06], surface: 0x241810, opacity: 0.8,
           ink: 0xFDF3E4, primary: 0xF0A83F, secondary: 0xD9907E, vivid: 0.9),
    recipe(.meadow, light: true, background: 0xE6EFD9, gradient: [0xCFE5EC, 0xE4EFCB], surface: 0xFCFEF8, opacity: 0.86,
           ink: 0x17240F, primary: 0x3F7D20, secondary: 0x8A4FA3),
    recipe(.lagoon, background: 0x031615, gradient: [0x0B4A4A, 0x07302F, 0x031615], surface: 0x092523, opacity: 0.78,
           ink: 0xEAFBF8, primary: 0x4FDCC8, secondary: 0x8FB6FF),
    recipe(.lavender, background: 0x100B1A, gradient: [0x3F3056, 0x281D40, 0x100B1A], surface: 0x1D1530, opacity: 0.78,
           ink: 0xF6F1FC, primary: 0xBFA2F2, secondary: 0xF0A0C4, vivid: 0.85),
  ]

  // MARK: Sky

  private static let sky: [DashboardTheme] = [
    recipe(.dawn, background: 0x171022, gradient: [0x2A2146, 0x6A3F5C, 0x3A2230], surface: 0x20182E, opacity: 0.82,
           ink: 0xFFF3F0, primary: 0xFFAE94, secondary: 0xC4A5F5, vivid: 0.9),
    recipe(.azure, light: true, background: 0xD6E8F7, gradient: [0xA9D0F0, 0xE6F2FA], surface: 0xFAFDFF, opacity: 0.86,
           ink: 0x0C2036, primary: 0x1769C2, secondary: 0x7A4CC4),
    recipe(.overcast, light: true, background: 0xDDE1E5, gradient: [0xCDD3D9, 0xE7EAED], surface: 0xFAFBFC, opacity: 0.86,
           ink: 0x1A2128, primary: 0x46647E, secondary: 0x6E5B8C, vivid: 0.7, radius: 16, numbers: .standard),
    recipe(.goldenHour, background: 0x1A0F08, gradient: [0x3C2A2E, 0x7A4A1E, 0x1A0F08], surface: 0x271A12, opacity: 0.83,
           ink: 0xFFF5E6, primary: 0xFFC163, secondary: 0xF09AA0, vivid: 0.95),
    recipe(.dusk, background: 0x0B0D1E, gradient: [0x141A3C, 0x3E2C5E, 0x1A1430], surface: 0x161830, opacity: 0.8,
           ink: 0xF2F1FC, primary: 0x93A4FF, secondary: 0xF093B8, vivid: 0.9),
    recipe(.moonlight, background: 0x070B12, gradient: [0x141E2E, 0x0E1622, 0x070B12], surface: 0x121A26, opacity: 0.78,
           ink: 0xF0F4FA, primary: 0xB8CCE8, secondary: 0xA9A6E0, vivid: 0.7),
    recipe(.starlight, background: 0x04060E, gradient: [0x070B1C, 0x111733, 0x04060E], surface: 0x0D1224, opacity: 0.72,
           ink: 0xF1F3FD, primary: 0x9DB4FF, secondary: 0xE0A3DC, vivid: 0.9),
    recipe(.storm, background: 0x090B11, gradient: [0x1B202C, 0x2B2F42, 0x090B11], surface: 0x151924, opacity: 0.8,
           ink: 0xF1F3FA, primary: 0xB2A8FF, secondary: 0x7FC7EA, vivid: 0.8, radius: 14, numbers: .standard),
    recipe(.rain, background: 0x070D11, gradient: [0x12212A, 0x1A2F38, 0x070D11], surface: 0x101C23, opacity: 0.78,
           ink: 0xECF4F6, primary: 0x7CC3D4, secondary: 0xE8A87C, vivid: 0.75),
    recipe(.snowfall, background: 0x0B1219, gradient: [0x22313F, 0x2E4151, 0x0B1219], surface: 0x17222D, opacity: 0.8,
           ink: 0xF4F9FC, primary: 0xB4DCF2, secondary: 0xC2B4EE, vivid: 0.75),
  ]

  // MARK: Space

  private static let space: [DashboardTheme] = [
    nebula,
    recipe(.galaxy, background: 0x05050D, gradient: [0x0A0A18, 0x1C1733, 0x05050D], surface: 0x111020, opacity: 0.72,
           ink: 0xF5F2FC, primary: 0xF2C9A0, secondary: 0x9CA8FF, vivid: 0.9),
    recipe(.eclipse, background: 0x050506, gradient: [0x0A0A0C, 0x1A1512, 0x050506], surface: 0x121113, opacity: 0.76,
           ink: 0xFAF6F1, primary: 0xFFCE8F, secondary: 0xC9B8D8, vivid: 0.8, radius: 22),
    recipe(.lunar, background: 0x08090A, gradient: [0x0E0F11, 0x232527, 0x08090A], surface: 0x16181A, opacity: 0.8,
           ink: 0xF4F4F2, primary: 0xD6D3C8, secondary: 0xA9BCD2, vivid: 0.6, numbers: .standard),
    recipe(.mars, background: 0x100705, gradient: [0x1A0B08, 0x4A1E12, 0x100705], surface: 0x21110C, opacity: 0.79,
           ink: 0xFDF0EA, primary: 0xF28A5E, secondary: 0xE6A8B4, vivid: 0.9),
    recipe(.saturn, background: 0x0A0806, gradient: [0x120F0C, 0x33291C, 0x0A0806], surface: 0x1B1611, opacity: 0.8,
           ink: 0xFBF5EA, primary: 0xE8CB94, secondary: 0xB3B0DC, vivid: 0.8, radius: 22),
    recipe(.orbit, background: 0x03070E, gradient: [0x040912, 0x0C2A4A, 0x03070E], surface: 0x0B1625, opacity: 0.76,
           ink: 0xEEF6FD, primary: 0x6CBEFF, secondary: 0x9FE0C8),
    recipe(.supernova, background: 0x0A0509, gradient: [0x150A14, 0x3C1526, 0x0A0509], surface: 0x1C0F1A, opacity: 0.77,
           ink: 0xFDF1F3, primary: 0xFF9C7A, secondary: 0x7FD0F5),
    recipe(.solar, background: 0x120601, gradient: [0x2B0F03, 0x6A2805, 0x120601], surface: 0x241106, opacity: 0.83,
           ink: 0xFFF4E4, primary: 0xFFB13D, secondary: 0xFF8C8C),
    recipe(.deepSpace, background: 0x020307, gradient: [0x04060C, 0x0A0F1A, 0x020307], surface: 0x0B0F18, opacity: 0.7,
           ink: 0xEFF2F8, primary: 0x86A6D8, secondary: 0xB49AD6, vivid: 0.8, radius: 14, numbers: .standard),
  ]

  // MARK: Technology

  private static let technology: [DashboardTheme] = [
    recipe(.circuit, background: 0x04110D, gradient: [0x08201A, 0x061812, 0x04110D], surface: 0x0B1F19, opacity: 0.78,
           ink: 0xECF8F2, primary: 0x55D6A0, secondary: 0xE6B86A, radius: 10, numbers: .standard),
    recipe(.blueprint, background: 0x0A1E3C, gradient: [0x10305C, 0x0C2648, 0x0A1E3C], surface: 0x0E2748, opacity: 0.82,
           ink: 0xF0F6FF, primary: 0x9CCBFF, secondary: 0xC3C0FF, vivid: 0.8, radius: 6, numbers: .standard),
    recipe(.oscilloscope, background: 0x030A07, gradient: [0x07170F, 0x051009, 0x030A07], surface: 0x0A1710, opacity: 0.8,
           ink: 0xE9FBEF, primary: 0x62F09A, secondary: 0x6FD8E8, vivid: 0.9, radius: 10, numbers: .standard),
    recipe(.amberTerminal, background: 0x0C0702, gradient: [0x1C1105, 0x120B03, 0x0C0702], surface: 0x1A1107, opacity: 0.82,
           ink: 0xFFF2DA, primary: 0xFFB84A, secondary: 0xF0937A, vivid: 0.85, radius: 8, numbers: .standard),
    recipe(.dataCenter, background: 0x05080D, gradient: [0x0B121C, 0x101B2A, 0x05080D], surface: 0x0F1722, opacity: 0.8,
           ink: 0xEEF4FB, primary: 0x55B6FF, secondary: 0x6FE0B4, radius: 8, numbers: .standard),
    recipe(.fiber, background: 0x050611, gradient: [0x0A0D22, 0x10143A, 0x050611], surface: 0x10132A, opacity: 0.76,
           ink: 0xF0F2FE, primary: 0x7CA2FF, secondary: 0xF285D0),
    recipe(.silicon, background: 0x0B0910, gradient: [0x1E1826, 0x2A2030, 0x0B0910], surface: 0x18141F, opacity: 0.82,
           ink: 0xF6F2F9, primary: 0xCFA6E8, secondary: 0x84CFC0, vivid: 0.85, radius: 6, numbers: .standard),
    recipe(.radar, background: 0x030D0D, gradient: [0x072120, 0x051716, 0x030D0D], surface: 0x0A1C1B, opacity: 0.79,
           ink: 0xE9FAF7, primary: 0x4FE0C4, secondary: 0xB4D86C, vivid: 0.9, radius: 12, numbers: .standard),
    recipe(.network, background: 0x070A12, gradient: [0x0E1626, 0x131D32, 0x070A12], surface: 0x111A2A, opacity: 0.78,
           ink: 0xEFF4FC, primary: 0x7FD0F2, secondary: 0xB39DF5, vivid: 0.9, radius: 16),
    recipe(.binary, background: 0x030810, gradient: [0x061322, 0x081A2E, 0x030810], surface: 0x0B1726, opacity: 0.8,
           ink: 0xEAF5FD, primary: 0x4CC9F0, secondary: 0x8E9BFF, radius: 8, numbers: .standard),
  ]

  // MARK: Futuristic

  private static let futuristic: [DashboardTheme] = [
    synthwave,
    recipe(.neonCity, background: 0x080714, gradient: [0x12102B, 0x3A1747, 0x080714], surface: 0x15112A, opacity: 0.78,
           ink: 0xF8F1FE, primary: 0x38E1F0, secondary: 0xFF6FC4, vivid: 1.1, radius: 10, numbers: .standard),
    recipe(.hologram, background: 0x0B0D16, gradient: [0x1B2236, 0x2E2444, 0x0B0D16], surface: 0x151927, opacity: 0.8,
           ink: 0xF4F6FD, primary: 0x8FE3E8, secondary: 0xE2A6F2, vivid: 0.9, radius: 22),
    recipe(.hyperspace, background: 0x02040C, gradient: [0x050A1C, 0x0C1A3E, 0x02040C], surface: 0x0A1122, opacity: 0.76,
           ink: 0xEFF5FF, primary: 0x86BFFF, secondary: 0xB6A4FF, radius: 14, numbers: .standard),
    recipe(.reactor, background: 0x03090E, gradient: [0x071A24, 0x0A2C3A, 0x03090E], surface: 0x0B1A23, opacity: 0.78,
           ink: 0xEAF8FC, primary: 0x4FE3F5, secondary: 0xFF9D6B, radius: 12, numbers: .standard),
    recipe(.quantum, background: 0x06050F, gradient: [0x100D26, 0x1C1742, 0x06050F], surface: 0x131029, opacity: 0.78,
           ink: 0xF3F1FE, primary: 0x9F8CFF, secondary: 0x58DCCB),
    recipe(.lattice, background: 0x070B0E, gradient: [0x101A20, 0x14252C, 0x070B0E], surface: 0x111B21, opacity: 0.8,
           ink: 0xEDF6F8, primary: 0x5BD6DC, secondary: 0xF2B45E, radius: 8, numbers: .standard),
    recipe(.wireframe, background: 0x060A0A, gradient: [0x0A1418, 0x0E2420, 0x060A0A], surface: 0x0E1818, opacity: 0.78,
           ink: 0xEDFAF6, primary: 0x7CF2C8, secondary: 0x8AB0FF, radius: 6, numbers: .standard),
    recipe(.chrome, background: 0x0A0C10, gradient: [0x1C2128, 0x3A424E, 0x0A0C10], surface: 0x181C22, opacity: 0.84,
           ink: 0xF5F8FB, primary: 0xC3D5E8, secondary: 0xC6B2E0, vivid: 0.75, radius: 22, numbers: .standard),
    recipe(.plasma, background: 0x0A0412, gradient: [0x180A2C, 0x3A1156, 0x0A0412], surface: 0x1A0E2B, opacity: 0.78,
           ink: 0xFAF0FE, primary: 0xD67CFF, secondary: 0x5CC8FF, vivid: 1.05, radius: 20),
  ]

  // MARK: Materials

  private static let materials: [DashboardTheme] = [
    recipe(.marble, light: true, background: 0xE9E9E8, gradient: [0xF2F2F1, 0xDEDEDD], surface: 0xFDFDFC, opacity: 0.87,
           ink: 0x1B1C1E, primary: 0x7A6035, secondary: 0x56698C, vivid: 0.8, radius: 10, numbers: .standard),
    recipe(.nero, background: 0x08080A, gradient: [0x121215, 0x1C1B1D, 0x08080A], surface: 0x141416, opacity: 0.82,
           ink: 0xF7F4EE, primary: 0xDDBD7A, secondary: 0xB7BCCB, vivid: 0.75, radius: 10, numbers: .standard),
    recipe(.walnut, background: 0x120A06, gradient: [0x3A2417, 0x2A190F, 0x120A06], surface: 0x21150E, opacity: 0.83,
           ink: 0xFAF0E6, primary: 0xE0A873, secondary: 0xB9B67E, vivid: 0.75, radius: 14),
    recipe(.birch, light: true, background: 0xE6D8C2, gradient: [0xEDE1CE, 0xDDCCB2], surface: 0xFDFAF4, opacity: 0.87,
           ink: 0x2B2115, primary: 0x8A5A1E, secondary: 0x4E6E60, vivid: 0.8, radius: 14),
    recipe(.steel, background: 0x0D1013, gradient: [0x2C3238, 0x3A4148, 0x14181B], surface: 0x171B1F, opacity: 0.85,
           ink: 0xF2F5F7, primary: 0x9FC0DC, secondary: 0xD6A77A, vivid: 0.75, radius: 8, numbers: .standard),
    recipe(.copper, background: 0x120906, gradient: [0x4E2A1C, 0x5A3020, 0x1C0E09], surface: 0x21130D, opacity: 0.85,
           ink: 0xFCF1EA, primary: 0xEE9E77, secondary: 0x7CC4B4, vivid: 0.8, radius: 10, numbers: .standard),
    recipe(.carbonFiber, background: 0x08090A, gradient: [0x16181A, 0x0E0F11, 0x08090A], surface: 0x131517, opacity: 0.84,
           ink: 0xF4F5F6, primary: 0xF0625A, secondary: 0xA8B4C2, vivid: 0.95, radius: 8, numbers: .standard),
    recipe(.velvet, background: 0x10040A, gradient: [0x360C1E, 0x4A1028, 0x10040A], surface: 0x230B17, opacity: 0.81,
           ink: 0xFCEFF3, primary: 0xF0849F, secondary: 0xDDB66E, vivid: 0.85, radius: 20),
    recipe(.concrete, background: 0x15171A, gradient: [0x3B3E42, 0x34373B, 0x1C1E21], surface: 0x1D2023, opacity: 0.87,
           ink: 0xF3F3F1, primary: 0xE9B44C, secondary: 0x93B5C6, vivid: 0.8, radius: 4, numbers: .standard),
    recipe(.malachite, background: 0x03110C, gradient: [0x0A3A29, 0x0C4631, 0x03110C], surface: 0x0A231A, opacity: 0.82,
           ink: 0xEDFAF3, primary: 0x55D39B, secondary: 0xE0C071, vivid: 0.85, radius: 18),
  ]

  // MARK: Abstract

  private static let abstract: [DashboardTheme] = [
    recipe(.silk, background: 0x070A16, gradient: [0x142046, 0x1C2C5C, 0x070A16], surface: 0x10172C, opacity: 0.8,
           ink: 0xF1F4FD, primary: 0x8FB0FF, secondary: 0xE6B98A, vivid: 0.85, radius: 22),
    recipe(.prism, background: 0x07070A, gradient: [0x0E0E14, 0x1D1A28, 0x07070A], surface: 0x131319, opacity: 0.78,
           ink: 0xF6F6FA, primary: 0x7FD8F0, secondary: 0xF28CB4, vivid: 1.05, radius: 12, numbers: .standard),
    recipe(.mosaic, background: 0x07131A, gradient: [0x14394A, 0x1A3344, 0x07131A], surface: 0x0F212B, opacity: 0.83,
           ink: 0xEFF8FA, primary: 0x6FCBD8, secondary: 0xF0A37C, vivid: 0.9, radius: 10),
    recipe(.papercut, light: true, background: 0xF3E3D8, gradient: [0xF7EDE4, 0xEBCDBB], surface: 0xFFFCF9, opacity: 0.87,
           ink: 0x2E1B16, primary: 0xB04A2C, secondary: 0x2F7480, vivid: 0.95, radius: 20),
    recipe(.bauhaus, background: 0x12131A, gradient: [0x22242E, 0x1B1D26, 0x12131A], surface: 0x1A1C25, opacity: 0.85,
           ink: 0xF7F3E9, primary: 0xF2B632, secondary: 0x6C9BE0, vivid: 1, radius: 4, numbers: .standard),
    recipe(.inkWash, light: true, background: 0xEAE7DF, gradient: [0xF1EEE7, 0xDAD7CF], surface: 0xFCFBF7, opacity: 0.86,
           ink: 0x1C1D1E, primary: 0xA83A30, secondary: 0x46626E, vivid: 0.7, radius: 6, numbers: .standard),
    recipe(.bloom, background: 0x100B18, gradient: [0x3A1E46, 0x4A2440, 0x1C2148], surface: 0x1B1427, opacity: 0.82,
           ink: 0xFCF3F9, primary: 0xFF9EB5, secondary: 0x9EB2FF, vivid: 0.95, radius: 24),
    recipe(.zen, light: true, background: 0xE6DFD2, gradient: [0xEBE5D9, 0xDCD3C3], surface: 0xFCFAF5, opacity: 0.86,
           ink: 0x25231D, primary: 0x4F6E45, secondary: 0x7B5E73, vivid: 0.7, radius: 22),
    recipe(.origami, background: 0x0B1016, gradient: [0x1E3040, 0x283A52, 0x0B1016], surface: 0x141C26, opacity: 0.82,
           ink: 0xF1F5F9, primary: 0x86C6E6, secondary: 0xF2A294, vivid: 0.9, radius: 6, numbers: .standard),
    recipe(.halftone, background: 0x0B0910, gradient: [0x1A1426, 0x2A1B38, 0x0B0910], surface: 0x17121F, opacity: 0.82,
           ink: 0xF8F3FA, primary: 0xF58FB0, secondary: 0x8FD3D0, vivid: 0.95, radius: 14, numbers: .standard),
  ]
}
