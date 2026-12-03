import CoreGraphics
import Foundation
import Testing
@testable import EdgeCore

@Suite struct CardFrameTests {
  private let card = CGRect(x: 0, y: 0, width: 306, height: 340)

  @Test func everyThemeHasItsOwnFrame() {
    let frames = DashboardTheme.all.map(\.frame)
    for (i, frame) in frames.enumerated() {
      let twin = frames[..<i].firstIndex(of: frame)
      #expect(twin == nil, "\(DashboardTheme.all[i].id) has the frame of \(twin.map { DashboardTheme.all[$0].id.rawValue } ?? "")")
    }
  }

  @Test(arguments: DashboardTheme.all) func contentStaysInsideTheFrame(_ t: DashboardTheme) {
    let frame = t.frame, padding = CardFrame.contentPadding
    #expect(!frame.lines.isEmpty)
    #expect(frame.clearance < padding)
    let inner = frame.corners.path(in: card, inset: frame.lines.map { $0.inset + $0.width }.max() ?? 0)
    for inset in [padding, frame.clearance + 0.1] {
      let content = card.insetBy(dx: inset, dy: inset)
      for corner in [CGPoint(x: content.minX, y: content.minY), CGPoint(x: content.maxX, y: content.minY),
                     CGPoint(x: content.maxX, y: content.maxY), CGPoint(x: content.minX, y: content.maxY)] {
        #expect(inner.contains(corner), "\(corner)")
      }
    }
  }

  /// Cards are 12 points apart; a hard shadow must not run under the next one.
  @Test(arguments: DashboardTheme.all) func hardShadowsFitBetweenCards(_ t: DashboardTheme) {
    for shadow in t.frame.shadows where shadow.radius == 0 { #expect(max(abs(shadow.x), abs(shadow.y)) <= 6) }
  }

  @Test(arguments: DashboardTheme.all) func textIsReadableUnderTheFinish(_ t: DashboardTheme) {
    var surface = t.surface
    for finish in t.frame.finish {
      switch finish {
      // What is left of the gloss where the content starts.
      case let .gloss(strength): surface = ThemeColor.white.opacity(strength * 1.5).over(surface)
      case let .streaks(color), let .light(color, _, _): surface = color.over(surface)
      // Both have faded by then.
      case .recess, .innerGlow: break
      }
    }
    #expect(t.textPrimary.over(surface).contrast(with: surface) >= 7)
    #expect(t.textSecondary.over(surface).contrast(with: surface) >= 4.5)
    #expect(t.textTertiary.over(surface).contrast(with: surface) >= 3)
  }

  @Test(arguments: [CardFrame.Corners.Style.round, .cut, .scoop, .notch], [0.0, 5.0])
  func outlineFillsItsRect(_ style: CardFrame.Corners.Style, _ inset: Double) {
    let path = CardFrame.Corners.all(style, 20).path(in: card, inset: inset)
    let box = path.boundingBox, expected = card.insetBy(dx: inset, dy: inset)
    #expect(abs(box.minX - expected.minX) < 0.01 && abs(box.minY - expected.minY) < 0.01)
    #expect(abs(box.maxX - expected.maxX) < 0.01 && abs(box.maxY - expected.maxY) < 0.01)
    #expect(path.contains(CGPoint(x: card.midX, y: card.midY)))
    for corner in [CGPoint(x: inset + 2, y: inset + 2), CGPoint(x: card.maxX - inset - 2, y: inset + 2),
                   CGPoint(x: card.maxX - inset - 2, y: card.maxY - inset - 2), CGPoint(x: inset + 2, y: card.maxY - inset - 2)] {
      #expect(!path.contains(corner), "\(corner)")
    }
  }

  /// Along the corner's diagonal, where rounding errors in an inset outline would show most.
  @Test(arguments: [CardFrame.Corners.Style.round, .cut, .scoop], [3.0, 8.0])
  func insetOutlineKeepsItsDistanceInTheCorners(_ style: CardFrame.Corners.Style, _ inset: Double) {
    func crossing(_ path: CGPath) -> Double {
      var d = 0.0
      while d < 60, !path.contains(CGPoint(x: d, y: d)) { d += 0.01 }
      return d * 2.0.squareRoot()
    }
    let corners = CardFrame.Corners.all(style, 20)
    #expect(abs(crossing(corners.path(in: card, inset: inset)) - crossing(corners.path(in: card)) - inset) < 0.05)
  }

  @Test func cornersAreNamedAsOnScreen() {
    let path = CardFrame.Corners(.cut, topLeft: 0, topRight: 30, bottomRight: 0, bottomLeft: 0).path(in: card)
    #expect(path.contains(CGPoint(x: 2, y: 2)))
    #expect(!path.contains(CGPoint(x: card.maxX - 2, y: 2)))
    #expect(path.contains(CGPoint(x: card.maxX - 2, y: card.maxY - 2)))
    #expect(path.contains(CGPoint(x: 2, y: card.maxY - 2)))
  }

  @Test func cornersShrinkToFitSmallCards() {
    let small = CGRect(x: 0, y: 0, width: 30, height: 20)
    for style in [CardFrame.Corners.Style.round, .cut, .scoop, .notch] {
      let box = CardFrame.Corners.all(style, 44).path(in: small).boundingBox
      #expect(small.insetBy(dx: -0.01, dy: -0.01).contains(box))
    }
  }
}
