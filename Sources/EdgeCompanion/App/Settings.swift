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
  /// One full-height terminal, at least two columns wide.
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

  /// Smallest footprint the widget works at.
  var minimumSize: WidgetSize { self == .terminal ? .large : .small }

  /// Footprint when added from the layout editor.
  var initialSize: WidgetSize { self == .terminal ? WidgetSize(columns: 4, rows: 2) : .small }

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

  init(id: UUID = UUID(), kind: WidgetKind, size: WidgetSize = .small) {
    self.id = id
    self.kind = kind
    self.size = size
  }

  private enum CodingKeys: String, CodingKey { case id, kind, size }

  init(from decoder: Decoder) throws {
    let c = try decoder.container(keyedBy: CodingKeys.self)
    let raw = try c.decode(String.self, forKey: .kind)
    guard let kind = WidgetKind.migrating(raw) else {
      throw DecodingError.dataCorruptedError(forKey: .kind, in: c, debugDescription: "retired widget \(raw)")
    }
    self.kind = kind
    id = (try? c.decodeIfPresent(UUID.self, forKey: .id)) ?? UUID()
    size = (try? c.decodeIfPresent(WidgetSize.self, forKey: .size)) ?? .small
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

  /// Whether a widget of this page works at `size` and has the room for it.
  func canResize(_ slot: WidgetSlot, to size: WidgetSize) -> Bool {
    let minimum = slot.kind.minimumSize
    return size != slot.size && size.columns >= minimum.columns && size.rows >= minimum.rows && hasRoom(for: size, replacing: slot.id)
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

  /// Skips retired widget kinds and duplicates instead of failing the whole layout.
  init(from decoder: Decoder) throws {
    let c = try decoder.container(keyedBy: CodingKeys.self)
    id = (try? c.decodeIfPresent(UUID.self, forKey: .id)) ?? UUID()
    var seen = Set<WidgetKind>()
    slots = ((try? c.decode([LenientSlot].self, forKey: .slots)) ?? []).compactMap(\.slot).filter { $0.kind.allowsMultiple || seen.insert($0.kind).inserted }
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
    launcherItems = v(.launcherItems, launcherItems)
    webURL = v(.webURL, webURL)
    webZoom = v(.webZoom, webZoom)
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

/// Changes to one placed widget, made from the layout editor and from the widget's own settings side.
extension AppSettings {
  private func location(of id: UUID) -> (page: Int, slot: Int)? {
    for (p, page) in pages.enumerated() {
      if let s = page.slots.firstIndex(where: { $0.id == id }) { return (p, s) }
    }
    return nil
  }

  mutating func resizeWidget(_ id: UUID, to size: WidgetSize) {
    guard let at = location(of: id) else { return }
    pages[at.page].slots[at.slot].size = size
  }

  mutating func removeWidget(_ id: UUID) {
    guard let at = location(of: id) else { return }
    pages[at.page].slots.remove(at: at.slot)
  }

  /// Swaps the widget with its neighbour in the page's order.
  mutating func shiftWidget(_ id: UUID, by delta: Int) {
    guard let at = location(of: id) else { return }
    let target = min(max(at.slot + delta, 0), pages[at.page].slots.count - 1)
    pages[at.page].slots.swapAt(at.slot, target)
  }

  /// False, changing nothing, when the other page has no room.
  @discardableResult
  mutating func moveWidget(_ id: UUID, toPage target: Int) -> Bool {
    guard let at = location(of: id), pages.indices.contains(target), target != at.page,
          pages[target].hasRoom(for: pages[at.page].slots[at.slot].size) else { return false }
    let slot = pages[at.page].slots.remove(at: at.slot)
    pages[target].slots.append(slot)
    return true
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
