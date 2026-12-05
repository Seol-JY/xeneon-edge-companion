import Foundation
import Testing
@testable import EdgeCore

@Suite struct SmartThingsParsingTests {
  private let page = """
    {"items":[
      {"deviceId":"d-light","name":"c2c-dimmer","label":"Ceiling","roomId":"r-living","locationId":"loc1",
       "healthState":{"state":"ONLINE"},
       "components":[{"id":"main","categories":[{"name":"Light","categoryType":"manufacturer"}],
         "capabilities":[
           {"id":"switch","version":1,"status":{"switch":{"value":"on","timestamp":"2026-12-01T10:00:00Z"}}},
           {"id":"switchLevel","version":1,"status":{"level":{"value":62,"unit":"%"}}},
           {"id":"refresh","version":1,"status":{}}]}]},
      {"deviceId":"d-lock","label":"","name":"Front door lock","roomId":null,"locationId":"loc1",
       "healthState":{"state":"OFFLINE"},
       "components":[{"id":"main","categories":[{"name":"SmartLock"}],
         "capabilities":[{"id":"lock","status":{"lock":{"value":"unlocked"}}},
                         {"id":"battery","status":{"battery":{"value":81,"unit":"%"}}}]}]},
      {"deviceId":"d-hub","label":"Hub","components":[{"id":"main","capabilities":[{"id":"bridge"}]}]},
      {"label":"no id"}
    ],
    "_links":{"next":{"href":"https://api.smartthings.com/v1/devices?page=1&includeStatus=true"}}}
    """

  @Test func devicePageParses() throws {
    let result = try #require(SmartThingsParser.devices(Data(page.utf8)))
    #expect(result.devices.map(\.id) == ["d-light", "d-lock", "d-hub"])
    #expect(result.next?.absoluteString == "https://api.smartthings.com/v1/devices?page=1&includeStatus=true")

    let light = result.devices[0]
    #expect(light.label == "Ceiling")
    #expect(light.roomID == "r-living")
    #expect(light.category == "Light")
    #expect(light.online == true)
    #expect(light.isOn == true)
    #expect(light.level == 62)
    #expect(light.control == .power)
    #expect(light.emphasis == .on)
    #expect(light.hasStatus)

    let lock = result.devices[1]
    #expect(lock.label == "Front door lock")   // empty label falls back to the name
    #expect(lock.roomID == nil)
    #expect(lock.isOffline)
    #expect(lock.control == .lock)
    #expect(lock.emphasis == .alert)
    #expect(lock.battery == 81)

    #expect(!result.devices[2].isShowable)
  }

  @Test func nextLinksOffTheAPIAreIgnored() throws {
    let json = #"{"items":[],"_links":{"next":{"href":"https://evil.example.com/v1/devices?page=2"}}}"#
    #expect(try #require(SmartThingsParser.devices(Data(json.utf8))).next == nil)
  }

  @Test func listWithoutStatusIsMarked() throws {
    let json = #"{"items":[{"deviceId":"a","label":"Plug","components":[{"id":"main","capabilities":[{"id":"switch"}]}]}]}"#
    let device = try #require(SmartThingsParser.devices(Data(json.utf8))?.devices.first)
    #expect(!device.hasStatus)
    #expect(device.isOn == nil)
  }

  @Test func deviceStatusParses() throws {
    let json = """
      {"components":{"main":{
        "switch":{"switch":{"value":"off"}},
        "temperatureMeasurement":{"temperature":{"value":71.6,"unit":"F"}},
        "contactSensor":{"contact":{"value":null}},
        "healthCheck":{"DeviceWatch-Enroll":{"value":{"protocol":"zigbee"}}}}}}
      """
    let status = try #require(SmartThingsParser.status(Data(json.utf8)))
    #expect(status["switch"]?["switch"] == .text("off"))
    #expect(status["temperatureMeasurement"]?["temperature"] == .number(71.6, unit: "F"))
    #expect(status["contactSensor"]?["contact"] == nil)
    #expect(status["healthCheck"]?.isEmpty == true)
  }

  @Test func locationsRoomsAndScenes() throws {
    let locations = try #require(SmartThingsParser.locations(Data(#"{"items":[{"locationId":"L","name":"Home"}]}"#.utf8)))
    #expect(locations == [SmartThingsLocation(id: "L", name: "Home")])
    let rooms = try #require(SmartThingsParser.rooms(Data(#"{"items":[{"roomId":"R","name":"Kitchen"}]}"#.utf8), location: "L"))
    #expect(rooms == [SmartThingsRoom(id: "R", name: "Kitchen", locationID: "L")])
    let scenes = try #require(SmartThingsParser.scenes(Data(#"{"items":[{"sceneId":"S","sceneName":"Movie night","locationId":"L"},{"sceneId":"T","sceneName":""}]}"#.utf8)))
    #expect(scenes.scenes == [SmartThingsScene(id: "S", name: "Movie night", locationID: "L"), SmartThingsScene(id: "T", name: "T")])
  }

  @Test func urlsRefuseUnsafeIDs() {
    #expect(SmartThingsParser.commandsURL(device: "6f3c-1a2b")?.absoluteString == "https://api.smartthings.com/v1/devices/6f3c-1a2b/commands")
    #expect(SmartThingsParser.executeURL(scene: "abc")?.absoluteString == "https://api.smartthings.com/v1/scenes/abc/execute")
    #expect(SmartThingsParser.roomsURL(location: "L1")?.absoluteString == "https://api.smartthings.com/v1/locations/L1/rooms")
    #expect(SmartThingsParser.commandsURL(device: "../me") == nil)
    #expect(SmartThingsParser.statusURL(device: "") == nil)
    #expect(SmartThingsParser.devicesURL.absoluteString == "https://api.smartthings.com/v1/devices?includeStatus=true&includeHealth=true")
  }
}

@Suite struct SmartThingsControlTests {
  private func device(_ caps: Set<String>, _ status: SmartThingsStatus = [:]) -> SmartThingsDevice {
    SmartThingsDevice(id: "d", label: "D", capabilities: caps, status: status)
  }

  @Test func powerToggles() {
    let off = device(["switch"], ["switch": ["switch": .text("off")]])
    #expect(off.tapAction == .power(true))
    #expect(off.commands(for: .power(true)) == [SmartThingsCommand(capability: "switch", command: "on")])
    let body = String(decoding: SmartThingsCommand.body(off.commands(for: .power(true))), as: UTF8.self)
    #expect(body == #"{"commands":[{"arguments":[],"capability":"switch","command":"on","component":"main"}]}"#)
  }

  @Test func levelTurnsOnAnOffDimmerAndZeroTurnsOff() {
    let off = device(["switch", "switchLevel"], ["switch": ["switch": .text("off")], "switchLevel": ["level": .number(40)]])
    #expect(off.commands(for: .level(70)) == [
      SmartThingsCommand(capability: "switch", command: "on"),
      SmartThingsCommand(capability: "switchLevel", command: "setLevel", arguments: [.int(70)]),
    ])
    #expect(off.commands(for: .level(0)) == [SmartThingsCommand(capability: "switch", command: "off")])
    #expect(off.commands(for: .level(150)).last == SmartThingsCommand(capability: "switchLevel", command: "setLevel", arguments: [.int(100)]))
    let on = device(["switch", "switchLevel"], ["switch": ["switch": .text("on")]])
    #expect(on.commands(for: .level(30)).count == 1)
  }

  @Test func locksAskBeforeUnlockingOnly() {
    let locked = device(["lock"], ["lock": ["lock": .text("locked")]])
    #expect(locked.tapAction == .lock(false))
    #expect(locked.needsConfirmation(.lock(false)))
    #expect(!locked.needsConfirmation(.lock(true)))
    #expect(locked.emphasis == .on)
    let unknown = device(["lock"])
    #expect(unknown.tapAction == .lock(true))
  }

  @Test func garageDoorsAlwaysAsk() {
    let closed = device(["garageDoorControl", "doorControl"], ["garageDoorControl": ["door": .text("closed")]])
    #expect(closed.control == .door)
    #expect(closed.tapAction == .door(open: true))
    #expect(closed.needsConfirmation(.door(open: true)))
    #expect(closed.needsConfirmation(.door(open: false)))
    #expect(closed.commands(for: .door(open: true)) == [SmartThingsCommand(capability: "garageDoorControl", command: "open")])
    let open = device(["doorControl"], ["doorControl": ["door": .text("open")]])
    #expect(open.tapAction == .door(open: false))
    #expect(open.emphasis == .alert)
  }

  @Test func controlPriority() {
    #expect(device(["switch", "lock"]).control == .lock)
    #expect(device(["switch", "windowShade"]).control == .shade)
    #expect(device(["valve", "switch"]).control == .valve)
    #expect(device(["temperatureMeasurement"]).control == .none)
    #expect(device(["temperatureMeasurement"]).tapAction == nil)
  }

  @Test func sensorsEmphasis() {
    #expect(device(["waterSensor"], ["waterSensor": ["water": .text("wet")]]).emphasis == .critical)
    #expect(device(["contactSensor"], ["contactSensor": ["contact": .text("open")]]).emphasis == .alert)
    #expect(device(["motionSensor"], ["motionSensor": ["motion": .text("active")]]).emphasis == .on)
    #expect(device(["motionSensor"], ["motionSensor": ["motion": .text("inactive")]]).emphasis == .off)
  }

  @Test func setpointFollowsTheMode() throws {
    let thermostat = device(["thermostatHeatingSetpoint", "thermostatCoolingSetpoint", "thermostatMode", "temperatureMeasurement"], [
      "thermostatMode": ["thermostatMode": .text("cool")],
      "thermostatCoolingSetpoint": ["coolingSetpoint": .number(74, unit: "F")],
      "thermostatHeatingSetpoint": ["heatingSetpoint": .number(68, unit: "F")],
    ])
    let cool = try #require(thermostat.setpoint)
    #expect(cool.command == "setCoolingSetpoint")
    #expect(cool.value == 74)
    #expect(cool.step == 1)
    #expect(thermostat.commands(for: .setpoint(75.4)) == [SmartThingsCommand(capability: "thermostatCoolingSetpoint", command: "setCoolingSetpoint", arguments: [.number(75)])])

    var heating = thermostat
    heating.status["thermostatMode"] = ["thermostatMode": .text("heat")]
    #expect(heating.setpoint?.command == "setHeatingSetpoint")
    #expect(heating.setpoint?.value == 68)

    let aircon = device(["switch", "thermostatCoolingSetpoint", "airConditionerMode"], [
      "thermostatCoolingSetpoint": ["coolingSetpoint": .number(24, unit: "C")],
    ])
    #expect(aircon.control == .power)
    #expect(aircon.setpoint?.step == 0.5)
    #expect(aircon.setpoint?.clamp(24.3) == 24.5)
    #expect(aircon.setpoint?.clamp(50) == 35)
  }
}

@Suite struct SmartThingsBoardTests {
  private let rooms = [
    SmartThingsRoom(id: "k", name: "Kitchen", locationID: "L"),
    SmartThingsRoom(id: "b", name: "Bedroom", locationID: "L"),
    SmartThingsRoom(id: "x", name: "Attic", locationID: "L"),
  ]

  private func d(_ id: String, _ label: String, room: String?, location: String = "L") -> SmartThingsDevice {
    SmartThingsDevice(id: id, label: label, roomID: room, locationID: location, capabilities: ["switch"])
  }

  @Test func orderAndFilters() {
    let all = [d("1", "Lamp 10", room: "k"), d("2", "Lamp 2", room: "k"), d("3", "Fan", room: "b"),
               d("4", "Porch", room: nil), d("5", "Other house", room: "k", location: "M"),
               SmartThingsDevice(id: "6", label: "Hub", roomID: "k", locationID: "L", capabilities: ["bridge"])]
    let shown = SmartThingsBoard.devices(all, rooms: rooms, location: "L", room: nil, hidden: ["3"])
    #expect(shown.map(\.id) == ["2", "1", "4"])
    #expect(SmartThingsBoard.devices(all, rooms: rooms, location: nil, room: "k", hidden: []).map(\.id) == ["2", "1", "5"])
    #expect(SmartThingsBoard.rooms(rooms, with: shown).map(\.id) == ["k"])
    #expect(SmartThingsBoard.rooms(rooms, with: all).map(\.name) == ["Bedroom", "Kitchen"])
  }

  @Test func gridPages() {
    let grid = SmartThingsGrid(size: CGSize(width: 1000, height: 400), minTile: CGSize(width: 220, height: 150), gap: 12)
    #expect(grid.columns == 4)
    #expect(grid.rows == 2)
    #expect(grid.pages(for: 0) == 1)
    #expect(grid.pages(for: 8) == 1)
    #expect(grid.pages(for: 9) == 2)
    #expect(grid.range(page: 1, count: 9) == 8 ..< 9)
    #expect(grid.range(page: 5, count: 9) == 9 ..< 9)
    let tiny = SmartThingsGrid(size: CGSize(width: 50, height: 50), minTile: CGSize(width: 220, height: 150), gap: 12)
    #expect(tiny.perPage == 1)
  }

  @Test func overridesHoldUntilTheDeviceCatchesUp() {
    let now = Date(timeIntervalSince1970: 1000)
    let off = SmartThingsDevice(id: "d", label: "D", capabilities: ["switch"], status: ["switch": ["switch": .text("off")]])
    let o = SmartThingsOverride(capability: "switch", attribute: "switch", before: .text("off"), expected: .text("on"), until: now.addingTimeInterval(10))

    // Not there yet: shown as on, still held.
    var merged = SmartThingsOverride.merge(off, [o], now: now)
    #expect(merged.device.isOn == true)
    #expect(merged.remaining == [o])

    // Caught up.
    var on = off
    on.status["switch"] = ["switch": .text("on")]
    merged = SmartThingsOverride.merge(on, [o], now: now)
    #expect(merged.remaining.isEmpty)

    // Ran out.
    merged = SmartThingsOverride.merge(off, [o], now: now.addingTimeInterval(11))
    #expect(merged.device.isOn == false)
    #expect(merged.remaining.isEmpty)

    // Changed some other way (a door went straight to open).
    let door = SmartThingsOverride(capability: "doorControl", attribute: "door", before: .text("closed"), expected: .text("opening"), until: now.addingTimeInterval(30))
    let opened = SmartThingsDevice(id: "g", label: "G", capabilities: ["doorControl"], status: ["doorControl": ["door": .text("open")]])
    merged = SmartThingsOverride.merge(opened, [door], now: now)
    #expect(merged.device.doorState == "open")
    #expect(merged.remaining.isEmpty)
  }
}

@Suite struct SmartThingsPaceTests {
  @Test func staysWellInsideTheMonthlyQuota() {
    #expect(SmartThingsPace.monthlyCalls(locations: 1) < 50_000)
    #expect(SmartThingsPace.monthlyCalls(locations: 3) < 50_000)
  }

  @Test func slowReadsWaitLonger() {
    #expect(SmartThingsPace.devices(after: 0) == 60)
    #expect(SmartThingsPace.devices(after: 1) == 60)
    #expect(SmartThingsPace.devices(after: 30) == 30 * 60)
  }

  @Test func backoffDoublesUpToFifteenMinutes() {
    #expect(SmartThingsPace.backoff(failures: 1) == 120)
    #expect(SmartThingsPace.backoff(failures: 2) == 240)
    #expect(SmartThingsPace.backoff(failures: 9) == 15 * 60)
  }
}

@Suite struct SmartThingsAuthTests {
  @Test func authorizeURL() throws {
    let url = SmartThingsOAuth.authorizeURL(clientID: "cid", redirectURI: "https://httpbin.org/get", state: "st")
    let items = try #require(URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems)
    func value(_ n: String) -> String? { items.first { $0.name == n }?.value }
    #expect(url.host == "api.smartthings.com")
    #expect(url.path == "/oauth/authorize")
    #expect(value("client_id") == "cid")
    #expect(value("response_type") == "code")
    #expect(value("redirect_uri") == "https://httpbin.org/get")
    #expect(value("scope") == "r:devices:* x:devices:* r:locations:* r:scenes:* x:scenes:*")
    #expect(value("state") == "st")
    #expect(url.absoluteString.contains("scope=r%3Adevices%3A%2A%20x%3Adevices"))
  }

  @Test func tokenRequests() {
    #expect(SmartThingsOAuth.basicAuthorization(clientID: "id", secret: "s3") == "Basic aWQ6czM=")
    let body = String(decoding: SmartThingsOAuth.tokenRequestBody(code: "c/1", clientID: "id", redirectURI: "https://httpbin.org/get"), as: UTF8.self)
    #expect(body == "grant_type=authorization_code&code=c%2F1&client_id=id&redirect_uri=https%3A%2F%2Fhttpbin.org%2Fget")
    let refresh = String(decoding: SmartThingsOAuth.refreshRequestBody(refreshToken: "r+1", clientID: "id"), as: UTF8.self)
    #expect(refresh == "grant_type=refresh_token&refresh_token=r%2B1&client_id=id")
  }

  @Test func pastedCodes() {
    let ok = SmartThingsOAuth.code(fromPasted: " https://httpbin.org/get?code=Ab3xYz&state=s1 \n", expectedState: "s1")
    #expect(ok == .success("Ab3xYz"))
    #expect(SmartThingsOAuth.code(fromPasted: "https://httpbin.org/get?code=Ab3xYz&state=other", expectedState: "s1") == .failure(.stateMismatch))
    #expect(SmartThingsOAuth.code(fromPasted: "https://httpbin.org/get?error=access_denied&state=s1", expectedState: "s1") == .failure(.denied))
    let httpbin = """
      {"args": {"code": "Q9wE1r", "state": "s1"}, "headers": {}, "url": "https://httpbin.org/get?code=Q9wE1r&state=s1"}
      """
    #expect(SmartThingsOAuth.code(fromPasted: httpbin, expectedState: "s1") == .success("Q9wE1r"))
    #expect(SmartThingsOAuth.code(fromPasted: #"{"args": {"code": "Zz12"}}"#, expectedState: "s1") == .success("Zz12"))
    #expect(SmartThingsOAuth.code(fromPasted: "Ab3xYz", expectedState: "s1") == .success("Ab3xYz"))
    #expect(SmartThingsOAuth.code(fromPasted: "https://example.com/?code=a%2Bb", expectedState: nil) == .success("a+b"))
    #expect(SmartThingsOAuth.code(fromPasted: "not a code", expectedState: "s1") == .failure(.noCode))
    #expect(SmartThingsOAuth.code(fromPasted: "", expectedState: "s1") == .failure(.noCode))
  }

  @Test func tokenParsingKeepsTheRotatedRefreshToken() throws {
    let now = Date(timeIntervalSince1970: 0)
    let first = try SmartThingsToken.parse(Data(#"{"access_token":"a1","refresh_token":"r1","expires_in":86399,"token_type":"bearer"}"#.utf8), now: now)
    #expect(first == SmartThingsToken(access: "a1", refresh: "r1", expires: now.addingTimeInterval(86399)))
    #expect(!first.needsRefresh(at: now))
    #expect(first.needsRefresh(at: now.addingTimeInterval(86399 - 200)))
    let second = try SmartThingsToken.parse(Data(#"{"access_token":"a2","refresh_token":"r2","expires_in":86399}"#.utf8), now: now, previous: first)
    #expect(second.refresh == "r2")
    let third = try SmartThingsToken.parse(Data(#"{"access_token":"a3"}"#.utf8), now: now, previous: second)
    #expect(third.refresh == "r2")
    #expect(throws: SmartThingsAuthError.self) { try SmartThingsToken.parse(Data(#"{"error":"invalid_grant"}"#.utf8)) }
    #expect(SmartThingsToken.isInvalidGrant(Data(#"{"error":"invalid_grant","error_description":"x"}"#.utf8)))
    #expect(!SmartThingsToken.isInvalidGrant(Data("oops".utf8)))
  }

  @Test func errors() {
    #expect(SmartThingsAPIError.classify(status: 204, body: nil, retryAfter: nil, rateLimitReset: nil) == nil)
    #expect(SmartThingsAPIError.classify(status: 401, body: nil, retryAfter: nil, rateLimitReset: nil) == .unauthorized)
    #expect(SmartThingsAPIError.classify(status: 403, body: nil, retryAfter: nil, rateLimitReset: nil) == .forbidden)
    #expect(SmartThingsAPIError.classify(status: 429, body: nil, retryAfter: "12", rateLimitReset: nil) == .rateLimited(retryAfter: 12))
    #expect(SmartThingsAPIError.wait(retryAfter: nil, rateLimitReset: "4500") == 5)
    #expect(SmartThingsAPIError.wait(retryAfter: nil, rateLimitReset: "40") == 40)
    #expect(SmartThingsAPIError.wait(retryAfter: nil, rateLimitReset: nil) == 30)
    let body = Data(#"{"requestId":"x","error":{"code":"ConstraintViolationError","message":"Device is offline"}}"#.utf8)
    #expect(SmartThingsAPIError.classify(status: 422, body: body, retryAfter: nil, rateLimitReset: nil) == .server(status: 422, message: "Device is offline"))
  }
}
