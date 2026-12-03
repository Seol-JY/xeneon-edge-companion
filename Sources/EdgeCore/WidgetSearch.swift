import Foundation

/// Text search over the widget list.
public enum WidgetSearch {
  /// Whether every word of `query` is part of one of `texts`, in any order and ignoring case and
  /// accents. An empty query matches everything.
  public static func matches(_ query: String, in texts: [String]) -> Bool {
    query.split(whereSeparator: \.isWhitespace).allSatisfy { word in
      texts.contains { $0.range(of: word, options: [.caseInsensitive, .diacriticInsensitive]) != nil }
    }
  }
}
