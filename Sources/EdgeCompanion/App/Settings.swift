import Combine
import EdgeCore
import Foundation

/// Settings that belong to one physical panel, keyed by its real serial number.
struct EdgeProfile: Codable, Equatable {
  var whiteBalance: WhiteBalance = .tunedD65
  /// Gains read from the panel the first time we saw it, so "restore" can put them back.
  var originalWhiteBalance: WhiteBalance?
  var originalColorPreset: UInt16?
  var applyColorOnConnect = true
  var touchCalibration: TouchCalibration = .identity
}

enum WidgetKind: String, Codable, CaseIterable, Identifiable {
  /// `network` also pages to disk activity; `system` pages to top processes.
  case clock, cpu, gpu, memory, network, sensors, battery, launcher, system, aiUsage, timer, volume
  /// Keep-awake durations and a sleep button.
  case sleep
  /// Current weather and forecast for a chosen place.
  case weather
  /// Discord voice: on a call or not, and with a linked app, who is in it.
  case discord
  /// Indoor temperature read through a user-selected Apple Home shortcut.
  case homeTemperature
  /// One full-height terminal, with its width configured separately.
  case terminal
  /// A web page (address in `AppSettings.webURL`).
  case web
  /// A photo, GIF or video on loop (file in `AppSettings.mediaItems`); any number may be placed.
  case media
  /// An empty cell for spacing; any number of them may be placed.
  case spacer
  var id: String { rawValue }

  /// Temporarily unavailable while shortcut execution causes system renderer load.
  var isAvailable: Bool { self != .homeTemperature }

  var allowsMultiple: Bool { self == .spacer || self == .media }

  /// Kinds from earlier versions, folded into the current ones (nil: dropped).
  static func migrating(_ raw: String) -> WidgetKind? {
    if let kind = WidgetKind(rawValue: raw) { return kind.isAvailable ? kind : nil }
    switch raw {
    case "disk": return .network
    case "processes": return .system
    case "claudeUsage", "codexUsage": return .aiUsage
    default: return nil   // bluetooth: shown in the power widget now
    }
  }
}

/// One widget on a dashboard page.
struct WidgetSlot: Codable, Equatable, Identifiable {
  var id = UUID()
  var kind: WidgetKind
  var size: WidgetSize = .small
  /// How opaque the user made this widget's card, 0 to 1; nil leaves it like the others.
  var cardOpacity: Double?

  init(id: UUID = UUID(), kind: WidgetKind, size: WidgetSize = .small) {
    self.id = id
    self.kind = kind
    self.size = size
  }

  private enum CodingKeys: String, CodingKey { case id, kind, size, cardOpacity }

  init(from decoder: Decoder) throws {
    let c = try decoder.container(keyedBy: CodingKeys.self)
    let raw = try c.decode(String.self, forKey: .kind)
    guard let kind = WidgetKind.migrating(raw) else {
      throw DecodingError.dataCorruptedError(forKey: .kind, in: c, debugDescription: "retired widget \(raw)")
    }
    self.kind = kind
    id = (try? c.decodeIfPresent(UUID.self, forKey: .id)) ?? UUID()
    size = (try? c.decodeIfPresent(WidgetSize.self, forKey: .size)) ?? .small
    cardOpacity = (try? c.decodeIfPresent(Double.self, forKey: .cardOpacity)).map { min(max($0, 0), 1) }
  }
}

/// A swipeable dashboard page; widgets pack into its two rows in order.
struct DashboardPage: Codable, Equatable, Identifiable {
  var id = UUID()
  var slots: [WidgetSlot]

  init(id: UUID = UUID(), slots: [WidgetSlot]) {
    self.id = id
    self.slots = slots
  }

  private enum CodingKeys: String, CodingKey { case id, slots }
  private struct LenientSlot: Decodable {
    let slot: WidgetSlot?
    init(from decoder: Decoder) throws { slot = try? WidgetSlot(from: decoder) }
  }

  /// Skips retired widget kinds and duplicates instead of failing the whole layout.
  init(from decoder: Decoder) throws {
    let c = try decoder.container(keyedBy: CodingKeys.self)
    id = (try? c.decodeIfPresent(UUID.self, forKey: .id)) ?? UUID()
    var seen = Set<WidgetKind>()
    slots = ((try? c.decode([LenientSlot].self, forKey: .slots)) ?? []).compactMap(\.slot).filter { $0.kind.allowsMultiple || seen.insert($0.kind).inserted }
  }

  static let defaultPages: [DashboardPage] = [
    DashboardPage(slots: [
      WidgetSlot(kind: .clock, size: .tall),
      WidgetSlot(kind: .network), WidgetSlot(kind: .cpu),
      WidgetSlot(kind: .sensors), WidgetSlot(kind: .gpu),
      WidgetSlot(kind: .battery), WidgetSlot(kind: .memory),
      WidgetSlot(kind: .system), WidgetSlot(kind: .aiUsage),
    ]),
    DashboardPage(slots: [
      WidgetSlot(kind: .launcher, size: .large),
    ]),
  ]
}

struct LauncherItem: Codable, Equatable, Identifiable {
  var id = UUID()
  var title: String
  /// Bundle identifier, absolute app path, URL ("https://…"), or "shell:<command>".
  var target: String
}

/// The file shown by one media widget.
struct MediaItem: Codable, Equatable {
  /// Name of the copy in `MediaLibrary.folder`.
  var file: String
  /// Name of the file the user picked, for display.
  var originalName: String
  /// Fill the card (cropping) rather than fit inside it.
  var fill = true
}

struct AppSettings: Codable, Equatable {
  var language: AppLanguage = .system

  // Touch
  var touchEnabled = true
  var longPressRightClick = true
  var horizontalMoveDrags = false
  var scrollSpeed = 1.0
  var momentumScrolling = true
  var restoreCursorAfterTouch = true

  // Edge as a dedicated surface
  var dashboardEnabled = true
  var mouseFenceEnabled = true
  /// Entering the Edge with Option held lets the pointer roam it until it leaves.
  var fenceBypassWithOption = true
  /// Keep the Dock off the Edge.
  var dockLockEnabled = true
  var evictWindows = true
  var ensureNativeResolution = true

  // Dashboard
  var terminalWidth = 1120.0
  var theme: DashboardTheme.ID = .midnight
  /// How opaque the user made the cards of each theme, by its ID; one that isn't here keeps its own.
  var cardOpacities: [String: Double] = [:]
  /// Off shows every theme's still image.
  var liveBackgrounds = true
  /// Shows the sky over `activeSkyPlace` in place of the theme's background.
  var skyBackground = false
  /// Nil follows the weather widget.
  var skyPlace: WeatherPlace?
  var terminalFontSize = 14.0
  var terminalUseTmux = true
  var pages: [DashboardPage] = DashboardPage.defaultPages
  var launcherItems: [LauncherItem] = [
    LauncherItem(title: "Finder", target: "com.apple.finder"),
    LauncherItem(title: "Safari", target: "com.apple.Safari"),
    LauncherItem(title: "Activity Monitor", target: "com.apple.ActivityMonitor"),
    LauncherItem(title: "System Settings", target: "com.apple.systempreferences"),
  ]
  /// Page shown by the web widget; a bare host gets https://.
  var webURL = ""
  var webZoom = 1.0
  /// A shortcut returning a temperature, and an optional room label.
  var homeTemperatureAutoRefresh = true
  var homeTemperatureShortcut = ""
  var homeTemperatureLabel = ""
  /// Place shown by the weather widget, picked from a search in Settings.
  var weatherPlace: WeatherPlace?
  var weatherUnit: WeatherUnit = .system
  /// Whether the weather widget stands on the sky as it is at the place, instead of the theme's card.
  var weatherSky = true
  /// The user's own Discord application for the RPC link; its secret is in the keychain.
  var discordClientID = ""
  /// Show each Mac notification banner across the dashboard for a moment.
  var notificationsEnabled = false
  /// Media widget files by slot id (uuidString).
  var mediaItems: [String: MediaItem] = [:]

  var profiles: [String: EdgeProfile] = [:]

  init() {}

  // Decode leniently so adding a field never wipes existing settings.
  init(from decoder: Decoder) throws {
    self.init()
    let c = try decoder.container(keyedBy: CodingKeys.self)
    func v<T: Decodable>(_ key: CodingKeys, _ current: T) -> T { (try? c.decodeIfPresent(T.self, forKey: key)) ?? current }
    language = v(.language, language)
    touchEnabled = v(.touchEnabled, touchEnabled)
    longPressRightClick = v(.longPressRightClick, longPressRightClick)
    horizontalMoveDrags = v(.horizontalMoveDrags, horizontalMoveDrags)
    scrollSpeed = v(.scrollSpeed, scrollSpeed)
    momentumScrolling = v(.momentumScrolling, momentumScrolling)
    restoreCursorAfterTouch = v(.restoreCursorAfterTouch, restoreCursorAfterTouch)
    dashboardEnabled = v(.dashboardEnabled, dashboardEnabled)
    mouseFenceEnabled = v(.mouseFenceEnabled, mouseFenceEnabled)
    fenceBypassWithOption = v(.fenceBypassWithOption, fenceBypassWithOption)
    dockLockEnabled = v(.dockLockEnabled, dockLockEnabled)
    evictWindows = v(.evictWindows, evictWindows)
    ensureNativeResolution = v(.ensureNativeResolution, ensureNativeResolution)
    terminalWidth = v(.terminalWidth, terminalWidth)
    theme = v(.theme, theme)
    cardOpacities = v(.cardOpacities, cardOpacities).mapValues { min(max($0, 0), 1) }
    liveBackgrounds = v(.liveBackgrounds, liveBackgrounds)
    skyBackground = v(.skyBackground, skyBackground)
    skyPlace = v(.skyPlace, skyPlace)
    terminalFontSize = v(.terminalFontSize, terminalFontSize)
    terminalUseTmux = v(.terminalUseTmux, terminalUseTmux)
    pages = v(.pages, pages)
    // Retired kinds can map onto a widget that already exists (e.g. processes → system):
    // keep the first occurrence across all pages, then drop pages left empty.
    var seen = Set<WidgetKind>()
    pages = pages.map { page in
      var p = page
      p.slots = page.slots.filter { $0.kind.allowsMultiple || seen.insert($0.kind).inserted }
      return p
    }.filter { !$0.slots.isEmpty }
    if pages.isEmpty { pages = DashboardPage.defaultPages }
    // Settings from before pages existed: keep the user's widgets on page 1 in column order.
    if (try? c.decodeIfPresent([DashboardPage].self, forKey: .pages)) == nil,
       let legacy = try? decoder.container(keyedBy: LegacyKeys.self).decodeIfPresent([String].self, forKey: .widgets) {
      pages = Self.migratedPages(from: legacy)
    }
    launcherItems = v(.launcherItems, launcherItems)
    webURL = v(.webURL, webURL)
    webZoom = v(.webZoom, webZoom)
    homeTemperatureAutoRefresh = v(.homeTemperatureAutoRefresh, homeTemperatureAutoRefresh)
    homeTemperatureShortcut = v(.homeTemperatureShortcut, homeTemperatureShortcut)
    homeTemperatureLabel = v(.homeTemperatureLabel, homeTemperatureLabel)
    weatherPlace = v(.weatherPlace, weatherPlace)
    weatherUnit = v(.weatherUnit, weatherUnit)
    weatherSky = v(.weatherSky, weatherSky)
    discordClientID = v(.discordClientID, discordClientID)
    notificationsEnabled = v(.notificationsEnabled, notificationsEnabled)
    mediaItems = v(.mediaItems, mediaItems)
    profiles = v(.profiles, profiles)
  }
}

extension AppSettings {
  private enum LegacyKeys: String, CodingKey { case widgets }

  /// Settings from before pages: start from the default layout, keeping only the widget kinds the
  /// user had (mapped onto today's kinds) plus anything new.
  static func migratedPages(from legacy: [String]) -> [DashboardPage] {
    let had = Set(legacy.compactMap(WidgetKind.migrating))
    let keep: Set<WidgetKind> = [.aiUsage]
    return DashboardPage.defaultPages.map { page in
      DashboardPage(slots: page.slots.filter { had.contains($0.kind) || keep.contains($0.kind) })
    }.filter { !$0.slots.isEmpty }
  }
}

extension AppSettings {
  /// How opaque the user made the current theme's cards, 0 to 1; nil leaves it to the theme.
  var themeOpacity: Double? { cardOpacities[theme.rawValue] }

  /// The place whose sky is behind the dashboard; nil for the theme's own background.
  var activeSkyPlace: WeatherPlace? { skyBackground ? skyPlace ?? weatherPlace : nil }

  /// The theme as the dashboard shows it.
  var dashboardTheme: DashboardTheme {
    let theme = DashboardTheme.theme(theme)
    return activeSkyPlace == nil ? theme : theme.overSky
  }

  /// The same for the terminal's card, which is solid until the user sets one of the two.
  var terminalOpacity: Double? {
    pages.flatMap(\.slots).first { $0.kind == .terminal }?.cardOpacity ?? themeOpacity
  }

  /// How opaque a widget's card is on the dashboard.
  func cardOpacity(of slot: WidgetSlot) -> Double {
    slot.cardOpacity ?? themeOpacity ?? (slot.kind == .terminal ? 1 : dashboardTheme.cardOpacity)
  }
}

/// Observable settings store persisted to UserDefaults as JSON.
final class SettingsStore: ObservableObject {
  static let shared = SettingsStore()
  private static let key = "settings.v1"

  @Published var settings: AppSettings {
    didSet {
      guard settings != oldValue else { return }
      ThemeStore.shared.apply(settings)
      save()
    }
  }

  private init() {
    if let data = UserDefaults.standard.data(forKey: Self.key),
       let decoded = try? JSONDecoder().decode(AppSettings.self, from: data) {
      settings = decoded
    } else {
      settings = AppSettings()
    }
    ThemeStore.shared.apply(settings)
  }

  func profile(for key: String) -> EdgeProfile {
    settings.profiles[key] ?? EdgeProfile()
  }

  func updateProfile(for key: String, _ change: (inout EdgeProfile) -> Void) {
    var p = profile(for: key)
    change(&p)
    settings.profiles[key] = p
  }

  private func save() {
    guard let data = try? JSONEncoder().encode(settings) else { return }
    UserDefaults.standard.set(data, forKey: Self.key)
  }
}
