import Foundation
import ImageIO
import Testing
@testable import EdgeCore

extension DashboardTheme: CustomTestStringConvertible {
  public var testDescription: String { id.rawValue }
}

@Suite struct DashboardThemeTests {
  @Test func everyIDHasItsOwnTheme() {
    #expect(DashboardTheme.all.map(\.id) == DashboardTheme.ID.allCases)
  }

  @Test func familiesHaveTenThemesEach() {
    for family in DashboardTheme.Family.allCases {
      #expect(family.themes.count == 10, "\(family)")
      for theme in family.themes { #expect(DashboardTheme.family(of: theme.id) == family) }
    }
    #expect(Set(DashboardTheme.all.map(\.id)).count == DashboardTheme.all.count)
  }

  /// Saved settings name themes by these values, so the ones that have shipped stay.
  @Test func shippedIDsStillLoad() {
    for name in ["midnight", "graphite", "aurora", "nebula", "synthwave", "forest", "ember", "daylight"] {
      #expect(DashboardTheme.ID(rawValue: name).map { DashboardTheme.theme($0).id.rawValue } == name)
    }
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

  @Test(arguments: [0xFFFFFF, 0x808080, 0xF09A63, 0x6FA8F5, 0x3F7D20, 0xD67CFF, 0x111111] as [UInt32])
  func oklchRoundTrips(_ hex: UInt32) {
    let color = ThemeColor(hex), back = OKLCH(color).color
    #expect(abs(color.red - back.red) < 0.004 && abs(color.green - back.green) < 0.004 && abs(color.blue - back.blue) < 0.004)
  }

  @Test func oklchMatchesReferenceValues() {
    let red = OKLCH(ThemeColor(0xFF0000))
    #expect(abs(red.lightness - 0.628) < 0.001 && abs(red.chroma - 0.2577) < 0.001 && abs(red.hue - 29.23) < 0.1)
  }

  private static let imageFolder = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
    .appendingPathComponent("../../Resources/Themes").standardizedFileURL

  /// The images the themes name are the ones the repository ships, and no others.
  @Test func imagesMatchTheThemes() throws {
    let shipped = try FileManager.default.contentsOfDirectory(atPath: Self.imageFolder.path).filter { $0.hasSuffix(".jpg") }
    #expect(Set(shipped) == Set(DashboardTheme.all.compactMap(\.image).map { "\($0).jpg" }))
  }

  /// The picture itself can be brighter than the theme's gradient, so text is checked over it too.
  @Test(arguments: DashboardTheme.all.filter { $0.image != nil }) func textIsReadableOverTheImage(_ t: DashboardTheme) throws {
    let url = Self.imageFolder.appendingPathComponent("\(try #require(t.image)).jpg")
    let source = try #require(CGImageSourceCreateWithURL(url as CFURL, nil))
    let image = try #require(CGImageSourceCreateImageAtIndex(source, 0, nil))
    #expect(image.width == LiveScene.width && image.height == LiveScene.height)
    t.expectReadable(over: image)
  }
}

extension DashboardTheme {
  /// Averages of 20 × 20 pixels of `image`: about a letter.
  static func letters(_ image: CGImage) -> [ThemeColor] {
    let width = 128, height = 36
    var pixels = [UInt8](repeating: 0, count: width * height * 4)
    pixels.withUnsafeMutableBytes { buffer in
      let context = CGContext(data: buffer.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                              space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
      context?.interpolationQuality = .high
      context?.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
    }
    return stride(from: 0, to: pixels.count, by: 4).map { i in
      ThemeColor(Double(pixels[i]) / 255, Double(pixels[i + 1]) / 255, Double(pixels[i + 2]) / 255)
    }
  }

  func expectReadable(over image: CGImage, _ comment: Comment? = nil) { expectReadable(over: Self.letters(image), comment) }

  func expectReadable(over letters: [ThemeColor], _ comment: Comment? = nil) {
    let t = self
    var primary = 21.0, secondary = 21.0, tertiary = 21.0, accent = 21.0
    for pixel in letters {
      let card = t.surface.opacity(t.cardOpacity).over(pixel)
      primary = min(primary, t.textPrimary.over(card).contrast(with: card))
      secondary = min(secondary, t.textSecondary.over(card).contrast(with: card))
      tertiary = min(tertiary, t.textTertiary.over(card).contrast(with: card))
      for color in t.accents.onCard { accent = min(accent, color.contrast(with: card)) }
    }
    #expect(primary >= 7, comment)
    #expect(secondary >= 4.5, comment)
    #expect(tertiary >= 3, comment)
    #expect(accent >= 2.5, comment)
  }
}
