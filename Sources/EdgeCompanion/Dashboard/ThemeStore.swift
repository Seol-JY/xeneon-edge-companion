import AppKit
import EdgeCore
import Observation
import SwiftUI

/// The theme in use. `SettingsStore` sets it; views follow it through `Theme`, whose tokens read
/// `palette`, so Observation redraws exactly the views that used one.
@Observable final class ThemeStore {
  static let shared = ThemeStore()

  private(set) var palette = ThemePalette(.theme(.midnight))

  func select(_ id: DashboardTheme.ID) {
    guard id != palette.theme.id else { return }
    palette = ThemePalette(.theme(id))
  }
}

/// A theme's colours as SwiftUI colours, made once per theme.
struct ThemePalette {
  let theme: DashboardTheme

  let background: Color
  let gradient: [Color]
  let surface: Color
  let card: Color
  let cardBorder: Color
  let ink: Color
  let track: Color
  let textPrimary: Color
  let textSecondary: Color
  let textTertiary: Color
  let onAccent: Color

  let cpu: Color
  let cpuBright: Color
  let cpuEfficiency: Color
  let gpu: Color
  let memory: Color
  let netIn: Color
  let netOut: Color
  let disk: Color
  let heat: Color
  let battery: Color
  let warning: Color
  let critical: Color
  let sleep: Color
  let claude: Color
  let codex: Color
  let grok: Color

  init(_ theme: DashboardTheme) {
    self.theme = theme
    background = Color(theme.background)
    gradient = theme.gradient.map { Color($0) }
    surface = Color(theme.surface)
    card = Color(theme.surface.opacity(theme.cardOpacity))
    cardBorder = Color(theme.cardBorder)
    ink = Color(theme.ink)
    track = Color(theme.ink.opacity(theme.isLight ? 0.12 : 0.08))
    textPrimary = Color(theme.textPrimary)
    textSecondary = Color(theme.textSecondary)
    textTertiary = Color(theme.textTertiary)
    onAccent = Color(theme.onAccent)
    let a = theme.accents
    cpu = Color(a.cpu)
    cpuBright = Color(a.cpuBright)
    cpuEfficiency = Color(a.cpuEfficiency)
    gpu = Color(a.gpu)
    memory = Color(a.memory)
    netIn = Color(a.netIn)
    netOut = Color(a.netOut)
    disk = Color(a.disk)
    heat = Color(a.heat)
    battery = Color(a.battery)
    warning = Color(a.warning)
    critical = Color(a.critical)
    sleep = Color(a.sleep)
    claude = Color(a.claude)
    codex = Color(a.codex)
    grok = Color(a.grok)
  }
}

extension Color {
  init(_ c: ThemeColor) { self.init(red: c.red, green: c.green, blue: c.blue, opacity: c.alpha) }
}

extension NSColor {
  convenience init(_ c: ThemeColor) { self.init(srgbRed: c.red, green: c.green, blue: c.blue, alpha: c.alpha) }
}

extension DashboardTheme.ID {
  var title: String {
    switch self {
    case .midnight: return tr("미드나이트", "Midnight")
    case .graphite: return tr("그래파이트", "Graphite")
    case .aurora: return tr("오로라", "Aurora")
    case .nebula: return tr("성운", "Nebula")
    case .synthwave: return tr("신스웨이브", "Synthwave")
    case .forest: return tr("숲", "Forest")
    case .ember: return tr("노을", "Ember")
    case .daylight: return tr("데이라이트", "Daylight")
    }
  }
}

/// What a theme puts behind the widgets: its image, or its gradient where the image can't be
/// loaded (outside the app bundle), over its plain colour.
struct ThemeBackground: View {
  let palette: ThemePalette
  /// Longest side to decode the image at; the default is the Edge's own width.
  var maxPixels = 2560

  var body: some View {
    ZStack {
      palette.background
      if let image = palette.theme.image.flatMap({ ThemeImages.image(named: $0, maxPixels: maxPixels) }) {
        // Laid over a clear colour so the image's own size never affects the layout.
        Color.clear
          .overlay(Image(nsImage: image).resizable().interpolation(.high).aspectRatio(contentMode: .fill))
          .clipped()
      } else if !palette.gradient.isEmpty {
        LinearGradient(colors: palette.gradient, startPoint: .top, endPoint: .bottom)
      }
    }
    .accessibilityHidden(true)
  }
}

/// Background images from the app bundle (Resources/Themes). Only the last full-size one stays in
/// memory; the thumbnails in Settings are small enough to keep.
enum ThemeImages {
  private static var fullSize: (name: String, image: NSImage)?
  private static var thumbnails: [String: NSImage] = [:]

  static func image(named name: String, maxPixels: Int) -> NSImage? {
    let isThumbnail = maxPixels < 1000
    if isThumbnail, let cached = thumbnails[name] { return cached }
    if !isThumbnail, let fullSize, fullSize.name == name { return fullSize.image }
    guard let url = Bundle.main.url(forResource: name, withExtension: "jpg", subdirectory: "Themes"),
          let source = CGImageSourceCreateWithURL(url as CFURL, nil),
          let cg = CGImageSourceCreateThumbnailAtIndex(source, 0, [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixels,
          ] as CFDictionary)
    else { return nil }
    let image = NSImage(cgImage: cg, size: NSSize(width: cg.width, height: cg.height))
    if isThumbnail { thumbnails[name] = image } else { fullSize = (name, image) }
    return image
  }
}
