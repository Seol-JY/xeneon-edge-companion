import Testing
@testable import EdgeCore

@Suite struct TmuxSessionNameTests {
  @Test func firstTerminalKeepsTheOriginalName() {
    #expect(TmuxSessionName.unused(by: []) == "edge")
  }

  @Test func furtherTerminalsAreNumbered() {
    #expect(TmuxSessionName.unused(by: ["edge"]) == "edge-2")
    #expect(TmuxSessionName.unused(by: ["edge", "edge-2"]) == "edge-3")
  }

  @Test func aFreedNameIsUsedAgain() {
    #expect(TmuxSessionName.unused(by: ["edge-2"]) == "edge")
    #expect(TmuxSessionName.unused(by: ["edge", "edge-3"]) == "edge-2")
  }
}
