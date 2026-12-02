import AppKit
import EdgeCore
import Foundation

/// Optional Spotify Web API link for the Spotify widget: Spotify Connect devices and volume,
/// library browsing, shuffle and repeat. The local now-playing in `SpotifyController` works
/// without it; everything here appears only once the user connects their own Spotify app.
///
/// OAuth is Authorization Code with PKCE (no client secret) through a loopback redirect. Tokens
/// live in the login keychain and are never logged. Requests refresh the token when it is about
/// to lapse, retry once after a 401, and back off for a 429's Retry-After. Polling is sparse:
/// playback state every 30 s only while a Spotify widget is on screen.
final class SpotifyWebAPI: ObservableObject {
  static let shared = SpotifyWebAPI()
  static let port: UInt16 = 47823
  static let redirectURI = SpotifyOAuth.redirectURI(port: port)
  static let dashboardURL = URL(string: "https://developer.spotify.com/dashboard")!

  enum Connection: Equatable {
    case off
    case waitingForBrowser
    case connected(user: String)
    case failed(String)
  }

  enum Panel: Equatable {
    case devices
    case library(SpotifyLibrarySection)
  }

  struct LibraryList: Equatable {
    var items: [SpotifyLibraryItem] = []
    var next: URL?
    var loading = false
    var loaded = false
  }

  @Published private(set) var connection: Connection = .off
  /// The devices or library sheet shown over the dashboard.
  @Published var panel: Panel?
  @Published private(set) var devices: [SpotifyDevice] = []
  @Published private(set) var devicesLoading = false
  @Published private(set) var playback: SpotifyPlayback?
  @Published private(set) var library: [SpotifyLibrarySection: LibraryList] = [:]
  /// The last failure worth showing; cleared by the next success or by the user.
  @Published var problem: SpotifyAPIError?
  /// Picked in the devices sheet; library playback goes there when nothing is active.
  @Published private(set) var targetDeviceID: String?

  var isConnected: Bool { if case .connected = connection { return true } else { return false } }
  var clientID: String { SettingsStore.shared.settings.spotifyClientID.trimmingCharacters(in: .whitespacesAndNewlines) }

  private var token: SpotifyToken?
  private var userName = ""
  /// The saved login is still being read. A new sign-in or a disconnect meanwhile clears this and wins.
  private var restoring = true
  private var refreshing = false
  private var tokenWaiters: [(Result<String, SpotifyAPIError>) -> Void] = []
  private var blockedUntil = Date.distantPast
  private var server: SpotifyLoopbackServer?
  private var authTimeout: DispatchWorkItem?
  private var users = 0
  private var poll: Timer?
  private var volumeWork: DispatchWorkItem?
  private var trackObserver: Any?

  private init() {
    SpotifyKeychain.load { [weak self] token, user in self?.restore(token, user: user) }
  }

  private func restore(_ saved: SpotifyToken?, user: String) {
    guard restoring else { return }
    restoring = false
    guard let saved, !saved.refresh.isEmpty else { return }
    token = saved
    userName = user
    // A sign-in under way goes on; cancelling it falls back to this login.
    guard connection != .waitingForBrowser else { return }
    connection = .connected(user: user)
    if users > 0 { startPolling() }
  }

  // MARK: Connect

  /// From Settings: opens Spotify's consent page in the browser and waits on the loopback port.
  func connect() {
    let clientID = clientID
    guard !clientID.isEmpty else { return }
    server?.stop()
    let verifier = SpotifyPKCE.makeVerifier()
    let state = SpotifyPKCE.makeState()
    let server = SpotifyLoopbackServer(port: Self.port, expectedState: state) { [weak self] result in
      guard let self else { return }
      self.server = nil
      self.authTimeout?.cancel()
      switch result {
      case let .success(code): self.exchange(code: code, verifier: verifier, clientID: clientID)
      case let .failure(error): self.connection = .failed(error.message)
      }
    }
    do {
      try server.start()
    } catch {
      connection = .failed(tr("포트 \(Self.port)을 열 수 없어요", "Couldn't listen on port \(Self.port)"))
      return
    }
    self.server = server
    connection = .waitingForBrowser
    let timeout = DispatchWorkItem { [weak self] in
      guard let self, self.connection == .waitingForBrowser else { return }
      self.server?.stop()
      self.server = nil
      self.connection = .failed(tr("시간이 초과됐어요. 다시 시도해 주세요.", "Timed out. Try again."))
    }
    authTimeout = timeout
    DispatchQueue.main.asyncAfter(deadline: .now() + 300, execute: timeout)
    let url = SpotifyOAuth.authorizeURL(clientID: clientID, redirectURI: Self.redirectURI,
                                        challenge: SpotifyPKCE.challenge(for: verifier), state: state)
    NSWorkspace.shared.open(url)
  }

  func cancelConnect() {
    server?.stop()
    server = nil
    authTimeout?.cancel()
    guard connection == .waitingForBrowser else { return }
    connection = token == nil ? .off : .connected(user: userName)
    if users > 0 { startPolling() }
  }

  func disconnect() {
    cancelConnect()
    restoring = false
    token = nil
    userName = ""
    SpotifyKeychain.set(nil, for: "token")
    SpotifyKeychain.set(nil, for: "user")
    connection = .off
    panel = nil
    devices = []
    playback = nil
    library = [:]
    problem = nil
    targetDeviceID = nil
    poll?.invalidate()
    poll = nil
  }

  private func exchange(code: String, verifier: String, clientID: String) {
    var request = URLRequest(url: SpotifyOAuth.tokenEndpoint)
    request.httpMethod = "POST"
    request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
    request.httpBody = SpotifyOAuth.tokenRequestBody(code: code, verifier: verifier, clientID: clientID, redirectURI: Self.redirectURI)
    URLSession.shared.dataTask(with: request) { [weak self] data, _, error in
      DispatchQueue.main.async {
        guard let self else { return }
        guard let data, error == nil else {
          self.connection = .failed(tr("오프라인이에요", "You're offline"))
          return
        }
        do {
          let token = try SpotifyToken.parse(data)
          self.restoring = false
          self.token = token
          self.userName = ""
          SpotifyKeychain.saveToken(token)
          self.connection = .connected(user: "")
          Log.info(.dashboard, "spotify: web api connected")
          self.fetchUser()
          if self.users > 0 { self.startPolling() }
        } catch {
          let message = (error as? SpotifyAuthError)?.message ?? tr("토큰을 받지 못했어요", "Couldn't get a token")
          Log.info(.dashboard, "spotify: token exchange failed: \(message)")
          self.connection = .failed(message)
        }
      }
    }.resume()
  }

  private func fetchUser() {
    send("GET", "https://api.spotify.com/v1/me") { [weak self] result in
      guard let self, case let .success(data) = result, let data,
            let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return }
      let name = json["display_name"] as? String ?? json["id"] as? String ?? ""
      self.userName = name
      SpotifyKeychain.set(name, for: "user")
      if self.isConnected { self.connection = .connected(user: name) }
    }
  }

  // MARK: Widget lifecycle

  /// The widget holds this while on screen; playback state is polled only meanwhile.
  func retain() {
    users += 1
    guard users == 1 else { return }
    if trackObserver == nil {
      // A new track or play state locally is a good moment to re-read shuffle and repeat.
      trackObserver = DistributedNotificationCenter.default().addObserver(
        forName: Notification.Name("com.spotify.client.PlaybackStateChanged"), object: nil, queue: .main) { [weak self] _ in
        guard let self, self.users > 0 else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { self.refreshPlayback() }
      }
    }
    startPolling()
  }

  private func startPolling() {
    guard isConnected, poll == nil else { return }
    refreshPlayback()
    let t = Timer(timeInterval: 30, repeats: true) { [weak self] _ in self?.refreshPlayback() }
    t.tolerance = 5
    RunLoop.main.add(t, forMode: .common)
    poll = t
  }

  func release() {
    users = max(0, users - 1)
    guard users == 0 else { return }
    poll?.invalidate()
    poll = nil
  }

  // MARK: Player

  func refreshPlayback() {
    guard isConnected else { return }
    send("GET", "https://api.spotify.com/v1/me/player", player: true, quiet: true) { [weak self] result in
      guard let self else { return }
      switch result {
      case let .success(data): self.playback = SpotifyPlayback.parse(data)
      case .failure(.noActiveDevice): self.playback = nil
      case .failure: break
      }
    }
  }

  func refreshDevices() {
    guard isConnected else { return }
    devicesLoading = true
    send("GET", "https://api.spotify.com/v1/me/player/devices") { [weak self] result in
      guard let self else { return }
      self.devicesLoading = false
      if case let .success(data) = result { self.devices = data.map(SpotifyDevice.parseList) ?? [] }
    }
  }

  /// Moves playback to `device` and keeps it playing.
  func transfer(to device: SpotifyDevice) {
    guard device.isSelectable else { return }
    targetDeviceID = device.id
    devices = devices.map { var d = $0; d.isActive = d.id == device.id; return d }
    send("PUT", "https://api.spotify.com/v1/me/player", json: ["device_ids": [device.id], "play": true], player: true) { [weak self] result in
      guard let self, case .success = result else { return }
      DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
        self.refreshDevices()
        self.refreshPlayback()
      }
    }
  }

  /// Sets the active device's volume; a burst of slider updates sends only the last value.
  /// `flush` sends at once (buttons, mute, end of a drag). If the request fails, `fallback`
  /// runs (the widget uses it to set the local Spotify app's volume).
  func setVolume(_ percent: Int, flush: Bool = false, fallback: (() -> Void)? = nil) {
    let value = SpotifyVolume.clamp(percent)
    devices = devices.map { var d = $0; if d.isActive { d.volume = value }; return d }
    if playback?.device != nil { playback?.device?.volume = value }
    volumeWork?.cancel()
    let work = DispatchWorkItem { [weak self] in
      self?.send("PUT", "https://api.spotify.com/v1/me/player/volume", query: ["volume_percent": "\(value)"], player: true) { result in
        if case .failure = result { fallback?() }
      }
    }
    volumeWork = work
    if flush {
      work.perform()
      return
    }
    DispatchQueue.main.asyncAfter(deadline: .now() + SpotifyVolume.debounce, execute: work)
  }

  func toggleShuffle() {
    let next = !(playback?.shuffle ?? false)
    playback?.shuffle = next
    send("PUT", "https://api.spotify.com/v1/me/player/shuffle", query: ["state": next ? "true" : "false"], player: true) { [weak self] result in
      if case .failure = result { self?.refreshPlayback() }
    }
  }

  func cycleRepeat() {
    let next = (playback?.repeatMode ?? .off).next
    playback?.repeatMode = next
    send("PUT", "https://api.spotify.com/v1/me/player/repeat", query: ["state": next.rawValue], player: true) { [weak self] result in
      if case .failure = result { self?.refreshPlayback() }
    }
  }

  /// Plays a library item on the active device, or on the device picked in the sheet when none
  /// is active. Liked songs play as a list of tracks from the tapped one on.
  func play(_ item: SpotifyLibraryItem, in section: SpotifyLibrarySection) {
    var contextURI: String?
    var uris: [String]?
    var offsetURI: String?
    if !item.isTrack {
      contextURI = item.contextURI ?? item.uri
    } else if let context = item.contextURI {
      contextURI = context
      offsetURI = item.uri
    } else {
      let list = library[section]?.items ?? []
      let start = list.firstIndex(of: item) ?? 0
      uris = list[start...].map(\.uri)
      if section == .recent { uris = [item.uri] }
    }
    let body = SpotifyPlayRequest.body(contextURI: contextURI, uris: uris, offsetURI: offsetURI)
    var query: [String: String] = [:]
    if playback?.device == nil, let target = targetDeviceID { query["device_id"] = target }
    send("PUT", "https://api.spotify.com/v1/me/player/play", query: query, json: body, player: true) { [weak self] result in
      guard let self else { return }
      if case .success = result {
        self.panel = nil
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { self.refreshPlayback() }
      }
    }
  }

  // MARK: Library

  func loadLibrary(_ section: SpotifyLibrarySection, more: Bool = false) {
    guard isConnected else { return }
    var list = library[section] ?? LibraryList()
    guard !list.loading else { return }
    if more { guard list.next != nil else { return } } else if list.loaded { return }
    let url = more ? list.next! : section.firstPage
    list.loading = true
    library[section] = list
    send("GET", url.absoluteString) { [weak self] result in
      guard let self else { return }
      var list = self.library[section] ?? LibraryList()
      list.loading = false
      if case let .success(data) = result, let data,
         let page = SpotifyLibraryParser.parse(data, section: section, startIndex: more ? list.items.count : 0) {
        list.items = more ? list.items + page.items : page.items
        list.next = page.next
        list.loaded = true
      }
      self.library[section] = list
    }
  }

  func reloadLibrary(_ section: SpotifyLibrarySection) {
    library[section] = nil
    loadLibrary(section)
  }

  // MARK: Requests

  /// Sends an authorised request. `player` marks /me/player endpoints (404 = no active device).
  /// `quiet` keeps a failure from replacing the problem shown to the user (background polls).
  private func send(_ method: String, _ urlString: String, query: [String: String] = [:], json: Any? = nil,
                    player: Bool = false, quiet: Bool = false, retried: Bool = false,
                    completion: @escaping (Result<Data?, SpotifyAPIError>) -> Void) {
    let finish: (Result<Data?, SpotifyAPIError>) -> Void = { [weak self] result in
      guard let self else { return }
      switch result {
      case .success: if !quiet, self.problem != nil, self.problem != .premiumRequired { self.problem = nil }
      case let .failure(error):
        if !quiet || error == .unauthorized { self.problem = error }
      }
      completion(result)
    }
    guard isConnected else { return finish(.failure(.notConnected)) }
    let wait = blockedUntil.timeIntervalSinceNow
    guard wait <= 0 else { return finish(.failure(.rateLimited(retryAfter: wait.rounded(.up)))) }
    guard var components = URLComponents(string: urlString) else { return }
    if !query.isEmpty {
      components.queryItems = (components.queryItems ?? []) + query.map { URLQueryItem(name: $0.key, value: $0.value) }
    }
    guard let url = components.url else { return }

    accessToken(force: retried) { [weak self] tokenResult in
      guard let self else { return }
      guard case let .success(access) = tokenResult else {
        if case let .failure(error) = tokenResult { finish(.failure(error)) }
        return
      }
      var request = URLRequest(url: url, timeoutInterval: 12)
      request.httpMethod = method
      request.setValue("Bearer \(access)", forHTTPHeaderField: "Authorization")
      if let json {
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try? JSONSerialization.data(withJSONObject: json)
      } else if method == "PUT" || method == "POST" {
        request.setValue("0", forHTTPHeaderField: "Content-Length")
      }
      URLSession.shared.dataTask(with: request) { data, response, error in
        DispatchQueue.main.async {
          guard let http = response as? HTTPURLResponse, error == nil else {
            finish(.failure(.offline))
            return
          }
          if http.statusCode == 401, !retried {
            self.send(method, urlString, query: query, json: json, player: player, quiet: quiet, retried: true, completion: completion)
            return
          }
          if let failure = SpotifyAPIError.classify(status: http.statusCode, body: data,
                                                    retryAfter: http.value(forHTTPHeaderField: "Retry-After"), player: player) {
            if case let .rateLimited(seconds) = failure { self.blockedUntil = Date().addingTimeInterval(seconds) }
            Log.debug(.dashboard, "spotify: \(method) \(url.path) → \(http.statusCode)")
            finish(.failure(failure))
            return
          }
          finish(.success(http.statusCode == 204 ? nil : data))
        }
      }.resume()
    }
  }

  /// A valid access token, refreshing first when it is about to lapse (or `force`d after a 401).
  /// Concurrent callers share one refresh.
  private func accessToken(force: Bool, completion: @escaping (Result<String, SpotifyAPIError>) -> Void) {
    guard let token else { return completion(.failure(.notConnected)) }
    if !force, !token.needsRefresh() { return completion(.success(token.access)) }
    tokenWaiters.append(completion)
    guard !refreshing else { return }
    refreshing = true
    var request = URLRequest(url: SpotifyOAuth.tokenEndpoint, timeoutInterval: 12)
    request.httpMethod = "POST"
    request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
    request.httpBody = SpotifyOAuth.refreshRequestBody(refreshToken: token.refresh, clientID: clientID)
    URLSession.shared.dataTask(with: request) { [weak self] data, response, error in
      DispatchQueue.main.async {
        guard let self else { return }
        self.refreshing = false
        let result: Result<String, SpotifyAPIError>
        if error != nil || response == nil {
          result = .failure(.offline)
        } else if let data, let fresh = try? SpotifyToken.parse(data, previous: self.token) {
          self.token = fresh
          SpotifyKeychain.saveToken(fresh)
          result = .success(fresh.access)
        } else if SpotifyToken.isInvalidGrant(data) {
          // Revoked in Spotify, or the Client ID changed: the user has to connect again.
          Log.info(.dashboard, "spotify: refresh token rejected; disconnected")
          self.token = nil
          SpotifyKeychain.set(nil, for: "token")
          self.connection = .failed(tr("Spotify 로그인이 만료됐어요. 다시 연결해 주세요.", "Spotify sign-in expired. Connect again."))
          result = .failure(.unauthorized)
        } else {
          let status = (response as? HTTPURLResponse)?.statusCode ?? 0
          result = .failure(.server(status: status, message: nil))
        }
        let waiters = self.tokenWaiters
        self.tokenWaiters = []
        waiters.forEach { $0(result) }
      }
    }.resume()
  }
}

extension SpotifyAPIError {
  /// What to tell the user.
  var userMessage: String {
    switch self {
    case .notConnected: return tr("Spotify가 연결되어 있지 않아요", "Spotify isn't connected")
    case .unauthorized: return tr("Spotify 로그인이 만료됐어요. 설정에서 다시 연결해 주세요.", "Spotify sign-in expired. Connect again in Settings.")
    case .premiumRequired: return tr("재생 제어에는 Spotify Premium이 필요해요", "Spotify Premium is required to control playback")
    case .noActiveDevice: return tr("재생 중인 기기가 없어요. 기기를 골라 주세요.", "No active device. Pick a device to play on.")
    case let .rateLimited(seconds): return tr("요청이 많아요. \(Int(seconds))초 뒤에 다시 시도해요.", "Too many requests. Try again in \(Int(seconds)) s.")
    case .offline: return tr("오프라인이에요", "You're offline")
    case let .server(status, message): return message.map { "Spotify: \($0)" } ?? tr("Spotify 오류 (\(status))", "Spotify error (\(status))")
    }
  }
}

/// Spotify tokens in the login keychain. macOS may hold a call until a password prompt is answered,
/// typically the first read after an update, so every call runs on one background queue, in order.
enum SpotifyKeychain {
  private static let service = "pro.seol.EdgeCompanion.spotify"
  private static let queue = DispatchQueue(label: "pro.seol.EdgeCompanion.spotify.keychain", qos: .userInitiated)

  /// Reads the saved login; `completion` runs on the main thread. The token is handed over only once
  /// both reads are through, so a refreshed one is never left unsaved behind a second prompt.
  static func load(completion: @escaping (SpotifyToken?, String) -> Void) {
    queue.async {
      let token = get("token").flatMap { try? JSONDecoder().decode(SpotifyToken.self, from: Data($0.utf8)) }
      let user = token == nil ? nil : get("user")
      DispatchQueue.main.async { completion(token, user ?? "") }
    }
  }

  private static func get(_ account: String) -> String? {
    let query: [CFString: Any] = [
      kSecClass: kSecClassGenericPassword, kSecAttrService: service, kSecAttrAccount: account,
      kSecReturnData: true, kSecMatchLimit: kSecMatchLimitOne,
    ]
    var out: CFTypeRef?
    guard SecItemCopyMatching(query as CFDictionary, &out) == errSecSuccess, let data = out as? Data else { return nil }
    return String(data: data, encoding: .utf8)
  }

  static func set(_ value: String?, for account: String) {
    queue.async { write(value, for: account) }
  }

  private static func write(_ value: String?, for account: String) {
    let query: [CFString: Any] = [kSecClass: kSecClassGenericPassword, kSecAttrService: service, kSecAttrAccount: account]
    SecItemDelete(query as CFDictionary)
    guard let value, !value.isEmpty else { return }
    var add = query
    add[kSecValueData] = Data(value.utf8)
    SecItemAdd(add as CFDictionary, nil)
  }

  static func saveToken(_ token: SpotifyToken) {
    guard let data = try? JSONEncoder().encode(token) else { return }
    set(String(data: data, encoding: .utf8), for: "token")
  }
}
