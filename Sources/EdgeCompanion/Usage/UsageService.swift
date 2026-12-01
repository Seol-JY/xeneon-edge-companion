import Combine
import EdgeCore
import Foundation

/// One rate-limit window: how much is used and when it resets.
struct UsageWindow: Codable, Equatable {
  var usedPercent: Double
  var resetsAt: Date?

  /// A window whose reset time has passed is empty again, even before fresh data arrives.
  func current(at now: Date = Date()) -> UsageWindow {
    if let resetsAt, resetsAt <= now { return UsageWindow(usedPercent: 0, resetsAt: nil) }
    return self
  }
}

struct UsageSnapshot: Codable, Equatable {
  var fiveHour: UsageWindow?
  var weekly: UsageWindow?
  var updatedAt: Date
  var plan: String?
  /// True when the values come from Codex's last session log rather than a live query.
  var fromLog = false
}

enum UsageState: Equatable {
  case unavailable(String)
  case waiting
  case ready(UsageSnapshot)
}

/// What the Grok page shows. `ready` carries the weekly window; the rest are the reasons it can't.
enum GrokState: Equatable {
  case waiting
  case notInstalled
  case notSignedIn
  case notAvailableYet
  case managedByTeam
  case unrecognized
  case failed
  case ready(UsageSnapshot, GrokUsageWindow.Period?)
}

/// Claude Code, Codex and Grok usage limits for the dashboard, without handling any credentials:
/// - Claude: Claude Code hands `rate_limits` to its status line command; ours stores just those
///   numbers in a file this service watches (official, offline). See `ClaudeStatusLine`.
/// - Codex: the Codex CLI's own `app-server` answers `account/rateLimits/read`; it does the
///   authenticated request itself. See `CodexUsage`.
/// - Grok: the Grok CLI's `grok usage --json`, also run by the CLI itself. See `GrokUsage`.
@MainActor
final class UsageService: ObservableObject {
  static let shared = UsageService()

  @Published private(set) var claude: UsageState = .waiting
  @Published private(set) var codex: UsageState = .waiting
  @Published private(set) var grok: GrokState = .waiting
  /// Ticks once a minute so reset countdowns and expired windows refresh.
  @Published private(set) var now = Date()

  private var users = 0
  private var claudeWatcher: DispatchSourceFileSystemObject?
  private var minuteTimer: Timer?
  private var codexTimer: Timer?
  private var codexQuerying = false
  private var lastCodexQuery = Date.distantPast
  private var lastCodexActivity: Date?
  private var grokTimer: Timer?
  private var grokQuerying = false
  private var nextGrokQuery = Date.distantPast
  private var grokFailures = 0
  private var lastGrokNote: String?

  /// The usage widget calls this on appear/disappear; watchers run only while it is shown.
  func retain(_ kind: WidgetKind) {
    guard kind == .aiUsage else { return }
    users += 1
    guard users == 1 else { return }
    startClaude()
    startCodex()
    startGrok()
    startMinuteTimer()
  }

  func release(_ kind: WidgetKind) {
    guard kind == .aiUsage else { return }
    users = max(0, users - 1)
    guard users == 0 else { return }
    claudeWatcher?.cancel()
    claudeWatcher = nil
    codexTimer?.invalidate()
    codexTimer = nil
    grokTimer?.invalidate()
    grokTimer = nil
    minuteTimer?.invalidate()
    minuteTimer = nil
  }

  private func startMinuteTimer() {
    guard minuteTimer == nil else { return }
    let t = Timer(timeInterval: 60, repeats: true) { [weak self] _ in
      MainActor.assumeIsolated { self?.now = Date() }
    }
    t.tolerance = 10
    RunLoop.main.add(t, forMode: .common)
    minuteTimer = t
  }

  // MARK: Claude

  private func startClaude() {
    reloadClaude()
    let dir = ClaudeStatusLine.storeURL.deletingLastPathComponent()
    try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    // The file is replaced atomically, so watch the folder rather than the file itself.
    let fd = open(dir.path, O_EVTONLY)
    guard fd >= 0 else { return }
    let source = DispatchSource.makeFileSystemObjectSource(fileDescriptor: fd, eventMask: [.write, .rename, .delete], queue: .main)
    source.setEventHandler { [weak self] in
      MainActor.assumeIsolated { self?.reloadClaude() }
    }
    source.setCancelHandler { close(fd) }
    source.resume()
    claudeWatcher = source
  }

  func reloadClaude() {
    if let snapshot = ClaudeStatusLine.readStore() {
      claude = .ready(snapshot)
    } else if ClaudeStatusLine.isConnected {
      claude = .unavailable(tr("Claude Code를 한 번 사용하면 표시돼요", "Shows after your next Claude Code reply"))
    } else {
      claude = .unavailable(tr("설정 → 대시보드에서 Claude Code를 연결하세요", "Connect Claude Code in Settings → Dashboard"))
    }
  }

  // MARK: Codex

  private func startCodex() {
    queryCodex()
    let t = Timer(timeInterval: 30, repeats: true) { [weak self] _ in
      MainActor.assumeIsolated { self?.codexTick() }
    }
    t.tolerance = 5
    RunLoop.main.add(t, forMode: .common)
    codexTimer = t
  }

  /// Every 30 s: re-query after fresh Codex activity (a session log changed), or every 2 minutes.
  private func codexTick() {
    let activity = CodexUsage.latestActivity()
    let sinceQuery = Date().timeIntervalSince(lastCodexQuery)
    if let activity, activity > lastCodexQuery, activity != lastCodexActivity, sinceQuery > 20 {
      lastCodexActivity = activity
      queryCodex()
    } else if sinceQuery >= 120 {
      queryCodex()
    }
  }

  func queryCodex() {
    guard !codexQuerying else { return }
    codexQuerying = true
    lastCodexQuery = Date()
    Task.detached(priority: .utility) {
      let result = CodexUsage.fetch()
      await MainActor.run {
        self.codexQuerying = false
        switch result {
        case let .success(snapshot): self.codex = .ready(snapshot)
        case let .failure(error):
          if case .ready = self.codex { return } // keep the last good value through a hiccup
          self.codex = .unavailable(error.message)
        }
      }
    }
  }

  // MARK: Grok

  private func startGrok() {
    nextGrokQuery = .distantPast
    queryGrok()
    let t = Timer(timeInterval: 60, repeats: true) { [weak self] _ in
      MainActor.assumeIsolated {
        guard let self, Date() >= self.nextGrokQuery else { return }
        self.queryGrok()
      }
    }
    t.tolerance = 10
    RunLoop.main.add(t, forMode: .common)
    grokTimer = t
  }

  func queryGrok() {
    guard !grokQuerying else { return }
    grokQuerying = true
    Task.detached(priority: .utility) {
      let result = GrokUsage.fetch()
      await MainActor.run {
        self.grokQuerying = false
        self.applyGrok(result)
      }
    }
  }

  private func applyGrok(_ result: GrokUsage.Fetch) {
    var next: GrokState
    switch result {
    case .notInstalled: next = .notInstalled
    case .failed: next = .failed
    case let .outcome(outcome):
      switch outcome {
      case let .active(window):
        let snapshot = UsageSnapshot(
          fiveHour: nil,
          weekly: UsageWindow(usedPercent: window.usedPercent, resetsAt: window.resetsAt),
          updatedAt: Date(), plan: nil)
        next = .ready(snapshot, window.period)
      case .notSignedIn: next = .notSignedIn
      case .notAvailableYet: next = .notAvailableYet
      case .managedByTeam: next = .managedByTeam
      case let .unrecognized(keys):
        next = .unrecognized
        // Names only, never values, so the shape can be fixed without exposing account data.
        let note = "Grok usage JSON not recognized; top-level keys: \(keys.joined(separator: ", "))"
        if note != lastGrokNote {
          lastGrokNote = note
          Log.info(.dashboard, note)
        }
      }
    }

    if case .ready = next {
      grokFailures = 0
    } else {
      grokFailures += 1
      // Keep the last good value through a hiccup, but not forever.
      if case let .ready(snapshot, _) = grok, Date().timeIntervalSince(snapshot.updatedAt) < 6 * 3600 { next = grok }
    }
    nextGrokQuery = Date().addingTimeInterval(GrokUsageParser.pollDelay(failures: grokFailures))
    if next != grok {
      grok = next
      Log.info(.dashboard, "Grok usage: \(Self.describe(next))")
    }
  }

  private static func describe(_ state: GrokState) -> String {
    switch state {
    case let .ready(snapshot, _): return "active (\(Int((snapshot.weekly?.usedPercent ?? 0).rounded()))% used)"
    case .waiting: return "waiting"
    case .notInstalled: return "CLI not installed"
    case .notSignedIn: return "not signed in"
    case .notAvailableYet: return "not available yet"
    case .managedByTeam: return "managed by team"
    case .unrecognized: return "unrecognized format"
    case .failed: return "query failed"
    }
  }
}
