/// Names of the terminal widgets' tmux sessions: "edge", then "edge-2", "edge-3"…
public enum TmuxSessionName {
  public static let first = "edge"

  /// The lowest name no placed terminal uses. A terminal that is removed and added again therefore
  /// comes back to the work still running in its session.
  public static func unused(by taken: [String]) -> String {
    let taken = Set(taken)
    guard taken.contains(first) else { return first }
    var n = 2
    while taken.contains("\(first)-\(n)") { n += 1 }
    return "\(first)-\(n)"
  }
}
