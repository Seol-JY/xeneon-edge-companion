import Testing
@testable import EdgeCore

@Suite struct WidgetSearchTests {
  private let memory = ["Memory", "Monitors", "Used memory, pressure and swap"]

  @Test func anEmptyQueryMatchesEverything() {
    #expect(WidgetSearch.matches("", in: memory))
    #expect(WidgetSearch.matches("  \n", in: memory))
    #expect(WidgetSearch.matches("", in: []))
  }

  @Test func ignoresCaseAndAccents() {
    #expect(WidgetSearch.matches("MEM", in: memory))
    #expect(WidgetSearch.matches("meteo", in: ["Météo"]))
  }

  @Test func everyWordHasToMatchInAnyOrderAndText() {
    #expect(WidgetSearch.matches("swap monitor", in: memory))
    #expect(!WidgetSearch.matches("memory weather", in: memory))
  }

  @Test func matchesKorean() {
    #expect(WidgetSearch.matches("날씨", in: ["현재 날씨와 예보"]))
    #expect(!WidgetSearch.matches("시계", in: ["현재 날씨와 예보"]))
  }
}
