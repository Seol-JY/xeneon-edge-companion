import Combine
import EdgeCore
import Foundation

/// The dashboard's grid; SwiftUI has a `GridLayout` of its own.
typealias EdgeGrid = EdgeCore.GridLayout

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
  /// Spotify's current track with artwork and playback controls.
  case spotify
  /// Indoor temperature read through a user-selected Apple Home shortcut.
  case homeTemperature
  /// Upcoming events and a month from the Mac's Calendar accounts.
  case calendar
  /// The terminal; one, as there is one session behind it.
  case terminal
  /// A web page (address in `AppSettings.webURL`).
  case web
  /// A photo, GIF or video on loop (file in `AppSettings.mediaItems`), or a Photos album as a
  /// slideshow (`AppSettings.photoAlbums`).
  case media
  /// Retired: held a gap open before widgets had spots of their own. Still read from pages saved
  /// then, to find the gaps, and never placed.
  case spacer
  var id: String { rawValue }

  /// `homeTemperature` is unavailable while shortcut execution causes system renderer load.
  var isAvailable: Bool { self != .homeTemperature && self != .spacer }

  /// Any widget can be placed several times, except the ones with a single thing behind them.
  var isSingle: Bool { self == .terminal || self == .web }

  /// Smallest footprint the widget works at.
  var minimumSize: WidgetSize { self == .terminal ? .wide : .small }

  /// Footprint when added.
  var initialSize: WidgetSize {
    switch self {
    case .terminal: return WidgetSize(columns: 4, rows: 2)
    // These read best side by side.
    case .spotify, .weather: return .wide
    default: return .small
    }
  }

  /// Kinds from earlier versions, folded into the current ones (nil: dropped).
  static func migrating(_ raw: String) -> WidgetKind? {
    if let kind = WidgetKind(rawValue: raw) { return kind.isAvailable || kind == .spacer ? kind : nil }
    switch raw {
    case "disk": return .network
    case "processes": return .system
    case "claudeUsage", "codexUsage": return .aiUsage
    default: return nil   // bluetooth: shown in the power widget now
    }
  }
}

/// What one placed widget shows. Each widget has its own, so two clocks can differ; a kind reads
/// only the fields it uses, and nil means its default.
struct WidgetOptions: Codable, Equatable {
  var clock: ClockOptions?
  /// The place of a weather widget, and of a clock's weather and sun times.
  var place: WeatherPlace?
  var weatherSource: WeatherSource?
  var launcherItems: [LauncherItem]?
}

/// One widget on a dashboard page.
struct WidgetSlot: Codable, Equatable, Identifiable {
  var id = UUID()
  var kind: WidgetKind
  var size: WidgetSize = .small
  /// Where it sits on the page's grid; without one it takes the first free spot.
  var spot: GridSpot?
  var options = WidgetOptions()

  init(id: UUID = UUID(), kind: WidgetKind, size: WidgetSize? = nil, spot: GridSpot? = nil, options: WidgetOptions = WidgetOptions()) {
    self.id = id
    self.kind = kind
    self.size = size ?? kind.initialSize
    self.spot = spot
    self.options = options
  }

  var clockOptions: ClockOptions { options.clock ?? ClockOptions() }
  var weatherSource: WeatherSource { options.weatherSource ?? .auto }
  var launcherItems: [LauncherItem] { options.launcherItems ?? LauncherItem.defaults }

  private enum CodingKeys: String, CodingKey { case id, kind, size, spot, options }

  init(from decoder: Decoder) throws {
    let c = try decoder.container(keyedBy: CodingKeys.self)
    let raw = try c.decode(String.self, forKey: .kind)
    guard let kind = WidgetKind.migrating(raw) else {
      throw DecodingError.dataCorruptedError(forKey: .kind, in: c, debugDescription: "retired widget \(raw)")
    }
    self.kind = kind
    id = (try? c.decodeIfPresent(UUID.self, forKey: .id)) ?? UUID()
    size = (try? c.decodeIfPresent(WidgetSize.self, forKey: .size)) ?? .small
    spot = try? c.decodeIfPresent(GridSpot.self, forKey: .spot)
    options = (try? c.decodeIfPresent(WidgetOptions.self, forKey: .options)) ?? WidgetOptions()
  }
}

/// A swipeable dashboard page; its widgets sit on a grid of 7 columns by 2 rows.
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

  /// Skips retired widget kinds instead of failing the whole layout.
  init(from decoder: Decoder) throws {
    let c = try decoder.container(keyedBy: CodingKeys.self)
    id = (try? c.decodeIfPresent(UUID.self, forKey: .id)) ?? UUID()
    slots = ((try? c.decode([LenientSlot].self, forKey: .slots)) ?? []).compactMap(\.slot)
  }

  static let defaultPages: [DashboardPage] = [
    DashboardPage(slots: [
      WidgetSlot(kind: .clock, size: .large),
      WidgetSlot(kind: .network), WidgetSlot(kind: .cpu),
      WidgetSlot(kind: .sensors), WidgetSlot(kind: .gpu),
      WidgetSlot(kind: .battery), WidgetSlot(kind: .memory),
      WidgetSlot(kind: .system), WidgetSlot(kind: .aiUsage, size: .wide),
    ]).settled(),
    DashboardPage(slots: [
      WidgetSlot(kind: .launcher, size: .large),
    ]).settled(),
  ]
}

extension DashboardPage {
  /// Where the widgets are. One that found no room is left out, which the editor never lets happen.
  var placements: [EdgeGrid.Placement] {
    EdgeGrid.place(slots.map(\.size), at: slots.map(\.spot)).placements
  }

  var freeCells: Int { EdgeGrid.columns * EdgeGrid.rows - placements.reduce(0) { $0 + $1.size.cells } }

  /// The page with every widget's spot written down.
  func settled() -> DashboardPage {
    var page = self
    page.arrange(placements)
    return page
  }

  /// Takes over a new arrangement of the page's widgets.
  mutating func arrange(_ placements: [EdgeGrid.Placement]) {
    for p in placements where slots.indices.contains(p.index) {
      slots[p.index].size = p.size
      slots[p.index].spot = p.spot
    }
  }

  /// The arrangement with one more widget, at `spot` if it is free; nil when the page has no room.
  func placements(adding size: WidgetSize, at spot: GridSpot? = nil) -> [EdgeGrid.Placement]? {
    EdgeGrid.adding(size, index: slots.count, at: spot, to: placements)
  }

  /// Puts a widget on the page; false when it has no room.
  @discardableResult
  mutating func add(_ slot: WidgetSlot, at spot: GridSpot? = nil) -> Bool {
    guard let placed = placements(adding: slot.size, at: spot ?? slot.spot) else { return false }
    slots.append(slot)
    arrange(placed)
    return true
  }

  /// Moves a widget to a spot, others stepping aside; false when they can't.
  @discardableResult
  mutating func move(_ id: UUID, to spot: GridSpot) -> Bool {
    guard let index = slots.firstIndex(where: { $0.id == id }), let placed = EdgeGrid.moving(index, of: placements, to: spot) else { return false }
    arrange(placed)
    return true
  }

  func placements(resizing id: UUID, to size: WidgetSize) -> [EdgeGrid.Placement]? {
    guard let index = slots.firstIndex(where: { $0.id == id }), size.columns >= slots[index].kind.minimumSize.columns,
          size.rows >= slots[index].kind.minimumSize.rows else { return nil }
    return EdgeGrid.resizing(index, of: placements, to: size)
  }

  @discardableResult
  mutating func resize(_ id: UUID, to size: WidgetSize) -> Bool {
    guard let placed = placements(resizing: id, to: size) else { return false }
    arrange(placed)
    return true
  }
}

struct LauncherItem: Codable, Equatable, Identifiable {
  var id = UUID()
  var title: String
  /// Bundle identifier, absolute app path, URL ("https://…"), or "shell:<command>".
  var target: String

  static let defaults = [
    LauncherItem(title: "Finder", target: "com.apple.finder"),
    LauncherItem(title: "Safari", target: "com.apple.Safari"),
    LauncherItem(title: "Activity Monitor", target: "com.apple.ActivityMonitor"),
    LauncherItem(title: "System Settings", target: "com.apple.systempreferences"),
  ]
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

/// The Photos album or folder shown by one media widget.
struct PhotoAlbumItem: Codable, Equatable {
  /// PhotoKit's local identifier of the album or folder.
  var collectionID: String
  /// Its name when picked, for display.
  var title: String
  /// Seconds each photo stays on screen.
  var interval = 15.0
  var shuffle = false
  /// Fill the card (cropping) rather than fit inside it.
  var fill = true

  static let intervals: [Double] = [5, 10, 15, 30, 60, 300, 900, 3600]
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
  /// 2: pages are a fixed grid and each widget carries its spot and its own options.
  var layoutVersion = AppSettings.currentLayout
  static let currentLayout = 2
  var terminalFontSize = 14.0
  var terminalUseTmux = true
  var pages: [DashboardPage] = DashboardPage.defaultPages

  // What every widget of a kind shared before each had its own options. Read once to hand them
  // over, and still saved so that going back to an earlier version finds its settings.
  var terminalWidth = 1120.0
  var launcherItems = LauncherItem.defaults
  var clock = ClockOptions()
  var weatherPlace: WeatherPlace?
  var weatherSource: WeatherSource = .auto

  /// Page shown by the web widget; a bare host gets https://.
  var webURL = ""
  var webZoom = 1.0
  /// Opt in only for a dashboard site that repeatedly saves large state.
  var webLimitStorageWrites = false
  /// A shortcut returning a temperature, and an optional room label.
  var homeTemperatureAutoRefresh = true
  var homeTemperatureShortcut = ""
  var homeTemperatureLabel = ""
  var weatherUnit: WeatherUnit = .system
  /// The user's own Discord application for the RPC link; its secret is in the keychain.
  var discordClientID = ""
  /// Calendars the calendar widget leaves out, by EventKit identifier.
  var hiddenCalendars: [String] = []
  /// Show each Mac notification banner across the dashboard for a moment.
  var notificationsEnabled = false
  /// Media widget files by slot id (uuidString).
  var mediaItems: [String: MediaItem] = [:]
  /// Media widgets showing a Photos album instead of a file, by slot id (uuidString).
  var photoAlbums: [String: PhotoAlbumItem] = [:]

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
    terminalFontSize = v(.terminalFontSize, terminalFontSize)
    terminalUseTmux = v(.terminalUseTmux, terminalUseTmux)
    pages = v(.pages, pages)
    layoutVersion = v(.layoutVersion, 0)
    // Only one of a kind with a single thing behind it: keep the first across all pages.
    var seen = Set<WidgetKind>()
    pages = pages.map { page in
      var p = page
      p.slots = page.slots.filter { !$0.kind.isSingle || seen.insert($0.kind).inserted }
      return p
    }
    // Settings from before pages existed: keep the user's widgets on page 1 in column order.
    var fromDefaults = false
    if (try? c.decodeIfPresent([DashboardPage].self, forKey: .pages)) == nil,
       let legacy = try? decoder.container(keyedBy: LegacyKeys.self).decodeIfPresent([String].self, forKey: .widgets) {
      pages = Self.migratedPages(from: legacy)
      fromDefaults = true
    }
    launcherItems = v(.launcherItems, launcherItems)
    clock = v(.clock, clock)
    webURL = v(.webURL, webURL)
    webZoom = v(.webZoom, webZoom)
    webLimitStorageWrites = v(.webLimitStorageWrites, webLimitStorageWrites)
    homeTemperatureAutoRefresh = v(.homeTemperatureAutoRefresh, homeTemperatureAutoRefresh)
    homeTemperatureShortcut = v(.homeTemperatureShortcut, homeTemperatureShortcut)
    homeTemperatureLabel = v(.homeTemperatureLabel, homeTemperatureLabel)
    weatherPlace = v(.weatherPlace, weatherPlace)
    weatherUnit = v(.weatherUnit, weatherUnit)
    weatherSource = v(.weatherSource, weatherSource)
    discordClientID = v(.discordClientID, discordClientID)
    hiddenCalendars = v(.hiddenCalendars, hiddenCalendars)
    notificationsEnabled = v(.notificationsEnabled, notificationsEnabled)
    mediaItems = v(.mediaItems, mediaItems)
    photoAlbums = v(.photoAlbums, photoAlbums)
    profiles = v(.profiles, profiles)

    if layoutVersion < Self.currentLayout {
      if !fromDefaults { moveToGrid() }
      handOverSharedOptions()
      layoutVersion = Self.currentLayout
    }
    pages = pages.map { page in
      var p = page
      p.slots.removeAll { $0.kind == .spacer }
      return p
    }.filter { !$0.slots.isEmpty }
    if pages.isEmpty { pages = DashboardPage.defaultPages }
  }
}

extension AppSettings {
  /// Pages from before the fixed grid: each widget goes to the cells nearest to where it was on
  /// screen, and the "empty space" tiles leave their gaps behind.
  private mutating func moveToGrid() {
    pages = pages.flatMap { page -> [DashboardPage] in
      let items = page.slots.map { LegacyGrid.Item(size: $0.size, isTerminal: $0.kind == .terminal, isSpacer: $0.kind == .spacer) }
      return LegacyGrid.pages(items, terminalWidth: terminalWidth).enumerated().map { i, placements in
        // The first keeps the page's identity; widgets that found no room continue on new ones.
        DashboardPage(id: i == 0 ? page.id : UUID(), slots: placements.sorted { $0.index < $1.index }.map { placement in
          var slot = page.slots[placement.index]
          slot.size = placement.size
          slot.spot = placement.spot
          return slot
        })
      }
    }
  }

  /// Gives every widget the options all of its kind shared until now.
  private mutating func handOverSharedOptions() {
    for p in pages.indices {
      for i in pages[p].slots.indices {
        switch pages[p].slots[i].kind {
        case .clock:
          pages[p].slots[i].options.clock = clock
          pages[p].slots[i].options.place = weatherPlace
        case .weather:
          pages[p].slots[i].options.place = weatherPlace
          pages[p].slots[i].options.weatherSource = weatherSource
        case .launcher:
          pages[p].slots[i].options.launcherItems = launcherItems
        default: break
        }
      }
    }
  }

  var slots: [WidgetSlot] { pages.flatMap(\.slots) }

  func slot(_ id: UUID) -> WidgetSlot? { slots.first { $0.id == id } }

  /// The page a widget is on.
  func pageIndex(of id: UUID) -> Int? { pages.firstIndex { $0.slots.contains { $0.id == id } } }

  mutating func updateSlot(_ id: UUID, _ change: (inout WidgetSlot) -> Void) {
    guard let p = pageIndex(of: id), let i = pages[p].slots.firstIndex(where: { $0.id == id }) else { return }
    change(&pages[p].slots[i])
  }

  /// A new widget of a kind. It starts like the first one of its kind already placed, so a second
  /// clock or weather widget is a copy to change rather than a blank to fill in.
  func newSlot(_ kind: WidgetKind) -> WidgetSlot {
    var options = slots.first { $0.kind == kind }?.options ?? WidgetOptions()
    if options.place == nil, kind == .clock || kind == .weather { options.place = slots.lazy.compactMap(\.options.place).first }
    return WidgetSlot(kind: kind, options: options)
  }

  /// The forecast source to use for a place: the one a weather widget showing it has.
  func weatherSource(for place: WeatherPlace) -> WeatherSource {
    slots.first { $0.kind == .weather && $0.options.place == place }?.weatherSource ?? .auto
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
  /// Moves the page to another place in the order.
  mutating func reorderPage(_ id: UUID, to index: Int) {
    guard let from = pages.firstIndex(where: { $0.id == id }), pages.indices.contains(index), index != from else { return }
    pages.insert(pages.remove(at: from), at: index)
  }
}

/// Observable settings store persisted to UserDefaults as JSON.
final class SettingsStore: ObservableObject {
  static let shared = SettingsStore()
  private static let key = "settings.v1"

  @Published var settings: AppSettings {
    didSet {
      guard settings != oldValue else { return }
      save()
    }
  }

  /// The settings as they were before the move to the fixed grid, kept untouched.
  private static let beforeGridKey = "settings.before-grid"

  private init() {
    if let data = UserDefaults.standard.data(forKey: Self.key),
       let decoded = try? JSONDecoder().decode(AppSettings.self, from: data) {
      settings = decoded
      let saved = (try? JSONSerialization.jsonObject(with: data) as? [String: Any])?["layoutVersion"] as? Int ?? 0
      if saved < AppSettings.currentLayout {
        if UserDefaults.standard.data(forKey: Self.beforeGridKey) == nil { UserDefaults.standard.set(data, forKey: Self.beforeGridKey) }
        // Written back at once, so the pages are moved to the grid only this one time.
        save()
      }
    } else {
      settings = AppSettings()
    }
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
