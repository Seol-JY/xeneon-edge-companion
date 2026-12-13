import Foundation

/// Mapping, clamping and mute behaviour for the Spotify widget's volume control (0...100).
/// Spotify's AppleScript and Web API both use this scale; there is no separate mute property,
/// so mute is volume 0 and unmute restores the last non-zero level.
public enum SpotifyVolume {
  /// Delay before a burst of slider updates is sent to Spotify.
  public static let debounce: TimeInterval = 0.35

  public static func clamp(_ percent: Int) -> Int {
    min(max(percent, 0), 100)
  }

  /// Maps a 0...1 slider position to 0...100, rounding to the nearest percent.
  public static func percent(fromFraction fraction: Double) -> Int {
    clamp(Int((min(max(fraction, 0), 1) * 100).rounded()))
  }

  public static func fraction(fromPercent percent: Int) -> Double {
    Double(clamp(percent)) / 100
  }

  public struct MuteChange: Equatable, Sendable {
    public var volume: Int
    /// The level to remember while muted; `nil` after unmute.
    public var remembered: Int?
    public var muted: Bool

    public init(volume: Int, remembered: Int?, muted: Bool) {
      self.volume = volume
      self.remembered = remembered
      self.muted = muted
    }
  }

  /// Mute sets volume to 0 and remembers `current`. Unmute restores `remembered`, or 50
  /// when there is nothing to restore (including a remembered 0).
  public static func toggleMute(current: Int, remembered: Int?) -> MuteChange {
    let volume = clamp(current)
    if volume == 0 {
      let restored = clamp(remembered ?? 50)
      return MuteChange(volume: restored == 0 ? 50 : restored, remembered: nil, muted: false)
    }
    return MuteChange(volume: 0, remembered: volume, muted: true)
  }
}
