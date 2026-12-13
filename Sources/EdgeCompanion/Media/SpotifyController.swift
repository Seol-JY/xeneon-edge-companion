import AppKit
import EdgeCore
import SwiftUI

/// What Spotify is playing, for the Spotify widget. Track and state changes arrive with Spotify's
/// `com.spotify.client.PlaybackStateChanged` distributed notification (no permission, no polling).
/// The artwork URL, a position resync while playing, the transport buttons and volume go through
/// Spotify's AppleScript dictionary, which macOS gates behind a one-time Automation prompt; without
/// it the widget still shows the track from the notification.
///
/// Nothing here launches Spotify: a script only runs after `NSRunningApplication` reports Spotify
/// as running, and each script checks again (`if application id … is running`) before it talks
/// to it. Only tapping the widget opens Spotify. The Spotify Web API is not used (no OAuth, no keys).
final class SpotifyController: ObservableObject {
  static let shared = SpotifyController()
  static let bundleID = "com.spotify.client"

  enum State { case notInstalled, notRunning, idle, playing, paused }

  struct Track: Equatable {
    /// "spotify:track:…"; empty for some local files and ads.
    var id: String
    var title: String
    var artist: String
    var album: String
    /// Seconds; 0 when unknown.
    var duration: TimeInterval

    var key: String { id.isEmpty ? "\(title)\u{1}\(artist)\u{1}\(album)" : id }
  }

  @Published private(set) var state: State = .notRunning
  @Published private(set) var track: Track?
  @Published private(set) var artwork: NSImage?
  /// Artwork blurred and saturated, drawn behind the player.
  @Published private(set) var backdrop: NSImage?
  /// A bright colour picked from the artwork.
  @Published private(set) var accent = Color.white
  /// Position at `positionDate`; while playing it runs on from there.
  @Published private(set) var position: TimeInterval = 0
  @Published private(set) var positionDate = Date()
  @Published private(set) var automationDenied = false
  /// Spotify's sound volume, 0...100; `nil` when Spotify is closed or the value hasn't been read.
  @Published private(set) var volume: Int?

  /// A track is loaded (playing or paused).
  var hasTrack: Bool { (state == .playing || state == .paused) && track != nil }

  /// Volume can be shown and changed while the Spotify app is running and Automation is allowed.
  var volumeAvailable: Bool {
    (state == .playing || state == .paused || state == .idle) && !automationDenied
  }

  static var appURL: URL? { NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) }
  static var isRunning: Bool { !NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).isEmpty }

  /// NSAppleScript instances are created and run only on this queue.
  private let scriptQueue = DispatchQueue(label: "pro.seol.EdgeCompanion.spotify", qos: .userInitiated)
  private var started = false
  private var pendingInfo: DispatchWorkItem?
  /// State from a notification or a button wins over AppleScript reads until then.
  private var stateHeldUntil = Date.distantPast
  /// Optimistic volume wins over AppleScript reads until then.
  private var volumeHeldUntil = Date.distantPast
  private var volumeWork: DispatchWorkItem?
  private var pendingVolume: Int?
  /// Last non-zero volume, used to unmute (Spotify has no mute property).
  private var volumeBeforeMute: Int?
  private var resync: Timer?
  /// Spotify widgets on the page being shown; the position resync runs only for them.
  private var viewers = 0
  private var suspension: NSObjectProtocol?
  /// Artwork URLs by track key, from AppleScript or Spotify's oEmbed page.
  private var artURLs: [String: URL] = [:]
  /// Decoded artwork by URL.
  private var artCache: [URL: MusicController.Art] = [:]
  /// The URL being fetched or shown, so the same cover isn't fetched twice.
  private var requestedArt: URL?
  private var artTrackKey: String?

  // MARK: Lifecycle

  func start() {
    guard !started else { return }
    started = true
    DistributedNotificationCenter.default().addObserver(
      self, selector: #selector(playbackChanged(_:)), name: Notification.Name("com.spotify.client.PlaybackStateChanged"),
      object: nil, suspensionBehavior: .deliverImmediately)
    let center = NSWorkspace.shared.notificationCenter
    center.addObserver(self, selector: #selector(appLaunched(_:)), name: NSWorkspace.didLaunchApplicationNotification, object: nil)
    center.addObserver(self, selector: #selector(appTerminated(_:)), name: NSWorkspace.didTerminateApplicationNotification, object: nil)
    suspension = NotificationCenter.default.addObserver(forName: .edgeDashboardSuspensionChanged, object: nil, queue: .main) { [weak self] _ in
      self?.visibilityChanged()
    }
    // Spotify only posts on changes, so ask once for what is already playing.
    refresh()
  }

  /// A Spotify widget came on screen.
  func show() {
    start()
    viewers += 1
    if viewers == 1 { visibilityChanged() }
  }

  /// A Spotify widget left the screen.
  func hide() {
    viewers = max(0, viewers - 1)
    if viewers == 0 { updateResync() }
  }

  /// Only called on the main thread: from the widgets, the main run loop's timer and main-queue notifications.
  private var isOnScreen: Bool {
    guard viewers > 0 else { return false }
    return MainActor.assumeIsolated { !TelemetryHub.shared.isSuspended }
  }

  /// Back on screen: the position may have moved while nothing was reading it.
  private func visibilityChanged() {
    if isOnScreen, resync == nil, state == .playing { refresh() }
    updateResync()
  }

  /// Track changes can post more than once; only the last one in a short window counts.
  @objc private func playbackChanged(_ note: Notification) {
    let info = note.userInfo ?? [:]
    pendingInfo?.cancel()
    let work = DispatchWorkItem { [weak self] in
      self?.pendingInfo = nil
      self?.handle(info)
    }
    pendingInfo = work
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.25, execute: work)
  }

  private func handle(_ info: [AnyHashable: Any]) {
    guard Self.isRunning else {
      apply(state: .notRunning, track: nil, position: 0)
      return
    }
    let newState: State
    switch (info["Player State"] as? String)?.lowercased() {
    case "playing": newState = .playing
    case "paused": newState = .paused
    default: newState = .idle
    }
    guard newState != .idle else {
      apply(state: .idle, track: nil, position: 0)
      return
    }
    var next = track
    if let title = info["Name"] as? String {
      next = Track(
        id: info["Track ID"] as? String ?? "",
        title: title,
        artist: info["Artist"] as? String ?? "",
        album: info["Album"] as? String ?? "",
        duration: ((info["Duration"] as? NSNumber)?.doubleValue ?? 0) / 1000)
    }
    let position = (info["Playback Position"] as? NSNumber)?.doubleValue
    stateHeldUntil = Date().addingTimeInterval(2)
    apply(state: newState, track: next, position: position)
    // The notification carries no artwork.
    refresh()
  }

  @objc private func appLaunched(_ note: Notification) {
    let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
    guard app?.bundleIdentifier == Self.bundleID else { return }
    if state == .notRunning || state == .notInstalled { apply(state: .idle, track: nil, position: 0) }
    // Give Spotify a moment to become scriptable.
    DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [weak self] in self?.refresh() }
  }

  @objc private func appTerminated(_ note: Notification) {
    let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
    guard app?.bundleIdentifier == Self.bundleID else { return }
    pendingInfo?.cancel()
    pendingInfo = nil
    apply(state: .notRunning, track: nil, position: 0)
  }

  // MARK: Transport

  func playPause() {
    // Show the change at once; Spotify's notification confirms it.
    stateHeldUntil = Date().addingTimeInterval(2)
    if state == .playing { apply(state: .paused, track: track, position: currentPosition()) }
    else if state == .paused { apply(state: .playing, track: track, position: position) }
    command("playpause")
  }

  func next() {
    command("next track")
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in self?.refresh() }
  }

  /// Spotify restarts the track, or goes back one when already near the start.
  func previous() {
    command("previous track")
    // Restarting the same track posts no notification.
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in self?.refresh() }
  }

  func seek(toFraction fraction: Double) {
    guard let duration = track?.duration, duration > 0, !automationDenied else { return }
    let target = duration * min(max(fraction, 0), 1)
    apply(state: state, track: track, position: target)
    command("set player position to \(target)")
  }

  /// Sets Spotify's sound volume (0...100). Slider drags are debounced; `flush` sends at once
  /// (buttons, mute, and the end of a drag). Never launches Spotify.
  func setVolume(_ percent: Int, flush: Bool = false) {
    guard Self.isRunning, !automationDenied else { return }
    let value = SpotifyVolume.clamp(percent)
    volume = value
    if value > 0 { volumeBeforeMute = value }
    volumeHeldUntil = Date().addingTimeInterval(2)
    pendingVolume = value
    volumeWork?.cancel()
    if flush {
      sendVolume(value)
      pendingVolume = nil
      return
    }
    let work = DispatchWorkItem { [weak self] in
      guard let self, let v = self.pendingVolume else { return }
      self.pendingVolume = nil
      self.sendVolume(v)
    }
    volumeWork = work
    DispatchQueue.main.asyncAfter(deadline: .now() + SpotifyVolume.debounce, execute: work)
  }

  func stepVolume(_ delta: Int) {
    setVolume((volume ?? 50) + delta, flush: true)
  }

  func toggleMute() {
    let change = SpotifyVolume.toggleMute(current: volume ?? 0, remembered: volumeBeforeMute)
    volumeBeforeMute = change.remembered
    setVolume(change.volume, flush: true)
  }

  private func sendVolume(_ value: Int) {
    command("set sound volume to \(value)")
  }

  /// Brings Spotify to the front, launching it if needed. Only called from a tap.
  func openSpotify() {
    guard let url = Self.appURL else { return }
    let config = NSWorkspace.OpenConfiguration()
    config.activates = true
    NSWorkspace.shared.openApplication(at: url, configuration: config) { _, error in
      if let error { Log.info(.dashboard, "spotify: open failed: \(error.localizedDescription)") }
    }
  }

  private func command(_ verb: String) {
    guard Self.isRunning else { return }
    run("""
    if application id "\(Self.bundleID)" is running then
      tell application id "\(Self.bundleID)" to \(verb)
    end if
    """) { _ in }
  }

  func currentPosition(at date: Date = Date()) -> TimeInterval {
    var p = position
    if state == .playing { p += date.timeIntervalSince(positionDate) }
    if let d = track?.duration, d > 0 { p = min(p, d) }
    return max(p, 0)
  }

  // MARK: Reading

  private static let snapshotSource = """
  if application id "com.spotify.client" is running then
    tell application id "com.spotify.client"
      with timeout of 3 seconds
        set s to player state
        set vol to sound volume
        if s is stopped then return {s, vol}
        try
          set t to current track
          return {s, player position, name of t, artist of t, album of t, duration of t, artwork url of t, id of t, vol}
        on error
          return {s, player position, vol}
        end try
      end timeout
    end tell
  end if
  return {}
  """

  /// Reads state, track, position and the artwork URL. Never runs while Spotify is closed.
  func refresh() {
    guard Self.appURL != nil else {
      apply(state: .notInstalled, track: nil, position: 0)
      return
    }
    guard Self.isRunning else {
      apply(state: .notRunning, track: nil, position: 0)
      return
    }
    if state == .notRunning || state == .notInstalled { apply(state: .idle, track: nil, position: 0) }
    run(Self.snapshotSource) { [weak self] result in
      guard let self, let list = result else { return }
      guard list.numberOfItems > 0 else {
        self.apply(state: Self.isRunning ? .idle : .notRunning, track: nil, position: 0)
        return
      }
      var state = Self.playerState(list.atIndex(1))
      if Date() < self.stateHeldUntil, self.state == .playing || self.state == .paused { state = self.state }
      if state == .idle, self.pendingInfo != nil { return }
      let position = list.numberOfItems >= 2 ? list.atIndex(2)?.doubleValue : nil
      var track = self.track
      var artURL: URL?
      if list.numberOfItems >= 8, let title = list.atIndex(3)?.stringValue {
        track = Track(
          id: list.atIndex(8)?.stringValue ?? "",
          title: title,
          artist: list.atIndex(4)?.stringValue ?? "",
          album: list.atIndex(5)?.stringValue ?? "",
          // Spotify reports the length in milliseconds.
          duration: (list.atIndex(6)?.doubleValue ?? 0) / 1000)
        if let s = list.atIndex(7)?.stringValue, !s.isEmpty { artURL = URL(string: s) }
      }
      if let artURL, let key = track?.key { self.artURLs[key] = artURL }
      self.apply(state: state, track: state == .idle ? nil : track, position: state == .idle ? 0 : position)
      self.applyVolume(from: list)
    }
  }

  /// Volume is the last item in every snapshot that found Spotify running.
  private func applyVolume(from list: NSAppleEventDescriptor) {
    guard Date() >= volumeHeldUntil || volume == nil else { return }
    guard list.numberOfItems >= 2, let raw = Self.intValue(list.atIndex(list.numberOfItems)) else { return }
    let value = SpotifyVolume.clamp(raw)
    volume = value
    if value > 0 { volumeBeforeMute = value }
  }

  private static func intValue(_ d: NSAppleEventDescriptor?) -> Int? {
    guard let d else { return nil }
    if let s = d.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines), let v = Int(s) { return v }
    let n = d.int32Value
    if n != 0 || d.descriptorType != typeNull { return Int(n) }
    return nil
  }

  private static func playerState(_ d: NSAppleEventDescriptor?) -> State {
    guard let d else { return .idle }
    if d.descriptorType == typeEnumerated || d.descriptorType == typeType {
      switch d.enumCodeValue {
      case fourCC("kPSP"): return .playing
      case fourCC("kPSp"): return .paused
      default: return .idle
      }
    }
    switch d.stringValue?.lowercased() {
    case "playing": return .playing
    case "paused": return .paused
    default: return .idle
    }
  }

  // MARK: Artwork

  /// Shows the artwork for the current track: the URL from AppleScript, or, without Automation,
  /// the cover from Spotify's public oEmbed page for the track.
  private func updateArtwork() {
    guard let track else {
      artTrackKey = nil
      requestedArt = nil
      if artwork != nil || backdrop != nil {
        artwork = nil
        backdrop = nil
        accent = .white
      }
      return
    }
    let key = track.key
    if let url = artURLs[key] {
      artTrackKey = key
      guard url != requestedArt else { return }
      requestedArt = url
      fetchArt(url, for: key)
      return
    }
    guard artTrackKey != key else { return }
    artTrackKey = key
    // The AppleScript read usually lands well within this; otherwise fall back to oEmbed.
    DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [weak self] in
      guard let self, self.track?.key == key, self.artURLs[key] == nil else { return }
      self.lookUpCover(for: track)
    }
  }

  private func lookUpCover(for track: Track) {
    let key = track.key
    let parts = track.id.split(separator: ":")
    guard parts.count == 3, parts[0] == "spotify", parts[1] == "track",
          var components = URLComponents(string: "https://open.spotify.com/oembed") else {
      clearArtwork(for: key)
      return
    }
    components.queryItems = [URLQueryItem(name: "url", value: "https://open.spotify.com/track/\(parts[2])")]
    guard let url = components.url else { return }
    URLSession.shared.dataTask(with: url) { [weak self] data, _, _ in
      struct OEmbed: Decodable { var thumbnail_url: String? }
      let cover = data.flatMap { try? JSONDecoder().decode(OEmbed.self, from: $0) }?.thumbnail_url.flatMap(URL.init(string:))
      DispatchQueue.main.async {
        guard let self, self.track?.key == key else { return }
        guard let cover else {
          self.clearArtwork(for: key)
          return
        }
        self.artURLs[key] = cover
        self.updateArtwork()
      }
    }.resume()
  }

  private func fetchArt(_ url: URL, for key: String) {
    if let cached = artCache[url] {
      show(cached, url: url, for: key)
      return
    }
    URLSession.shared.dataTask(with: url) { [weak self] data, _, _ in
      // Decoding, blurring and sampling stay off the main thread.
      let art = data.flatMap(MusicController.makeArt)
      DispatchQueue.main.async {
        guard let self, self.track?.key == key else { return }
        if let art { self.show(art, url: url, for: key) } else {
          self.requestedArt = nil
          self.clearArtwork(for: key)
        }
      }
    }.resume()
  }

  private func show(_ art: MusicController.Art, url: URL, for key: String) {
    guard track?.key == key else { return }
    artCache[url] = art
    if artCache.count > 30, let old = artCache.keys.first(where: { $0 != url }) { artCache[old] = nil }
    if artURLs.count > 200 { artURLs = artURLs.filter { $0.key == key } }
    withAnimation(.easeInOut(duration: 0.45)) {
      artwork = art.image
      backdrop = art.backdrop
      accent = art.accent
    }
  }

  private func clearArtwork(for key: String) {
    guard track?.key == key else { return }
    withAnimation(.easeInOut(duration: 0.45)) {
      artwork = nil
      backdrop = nil
      accent = .white
    }
  }

  // MARK: State

  private func apply(state newState: State, track newTrack: Track?, position newPosition: TimeInterval?) {
    if let p = newPosition {
      position = p
      positionDate = Date()
    } else if newState != state {
      // Keep the bar where it is across a play/pause change until Spotify reports the position.
      position = currentPosition()
      positionDate = Date()
    }
    if newTrack != track { track = newTrack }
    if newState != state { state = newState }
    if newState == .notRunning || newState == .notInstalled {
      volume = nil
      volumeWork?.cancel()
      pendingVolume = nil
    }
    updateArtwork()
    updateResync()
  }

  /// Seeking from Spotify itself may post nothing, so re-read the position now and then while playing
  /// and a widget is on screen.
  private func updateResync() {
    let wanted = state == .playing && !automationDenied && isOnScreen
    if wanted, resync == nil {
      resync = Timer.scheduledTimer(withTimeInterval: 15, repeats: true) { [weak self] _ in self?.refresh() }
      resync?.tolerance = 3
    } else if !wanted, let timer = resync {
      timer.invalidate()
      resync = nil
    }
  }

  // MARK: AppleScript

  private func run(_ source: String, completion: @escaping (NSAppleEventDescriptor?) -> Void) {
    scriptQueue.async { [weak self] in
      // Checked again right before running: a script aimed at a closed app would launch it.
      guard Self.isRunning else {
        DispatchQueue.main.async { completion(nil) }
        return
      }
      var error: NSDictionary?
      let result = NSAppleScript(source: source)?.executeAndReturnError(&error)
      let code = error?[NSAppleScript.errorNumber] as? Int
      if let code, let message = error?[NSAppleScript.errorMessage] as? String {
        Log.debug(.dashboard, "spotify script error \(code): \(message)")
      }
      DispatchQueue.main.async {
        guard let self else { return }
        // -1743: the user turned Automation off for Spotify.
        let denied = code == -1743
        if denied != self.automationDenied {
          self.automationDenied = denied
          self.updateResync()
        }
        completion(error == nil ? result : nil)
      }
    }
  }

  private static func fourCC(_ s: String) -> OSType {
    s.utf8.reduce(0) { $0 << 8 | OSType($1) }
  }
}
