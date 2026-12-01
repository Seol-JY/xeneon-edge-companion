import Foundation

/// The AI services the usage widget has a page for, in page order.
public enum UsageEngine: String, CaseIterable, Equatable {
  case claude, codex, grok
}

/// Which usage pages exist and which one to open. One page per engine; an engine whose CLI isn't
/// installed has no page, and Claude Code always keeps one so its setup hint has somewhere to live.
public enum UsagePageModel {
  /// All engines in page order minus the hidden ones. Never empty: if everything is hidden the
  /// widget still shows Claude Code.
  public static func engines(hidden: Set<UsageEngine>) -> [UsageEngine] {
    let shown = UsageEngine.allCases.filter { !hidden.contains($0) }
    return shown.isEmpty ? [.claude] : shown
  }

  /// A page number kept within `0 ..< count`.
  public static func clamp(_ index: Int, count: Int) -> Int {
    min(max(index, 0), max(count - 1, 0))
  }

  /// The page to open: the engine that was showing last time if it still has a page, else the first.
  public static func restoredIndex(saved: String?, engines: [UsageEngine]) -> Int {
    guard let saved, let engine = UsageEngine(rawValue: saved), let index = engines.firstIndex(of: engine) else { return 0 }
    return index
  }

  /// The engine on `page`, clamping a stale page number.
  public static func engine(at page: Int, in engines: [UsageEngine]) -> UsageEngine {
    engines[clamp(page, count: engines.count)]
  }

  /// The page number to show after the engine list changes, so the same engine stays on screen
  /// when another page appears or disappears before it.
  public static func pageKeeping(_ engine: UsageEngine, in engines: [UsageEngine], fallback: Int) -> Int {
    engines.firstIndex(of: engine) ?? clamp(fallback, count: engines.count)
  }
}
