import AppKit
import Combine
import EdgeCore
import Foundation

/// The house's SmartThings devices, rooms and scenes for the SmartThings widget, and the commands
/// it sends. Signs in either with the user's own SmartThings API app (OAuth, tokens refresh
/// themselves) or with a personal access token (quick, but new ones last 24 hours).
///
/// Reads are sparse (see `SmartThingsPace`): the whole house in one request (`includeStatus`)
/// once a minute while a widget is on screen and the Edge is awake, scenes every 30 minutes, rooms
/// and locations every hour, so a widget on screen all month uses under half of the Developer
/// Plan's 100,000 calls. Failures back off up to 15 minutes, and a 429 waits as long as
/// SmartThings asks. Tokens and the client secret live in the login keychain and are never logged.
@MainActor
final class SmartThingsService: ObservableObject {
  static let shared = SmartThingsService()

  enum Connection: Equatable {
    case off
    /// The browser has the consent page; the address it lands on has to be pasted back.
    case waitingForCode
    case connecting
    case connected
    case failed(String)
  }

  @Published private(set) var connection: Connection = .off
  @Published private(set) var locations: [SmartThingsLocation] = []
  @Published private(set) var rooms: [SmartThingsRoom] = []
  /// Every device as last read, with changes the widget made and SmartThings hasn't reported yet.
  @Published private(set) var devices: [SmartThingsDevice] = []
  @Published private(set) var scenes: [SmartThingsScene] = []
  /// True once the devices have been read since connecting.
  @Published private(set) var loaded = false
  @Published private(set) var lastUpdate: Date?
  /// The last failure worth showing; cleared by the next success or by the user.
  @Published var problem: SmartThingsAPIError?
  /// Devices and scenes with a request under way.
  @Published private(set) var busy: Set<String> = []
  /// The scene that just ran, for a moment.
  @Published private(set) var ranScene: String?
  /// The room each widget shows (nil: all), by slot id. Kept here so it survives page turns.
  @Published var selectedRooms: [UUID: String] = [:]

  var isConnected: Bool { connection == .connected }
  /// Signed in with a personal access token rather than an app.
  private(set) var usesPersonalToken = false
  var hasClientSecret: Bool { SmartThingsKeychain.get("secret")?.isEmpty == false }

  private var settings: AppSettings { SettingsStore.shared.settings }
  private var clientID: String { settings.smartThingsClientID.trimmingCharacters(in: .whitespacesAndNewlines) }
  private var redirectURI: String {
    let uri = settings.smartThingsRedirectURI.trimmingCharacters(in: .whitespacesAndNewlines)
    return uri.isEmpty ? SmartThingsOAuth.defaultRedirectURI : uri
  }

  private var token: SmartThingsToken?
  private var personalToken: String?
  private var refreshTask: Task<Result<String, SmartThingsAPIError>, Never>?
  private var pendingState: String?
  private var blockedUntil = Date.distantPast

  /// Devices as SmartThings last reported them, and the changes shown over them.
  private var raw: [String: SmartThingsDevice] = [:]
  private var order: [String] = []
  private var overrides: [String: [SmartThingsOverride]] = [:]
  private var setpointTargets: [String: Double] = [:]
  private var setpointWork: [String: DispatchWorkItem] = [:]

  private var shown = Set<UUID>()
  private var timer: Timer?
  private var loadingDevices = false
  private var nextDevices = Date.distantPast
  private var nextRooms = Date.distantPast
  private var nextScenes = Date.distantPast
  /// Rooms may be read only 50 times an hour, so the refresh button re-reads them at most every 5 minutes.
  private var roomsRead = Date.distantPast
  private var failures = 0
  private var subscriptions = Set<AnyCancellable>()

  private let session: URLSession = {
    let config = URLSessionConfiguration.ephemeral
    config.timeoutIntervalForRequest = 15
    config.requestCachePolicy = .reloadIgnoringLocalCacheData
    config.httpShouldSetCookies = false
    return URLSession(configuration: config)
  }()

  private init() {
    if let saved = SmartThingsKeychain.loadToken(), !saved.refresh.isEmpty {
      token = saved
      connection = .connected
    } else if let pat = SmartThingsKeychain.get("pat"), !pat.isEmpty {
      personalToken = pat
      usesPersonalToken = true
      connection = .connected
    }
    NotificationCenter.default.publisher(for: .edgeDashboardSuspensionChanged).sink { [weak self] _ in
      MainActor.assumeIsolated { self?.updateTimer() }
    }
    .store(in: &subscriptions)
  }

  // MARK: Widget lifecycle

  /// A widget calls this when it appears; reads happen only while one is shown.
  func show(_ view: UUID) {
    shown.insert(view)
    updateTimer()
  }

  func hide(_ view: UUID) {
    shown.remove(view)
    updateTimer()
  }

  /// For Settings: reads once if nothing is loaded or it is old, without polling.
  func refreshIfStale() {
    guard isConnected else { return }
    if lastUpdate.map({ Date().timeIntervalSince($0) > 60 }) ?? true { nextDevices = .distantPast }
    tick()
  }

  /// The refresh button: everything, now.
  func refreshNow() {
    nextDevices = .distantPast
    nextRooms = min(nextRooms, roomsRead.addingTimeInterval(300))
    nextScenes = .distantPast
    failures = 0
    tick()
  }

  private func updateTimer() {
    guard isConnected, !shown.isEmpty, !TelemetryHub.shared.isSuspended else {
      timer?.invalidate()
      timer = nil
      return
    }
    guard timer == nil else { return }
    let t = Timer(timeInterval: 5, repeats: true) { [weak self] _ in
      MainActor.assumeIsolated { self?.tick() }
    }
    t.tolerance = 2
    RunLoop.main.add(t, forMode: .common)
    timer = t
    tick()
  }

  private func tick() {
    guard isConnected else { return }
    let now = Date()
    if now >= nextRooms {
      nextRooms = now.addingTimeInterval(SmartThingsPace.places)
      Task { await loadPlaces() }
    }
    if now >= nextScenes {
      nextScenes = now.addingTimeInterval(SmartThingsPace.scenes)
      Task { await loadScenes() }
    }
    if now >= nextDevices, !loadingDevices {
      Task { await loadDevices() }
    }
  }

  // MARK: Reads

  private func loadDevices() async {
    loadingDevices = true
    defer { loadingDevices = false }
    var all: [SmartThingsDevice] = []
    var next: URL? = SmartThingsParser.devicesURL
    var calls = 0
    while let url = next, calls < 20 {
      calls += 1
      switch await request("GET", url, quiet: loaded) {
      case let .success(data):
        guard let data, let page = SmartThingsParser.devices(data) else {
          failed()
          return
        }
        all += page.devices
        next = page.next
      case .failure:
        failed()
        return
      }
    }
    // A list without status (an older API) is read device by device, at a slower pace.
    for i in all.indices where !all[i].hasStatus && all[i].isShowable {
      calls += 1
      guard let url = SmartThingsParser.statusURL(device: all[i].id),
            case let .success(data?) = await request("GET", url, quiet: true),
            let status = SmartThingsParser.status(data) else { continue }
      all[i].status = status
    }
    failures = 0
    nextDevices = Date().addingTimeInterval(SmartThingsPace.devices(after: calls))
    raw = Dictionary(all.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
    order = all.map(\.id)
    publishDevices()
    loaded = true
    lastUpdate = Date()
    if problem == .offline || problem.map(isServerError) == true { problem = nil }
  }

  private func isServerError(_ e: SmartThingsAPIError) -> Bool {
    if case .server = e { return true } else { return false }
  }

  private func failed() {
    failures += 1
    nextDevices = max(nextDevices, Date().addingTimeInterval(SmartThingsPace.backoff(failures: failures)))
  }

  private func loadPlaces() async {
    guard case let .success(data?) = await request("GET", SmartThingsParser.locationsURL, quiet: true),
          let locations = SmartThingsParser.locations(data) else {
      nextRooms = Date().addingTimeInterval(120)
      return
    }
    self.locations = locations
    roomsRead = Date()
    var rooms: [SmartThingsRoom] = []
    for location in locations {
      guard let url = SmartThingsParser.roomsURL(location: location.id),
            case let .success(data?) = await request("GET", url, quiet: true),
            let list = SmartThingsParser.rooms(data, location: location.id) else { continue }
      rooms += list
    }
    self.rooms = rooms
  }

  private func loadScenes() async {
    var all: [SmartThingsScene] = []
    var next: URL? = SmartThingsParser.scenesURL
    var pages = 0
    while let url = next, pages < 10 {
      pages += 1
      guard case let .success(data?) = await request("GET", url, quiet: true),
            let page = SmartThingsParser.scenes(data) else {
        nextScenes = Date().addingTimeInterval(120)
        return
      }
      all += page.scenes
      next = page.next
    }
    scenes = all.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
  }

  /// One device, a moment after a command.
  private func reload(_ id: String) async {
    guard let url = SmartThingsParser.statusURL(device: id),
          case let .success(data?) = await request("GET", url, quiet: true),
          let status = SmartThingsParser.status(data), var device = raw[id] else { return }
    device.status = status
    raw[id] = device
    publishDevices()
  }

  private func publishDevices() {
    let now = Date()
    var merged: [SmartThingsDevice] = []
    merged.reserveCapacity(order.count)
    for id in order {
      guard let device = raw[id] else { continue }
      let result = SmartThingsOverride.merge(device, overrides[id] ?? [], now: now)
      overrides[id] = result.remaining.isEmpty ? nil : result.remaining
      merged.append(result.device)
    }
    if merged != devices { devices = merged }
  }

  // MARK: Commands

  /// Turns, locks, opens or closes a device. The tile changes at once and settles when
  /// SmartThings reports the new state.
  func perform(_ action: SmartThingsAction, on device: SmartThingsDevice) {
    let commands = device.commands(for: action)
    guard isConnected, !commands.isEmpty, let url = SmartThingsParser.commandsURL(device: device.id) else { return }
    expect(action, on: device)
    busy.insert(device.id)
    Task {
      let result = await request("POST", url, body: SmartThingsCommand.body(commands))
      busy.remove(device.id)
      switch result {
      case .success:
        // Commands are queued; the device reports a moment later.
        try? await Task.sleep(for: .seconds(2.5))
        await reload(device.id)
      case .failure:
        overrides[device.id] = nil
        publishDevices()
        await reload(device.id)
      }
    }
  }

  /// − and + on a thermostat: the target shows at once, and one command goes out once the taps stop.
  func nudgeSetpoint(_ device: SmartThingsDevice, steps: Int) {
    guard let setpoint = device.setpoint, let current = setpointTargets[device.id] ?? setpoint.value else { return }
    let target = setpoint.clamp(current + Double(steps) * setpoint.step)
    setpointTargets[device.id] = target
    expect(.setpoint(target), on: device)
    setpointWork[device.id]?.cancel()
    let work = DispatchWorkItem { [weak self] in
      MainActor.assumeIsolated {
        guard let self else { return }
        self.setpointTargets[device.id] = nil
        self.setpointWork[device.id] = nil
        self.perform(.setpoint(target), on: self.devices.first { $0.id == device.id } ?? device)
      }
    }
    setpointWork[device.id] = work
    DispatchQueue.main.asyncAfter(deadline: .now() + 1.2, execute: work)
  }

  private func expect(_ action: SmartThingsAction, on device: SmartThingsDevice) {
    let base = raw[device.id] ?? device
    let hold: TimeInterval
    switch action {
    case .door, .shade: hold = 45   // they take a while to move
    default: hold = 15
    }
    var list = overrides[device.id] ?? []
    for e in device.expectedValues(for: action) {
      list.removeAll { $0.capability == e.capability && $0.attribute == e.attribute }
      list.append(SmartThingsOverride(capability: e.capability, attribute: e.attribute, before: base.value(e.capability, e.attribute),
                                      expected: e.value, until: Date().addingTimeInterval(hold)))
    }
    overrides[device.id] = list
    publishDevices()
  }

  func run(_ scene: SmartThingsScene) {
    guard isConnected, let url = SmartThingsParser.executeURL(scene: scene.id), !busy.contains(scene.id) else { return }
    busy.insert(scene.id)
    Task {
      let result = await request("POST", url, body: nil)
      busy.remove(scene.id)
      guard case .success = result else { return }
      ranScene = scene.id
      try? await Task.sleep(for: .seconds(2))
      if ranScene == scene.id { ranScene = nil }
      // The scene's devices report over the next moments.
      nextDevices = .distantPast
      tick()
    }
  }

  // MARK: Requests

  /// An authorised request. `quiet` keeps a failure from replacing what the widget says (polls).
  private func request(_ method: String, _ url: URL, body: Data? = nil, quiet: Bool = false,
                       retried: Bool = false) async -> Result<Data?, SmartThingsAPIError> {
    let result = await perform(method, url, body: body, retried: retried)
    switch result {
    case .success:
      if !quiet, problem != nil, problem != .unauthorized { problem = nil }
    case let .failure(error):
      if !quiet || error == .unauthorized || error == .forbidden { problem = error }
    }
    return result
  }

  private func perform(_ method: String, _ url: URL, body: Data?, retried: Bool) async -> Result<Data?, SmartThingsAPIError> {
    guard isConnected else { return .failure(.notConnected) }
    // Lists (/v1/devices, /v1/scenes, /v1/locations) share one limit; one device's or scene's own
    // limit must not stop the rest of the house.
    let list = url.pathComponents.count <= 3
    let wait = blockedUntil.timeIntervalSinceNow
    guard !list || wait <= 0 else { return .failure(.rateLimited(retryAfter: wait.rounded(.up))) }
    let access: String
    switch await accessToken(force: retried) {
    case let .success(a): access = a
    case let .failure(e): return .failure(e)
    }
    var request = URLRequest(url: url)
    request.httpMethod = method
    request.setValue("Bearer \(access)", forHTTPHeaderField: "Authorization")
    request.setValue("application/json", forHTTPHeaderField: "Accept")
    if let body {
      request.setValue("application/json", forHTTPHeaderField: "Content-Type")
      request.httpBody = body
    } else if method == "POST" {
      request.setValue("application/json", forHTTPHeaderField: "Content-Type")
      request.httpBody = Data("{}".utf8)
    }
    let data: Data
    let http: HTTPURLResponse
    do {
      let (d, response) = try await session.data(for: request)
      guard let h = response as? HTTPURLResponse else { return .failure(.offline) }
      data = d
      http = h
    } catch {
      return .failure(.offline)
    }
    if http.statusCode == 401, !retried, !usesPersonalToken {
      return await perform(method, url, body: body, retried: true)
    }
    if let failure = SmartThingsAPIError.classify(status: http.statusCode, body: data,
                                                  retryAfter: http.value(forHTTPHeaderField: "Retry-After"),
                                                  rateLimitReset: http.value(forHTTPHeaderField: "X-RateLimit-Reset")) {
      Log.debug(.dashboard, "smartthings: \(method) \(url.path) → \(http.statusCode)")
      switch failure {
      case let .rateLimited(seconds) where list: blockedUntil = Date().addingTimeInterval(seconds)
      case .unauthorized where usesPersonalToken:
        connection = .failed(tr("토큰이 만료됐거나 거부됐어요. 새 토큰을 붙여 넣어 주세요.", "The token expired or was refused. Paste a new one."))
        updateTimer()
      default: break
      }
      return .failure(failure)
    }
    return .success(http.statusCode == 204 || data.isEmpty ? nil : data)
  }

  /// A valid access token, refreshed when it is about to lapse (or `force`d after a 401).
  /// Refresh tokens work once, so concurrent callers share one refresh.
  private func accessToken(force: Bool) async -> Result<String, SmartThingsAPIError> {
    if usesPersonalToken {
      guard let personalToken else { return .failure(.notConnected) }
      return .success(personalToken)
    }
    guard let token else { return .failure(.notConnected) }
    if !force, !token.needsRefresh() { return .success(token.access) }
    if let refreshTask { return await refreshTask.value }
    let task = Task { await self.refresh(token) }
    refreshTask = task
    let result = await task.value
    refreshTask = nil
    return result
  }

  private func refresh(_ current: SmartThingsToken) async -> Result<String, SmartThingsAPIError> {
    guard let secret = SmartThingsKeychain.get("secret"), !clientID.isEmpty else {
      signedOut(tr("SmartThings 앱 정보가 없어요. 다시 연결해 주세요.", "The SmartThings app details are missing. Connect again."))
      return .failure(.unauthorized)
    }
    var request = URLRequest(url: SmartThingsOAuth.tokenEndpoint)
    request.httpMethod = "POST"
    request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
    request.setValue("application/json", forHTTPHeaderField: "Accept")
    request.setValue(SmartThingsOAuth.basicAuthorization(clientID: clientID, secret: secret), forHTTPHeaderField: "Authorization")
    request.httpBody = SmartThingsOAuth.refreshRequestBody(refreshToken: current.refresh, clientID: clientID)
    do {
      let (data, response) = try await session.data(for: request)
      if let fresh = try? SmartThingsToken.parse(data, previous: current) {
        token = fresh
        SmartThingsKeychain.saveToken(fresh)
        return .success(fresh.access)
      }
      if SmartThingsToken.isInvalidGrant(data) {
        Log.info(.dashboard, "smartthings: refresh token rejected; signed out")
        signedOut(tr("SmartThings 로그인이 만료됐어요. 다시 연결해 주세요.", "SmartThings sign-in expired. Connect again."))
        return .failure(.unauthorized)
      }
      return .failure(.server(status: (response as? HTTPURLResponse)?.statusCode ?? 0, message: nil))
    } catch {
      return .failure(.offline)
    }
  }

  private func signedOut(_ message: String) {
    token = nil
    SmartThingsKeychain.set(nil, for: "token")
    connection = .failed(message)
    updateTimer()
  }

  // MARK: Connect

  /// Signs in with a personal access token from account.smartthings.com/tokens.
  func connect(personalToken pat: String) {
    let pat = pat.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !pat.isEmpty else { return }
    forgetSession()
    personalToken = pat
    usesPersonalToken = true
    connection = .connecting
    Task { await verify(save: { SmartThingsKeychain.set(pat, for: "pat") }) }
  }

  /// Opens SmartThings' consent page for the user's own API app. The address the browser lands
  /// on is pasted into `finish(pasted:)`.
  func beginAuthorization(secret: String) {
    let clientID = clientID
    guard !clientID.isEmpty else { return }
    if !secret.isEmpty { SmartThingsKeychain.set(secret, for: "secret") }
    guard hasClientSecret else { return }
    let state = UUID().uuidString
    pendingState = state
    connection = .waitingForCode
    NSWorkspace.shared.open(SmartThingsOAuth.authorizeURL(clientID: clientID, redirectURI: redirectURI, state: state))
  }

  /// Exchanges the code in what the user pasted for tokens.
  func finish(pasted: String) {
    switch SmartThingsOAuth.code(fromPasted: pasted, expectedState: pendingState) {
    case let .failure(error):
      connection = .failed(Self.message(for: error))
    case let .success(code):
      exchange(code: code)
    }
  }

  func cancelAuthorization() {
    pendingState = nil
    if connection == .waitingForCode { connection = .off }
  }

  private func exchange(code: String) {
    let clientID = clientID, redirectURI = redirectURI
    guard let secret = SmartThingsKeychain.get("secret") else { return }
    connection = .connecting
    var request = URLRequest(url: SmartThingsOAuth.tokenEndpoint)
    request.httpMethod = "POST"
    request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
    request.setValue("application/json", forHTTPHeaderField: "Accept")
    request.setValue(SmartThingsOAuth.basicAuthorization(clientID: clientID, secret: secret), forHTTPHeaderField: "Authorization")
    request.httpBody = SmartThingsOAuth.tokenRequestBody(code: code, clientID: clientID, redirectURI: redirectURI)
    Task {
      do {
        let (data, response) = try await session.data(for: request)
        do {
          let fresh = try SmartThingsToken.parse(data)
          forgetSession()
          pendingState = nil
          token = fresh
          await verify(save: { SmartThingsKeychain.saveToken(fresh) })
        } catch {
          let status = (response as? HTTPURLResponse)?.statusCode ?? 0
          let detail = (error as? SmartThingsAuthError).map(Self.message) ?? "HTTP \(status)"
          Log.info(.dashboard, "smartthings: token exchange failed (HTTP \(status))")
          connection = .failed(tr("토큰을 받지 못했어요: \(detail)", "Couldn't get a token: \(detail)"))
        }
      } catch {
        connection = .failed(tr("오프라인이에요", "You're offline"))
      }
    }
  }

  /// Reads the locations to check the new sign-in, then saves it and loads everything.
  private func verify(save: () -> Void) async {
    connection = .connected
    switch await request("GET", SmartThingsParser.locationsURL) {
    case .success:
      save()
      Log.info(.dashboard, "smartthings: connected (\(usesPersonalToken ? "token" : "app"))")
      problem = nil
      refreshNow()
      updateTimer()
    case let .failure(error):
      let message = error == .unauthorized || error == .forbidden
        ? tr("SmartThings가 거부했어요. 권한(기기, 위치, 장면)을 확인해 주세요.", "SmartThings refused it. Check its scopes (devices, locations, scenes).")
        : error.userMessage
      forgetSession()
      connection = .failed(message)
    }
  }

  func disconnect() {
    forgetSession()
    pendingState = nil
    connection = .off
  }

  /// Drops the sign-in and what was read with it. The client secret stays for reconnecting.
  private func forgetSession() {
    token = nil
    personalToken = nil
    usesPersonalToken = false
    refreshTask = nil
    SmartThingsKeychain.set(nil, for: "token")
    SmartThingsKeychain.set(nil, for: "pat")
    raw = [:]
    order = []
    overrides = [:]
    devices = []
    rooms = []
    locations = []
    scenes = []
    loaded = false
    lastUpdate = nil
    problem = nil
    nextDevices = .distantPast
    nextRooms = .distantPast
    nextScenes = .distantPast
    roomsRead = .distantPast
    updateTimer()
  }

  private static func message(for error: SmartThingsAuthError) -> String {
    switch error {
    case .noCode: return tr("붙여 넣은 내용에서 코드를 찾지 못했어요", "No code in what was pasted")
    case .stateMismatch: return tr("다른 요청의 응답이에요. 다시 연결해 주세요.", "That answer belongs to another request. Connect again.")
    case .denied: return tr("SmartThings에서 허용하지 않았어요", "Access wasn't allowed in SmartThings")
    case let .provider(e): return "SmartThings: \(e)"
    case let .tokenResponse(e): return e
    }
  }
}

extension SmartThingsAPIError {
  var userMessage: String {
    switch self {
    case .notConnected: return tr("SmartThings가 연결되어 있지 않아요", "SmartThings isn't connected")
    case .unauthorized: return tr("SmartThings 로그인이 만료됐어요. 설정에서 다시 연결해 주세요.", "SmartThings sign-in expired. Connect again in Settings.")
    case .forbidden: return tr("권한이 없어요. 토큰이나 앱의 권한과 SmartThings API 요금제를 확인해 주세요.", "Not allowed. Check the token's or app's scopes, and the account's SmartThings API plan.")
    case let .rateLimited(seconds): return tr("요청이 많아요. \(Int(seconds))초 뒤에 다시 시도해요.", "Too many requests. Trying again in \(Int(seconds)) s.")
    case .offline: return tr("SmartThings에 연결할 수 없어요", "Can't reach SmartThings")
    case let .server(status, message): return message.map { "SmartThings: \($0)" } ?? tr("SmartThings 오류 (\(status))", "SmartThings error (\(status))")
    }
  }
}

/// SmartThings tokens and the client secret in the login keychain.
enum SmartThingsKeychain {
  private static let service = "pro.seol.EdgeCompanion.smartthings"

  static func get(_ account: String) -> String? {
    let query: [CFString: Any] = [
      kSecClass: kSecClassGenericPassword, kSecAttrService: service, kSecAttrAccount: account,
      kSecReturnData: true, kSecMatchLimit: kSecMatchLimitOne,
    ]
    var out: CFTypeRef?
    guard SecItemCopyMatching(query as CFDictionary, &out) == errSecSuccess, let data = out as? Data else { return nil }
    return String(data: data, encoding: .utf8)
  }

  static func set(_ value: String?, for account: String) {
    let query: [CFString: Any] = [kSecClass: kSecClassGenericPassword, kSecAttrService: service, kSecAttrAccount: account]
    SecItemDelete(query as CFDictionary)
    guard let value, !value.isEmpty else { return }
    var add = query
    add[kSecValueData] = Data(value.utf8)
    SecItemAdd(add as CFDictionary, nil)
  }

  static func loadToken() -> SmartThingsToken? {
    get("token").flatMap { try? JSONDecoder().decode(SmartThingsToken.self, from: Data($0.utf8)) }
  }

  static func saveToken(_ token: SmartThingsToken) {
    guard let data = try? JSONEncoder().encode(token) else { return }
    set(String(data: data, encoding: .utf8), for: "token")
  }
}
