import Foundation
import Testing
@testable import EdgeCore

@Suite struct GrokUsageParserTests {
  private let now = Date(timeIntervalSince1970: 1_796_000_000)

  private func run(_ json: String, exit: Int32 = 0, stderr: String = "") -> GrokUsageOutcome {
    GrokUsageParser.interpret(exitCode: exit, stdout: json, stderr: stderr, now: now)
  }

  private func window(_ outcome: GrokUsageOutcome) -> GrokUsageWindow? {
    if case let .active(w) = outcome { return w }
    return nil
  }

  // MARK: CLI messages

  @Test func currentShellRouteErrorIsNotAvailableYet() {
    let err = "Error: `grok usage` can't show your plan's usage here yet. Run /usage inside grok instead.\n"
    #expect(run("", exit: 1, stderr: err) == .notAvailableYet)
  }

  @Test func curlyApostropheStillMatches() {
    let err = "Error: `grok usage` can\u{2019}t show your plan\u{2019}s usage here yet."
    #expect(run("", exit: 1, stderr: err) == .notAvailableYet)
  }

  @Test func backgroundServiceTooOldIsNotAvailableYet() {
    #expect(run("", exit: 1, stderr: "Grok's background service can't report usage yet") == .notAvailableYet)
  }

  @Test func notSignedInOnStderr() {
    #expect(run("", exit: 1, stderr: "You are not signed in. Run `grok login`.") == .notSignedIn)
  }

  @Test func teamManagedMessage() {
    #expect(run("Usage limits are managed by your team.\n") == .managedByTeam)
  }

  @Test func nonJSONOutputIsNotAvailableYet() {
    #expect(run("Plan: SuperGrok  weekly 42% used") == .notAvailableYet)
    #expect(run("") == .notAvailableYet)
  }

  @Test func unknownFailureIsNotAvailableYet() {
    #expect(run("", exit: 2, stderr: "something odd") == .notAvailableYet)
  }

  // MARK: JSON shapes

  @Test func snakeCasePercentAndEpochReset() {
    let w = window(run(#"{"weekly":{"used_percent":42.5,"resets_at":1796500000}}"#))
    #expect(w?.usedPercent == 42.5)
    #expect(w?.resetsAt == Date(timeIntervalSince1970: 1_796_500_000))
    #expect(w?.period == .weekly)
  }

  @Test func camelCaseInsideALimitsArrayWithISOReset() {
    let json = #"{"plan":"SuperGrok","limits":[{"window":"weekly","usedPercent":10,"resetAt":"2026-12-07T00:00:00Z"}]}"#
    let w = window(run(json))
    #expect(w?.usedPercent == 10)
    #expect(w?.resetsAt == ISO8601DateFormatter().date(from: "2026-12-07T00:00:00Z"))
    #expect(w?.period == .weekly)
  }

  @Test func usedOverLimitWithFractionalISOReset() {
    let w = window(run(#"{"usage":{"used":30,"limit":120,"reset_time":"2026-12-07T12:00:00.250Z"}}"#))
    #expect(w?.usedPercent == 25)
    #expect(w?.resetsAt != nil)
  }

  @Test func remainingAndLimit() {
    let w = window(run(#"{"pool":{"remaining":75,"limit":100}}"#))
    #expect(w?.usedPercent == 25)
  }

  @Test func remainingPercentIsInverted() {
    let w = window(run(#"{"weekly":{"remaining_percent":80}}"#))
    #expect(w?.usedPercent == 20)
  }

  @Test func fractionIsScaledToPercent() {
    let w = window(run(#"{"weekly":{"used_fraction":0.37}}"#))
    #expect(abs((w?.usedPercent ?? 0) - 37) < 0.0001)
  }

  @Test func utilizationIsAlreadyAPercent() {
    let w = window(run(#"{"weekly":{"utilization":6.0}}"#))
    #expect(w?.usedPercent == 6)
  }

  @Test func epochMillisecondsAreRecognised() {
    let w = window(run(#"{"weekly":{"percent":5,"resetsAt":1796500000000}}"#))
    #expect(w?.resetsAt == Date(timeIntervalSince1970: 1_796_500_000))
  }

  @Test func secondsUntilResetAreRelativeToNow() {
    let w = window(run(#"{"weekly":{"percent":5,"resets_in_seconds":3600}}"#))
    #expect(w?.resetsAt == now.addingTimeInterval(3600))
  }

  @Test func resetOnTheParentIsInherited() {
    let w = window(run(#"{"resets_at":1796500000,"weekly":{"used_percent":12}}"#))
    #expect(w?.usedPercent == 12)
    #expect(w?.resetsAt == Date(timeIntervalSince1970: 1_796_500_000))
  }

  @Test func weeklyBeatsSessionAndCredits() {
    let json = """
    {"session":{"used_percent":90},"credits":{"used":5,"limit":10},"weekly":{"used_percent":33,"resets_at":1796500000}}
    """
    let w = window(run(json))
    #expect(w?.usedPercent == 33)
  }

  @Test func percentIsClampedAndBooleansIgnored() {
    #expect(window(run(#"{"weekly":{"used_percent":130}}"#))?.usedPercent == 100)
    #expect(window(run(#"{"weekly":{"percent":true}}"#)) == nil)
  }

  @Test func percentStringsAreAccepted() {
    #expect(window(run(#"{"weekly":{"used_percent":"41.5%"}}"#))?.usedPercent == 41.5)
  }

  // MARK: Unrecognised

  @Test func jsonWithoutAUsageWindowReportsOnlyTopLevelKeys() {
    let outcome = run(#"{"plan":"SuperGrok","seat":{"id":"abc"},"status":"ok"}"#)
    #expect(outcome == .unrecognized(topLevelKeys: ["plan", "seat", "status"]))
  }

  @Test func topLevelArrayIsReportedAsArray() {
    #expect(run(#"[{"name":"x"}]"#) == .unrecognized(topLevelKeys: ["[array]"]))
  }

  // MARK: Cadence

  @Test func pollingBacksOffThenCaps() {
    #expect(GrokUsageParser.pollDelay(failures: 0) == 300)
    #expect(GrokUsageParser.pollDelay(failures: 1) == 300)
    #expect(GrokUsageParser.pollDelay(failures: 2) == 600)
    #expect(GrokUsageParser.pollDelay(failures: 3) == 1200)
    #expect(GrokUsageParser.pollDelay(failures: 4) == 1800)
    #expect(GrokUsageParser.pollDelay(failures: 20) == 1800)
  }
}
