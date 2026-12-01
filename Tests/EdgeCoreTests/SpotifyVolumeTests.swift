import Foundation
import Testing
@testable import EdgeCore

@Suite struct SpotifyVolumeTests {
  @Test func clampLimitsTo0And100() {
    #expect(SpotifyVolume.clamp(-20) == 0)
    #expect(SpotifyVolume.clamp(0) == 0)
    #expect(SpotifyVolume.clamp(47) == 47)
    #expect(SpotifyVolume.clamp(100) == 100)
    #expect(SpotifyVolume.clamp(101) == 100)
    #expect(SpotifyVolume.clamp(Int.max) == 100)
  }

  @Test func fractionMapsToNearestPercent() {
    #expect(SpotifyVolume.percent(fromFraction: 0) == 0)
    #expect(SpotifyVolume.percent(fromFraction: 1) == 100)
    #expect(SpotifyVolume.percent(fromFraction: 0.5) == 50)
    #expect(SpotifyVolume.percent(fromFraction: 0.604) == 60)
    #expect(SpotifyVolume.percent(fromFraction: 0.605) == 61)
    #expect(SpotifyVolume.percent(fromFraction: -0.4) == 0)
    #expect(SpotifyVolume.percent(fromFraction: 1.7) == 100)
    #expect(SpotifyVolume.fraction(fromPercent: 0) == 0)
    #expect(SpotifyVolume.fraction(fromPercent: 100) == 1)
    #expect(SpotifyVolume.fraction(fromPercent: 25) == 0.25)
    #expect(SpotifyVolume.fraction(fromPercent: -5) == 0)
    #expect(SpotifyVolume.fraction(fromPercent: 140) == 1)
  }

  @Test func muteRemembersAndRestoresVolume() {
    let muted = SpotifyVolume.toggleMute(current: 72, remembered: 40)
    #expect(muted == SpotifyVolume.MuteChange(volume: 0, remembered: 72, muted: true))
    let unmuted = SpotifyVolume.toggleMute(current: 0, remembered: 72)
    #expect(unmuted == SpotifyVolume.MuteChange(volume: 72, remembered: nil, muted: false))
  }

  @Test func unmuteWithoutAMemoryUsesAMidLevel() {
    let fresh = SpotifyVolume.toggleMute(current: 0, remembered: nil)
    #expect(fresh == SpotifyVolume.MuteChange(volume: 50, remembered: nil, muted: false))
    let zero = SpotifyVolume.toggleMute(current: 0, remembered: 0)
    #expect(zero == SpotifyVolume.MuteChange(volume: 50, remembered: nil, muted: false))
    let clamped = SpotifyVolume.toggleMute(current: 200, remembered: nil)
    #expect(clamped.volume == 0 && clamped.remembered == 100 && clamped.muted)
  }

  @Test func debounceIntervalIsAShortSliderDelay() {
    #expect(SpotifyVolume.debounce == 0.35)
  }
}
