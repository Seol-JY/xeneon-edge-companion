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
  /// Discord voice: on a call or not, and with a linked app, who is in it.
  case discord
  /// Indoor temperature read through a user-selected Apple Home shortcut.
  case homeTemperature
  /// A full-height terminal, at least two columns wide.
  case terminal
  /// A web page (address in `WidgetOptions.webURL`).
  case web
  /// A photo, GIF or video on loop (file in `AppSettings.mediaItems`).
  case media
  /// The whole machine in one widget.
  case monitor
  /// Every temperature zone, chip clocks, energy use, and what the battery reports.
  case temperatures, chipClocks, energy, batteryDetail
  /// Memory pressure and swap, volumes and SSD health, ping and link, busiest apps, a list of checks.
  case memoryPressure, storage, networkQuality, activity, diagnostics
  /// An empty cell for spacing.
  case spacer
  var id: String { rawValue }

  /// Temporarily unavailable while shortcut execution causes system renderer load.
  var isAvailable: Bool { self != .homeTemperature }

  /// Whether the kind reads `WidgetOptions`. Accounts (AI usage, Discord) belong to the whole app,
  /// and media widgets keep their files in `AppSettings`.
  var usesOptions: Bool {
    switch self {
    case .web, .terminal, .launcher: return true
    case .monitor, .temperatures, .chipClocks, .energy, .memoryPressure, .storage, .networkQuality, .activity, .batteryDetail, .diagnostics: return true
    default: return false
    }
  }

  /// Smallest footprint the widget works at.
  var minimumSize: WidgetSize { self == .terminal ? .large : .small }

  /// Footprint when added from the layout editor.
  var initialSize: WidgetSize {
    switch self {
    case .terminal, .monitor: return WidgetSize(columns: 4, rows: 2)
    case .temperatures, .chipClocks, .energy, .memoryPressure, .storage, .networkQuality, .activity, .batteryDetail, .diagnostics: return .wide
    default: return .small
    }
  }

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
  var options = WidgetOptions()

  init(id: UUID = UUID(), kind: WidgetKind, size: WidgetSize = .small) {
    self.id = id
    self.kind = kind
    self.size = size
  }

  private enum CodingKeys: String, CodingKey { case id, kind, size, options }

  init(from decoder: Decoder) throws {
    let c = try decoder.container(keyedBy: CodingKeys.self)
    let raw = try c.decode(String.self, forKey: .kind)
    guard let kind = WidgetKind.migrating(raw) else {
      throw DecodingError.dataCorruptedError(forKey: .kind, in: c, debugDescription: "retired widget \(raw)")
    }
    self.kind = kind
    id = (try? c.decodeIfPresent(UUID.self, forKey: .id)) ?? UUID()
    size = (try? c.decodeIfPresent(WidgetSize.self, forKey: .size)) ?? .small
    options = (try? c.decodeIfPresent(WidgetOptions.self, forKey: .options)) ?? WidgetOptions()
  }

  func encode(to encoder: Encoder) throws {
    var c = encoder.container(keyedBy: CodingKeys.self)
    try c.encode(id, forKey: .id)
    try c.encode(kind, forKey: .kind)
    try c.encode(size, forKey: .size)
    if kind.usesOptions { try c.encode(options, forKey: .options) }
  }
}

/// A swipeable dashboard page; widgets pack into its 8 × 2 grid in order.
struct DashboardPage: Codable, Equatable, Identifiable {
  var id = UUID()
  var slots: [WidgetSlot]

  init(id: UUID = UUID(), slots: [WidgetSlot]) {
    self.id = id
    self.slots = slots
  }

  /// Whether the page still has room after adding a widget, or after giving one a new size.
  func hasRoom(for size: WidgetSize, replacing id: UUID? = nil) -> Bool {
    GridLayout.pack(slots.filter { $0.id != id }.map(\.size) + [size]) != nil
  }

  /// The page itself, followed by extra pages for widgets that don't fit on it.
  func splitToFit() -> [DashboardPage] {
    let runs = GridLayout.paginate(slots.map(\.size))
    guard runs.count > 1 else { return [self] }
    return runs.enumerated().map { i, run in
      DashboardPage(id: i == 0 ? id : UUID(), slots: Array(slots[run]))
    }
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
      WidgetSlot(kind: .clock, size: WidgetSize(columns: 4, rows: 2)),
      WidgetSlot(kind: .network), WidgetSlot(kind: .cpu),
      WidgetSlot(kind: .sensors), WidgetSlot(kind: .gpu),
      WidgetSlot(kind: .battery), WidgetSlot(kind: .memory),
      WidgetSlot(kind: .system), WidgetSlot(kind: .aiUsage),
    ]),
    DashboardPage(slots: [
      WidgetSlot(kind: .launcher, size: WidgetSize(columns: 8, rows: 2)),
    ]),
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
  /// The widgets, each with its own settings in `WidgetSlot.options`.
  var pages: [DashboardPage] = DashboardPage.defaultPages
  /// What earlier versions had saved for kinds that were on no page when widgets got their own
  /// settings, by kind (rawValue). The first widget added of a kind takes it over.
  var unplacedOptions: [String: WidgetOptions] = [:]
  /// A shortcut returning a temperature, and an optional room label.
  var homeTemperatureAutoRefresh = true
  var homeTemperatureShortcut = ""
  var homeTemperatureLabel = ""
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
    pages = v(.pages, pages)
    let sharedOptions = WidgetOptions.shared(in: decoder)
    if sharedOptions != nil {
      // Most kinds could be placed only once then, and retired kinds can map onto a widget that
      // already exists (e.g. processes → system): keep the first occurrence across all pages.
      var seen = Set<WidgetKind>()
      for i in pages.indices {
        pages[i].slots.removeAll { $0.kind != .spacer && $0.kind != .media && !seen.insert($0.kind).inserted }
      }
    }
    pages.removeAll(where: \.slots.isEmpty)
    if pages.isEmpty { pages = DashboardPage.defaultPages }
    // Settings from before pages existed: keep the user's widgets on page 1 in column order.
    if (try? c.decodeIfPresent([DashboardPage].self, forKey: .pages)) == nil,
       let legacy = try? decoder.container(keyedBy: LegacyKeys.self).decodeIfPresent([String].self, forKey: .widgets) {
      pages = Self.migratedPages(from: legacy)
    }
    // The terminal used to take one column with a width in points; give it the nearest whole columns.
    let terminalWidth = (try? decoder.container(keyedBy: LegacyKeys.self).decodeIfPresent(Double.self, forKey: .terminalWidth)) ?? 1120
    pages = pages.flatMap { page in
      var p = page
      for i in p.slots.indices where p.slots[i].kind == .terminal {
        let columns = p.slots[i].size.columns
        p.slots[i].size = WidgetSize(columns: columns > 1 ? columns : Self.terminalColumns(forWidth: terminalWidth), rows: 2)
      }
      // Pages used to grow past eight columns.
      return p.splitToFit()
    }
    unplacedOptions = v(.unplacedOptions, unplacedOptions)
    if let sharedOptions {
      for kind in [WidgetKind.web, .terminal, .launcher] { unplacedOptions[kind.rawValue] = sharedOptions }
      for p in pages.indices {
        for s in pages[p].slots.indices where pages[p].slots[s].kind.usesOptions {
          pages[p].slots[s].options = sharedOptions
          unplacedOptions[pages[p].slots[s].kind.rawValue] = nil
        }
      }
    }
    homeTemperatureAutoRefresh = v(.homeTemperatureAutoRefresh, homeTemperatureAutoRefresh)
    homeTemperatureShortcut = v(.homeTemperatureShortcut, homeTemperatureShortcut)
    homeTemperatureLabel = v(.homeTemperatureLabel, homeTemperatureLabel)
    discordClientID = v(.discordClientID, discordClientID)
    notificationsEnabled = v(.notificationsEnabled, notificationsEnabled)
    mediaItems = v(.mediaItems, mediaItems)
    profiles = v(.profiles, profiles)
  }
}

extension AppSettings {
  private enum LegacyKeys: String, CodingKey { case widgets, terminalWidth }

  /// Whole columns nearest to a terminal width in points on the Edge's 2560 pt wide panel.
  private static func terminalColumns(forWidth width: Double) -> Int {
    let cell = GridLayout.Cells(in: CGSize(width: 2560 - Theme.padding * 2, height: 0), gap: Theme.gap).width
    return max(WidgetKind.terminal.minimumSize.columns, Int(((width + Theme.gap) / (cell + Theme.gap)).rounded()))
  }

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

/// The placed widgets, on whichever page they are.
extension AppSettings {
  private func location(of id: UUID) -> (page: Int, slot: Int)? {
    for (p, page) in pages.enumerated() {
      if let s = page.slots.firstIndex(where: { $0.id == id }) { return (p, s) }
    }
    return nil
  }

  func widget(_ id: UUID) -> WidgetSlot? {
    location(of: id).map { pages[$0.page].slots[$0.slot] }
  }

  /// The settings of one placed widget. Writing to a widget that is gone does nothing.
  subscript(widget id: UUID) -> WidgetOptions {
    get { widget(id)?.options ?? WidgetOptions() }
    set {
      guard let at = location(of: id) else { return }
      pages[at.page].slots[at.slot].options = newValue
    }
  }

  /// Adds a widget with settings of its own, starting from the defaults.
  mutating func addWidget(_ kind: WidgetKind, size: WidgetSize, toPage page: Int) -> UUID {
    var slot = WidgetSlot(kind: kind, size: size)
    if let earlier = unplacedOptions.removeValue(forKey: kind.rawValue) { slot.options = earlier }
    if kind == .terminal {
      slot.options.terminalSession = TmuxSessionName.unused(by: pages.flatMap(\.slots).filter { $0.kind == .terminal }.map(\.options.terminalSession))
    }
    pages[page].slots.append(slot)
    return slot.id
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

  private init() {
    if let data = UserDefaults.standard.data(forKey: Self.key),
       let decoded = try? JSONDecoder().decode(AppSettings.self, from: data) {
      settings = decoded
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
