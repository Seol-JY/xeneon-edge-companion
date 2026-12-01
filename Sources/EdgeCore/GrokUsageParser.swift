import Foundation

/// One usage window read from `grok usage --json`: how much is used and when it resets.
public struct GrokUsageWindow: Equatable {
  public enum Period: String, Equatable { case weekly, monthly }

  public var usedPercent: Double
  public var resetsAt: Date?
  /// Only set when the JSON itself says the window is weekly or monthly.
  public var period: Period?

  public init(usedPercent: Double, resetsAt: Date? = nil, period: Period? = nil) {
    self.usedPercent = usedPercent
    self.resetsAt = resetsAt
    self.period = period
  }
}

public enum GrokUsageOutcome: Equatable {
  /// A usage window was found in the JSON.
  case active(GrokUsageWindow)
  /// The CLI says there is no signed-in account.
  case notSignedIn
  /// The CLI can't report plan usage on this machine yet (the shell route's "can't show your plan's
  /// usage here yet" error), or it printed something that isn't JSON.
  case notAvailableYet
  /// "Usage limits are managed by your team." (a deployment that meters its own turns).
  case managedByTeam
  /// JSON came back but no usage window could be found in it. Only the top-level key names are kept.
  case unrecognized(topLevelKeys: [String])
}

/// Reads the output of `grok usage --json` without depending on its exact shape. xAI documents the
/// command (the plan's usage limit as JSON) but not the fields, so this looks for a percent-used
/// (or used / limit) value and a reset time under plausible key names and prefers a weekly window.
/// No credentials are involved: the Grok CLI makes the signed-in request itself.
public enum GrokUsageParser {
  public static func interpret(exitCode: Int32, stdout: String, stderr: String, now: Date = Date()) -> GrokUsageOutcome {
    let out = stdout.trimmingCharacters(in: .whitespacesAndNewlines)
    let combined = normalizeText(out + "\n" + stderr)

    if combined.contains("managed by your team") { return .managedByTeam }
    if exitCode != 0 { return classifyFailure(combined) }
    if out.isEmpty { return .notAvailableYet }

    guard let data = out.data(using: .utf8),
          let root = try? JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed]),
          root is [String: Any] || root is [Any] else {
      return classifyFailure(combined)
    }
    if let window = findWindow(in: root, now: now) { return .active(window) }
    return .unrecognized(topLevelKeys: topLevelKeys(of: root))
  }

  /// Seconds between `grok usage --json` runs: 5 minutes while it works, then doubling after each
  /// miss (10, 20, 30 minutes) so a build that can't report usage yet is only asked rarely.
  public static func pollDelay(failures: Int) -> TimeInterval {
    failures <= 0 ? 300 : min(300 * pow(2, Double(failures - 1)), 1800)
  }

  /// Failure text from the CLI: "not signed in" wins over the generic "not available yet".
  static func classifyFailure(_ text: String) -> GrokUsageOutcome {
    let notAvailable = ["can't show your plan's usage", "can't report usage", "background service", "run /usage inside grok"]
    if notAvailable.contains(where: { text.contains($0) }) { return .notAvailableYet }
    let signedOut = ["not signed in", "not logged in", "no login", "sign in", "log in", "grok login", "unauthenticated", "unauthorized"]
    if signedOut.contains(where: { text.contains($0) }) { return .notSignedIn }
    return .notAvailableYet
  }

  private static func normalizeText(_ s: String) -> String {
    s.lowercased().replacingOccurrences(of: "\u{2019}", with: "'")
  }

  static func topLevelKeys(of root: Any) -> [String] {
    if let dict = root as? [String: Any] { return dict.keys.sorted() }
    return ["[array]"]
  }

  // MARK: Key names

  private static func norm(_ key: String) -> String {
    key.lowercased().filter { $0 != "_" && $0 != "-" && $0 != " " }
  }

  /// Already a percentage from 0 to 100.
  private static let percentKeys: Set<String> = [
    "percent", "usedpercent", "usedpercentage", "percentused", "percentageused", "usagepercent",
    "usagepercentage", "pctused", "usedpct", "pct", "percentage", "utilization", "utilisation",
  ]
  /// A fraction from 0 to 1.
  private static let fractionKeys: Set<String> = ["usedfraction", "fractionused", "usageratio", "ratio", "fraction"]
  private static let remainingPercentKeys: Set<String> = ["remainingpercent", "percentremaining", "percentleft", "remainingpct", "leftpercent", "remainingpercentage"]
  private static let usedKeys: Set<String> = ["used", "usage", "consumed", "spent", "usedunits", "usedtokens", "tokensused", "current", "usedcredits"]
  private static let limitKeys: Set<String> = ["limit", "max", "maximum", "quota", "allowance", "total", "cap", "included", "includedusage", "allotment", "usagelimit"]
  private static let remainingKeys: Set<String> = ["remaining", "left", "remainingunits", "remainingtokens"]
  private static let resetKeys: Set<String> = [
    "resetsat", "resetat", "reset", "resettime", "resettimestamp", "resetdate", "nextreset", "nextresetat",
    "resetson", "renewsat", "renewat", "periodend", "windowend", "endsat", "endtime", "expiresat",
  ]
  private static let resetInKeys: Set<String> = [
    "resetsin", "resetin", "resetinseconds", "resetsinseconds", "secondsuntilreset", "secondstoreset", "timeuntilreset", "resetafter",
  ]
  private static let labelKeys: Set<String> = ["window", "name", "type", "period", "label", "id", "kind", "scope", "interval"]

  // MARK: Search

  private struct Candidate {
    var percent: Double
    var reset: Date?
    var text: String
    var order: Int
  }

  static func findWindow(in root: Any, now: Date) -> GrokUsageWindow? {
    var candidates: [Candidate] = []
    var counter = 0
    walk(root, path: [], inheritedReset: nil, now: now, counter: &counter, into: &candidates)
    guard !candidates.isEmpty else { return nil }

    func score(_ c: Candidate) -> Int {
      var s = 0
      let t = c.text
      if t.contains("week") || t.contains("7d") || t.contains("sevenday") { s += 4 }
      if ["pool", "plan", "limit", "allowance", "included", "window"].contains(where: { t.contains($0) }) { s += 1 }
      if ["session", "turn", "context"].contains(where: { t.contains($0) }) { s -= 2 }
      if ["credit", "topup", "balance", "additional", "extra", "prepaid"].contains(where: { t.contains($0) }) { s -= 3 }
      if ["fivehour", "5h", "daily"].contains(where: { t.contains($0) }) { s -= 1 }
      if c.reset != nil { s += 1 }
      return s
    }
    // Highest score wins; earlier in the document breaks ties.
    guard let best = candidates.min(by: { a, b in
      let sa = score(a), sb = score(b)
      return sa != sb ? sa > sb : a.order < b.order
    }) else { return nil }

    let period: GrokUsageWindow.Period?
    if best.text.contains("week") || best.text.contains("7d") || best.text.contains("sevenday") {
      period = .weekly
    } else if best.text.contains("month") {
      period = .monthly
    } else {
      period = nil
    }
    return GrokUsageWindow(usedPercent: min(100, max(0, best.percent)), resetsAt: best.reset, period: period)
  }

  private static func walk(_ value: Any, path: [String], inheritedReset: Date?, now: Date, counter: inout Int, into out: inout [Candidate]) {
    if let array = value as? [Any] {
      for item in array { walk(item, path: path, inheritedReset: inheritedReset, now: now, counter: &counter, into: &out) }
      return
    }
    guard let dict = value as? [String: Any] else { return }

    var fields: [String: Any] = [:]
    for (k, v) in dict { fields[norm(k)] = v }

    let ownReset = resetDate(in: fields, now: now)
    let reset = ownReset ?? inheritedReset

    if let percent = percentUsed(in: fields) {
      var words = path
      for (k, v) in dict where labelKeys.contains(norm(k)) {
        if let s = v as? String { words.append(s) }
      }
      counter += 1
      out.append(Candidate(percent: percent, reset: reset, text: words.map(norm).joined(separator: "/"), order: counter))
    }
    for key in dict.keys.sorted() {
      guard let child = dict[key], child is [String: Any] || child is [Any] else { continue }
      walk(child, path: path + [key], inheritedReset: reset, now: now, counter: &counter, into: &out)
    }
  }

  private static func number(_ value: Any?) -> Double? {
    if let n = value as? NSNumber {
      if CFGetTypeID(n) == CFBooleanGetTypeID() { return nil }
      let d = n.doubleValue
      return d.isFinite ? d : nil
    }
    if let s = value as? String, let d = Double(s.trimmingCharacters(in: CharacterSet(charactersIn: "% \n"))), d.isFinite { return d }
    return nil
  }

  private static func percentUsed(in f: [String: Any]) -> Double? {
    for key in f.keys.sorted() where percentKeys.contains(key) {
      if let v = number(f[key]) { return v }
    }
    for key in f.keys.sorted() where fractionKeys.contains(key) {
      if let v = number(f[key]) { return v * 100 }
    }
    for key in f.keys.sorted() where remainingPercentKeys.contains(key) {
      if let v = number(f[key]) { return 100 - v }
    }
    let limit = f.keys.sorted().first(where: { limitKeys.contains($0) }).flatMap { number(f[$0]) }
    guard let limit, limit > 0 else { return nil }
    if let used = f.keys.sorted().first(where: { usedKeys.contains($0) }).flatMap({ number(f[$0]) }) {
      return used / limit * 100
    }
    if let remaining = f.keys.sorted().first(where: { remainingKeys.contains($0) }).flatMap({ number(f[$0]) }) {
      return (limit - remaining) / limit * 100
    }
    return nil
  }

  private static func resetDate(in f: [String: Any], now: Date) -> Date? {
    for key in f.keys.sorted() where resetKeys.contains(key) {
      if let d = date(f[key]) { return d }
    }
    for key in f.keys.sorted() where resetInKeys.contains(key) {
      if let seconds = number(f[key]) { return now.addingTimeInterval(seconds) }
    }
    return nil
  }

  /// Epoch seconds or milliseconds (number or numeric string), or an ISO 8601 timestamp.
  static func date(_ value: Any?) -> Date? {
    if let n = number(value) {
      guard n > 0 else { return nil }
      return Date(timeIntervalSince1970: n > 100_000_000_000 ? n / 1000 : n)
    }
    guard let s = (value as? String)?.trimmingCharacters(in: .whitespaces), !s.isEmpty else { return nil }
    let withFraction = ISO8601DateFormatter()
    withFraction.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    if let d = withFraction.date(from: s) { return d }
    let plain = ISO8601DateFormatter()
    plain.formatOptions = [.withInternetDateTime]
    return plain.date(from: s)
  }
}
