import AppKit
import EdgeCore
import Observation
import SwiftUI

/// The theme in use. `SettingsStore` sets it; views follow it through `Theme`, whose tokens read
/// `palette`, so Observation redraws exactly the views that used one.
@Observable final class ThemeStore {
  static let shared = ThemeStore()

  private(set) var palette = ThemePalette(.theme(.midnight))
  /// How opaque the user made this theme's cards; nil leaves it to the theme.
  private(set) var cardOpacity: Double?
  /// Whether themes that have a moving background may use it.
  private(set) var isLive = true
  /// Whose sky takes the place of the theme's background, if any.
  private(set) var skyPlace: WeatherPlace?

  func apply(_ settings: AppSettings) {
    let place = settings.activeSkyPlace
    if settings.theme != palette.theme.id || (place == nil) != (skyPlace == nil) { palette = ThemePalette(settings.dashboardTheme) }
    if place != skyPlace { skyPlace = place }
    if settings.themeOpacity != cardOpacity { cardOpacity = settings.themeOpacity }
    if settings.liveBackgrounds != isLive { isLive = settings.liveBackgrounds }
  }
}

/// A theme's colours as SwiftUI colours, made once per theme.
struct ThemePalette {
  let theme: DashboardTheme
  let frame: CardFrame

  let background: Color
  let gradient: [Color]
  let surface: Color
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
    frame = theme.frame
    background = Color(theme.background)
    gradient = theme.gradient.map { Color($0) }
    surface = Color(theme.surface)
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
    // Essentials
    case .midnight: return tr("미드나이트", "Midnight")
    case .graphite: return tr("그래파이트", "Graphite")
    case .daylight: return tr("데이라이트", "Daylight")
    case .slate: return tr("슬레이트", "Slate")
    case .navy: return tr("네이비", "Navy")
    case .onyx: return tr("오닉스", "Onyx")
    case .espresso: return tr("에스프레소", "Espresso")
    case .burgundy: return tr("버건디", "Burgundy")
    case .porcelain: return tr("포슬린", "Porcelain")
    case .linen: return tr("리넨", "Linen")
    // Nature
    case .aurora: return tr("오로라", "Aurora")
    case .forest: return tr("숲", "Forest")
    case .ember: return tr("노을", "Ember")
    case .ocean: return tr("바다", "Ocean")
    case .glacier: return tr("빙하", "Glacier")
    case .canyon: return tr("협곡", "Canyon")
    case .autumn: return tr("가을", "Autumn")
    case .meadow: return tr("초원", "Meadow")
    case .lagoon: return tr("라군", "Lagoon")
    case .lavender: return tr("라벤더", "Lavender")
    // Sky
    case .dawn: return tr("새벽", "Dawn")
    case .azure: return tr("푸른 하늘", "Azure")
    case .overcast: return tr("흐림", "Overcast")
    case .goldenHour: return tr("골든 아워", "Golden Hour")
    case .dusk: return tr("해 질 녘", "Dusk")
    case .moonlight: return tr("달빛", "Moonlight")
    case .starlight: return tr("별빛", "Starlight")
    case .storm: return tr("폭풍", "Storm")
    case .rain: return tr("비", "Rain")
    case .snowfall: return tr("눈", "Snowfall")
    // Space
    case .nebula: return tr("성운", "Nebula")
    case .galaxy: return tr("은하", "Galaxy")
    case .eclipse: return tr("일식", "Eclipse")
    case .lunar: return tr("달", "Lunar")
    case .mars: return tr("화성", "Mars")
    case .saturn: return tr("토성", "Saturn")
    case .orbit: return tr("궤도", "Orbit")
    case .supernova: return tr("초신성", "Supernova")
    case .solar: return tr("태양", "Solar")
    case .deepSpace: return tr("심우주", "Deep Space")
    // Technology
    case .circuit: return tr("회로", "Circuit")
    case .blueprint: return tr("청사진", "Blueprint")
    case .oscilloscope: return tr("오실로스코프", "Oscilloscope")
    case .amberTerminal: return tr("앰버 터미널", "Amber Terminal")
    case .dataCenter: return tr("데이터 센터", "Data Center")
    case .fiber: return tr("광섬유", "Fiber")
    case .silicon: return tr("실리콘", "Silicon")
    case .radar: return tr("레이더", "Radar")
    case .network: return tr("네트워크", "Network")
    case .binary: return tr("이진수", "Binary")
    // Futuristic
    case .synthwave: return tr("신스웨이브", "Synthwave")
    case .neonCity: return tr("네온 시티", "Neon City")
    case .hologram: return tr("홀로그램", "Hologram")
    case .hyperspace: return tr("하이퍼스페이스", "Hyperspace")
    case .reactor: return tr("리액터", "Reactor")
    case .quantum: return tr("퀀텀", "Quantum")
    case .lattice: return tr("격자", "Lattice")
    case .wireframe: return tr("와이어프레임", "Wireframe")
    case .chrome: return tr("크롬", "Chrome")
    case .plasma: return tr("플라스마", "Plasma")
    // Materials
    case .marble: return tr("대리석", "Marble")
    case .nero: return tr("네로", "Nero")
    case .walnut: return tr("호두나무", "Walnut")
    case .birch: return tr("자작나무", "Birch")
    case .steel: return tr("스틸", "Steel")
    case .copper: return tr("구리", "Copper")
    case .carbonFiber: return tr("탄소 섬유", "Carbon Fiber")
    case .velvet: return tr("벨벳", "Velvet")
    case .concrete: return tr("콘크리트", "Concrete")
    case .malachite: return tr("공작석", "Malachite")
    // Abstract
    case .silk: return tr("실크", "Silk")
    case .prism: return tr("프리즘", "Prism")
    case .mosaic: return tr("모자이크", "Mosaic")
    case .papercut: return tr("페이퍼컷", "Papercut")
    case .bauhaus: return tr("바우하우스", "Bauhaus")
    case .inkWash: return tr("수묵", "Ink Wash")
    case .bloom: return tr("블룸", "Bloom")
    case .zen: return tr("젠", "Zen")
    case .origami: return tr("오리가미", "Origami")
    case .halftone: return tr("하프톤", "Halftone")
    }
  }
}

extension DashboardTheme.Family {
  var title: String {
    switch self {
    case .essentials: return tr("기본", "Essentials")
    case .nature: return tr("자연", "Nature")
    case .sky: return tr("하늘", "Sky")
    case .space: return tr("우주", "Space")
    case .technology: return tr("기술", "Technology")
    case .futuristic: return tr("미래", "Futuristic")
    case .materials: return tr("소재", "Materials")
    case .abstract: return tr("추상", "Abstract")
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
/// memory, and the last few families' thumbnails.
enum ThemeImages {
  private static var fullSize: (name: String, image: NSImage)?
  private static let thumbnails: NSCache<NSString, NSImage> = {
    let cache = NSCache<NSString, NSImage>()
    cache.countLimit = 30
    return cache
  }()

  static func image(named name: String, maxPixels: Int) -> NSImage? {
    let isThumbnail = maxPixels < 1000
    if isThumbnail, let cached = thumbnails.object(forKey: name as NSString) { return cached }
    if !isThumbnail, let fullSize, fullSize.name == name { return fullSize.image }
    guard let url = Bundle.main.url(forResource: name, withExtension: "jpg", subdirectory: "Themes"),
          let source = CGImageSourceCreateWithURL(url as CFURL, nil),
          let cg = CGImageSourceCreateThumbnailAtIndex(source, 0, [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixels,
          ] as CFDictionary)
    else { return nil }
    let image = NSImage(cgImage: cg, size: NSSize(width: cg.width, height: cg.height))
    if isThumbnail { thumbnails.setObject(image, forKey: name as NSString) } else { fullSize = (name, image) }
    return image
  }
}
