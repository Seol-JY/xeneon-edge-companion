import CoreGraphics
import Foundation

// SmartThings REST API (api.smartthings.com/v1): devices with their status, rooms, locations and
// scenes, and the commands the widget sends. Pure parsing and decisions, so they can be unit tested.

/// One attribute's value, such as `switch` = "on" or `temperature` = 21.5 °C.
public struct SmartThingsValue: Equatable, Sendable {
  public var string: String?
  public var number: Double?
  public var unit: String?

  public init(string: String? = nil, number: Double? = nil, unit: String? = nil) {
    self.string = string
    self.number = number
    self.unit = unit
  }

  public static func text(_ s: String) -> SmartThingsValue { SmartThingsValue(string: s) }
  public static func number(_ n: Double, unit: String? = nil) -> SmartThingsValue { SmartThingsValue(number: n, unit: unit) }

  /// `{"value": …, "unit": …}`; nil for null values and anything that isn't text or a number.
  static func parse(_ any: Any?) -> SmartThingsValue? {
    guard let object = any as? [String: Any] else { return nil }
    let unit = object["unit"] as? String
    switch object["value"] {
    case let n as NSNumber:
      if CFGetTypeID(n) == CFBooleanGetTypeID() { return SmartThingsValue(string: n.boolValue ? "true" : "false", unit: unit) }
      return SmartThingsValue(number: n.doubleValue, unit: unit)
    case let s as String:
      return SmartThingsValue(string: s, number: Double(s), unit: unit)
    default:
      return nil
    }
  }
}

/// Attributes of a device's main component: capability → attribute → value.
public typealias SmartThingsStatus = [String: [String: SmartThingsValue]]

public struct SmartThingsLocation: Equatable, Identifiable, Sendable {
  public var id: String
  public var name: String
  public init(id: String, name: String) { self.id = id; self.name = name }
}

public struct SmartThingsRoom: Equatable, Identifiable, Sendable {
  public var id: String
  public var name: String
  public var locationID: String
  public init(id: String, name: String, locationID: String) { self.id = id; self.name = name; self.locationID = locationID }
}

public struct SmartThingsScene: Equatable, Identifiable, Sendable {
  public var id: String
  public var name: String
  public var locationID: String?
  public init(id: String, name: String, locationID: String? = nil) { self.id = id; self.name = name; self.locationID = locationID }
}

/// What a tap on a device's tile does.
public enum SmartThingsControl: Equatable, Sendable {
  /// `switch`: lights, plugs, TVs, fans, air conditioners.
  case power
  case lock
  /// `garageDoorControl` or `doorControl`.
  case door
  case shade
  case valve
  /// Sensors and anything else the widget only reads.
  case none
}

/// How a tile is drawn: lit, quiet, or asking for attention (unlocked, open, wet).
public enum SmartThingsEmphasis: Equatable, Sendable {
  case off, on, alert, critical
}

public enum SmartThingsAction: Equatable, Sendable {
  case power(Bool)
  /// 1–100; 0 is sent as `power(false)`.
  case level(Int)
  case lock(Bool)
  case door(open: Bool)
  case shade(open: Bool)
  case valve(open: Bool)
  case setpoint(Double)
}

public struct SmartThingsCommand: Equatable, Encodable, Sendable {
  public enum Argument: Equatable, Encodable, Sendable {
    case int(Int)
    case number(Double)

    public func encode(to encoder: Encoder) throws {
      var c = encoder.singleValueContainer()
      switch self {
      case let .int(i): try c.encode(i)
      case let .number(n): try c.encode(n)
      }
    }
  }

  public var component = "main"
  public var capability: String
  public var command: String
  public var arguments: [Argument] = []

  public init(capability: String, command: String, arguments: [Argument] = []) {
    self.capability = capability
    self.command = command
    self.arguments = arguments
  }

  /// The body of POST /v1/devices/{deviceId}/commands.
  public static func body(_ commands: [SmartThingsCommand]) -> Data {
    struct Body: Encodable { var commands: [SmartThingsCommand] }
    let encoder = JSONEncoder()
    encoder.outputFormatting = .sortedKeys
    return (try? encoder.encode(Body(commands: commands))) ?? Data()
  }
}

/// The setpoint a thermostat or air conditioner tile changes with − and +.
public struct SmartThingsSetpoint: Equatable, Sendable {
  public var capability: String
  public var command: String
  public var attribute: String
  public var value: Double?
  public var unit: String?

  /// Whole degrees in Fahrenheit, half degrees in Celsius.
  public var step: Double { unit == "F" ? 1 : 0.5 }

  public func clamp(_ v: Double) -> Double {
    let range: ClosedRange<Double> = unit == "F" ? 45 ... 95 : 7 ... 35
    return min(max((v / step).rounded() * step, range.lowerBound), range.upperBound)
  }
}

public struct SmartThingsDevice: Equatable, Identifiable, Sendable {
  public var id: String
  public var label: String
  public var roomID: String?
  public var locationID: String?
  /// The main component's first category, such as "Light", "SmartPlug" or "Thermostat".
  public var category: String
  /// The main component's capabilities.
  public var capabilities: Set<String>
  public var status: SmartThingsStatus
  /// From `healthState` when the list was read with `includeHealth`; nil if unknown.
  public var online: Bool?
  /// False when the list came without status (no `includeStatus`), so it has to be read per device.
  public var hasStatus: Bool

  public init(id: String, label: String, roomID: String? = nil, locationID: String? = nil, category: String = "",
              capabilities: Set<String> = [], status: SmartThingsStatus = [:], online: Bool? = nil, hasStatus: Bool = true) {
    self.id = id; self.label = label; self.roomID = roomID; self.locationID = locationID; self.category = category
    self.capabilities = capabilities; self.status = status; self.online = online; self.hasStatus = hasStatus
  }

  public func value(_ capability: String, _ attribute: String) -> SmartThingsValue? { status[capability]?[attribute] }
  func text(_ capability: String, _ attribute: String) -> String? { value(capability, attribute)?.string }

  /// Capabilities the widget can show or control. Devices with none (hubs, bridges) aren't listed.
  public static let known: Set<String> = [
    "switch", "switchLevel", "lock", "doorControl", "garageDoorControl", "windowShade", "valve",
    "thermostatHeatingSetpoint", "thermostatCoolingSetpoint", "temperatureMeasurement", "relativeHumidityMeasurement",
    "contactSensor", "motionSensor", "presenceSensor", "waterSensor", "smokeDetector", "carbonMonoxideDetector",
    "powerMeter", "button",
  ]

  public var isShowable: Bool { !capabilities.isDisjoint(with: Self.known) }
  public var isOffline: Bool { online == false }

  // MARK: Control

  public var control: SmartThingsControl {
    if capabilities.contains("lock") { return .lock }
    if capabilities.contains("garageDoorControl") || capabilities.contains("doorControl") { return .door }
    if capabilities.contains("valve") { return .valve }
    if capabilities.contains("windowShade") { return .shade }
    if capabilities.contains("switch") { return .power }
    return .none
  }

  /// What a tap on the tile does now, or nil if a tap does nothing.
  public var tapAction: SmartThingsAction? {
    switch control {
    case .power: return .power(!(isOn ?? false))
    case .lock: return .lock(lockState != "locked")
    case .door: return .door(open: doorState == "closed" || doorState == "closing")
    case .shade: return .shade(open: shadeState == "closed" || shadeState == "closing")
    case .valve: return .valve(open: valveState == "closed")
    case .none: return nil
    }
  }

  /// Unlocking, and moving doors and valves, ask for a second tap: they act on the house where
  /// nobody may be watching. Locking doesn't.
  public func needsConfirmation(_ action: SmartThingsAction) -> Bool {
    switch action {
    case let .lock(lock): return !lock
    case .door, .valve: return true
    default: return false
    }
  }

  public func commands(for action: SmartThingsAction) -> [SmartThingsCommand] {
    switch action {
    case let .power(on):
      return capabilities.contains("switch") ? [SmartThingsCommand(capability: "switch", command: on ? "on" : "off")] : []
    case let .level(level):
      guard capabilities.contains("switchLevel") else { return [] }
      let clamped = min(max(level, 0), 100)
      if clamped == 0 { return commands(for: .power(false)) }
      let set = SmartThingsCommand(capability: "switchLevel", command: "setLevel", arguments: [.int(clamped)])
      // Not every dimmer turns on by itself when its level is set.
      return isOn == false && capabilities.contains("switch") ? [SmartThingsCommand(capability: "switch", command: "on"), set] : [set]
    case let .lock(lock):
      return capabilities.contains("lock") ? [SmartThingsCommand(capability: "lock", command: lock ? "lock" : "unlock")] : []
    case let .door(open):
      let capability = capabilities.contains("garageDoorControl") ? "garageDoorControl" : "doorControl"
      return capabilities.contains(capability) ? [SmartThingsCommand(capability: capability, command: open ? "open" : "close")] : []
    case let .shade(open):
      return capabilities.contains("windowShade") ? [SmartThingsCommand(capability: "windowShade", command: open ? "open" : "close")] : []
    case let .valve(open):
      return capabilities.contains("valve") ? [SmartThingsCommand(capability: "valve", command: open ? "open" : "close")] : []
    case let .setpoint(value):
      guard let setpoint else { return [] }
      return [SmartThingsCommand(capability: setpoint.capability, command: setpoint.command, arguments: [.number(setpoint.clamp(value))])]
    }
  }

  /// The attributes an action is expected to change, shown at once while the device catches up.
  public func expectedValues(for action: SmartThingsAction) -> [(capability: String, attribute: String, value: SmartThingsValue)] {
    switch action {
    case let .power(on):
      return [("switch", "switch", .text(on ? "on" : "off"))]
    case let .level(level):
      let clamped = min(max(level, 0), 100)
      if clamped == 0 { return expectedValues(for: .power(false)) }
      return [("switchLevel", "level", .number(Double(clamped), unit: "%")), ("switch", "switch", .text("on"))]
    case let .lock(lock):
      return [("lock", "lock", .text(lock ? "locked" : "unlocked"))]
    case let .door(open):
      let capability = capabilities.contains("garageDoorControl") ? "garageDoorControl" : "doorControl"
      return [(capability, "door", .text(open ? "opening" : "closing"))]
    case let .shade(open):
      return [("windowShade", "windowShade", .text(open ? "opening" : "closing"))]
    case let .valve(open):
      return [("valve", "valve", .text(open ? "open" : "closed"))]
    case let .setpoint(value):
      guard let setpoint else { return [] }
      return [(setpoint.capability, setpoint.attribute, .number(setpoint.clamp(value), unit: setpoint.unit))]
    }
  }

  // MARK: Readings

  public var isOn: Bool? { text("switch", "switch").map { $0 == "on" } }

  /// 0–100 for dimmers.
  public var level: Int? {
    guard capabilities.contains("switchLevel"), let n = value("switchLevel", "level")?.number else { return nil }
    return Int(n.rounded())
  }

  public var lockState: String? { text("lock", "lock") }
  public var doorState: String? { text("garageDoorControl", "door") ?? text("doorControl", "door") }
  public var shadeState: String? { text("windowShade", "windowShade") }
  public var valveState: String? { text("valve", "valve") }
  public var temperature: SmartThingsValue? { value("temperatureMeasurement", "temperature") }
  public var humidity: Double? { value("relativeHumidityMeasurement", "humidity")?.number }
  public var contact: String? { text("contactSensor", "contact") }
  public var motion: String? { text("motionSensor", "motion") }
  public var presence: String? { text("presenceSensor", "presence") }
  public var water: String? { text("waterSensor", "water") }
  public var smoke: String? { text("smokeDetector", "smoke") }
  public var carbonMonoxide: String? { text("carbonMonoxideDetector", "carbonMonoxide") }
  public var battery: Int? { value("battery", "battery")?.number.map { Int($0.rounded()) } }
  public var power: Double? { value("powerMeter", "power")?.number }
  public var thermostatMode: String? { text("thermostatMode", "thermostatMode") ?? text("airConditionerMode", "airConditionerMode") }
  public var operatingState: String? { text("thermostatOperatingState", "thermostatOperatingState") }

  /// Cooling when the mode says so or nothing else is there; heating otherwise.
  public var setpoint: SmartThingsSetpoint? {
    let heat = capabilities.contains("thermostatHeatingSetpoint")
    let cool = capabilities.contains("thermostatCoolingSetpoint")
    guard heat || cool else { return nil }
    let mode = thermostatMode?.lowercased() ?? ""
    let useCool = cool && (!heat || mode == "cool" || mode == "dry")
    let attribute = useCool ? "coolingSetpoint" : "heatingSetpoint"
    let capability = useCool ? "thermostatCoolingSetpoint" : "thermostatHeatingSetpoint"
    let v = value(capability, attribute)
    return SmartThingsSetpoint(capability: capability, command: useCool ? "setCoolingSetpoint" : "setHeatingSetpoint",
                               attribute: attribute, value: v?.number, unit: v?.unit ?? temperature?.unit)
  }

  public var emphasis: SmartThingsEmphasis {
    if water == "wet" || smoke == "detected" || carbonMonoxide == "detected" { return .critical }
    switch control {
    case .lock:
      guard let lockState else { return .off }
      return lockState == "locked" ? .on : .alert
    case .door:
      guard let doorState, doorState != "unknown" else { return .off }
      return doorState == "closed" ? .off : .alert
    case .shade:
      guard let shadeState, shadeState != "unknown" else { return .off }
      return shadeState == "closed" ? .off : .on
    case .valve:
      return valveState == "open" ? .on : .off
    case .power:
      return isOn == true ? .on : .off
    case .none:
      if contact == "open" { return .alert }
      if motion == "active" || presence == "present" { return .on }
      return .off
    }
  }

  // MARK: Parsing

  /// One item of GET /v1/devices, read with `includeStatus=true&includeHealth=true` when possible.
  static func parse(_ item: [String: Any]) -> SmartThingsDevice? {
    guard let id = item["deviceId"] as? String, !id.isEmpty else { return nil }
    let label = (item["label"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? item["name"] as? String ?? id
    let components = item["components"] as? [[String: Any]] ?? []
    let main = components.first { $0["id"] as? String == "main" } ?? components.first
    var capabilities = Set<String>()
    var status = SmartThingsStatus()
    var hasStatus = false
    for capability in main?["capabilities"] as? [[String: Any]] ?? [] {
      guard let cid = capability["id"] as? String else { continue }
      capabilities.insert(cid)
      if let attributes = capability["status"] as? [String: Any] {
        hasStatus = true
        status[cid] = attributes.compactMapValues(SmartThingsValue.parse)
      }
    }
    let categories = main?["categories"] as? [[String: Any]] ?? []
    let category = categories.first?["name"] as? String ?? ""
    var online: Bool?
    if let health = item["healthState"] as? [String: Any], let state = health["state"] as? String {
      online = state.uppercased() != "OFFLINE"
    }
    return SmartThingsDevice(id: id, label: label, roomID: (item["roomId"] as? String).flatMap { $0.isEmpty ? nil : $0 },
                             locationID: item["locationId"] as? String, category: category, capabilities: capabilities,
                             status: status, online: online, hasStatus: hasStatus || capabilities.isEmpty)
  }
}

// MARK: - Responses

public enum SmartThingsParser {
  public static let api = URL(string: "https://api.smartthings.com/v1/")!

  public static var devicesURL: URL { URL(string: "devices?includeStatus=true&includeHealth=true", relativeTo: api)!.absoluteURL }
  public static var locationsURL: URL { URL(string: "locations", relativeTo: api)!.absoluteURL }
  public static var scenesURL: URL { URL(string: "scenes", relativeTo: api)!.absoluteURL }

  public static func roomsURL(location: String) -> URL? { url("locations", location, "rooms") }
  public static func statusURL(device: String) -> URL? { url("devices", device, "status") }
  public static func commandsURL(device: String) -> URL? { url("devices", device, "commands") }
  public static func executeURL(scene: String) -> URL? { url("scenes", scene, "execute") }

  /// IDs are UUIDs; anything that would change the path is refused.
  static func url(_ parts: String...) -> URL? {
    let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-_"))
    guard parts.allSatisfy({ !$0.isEmpty && $0.unicodeScalars.allSatisfy(allowed.contains) }) else { return nil }
    return URL(string: parts.joined(separator: "/"), relativeTo: api)?.absoluteURL
  }

  /// A page of `items` and the next page's address from `_links.next.href`.
  public static func page(_ data: Data) -> (items: [[String: Any]], next: URL?)? {
    guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
    let items = json["items"] as? [[String: Any]] ?? []
    let links = json["_links"] as? [String: Any]
    let next = ((links?["next"] as? [String: Any])?["href"] as? String).flatMap(URL.init(string:))
    // Only follow links that stay on the API host (they carry the token).
    return (items, next?.host == api.host && next?.scheme == "https" ? next : nil)
  }

  public static func devices(_ data: Data) -> (devices: [SmartThingsDevice], next: URL?)? {
    page(data).map { ($0.items.compactMap(SmartThingsDevice.parse), $0.next) }
  }

  public static func locations(_ data: Data) -> [SmartThingsLocation]? {
    page(data)?.items.compactMap { item in
      guard let id = item["locationId"] as? String else { return nil }
      return SmartThingsLocation(id: id, name: item["name"] as? String ?? "")
    }
  }

  public static func rooms(_ data: Data, location: String) -> [SmartThingsRoom]? {
    page(data)?.items.compactMap { item in
      guard let id = item["roomId"] as? String else { return nil }
      return SmartThingsRoom(id: id, name: item["name"] as? String ?? "", locationID: item["locationId"] as? String ?? location)
    }
  }

  public static func scenes(_ data: Data) -> (scenes: [SmartThingsScene], next: URL?)? {
    page(data).map { page in
      (page.items.compactMap { item in
        guard let id = item["sceneId"] as? String else { return nil }
        let name = (item["sceneName"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? id
        return SmartThingsScene(id: id, name: name, locationID: item["locationId"] as? String)
      }, page.next)
    }
  }

  /// GET /v1/devices/{id}/status: the main component's attributes.
  public static func status(_ data: Data) -> SmartThingsStatus? {
    guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
          let components = json["components"] as? [String: Any],
          let main = (components["main"] ?? components.values.first) as? [String: Any] else { return nil }
    var status = SmartThingsStatus()
    for (capability, attributes) in main {
      guard let attributes = attributes as? [String: Any] else { continue }
      status[capability] = attributes.compactMapValues(SmartThingsValue.parse)
    }
    return status
  }
}

// MARK: - What the widget shows

public enum SmartThingsBoard {
  /// The devices of `location` (all when nil) that aren't hidden and are in `room` (all when nil),
  /// ordered by room name, then by label. Devices without a room come last.
  public static func devices(_ all: [SmartThingsDevice], rooms: [SmartThingsRoom], location: String?, room: String?,
                             hidden: Set<String>) -> [SmartThingsDevice] {
    let order = roomOrder(rooms)
    return all
      .filter { $0.isShowable && !hidden.contains($0.id) }
      .filter { location == nil || $0.locationID == location }
      .filter { room == nil || $0.roomID == room }
      .sorted { a, b in
        let ra = a.roomID.flatMap { order[$0] } ?? Int.max, rb = b.roomID.flatMap { order[$0] } ?? Int.max
        if ra != rb { return ra < rb }
        let byLabel = a.label.localizedStandardCompare(b.label)
        return byLabel == .orderedSame ? a.id < b.id : byLabel == .orderedAscending
      }
  }

  /// Rooms holding at least one of `devices`, by name.
  public static func rooms(_ rooms: [SmartThingsRoom], with devices: [SmartThingsDevice]) -> [SmartThingsRoom] {
    let used = Set(devices.compactMap(\.roomID))
    return rooms.filter { used.contains($0.id) }.sorted(by: Self.byName)
  }

  static func roomOrder(_ rooms: [SmartThingsRoom]) -> [String: Int] {
    Dictionary(rooms.sorted(by: byName).enumerated().map { ($1.id, $0) }, uniquingKeysWith: { a, _ in a })
  }

  static func byName(_ a: SmartThingsRoom, _ b: SmartThingsRoom) -> Bool {
    let c = a.name.localizedStandardCompare(b.name)
    return c == .orderedSame ? a.id < b.id : c == .orderedAscending
  }
}

/// Tiles of at least a minimum size filling a rectangle, and the pages they need.
public struct SmartThingsGrid: Equatable, Sendable {
  public let columns: Int
  public let rows: Int

  public init(columns: Int, rows: Int) {
    self.columns = max(1, columns)
    self.rows = max(1, rows)
  }

  public init(size: CGSize, minTile: CGSize, gap: CGFloat) {
    self.init(columns: Int((size.width + gap) / (minTile.width + gap)),
              rows: Int((size.height + gap) / (minTile.height + gap)))
  }

  public var perPage: Int { columns * rows }

  public func pages(for count: Int) -> Int { max(1, (count + perPage - 1) / perPage) }

  public func range(page: Int, count: Int) -> Range<Int> {
    let start = min(max(page, 0) * perPage, count)
    return start ..< min(start + perPage, count)
  }
}

/// A change the widget made and shows before SmartThings reports it. It holds until a reading
/// matches it, a reading shows the attribute changed some other way, or it runs out.
public struct SmartThingsOverride: Equatable, Sendable {
  public var capability: String
  public var attribute: String
  public var before: SmartThingsValue?
  public var expected: SmartThingsValue
  public var until: Date

  public init(capability: String, attribute: String, before: SmartThingsValue?, expected: SmartThingsValue, until: Date) {
    self.capability = capability; self.attribute = attribute; self.before = before; self.expected = expected; self.until = until
  }

  static func same(_ a: SmartThingsValue?, _ b: SmartThingsValue?) -> Bool {
    if let x = a?.number, let y = b?.number { return abs(x - y) < 0.01 }
    return a?.string == b?.string
  }

  /// Applies what still holds to a fresh reading, and returns the overrides left.
  public static func merge(_ device: SmartThingsDevice, _ overrides: [SmartThingsOverride], now: Date = Date())
    -> (device: SmartThingsDevice, remaining: [SmartThingsOverride]) {
    var device = device
    var remaining: [SmartThingsOverride] = []
    for o in overrides where o.until > now {
      let reading = device.value(o.capability, o.attribute)
      if same(reading, o.expected) || !same(reading, o.before) { continue }
      device.status[o.capability, default: [:]][o.attribute] = o.expected
      remaining.append(o)
    }
    return (device, remaining)
  }
}

// MARK: - Sign-in

/// How often the widget reads, so one left on screen all month stays well inside the Developer
/// Plan's 100,000 API calls a month and leaves room for the account's other apps.
public enum SmartThingsPace {
  /// Device reads average one call a minute, whatever a read takes: about 43,200 a month.
  public static let secondsPerCall: TimeInterval = 60
  public static let scenes: TimeInterval = 30 * 60
  /// Locations and their rooms.
  public static let places: TimeInterval = 60 * 60
  /// Failures wait twice as long each time, up to this.
  public static let longestBackoff: TimeInterval = 15 * 60

  /// The wait before the next device read, after one that made `calls` requests.
  public static func devices(after calls: Int) -> TimeInterval {
    secondsPerCall * Double(max(calls, 1))
  }

  public static func backoff(failures: Int) -> TimeInterval {
    min(secondsPerCall * pow(2, Double(min(max(failures, 1), 10))), longestBackoff)
  }

  /// Reads in a 30-day month with a widget always on screen, before any taps.
  public static func monthlyCalls(locations: Int) -> Int {
    let month: TimeInterval = 30 * 24 * 3600
    return Int(month / secondsPerCall) + Int(month / scenes) + Int(month / places) * (1 + max(locations, 1))
  }
}

/// OAuth 2.0 authorization code flow for a SmartThings API (OAuth-In) app the user makes with the
/// SmartThings CLI. SmartThings wants an https redirect, so the code comes back by pasting the
/// address the browser lands on.
public enum SmartThingsOAuth {
  public static let authorizeEndpoint = URL(string: "https://api.smartthings.com/oauth/authorize")!
  public static let tokenEndpoint = URL(string: "https://api.smartthings.com/oauth/token")!
  public static let defaultRedirectURI = "https://httpbin.org/get"

  /// Read and control devices, read locations and rooms, read and run scenes.
  public static let scopes = ["r:devices:*", "x:devices:*", "r:locations:*", "r:scenes:*", "x:scenes:*"]

  public static func authorizeURL(clientID: String, redirectURI: String, state: String, scopes: [String] = scopes) -> URL {
    var c = URLComponents(url: authorizeEndpoint, resolvingAgainstBaseURL: false)!
    c.percentEncodedQueryItems = [
      ("client_id", clientID),
      ("response_type", "code"),
      ("redirect_uri", redirectURI),
      ("scope", scopes.joined(separator: " ")),
      ("state", state),
    ].map { URLQueryItem(name: $0.0, value: formEscape($0.1)) }
    return c.url!
  }

  /// `Basic base64(clientID:secret)` for the token endpoint.
  public static func basicAuthorization(clientID: String, secret: String) -> String {
    "Basic " + Data("\(clientID):\(secret)".utf8).base64EncodedString()
  }

  public static func tokenRequestBody(code: String, clientID: String, redirectURI: String) -> Data {
    Data(formEncode([
      ("grant_type", "authorization_code"),
      ("code", code),
      ("client_id", clientID),
      ("redirect_uri", redirectURI),
    ]).utf8)
  }

  public static func refreshRequestBody(refreshToken: String, clientID: String) -> Data {
    Data(formEncode([
      ("grant_type", "refresh_token"),
      ("refresh_token", refreshToken),
      ("client_id", clientID),
    ]).utf8)
  }

  /// `application/x-www-form-urlencoded`, escaping everything but RFC 3986 unreserved characters.
  static func formEncode(_ fields: [(String, String)]) -> String {
    fields.map { "\(formEscape($0.0))=\(formEscape($0.1))" }.joined(separator: "&")
  }

  static func formEscape(_ s: String) -> String {
    var allowed = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789")
    allowed.insert(charactersIn: "-._~")
    return s.addingPercentEncoding(withAllowedCharacters: allowed) ?? s
  }

  /// The authorization code from what the user pasted: the address the browser landed on, the
  /// page httpbin shows for it, or the bare code.
  public static func code(fromPasted text: String, expectedState: String?) -> Result<String, SmartThingsAuthError> {
    let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !text.isEmpty else { return .failure(.noCode) }
    if let error = parameter("error", in: text) {
      return .failure(error == "access_denied" ? .denied : .provider(error))
    }
    if let code = parameter("code", in: text) ?? jsonString("code", in: text) {
      let state = parameter("state", in: text) ?? jsonString("state", in: text)
      if let expectedState, let state, state != expectedState { return .failure(.stateMismatch) }
      return .success(code)
    }
    if text.range(of: "^[A-Za-z0-9._~-]{4,}$", options: .regularExpression) != nil { return .success(text) }
    return .failure(.noCode)
  }

  /// `name=value` after `?` or `&`, percent-decoded.
  static func parameter(_ name: String, in text: String) -> String? {
    guard let range = text.range(of: "[?&]\(name)=([^&#\"\\s]+)", options: .regularExpression) else { return nil }
    let value = text[range].drop(while: { $0 != "=" }).dropFirst()
    return String(value).removingPercentEncoding ?? String(value)
  }

  static func jsonString(_ name: String, in text: String) -> String? {
    guard let range = text.range(of: "\"\(name)\"\\s*:\\s*\"[^\"]+\"", options: .regularExpression) else { return nil }
    let match = text[range]
    guard let colon = match.firstIndex(of: ":") else { return nil }
    let value = match[match.index(after: colon)...].trimmingCharacters(in: .whitespaces)
    return String(value.dropFirst().dropLast())
  }
}

public enum SmartThingsAuthError: Error, Equatable {
  case noCode
  case stateMismatch
  case denied
  case provider(String)
  case tokenResponse(String)
}

/// Access and refresh tokens, kept in the keychain as JSON. A refresh token works once: each
/// refresh brings a new one, which has to be saved before the next.
public struct SmartThingsToken: Codable, Equatable, Sendable {
  public var access: String
  public var refresh: String
  public var expires: Date

  public init(access: String, refresh: String, expires: Date) {
    self.access = access
    self.refresh = refresh
    self.expires = expires
  }

  /// Refresh five minutes early: access tokens last about a day.
  public func needsRefresh(at now: Date = Date(), margin: TimeInterval = 300) -> Bool {
    access.isEmpty || now.addingTimeInterval(margin) >= expires
  }

  public static func parse(_ data: Data, now: Date = Date(), previous: SmartThingsToken? = nil) throws -> SmartThingsToken {
    struct Response: Decodable {
      var access_token: String?
      var refresh_token: String?
      var expires_in: Double?
      var error: String?
      var error_description: String?
    }
    guard let r = try? JSONDecoder().decode(Response.self, from: data) else {
      throw SmartThingsAuthError.tokenResponse("Unreadable token response")
    }
    guard let access = r.access_token, !access.isEmpty else {
      throw SmartThingsAuthError.tokenResponse(r.error_description ?? r.error ?? "No access token")
    }
    let refresh = (r.refresh_token?.isEmpty == false ? r.refresh_token : nil) ?? previous?.refresh ?? ""
    return SmartThingsToken(access: access, refresh: refresh, expires: now.addingTimeInterval(r.expires_in ?? 86400))
  }

  /// The grant is gone (revoked, expired or already used): the user has to connect again.
  public static func isInvalidGrant(_ data: Data?) -> Bool {
    guard let data, let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return false }
    return ["invalid_grant", "invalid_client", "unauthorized_client"].contains(json["error"] as? String ?? "")
  }
}

// MARK: - Errors

public enum SmartThingsAPIError: Error, Equatable {
  case notConnected
  /// The token was refused even after a refresh (or a personal access token ran out).
  case unauthorized
  /// The token lacks a scope, or the device refuses the command.
  case forbidden
  case rateLimited(retryAfter: TimeInterval)
  case offline
  case server(status: Int, message: String?)

  public static func classify(status: Int, body: Data?, retryAfter: String?, rateLimitReset: String?) -> SmartThingsAPIError? {
    guard !(200 ..< 300).contains(status) else { return nil }
    switch status {
    case 401: return .unauthorized
    case 403: return .forbidden
    case 429: return .rateLimited(retryAfter: wait(retryAfter: retryAfter, rateLimitReset: rateLimitReset))
    default: return .server(status: status, message: message(body))
    }
  }

  /// Seconds to wait after a 429: Retry-After, else X-RateLimit-Reset (documented both in seconds
  /// and in milliseconds; large values are taken as milliseconds), else 30. At most 15 minutes.
  public static func wait(retryAfter: String?, rateLimitReset: String?) -> TimeInterval {
    if let s = retryAfter.flatMap({ Double($0.trimmingCharacters(in: .whitespaces)) }), s >= 0 { return min(max(s, 1), 900) }
    if var s = rateLimitReset.flatMap({ Double($0.trimmingCharacters(in: .whitespaces)) }), s >= 0 {
      if s > 1000 { s /= 1000 }
      return min(max(s.rounded(.up), 1), 900)
    }
    return 30
  }

  /// `{"error": {"code": …, "message": …}}`.
  static func message(_ body: Data?) -> String? {
    guard let body, let json = try? JSONSerialization.jsonObject(with: body) as? [String: Any] else { return nil }
    if let error = json["error"] as? [String: Any] { return error["message"] as? String }
    return json["message"] as? String
  }
}
