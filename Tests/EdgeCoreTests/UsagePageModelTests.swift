import Foundation
import Testing
@testable import EdgeCore

@Suite struct UsagePageModelTests {
  @Test func pagesFollowEngineOrder() {
    #expect(UsagePageModel.engines(hidden: []) == [.claude, .codex, .grok])
  }

  @Test func hiddenEnginesHaveNoPage() {
    #expect(UsagePageModel.engines(hidden: [.codex]) == [.claude, .grok])
    #expect(UsagePageModel.engines(hidden: [.codex, .grok]) == [.claude])
  }

  @Test func neverEmpty() {
    #expect(UsagePageModel.engines(hidden: Set(UsageEngine.allCases)) == [.claude])
  }

  @Test func clampKeepsPageInRange() {
    #expect(UsagePageModel.clamp(-1, count: 3) == 0)
    #expect(UsagePageModel.clamp(2, count: 3) == 2)
    #expect(UsagePageModel.clamp(5, count: 3) == 2)
    #expect(UsagePageModel.clamp(1, count: 0) == 0)
  }

  @Test func restoresLastViewedEngine() {
    let all: [UsageEngine] = [.claude, .codex, .grok]
    #expect(UsagePageModel.restoredIndex(saved: "grok", engines: all) == 2)
    #expect(UsagePageModel.restoredIndex(saved: "codex", engines: [.claude, .grok]) == 0)
    #expect(UsagePageModel.restoredIndex(saved: "nonsense", engines: all) == 0)
    #expect(UsagePageModel.restoredIndex(saved: nil, engines: all) == 0)
  }

  @Test func engineAtPageClampsStalePage() {
    #expect(UsagePageModel.engine(at: 1, in: [.claude, .grok]) == .grok)
    #expect(UsagePageModel.engine(at: 7, in: [.claude, .grok]) == .grok)
    #expect(UsagePageModel.engine(at: -3, in: [.claude, .grok]) == .claude)
  }

  @Test func sameEngineStaysOnScreenWhenPagesChange() {
    // Codex disappears while Grok is showing: Grok moves from page 2 to page 1.
    #expect(UsagePageModel.pageKeeping(.grok, in: [.claude, .grok], fallback: 2) == 1)
    // The engine on screen is gone: fall back to a clamped page.
    #expect(UsagePageModel.pageKeeping(.codex, in: [.claude, .grok], fallback: 1) == 1)
    #expect(UsagePageModel.pageKeeping(.codex, in: [.claude], fallback: 2) == 0)
  }
}
