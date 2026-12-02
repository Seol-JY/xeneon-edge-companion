import Foundation
import Testing
@testable import EdgeCore

@Suite struct DashboardThemeTests {
  @Test func everyIDHasItsOwnTheme() {
    #expect(DashboardTheme.all.map(\.id) == DashboardTheme.ID.allCases)
  }

  /// What is behind a card's content once the background shows through it.
  private func cardColors(_ t: DashboardTheme) -> [ThemeColor] {
    [t.surface] + ([t.background] + t.gradient).map { t.surface.opacity(t.cardOpacity).over($0) }
  }

  @Test(arguments: DashboardTheme.all) func textIsReadableOnCards(_ t: DashboardTheme) {
    for card in cardColors(t) {
      #expect(t.textPrimary.over(card).contrast(with: card) >= 7)
      #expect(t.textSecondary.over(card).contrast(with: card) >= 4.5)
      #expect(t.textTertiary.over(card).contrast(with: card) >= 3)
    }
    #expect(t.terminalForeground.contrast(with: t.surface) >= 7)
  }

  @Test(arguments: DashboardTheme.all) func accentsStandOutOnCards(_ t: DashboardTheme) {
    for card in cardColors(t) {
      for accent in t.accents.onCard { #expect(accent.contrast(with: card) >= 3) }
    }
  }

  @Test(arguments: DashboardTheme.all) func filledButtonsAreReadable(_ t: DashboardTheme) {
    for fill in [t.accents.memory, t.accents.critical, t.textPrimary.over(t.surface), t.textTertiary.over(t.surface)] {
      #expect(t.onAccent.contrast(with: fill) >= 3)
    }
    // The sleep panel's text is white in every theme.
    #expect(ThemeColor.white.contrast(with: t.accents.sleep) >= 4.5)
  }

  @Test(arguments: DashboardTheme.all) func ansiColorsAreReadable(_ t: DashboardTheme) {
    guard let ansi = t.ansiColors else {
      #expect(t.id == .midnight)
      return
    }
    #expect(ansi.count == 16)
    // ANSI black is close to the background on dark themes, as usual.
    for color in ansi.dropFirst() { #expect(color.contrast(with: t.surface) >= 3) }
  }

  @Test func isLightMatchesTheColors() {
    for t in DashboardTheme.all { #expect(t.isLight == (t.surface.luminance > t.ink.luminance)) }
  }

  @Test func colorMath() {
    #expect(ThemeColor(0xFF8000) == ThemeColor(1, 128.0 / 255, 0))
    #expect(ThemeColor.white.opacity(0.5).over(.black) == ThemeColor(0.5, 0.5, 0.5))
    #expect(ThemeColor.black.mixed(with: .white, 0.25) == ThemeColor(0.25, 0.25, 0.25))
    #expect(abs(ThemeColor.white.contrast(with: .black) - 21) < 0.001)
  }

  /// The images the themes name are the ones the repository ships.
  @Test func imagesExist() {
    let folder = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
      .appendingPathComponent("../../Resources/Themes").standardizedFileURL
    for image in DashboardTheme.all.compactMap(\.image) {
      #expect(FileManager.default.fileExists(atPath: folder.appendingPathComponent("\(image).jpg").path), "\(image).jpg")
    }
  }
}
