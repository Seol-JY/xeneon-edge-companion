import Foundation
import Testing
@testable import EdgeCore

@Suite struct AlarmTests {
  @Test func standardLimitsAreConsistent() {
    for metric in AlarmMetric.allCases {
      let rule = metric.rule, limit = rule.standard
      #expect(rule.range.contains(limit.warning) && rule.range.contains(limit.critical), "\(metric)")
      #expect(rule.isBelow ? limit.critical < limit.warning : limit.critical > limit.warning, "\(metric)")
      #expect(rule.step > 0 && rule.slack >= 0, "\(metric)")
    }
  }

  @Test func levelsAboveAndBelow() {
    let temperature = AlarmMetric.cpuTemperature.rule
    let hot = AlarmLimit(isOn: true, warning: 90, critical: 100)
    #expect(hot.level(of: 89.9, rule: temperature) == .normal)
    #expect(hot.level(of: 90, rule: temperature) == .warning)
    #expect(hot.level(of: 100, rule: temperature) == .critical)
    let free = AlarmLimit(isOn: true, warning: 10, critical: 5)
    #expect(free.level(of: 11, rule: AlarmMetric.diskFree.rule) == .normal)
    #expect(free.level(of: 10, rule: AlarmMetric.diskFree.rule) == .warning)
    #expect(free.level(of: 2, rule: AlarmMetric.diskFree.rule) == .critical)
  }

  @Test func offOrUnreadableIsNormal() {
    let rule = AlarmMetric.cpuTemperature.rule
    #expect(AlarmLimit(isOn: false, warning: 50, critical: 60).level(of: 200, rule: rule) == .normal)
    #expect(AlarmLimit(isOn: true, warning: 50, critical: 60).level(of: .nan, rule: rule) == .normal)
  }

  @Test func levelOnlyDropsPastTheSlack() {
    let rule = AlarmMetric.cpuTemperature.rule
    let limit = AlarmLimit(isOn: true, warning: 90, critical: 100)
    #expect(limit.level(of: 88, rule: rule, current: .warning) == .warning)
    #expect(limit.level(of: 86, rule: rule, current: .warning) == .normal)
    #expect(limit.level(of: 98, rule: rule, current: .critical) == .critical)
    #expect(limit.level(of: 96, rule: rule, current: .critical) == .warning)
    #expect(limit.level(of: 98, rule: rule, current: .warning) == .warning)
  }

  @Test func movingALimitKeepsTheirOrder() throws {
    let rule = AlarmMetric.cpuTemperature.rule
    let limit = AlarmLimit(isOn: true, warning: 99, critical: 100)
    let raised = try #require(limit.moving(.warning, by: 3, rule: rule))
    #expect(raised.warning == 102 && raised.critical == 102)
    let lowered = try #require(limit.moving(.critical, by: -5, rule: rule))
    #expect(lowered.critical == 95 && lowered.warning == 95)
    let battery = AlarmMetric.batteryLevel.rule
    let low = try #require(AlarmLimit(isOn: true, warning: 20, critical: 15).moving(.critical, by: 2, rule: battery))
    #expect(low.critical == 25 && low.warning == 25)
  }

  @Test func movingStopsAtTheEnd() {
    let rule = AlarmMetric.cpuTemperature.rule
    #expect(AlarmLimit(isOn: true, warning: 90, critical: 115).moving(.critical, by: 1, rule: rule) == nil)
    #expect(AlarmLimit(isOn: true, warning: 40, critical: 90).moving(.warning, by: -1, rule: rule) == nil)
  }

  @Test func settingsRoundTripAndDropNonsense() throws {
    var settings = AlarmSettings()
    settings[.cpuTemperature] = AlarmLimit(isOn: true, warning: 70, critical: 80)
    settings.sound = true
    let copy = try JSONDecoder().decode(AlarmSettings.self, from: JSONEncoder().encode(settings))
    #expect(copy == settings)
    #expect(copy.hasOwnLimits)

    let json = #"{"delay": 7, "limits": {"future": {"isOn": true, "warning": 1, "critical": 2}, "cpuTemperature": {"isOn": true, "warning": 500, "critical": 90}}}"#
    let odd = try JSONDecoder().decode(AlarmSettings.self, from: Data(json.utf8))
    #expect(odd.delay == AlarmSettings().delay)
    #expect(odd.isOn && odd.banner && !odd.sound)
    #expect(odd[.cpuTemperature].warning <= odd[.cpuTemperature].critical)
    #expect(AlarmMetric.cpuTemperature.rule.range.contains(odd[.cpuTemperature].critical))
  }

  @Test func standardLimitsAreNotStored() {
    var settings = AlarmSettings()
    settings[.cpuTemperature] = AlarmLimit(isOn: true, warning: 70, critical: 80)
    settings[.cpuTemperature] = AlarmMetric.cpuTemperature.rule.standard
    #expect(!settings.hasOwnLimits)
    #expect(settings == AlarmSettings())
  }

  private let limit = AlarmLimit(isOn: true, warning: 90, critical: 100)
  private let rule = AlarmMetric.cpuTemperature.rule

  @Test func risesOnlyAfterTheDelay() {
    var t = AlarmTracker()
    let rises = (0 ... 12).filter { t.update(95, limit: limit, rule: rule, delay: 10, at: Double($0)) }
    #expect(rises == [10])
    #expect(t.level == .warning)
  }

  @Test func aShortSpikeDoesNothing() {
    var t = AlarmTracker()
    for s in 0 ..< 60 {
      // Eight seconds above, two below.
      let rose = t.update(s % 10 < 8 ? 99 : 50, limit: limit, rule: rule, delay: 10, at: Double(s))
      #expect(!rose)
    }
    #expect(t.level == .normal)
  }

  @Test func noDelayRisesAtOnce() {
    var t = AlarmTracker()
    let rose = t.update(101, limit: limit, rule: rule, delay: 0, at: 0)
    #expect(rose)
    #expect(t.level == .critical)
  }

  @Test func eachLimitHasItsOwnDelay() {
    var t = AlarmTracker()
    for s in 0 ..< 8 { t.update(95, limit: limit, rule: rule, delay: 10, at: Double(s)) }
    let levels = (8 ... 20).map { s -> AlarmLevel in
      t.update(101, limit: limit, rule: rule, delay: 10, at: Double(s))
      return t.level
    }
    #expect(levels[1] == .normal)
    #expect(levels[2] == .warning)
    #expect(levels[9] == .warning)
    #expect(levels[10] == .critical)
  }

  @Test func clearsAfterStayingBack() {
    var t = AlarmTracker()
    t.update(101, limit: limit, rule: rule, delay: 0, at: 0)
    t.update(50, limit: limit, rule: rule, delay: 0, at: 1)
    #expect(t.level == .critical)
    t.update(50, limit: limit, rule: rule, delay: 0, at: 6)
    #expect(t.level == .normal)
  }

  @Test func acknowledgingLastsUntilTheLevelChanges() {
    var t = AlarmTracker()
    t.acknowledge()
    #expect(!t.isAcknowledged)
    t.update(95, limit: limit, rule: rule, delay: 0, at: 0)
    t.acknowledge()
    t.update(95, limit: limit, rule: rule, delay: 0, at: 5)
    #expect(t.isAcknowledged)
    let rose = t.update(101, limit: limit, rule: rule, delay: 0, at: 6)
    #expect(rose)
    #expect(!t.isAcknowledged)
  }

  @Test func aMissingReadingClears() {
    var t = AlarmTracker()
    t.update(101, limit: limit, rule: rule, delay: 0, at: 0)
    t.update(nil, limit: limit, rule: rule, delay: 0, at: 1)
    t.update(nil, limit: limit, rule: rule, delay: 0, at: 7)
    #expect(t.level == .normal)
  }
}
