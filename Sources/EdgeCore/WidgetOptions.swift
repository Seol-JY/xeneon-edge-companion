import Foundation

public struct LauncherItem: Codable, Equatable, Identifiable, Sendable {
  public var id = UUID()
  public var title: String
  /// Bundle identifier, absolute app path, URL ("https://…"), or "shell:<command>".
  public var target: String

  public init(title: String, target: String) {
    self.title = title
    self.target = target
  }
}

/// The settings of one placed widget. Any kind can be placed several times, each with its own; a
/// kind reads only the fields it needs.
public struct WidgetOptions: Codable, Equatable, Sendable {
  /// Page shown by a web widget; a bare host gets https://.
  public var webURL = ""
  public var webZoom = 1.0
  public var terminalFontSize = 14.0
  public var terminalUseTmux = true
  /// The terminal's own tmux session, see `TmuxSessionName`.
  public var terminalSession = TmuxSessionName.first
  public var launcherItems = [
    LauncherItem(title: "Finder", target: "com.apple.finder"),
    LauncherItem(title: "Safari", target: "com.apple.Safari"),
    LauncherItem(title: "Activity Monitor", target: "com.apple.ActivityMonitor"),
    LauncherItem(title: "System Settings", target: "com.apple.systempreferences"),
  ]
  /// The SmartThings location a widget shows ("" for all), the devices it leaves out, and whether it lists scenes.
  public var smartThingsLocation = ""
  public var smartThingsHidden: [String] = []
  public var smartThingsScenes = true

  public init() {}

  // Decode leniently so adding a field never wipes existing settings.
  public init(from decoder: Decoder) throws {
    self.init()
    let c = try decoder.container(keyedBy: CodingKeys.self)
    func v<T: Decodable>(_ key: CodingKeys, _ current: T) -> T { (try? c.decodeIfPresent(T.self, forKey: key)) ?? current }
    webURL = v(.webURL, webURL)
    webZoom = v(.webZoom, webZoom)
    terminalFontSize = v(.terminalFontSize, terminalFontSize)
    terminalUseTmux = v(.terminalUseTmux, terminalUseTmux)
    terminalSession = v(.terminalSession, terminalSession)
    launcherItems = v(.launcherItems, launcherItems)
    smartThingsLocation = v(.smartThingsLocation, smartThingsLocation)
    smartThingsHidden = v(.smartThingsHidden, smartThingsHidden)
    smartThingsScenes = v(.smartThingsScenes, smartThingsScenes)
  }

  /// The one set all widgets shared in earlier versions, saved under the same names among the app's
  /// other settings; nil once widgets have their own. All those versions saved the launcher's items.
  public static func shared(in decoder: Decoder) -> WidgetOptions? {
    guard let c = try? decoder.container(keyedBy: CodingKeys.self), c.contains(.launcherItems) else { return nil }
    return try? WidgetOptions(from: decoder)
  }
}
