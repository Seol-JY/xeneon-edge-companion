import Foundation

/// How bad a reading is against its limits.
public enum AlarmLevel: Int, Codable, Comparable, Sendable {
  case normal, warning, critical
  public static func < (a: AlarmLevel, b: AlarmLevel) -> Bool { a.rawValue < b.rawValue }
}

/// A reading that can have limits. Values are in the unit people set them in (percent, °C, watts…).
public enum AlarmMetric: String, Codable, CaseIterable, Sendable {
  case cpuUsage, gpuUsage, memoryPressure, swapUsed
  case cpuTemperature, gpuTemperature, ssdTemperature, batteryTemperature, caseTemperature, thermalState
  case systemPower
  case diskFree, diskLatency, ssdWear
  case pingLatency, packetLoss, wifiSignal
  case batteryLevel, batteryHealth
  case appCPU, appMemory
  case problemReports
}

/// What the limits of a metric mean and what they start as.
public struct AlarmRule: Equatable, Sendable {
  public enum Unit: Sendable { case percent, celsius, watts, gigabytes, milliseconds, decibels, count, thermalState }

  public var unit: Unit
  /// Whether low readings are the bad ones (free space, battery, signal).
  public var isBelow = false
  /// Values a limit can take, and the step its buttons move by.
  public var range: ClosedRange<Double>
  public var step: Double
  public var standard: AlarmLimit
  /// How far a reading has to come back past a limit before the alarm clears.
  public var slack: Double

  init(_ unit: Unit, below: Bool = false, _ range: ClosedRange<Double>, step: Double, warning: Double, critical: Double,
       isOn: Bool = true, slack: Double) {
    self.unit = unit
    isBelow = below
    self.range = range
    self.step = step
    self.slack = slack
    standard = AlarmLimit(isOn: isOn, warning: warning, critical: critical)
  }
}

extension AlarmMetric {
  public var rule: AlarmRule {
    switch self {
    case .cpuUsage: return AlarmRule(.percent, 10 ... 100, step: 5, warning: 90, critical: 100, isOn: false, slack: 5)
    case .gpuUsage: return AlarmRule(.percent, 10 ... 100, step: 5, warning: 90, critical: 100, isOn: false, slack: 5)
    case .memoryPressure: return AlarmRule(.percent, 10 ... 100, step: 5, warning: 70, critical: 85, slack: 3)
    case .swapUsed: return AlarmRule(.gigabytes, 1 ... 128, step: 1, warning: 12, critical: 24, slack: 0.5)
    case .cpuTemperature: return AlarmRule(.celsius, 40 ... 115, step: 1, warning: 95, critical: 103, slack: 3)
    case .gpuTemperature: return AlarmRule(.celsius, 40 ... 115, step: 1, warning: 95, critical: 103, slack: 3)
    case .ssdTemperature: return AlarmRule(.celsius, 30 ... 90, step: 1, warning: 65, critical: 75, slack: 2)
    case .batteryTemperature: return AlarmRule(.celsius, 25 ... 60, step: 1, warning: 40, critical: 45, slack: 1)
    case .caseTemperature: return AlarmRule(.celsius, 25 ... 60, step: 1, warning: 43, critical: 48, slack: 1)
    // ProcessInfo.ThermalState: 1 fair, 2 serious, 3 critical.
    case .thermalState: return AlarmRule(.thermalState, 1 ... 3, step: 1, warning: 2, critical: 3, slack: 0)
    case .systemPower: return AlarmRule(.watts, 5 ... 500, step: 5, warning: 60, critical: 90, isOn: false, slack: 2)
    case .diskFree: return AlarmRule(.percent, below: true, 1 ... 50, step: 1, warning: 10, critical: 5, slack: 0.5)
    case .diskLatency: return AlarmRule(.milliseconds, 1 ... 500, step: 5, warning: 20, critical: 100, isOn: false, slack: 1)
    case .ssdWear: return AlarmRule(.percent, 10 ... 100, step: 5, warning: 80, critical: 95, slack: 0)
    case .pingLatency: return AlarmRule(.milliseconds, 5 ... 1000, step: 5, warning: 100, critical: 250, slack: 5)
    case .packetLoss: return AlarmRule(.percent, 1 ... 100, step: 1, warning: 5, critical: 20, slack: 1)
    case .wifiSignal: return AlarmRule(.decibels, below: true, -95 ... -40, step: 1, warning: -72, critical: -82, slack: 2)
    case .batteryLevel: return AlarmRule(.percent, below: true, 5 ... 95, step: 5, warning: 20, critical: 10, slack: 1)
    case .batteryHealth: return AlarmRule(.percent, below: true, 50 ... 99, step: 1, warning: 80, critical: 70, slack: 0)
    case .appCPU: return AlarmRule(.percent, 50 ... 1600, step: 50, warning: 300, critical: 600, isOn: false, slack: 20)
    case .appMemory: return AlarmRule(.gigabytes, 1 ... 128, step: 1, warning: 8, critical: 16, isOn: false, slack: 0.2)
    case .problemReports: return AlarmRule(.count, 1 ... 50, step: 1, warning: 3, critical: 10, slack: 0)
    }
  }
}

/// The two limits of one metric.
public struct AlarmLimit: Codable, Equatable, Sendable {
  public var isOn: Bool
  public var warning: Double
  public var critical: Double

  public init(isOn: Bool, warning: Double, critical: Double) {
    self.isOn = isOn
    self.warning = warning
    self.critical = critical
  }

  /// How bad `value` is on its own. With `current` the level it was at, it only drops once the
  /// value is back past the limit by the rule's slack, so it doesn't flicker around it.
  public func level(of value: Double, rule: AlarmRule, current: AlarmLevel = .normal) -> AlarmLevel {
    guard isOn, value.isFinite else { return .normal }
    func reached(_ limit: Double, _ level: AlarmLevel) -> Bool {
      let slack = current >= level ? rule.slack : 0
      return rule.isBelow ? value <= limit + slack : value >= limit - slack
    }
    if reached(critical, .critical) { return .critical }
    return reached(warning, .warning) ? .warning : .normal
  }

  /// Moves one limit by `steps`, taking the other along so that critical is never reached first.
  /// Nil when it is already at the end of its range.
  public func moving(_ level: AlarmLevel, by steps: Int, rule: AlarmRule) -> AlarmLimit? {
    let old = level == .critical ? critical : warning
    return setting(level, to: old + Double(steps) * rule.step, rule: rule, unlessAt: old)
  }

  public func setting(_ level: AlarmLevel, to value: Double, rule: AlarmRule) -> AlarmLimit {
    setting(level, to: value, rule: rule, unlessAt: nil) ?? self
  }

  private func setting(_ level: AlarmLevel, to value: Double, rule: AlarmRule, unlessAt old: Double?) -> AlarmLimit? {
    let new = min(max(value, rule.range.lowerBound), rule.range.upperBound)
    guard new != old else { return nil }
    var limit = self
    if level == .critical {
      limit.critical = new
      limit.warning = rule.isBelow ? max(warning, new) : min(warning, new)
    } else {
      limit.warning = new
      limit.critical = rule.isBelow ? min(critical, new) : max(critical, new)
    }
    return limit
  }

  /// What a settings file says, kept within the rule.
  func sanitized(_ rule: AlarmRule) -> AlarmLimit {
    let bounded = setting(.critical, to: critical.isFinite ? critical : rule.standard.critical, rule: rule)
    return bounded.setting(.warning, to: warning.isFinite ? bounded.warning : rule.standard.warning, rule: rule)
  }
}

/// The alarms of one placed widget.
public struct AlarmSettings: Codable, Equatable, Sendable {
  public var isOn = true
  /// Seconds a reading has to stay past a limit before the widget alarms.
  public var delay = 10.0
  public var sound = false
  /// Announce it across the dashboard while the widget's page isn't showing.
  public var banner = true
  /// Limits the user changed, by `AlarmMetric` raw value; the others follow their rule.
  private var limits: [String: AlarmLimit] = [:]

  public static let delays: [Double] = [0, 5, 10, 30, 60, 300]

  public init() {}

  public subscript(metric: AlarmMetric) -> AlarmLimit {
    get { limits[metric.rawValue] ?? metric.rule.standard }
    set { limits[metric.rawValue] = newValue == metric.rule.standard ? nil : newValue }
  }

  public var hasOwnLimits: Bool { !limits.isEmpty }
  public mutating func resetLimits() { limits = [:] }

  private enum CodingKeys: String, CodingKey { case isOn, delay, sound, banner, limits }

  public init(from decoder: Decoder) throws {
    let c = try decoder.container(keyedBy: CodingKeys.self)
    func v<T: Decodable>(_ key: CodingKeys, _ current: T) -> T { (try? c.decodeIfPresent(T.self, forKey: key)) ?? current }
    isOn = v(.isOn, isOn)
    delay = v(.delay, delay)
    if !Self.delays.contains(delay) { delay = AlarmSettings().delay }
    sound = v(.sound, sound)
    banner = v(.banner, banner)
    for (name, limit) in v(.limits, limits) {
      // A metric this version doesn't know is dropped.
      if let metric = AlarmMetric(rawValue: name) { self[metric] = limit.sanitized(metric.rule) }
    }
  }
}

/// Follows one metric of one widget over time: each limit has to stay crossed for the delay before
/// the level rises to it, and the reading has to stay back for `clearing` seconds before it falls.
public struct AlarmTracker: Equatable, Sendable {
  public private(set) var level: AlarmLevel = .normal
  /// Silenced by the user; cleared when the level changes.
  public private(set) var isAcknowledged = false
  /// Since when the reading has been past each limit above the current level, and back under it.
  private var warningSince: Double?
  private var criticalSince: Double?
  private var clearSince: Double?

  public static let clearing = 5.0

  public init() {}

  /// Takes the reading at `time` (seconds on any steady clock) and returns whether the level rose.
  /// No reading counts as normal.
  @discardableResult
  public mutating func update(_ value: Double?, limit: AlarmLimit, rule: AlarmRule, delay: Double, at time: Double) -> Bool {
    let target = value.map { limit.level(of: $0, rule: rule, current: level) } ?? .normal
    warningSince = target >= .warning ? warningSince ?? time : nil
    criticalSince = target == .critical ? criticalSince ?? time : nil
    clearSince = target < level ? clearSince ?? time : nil

    var next = level
    if level < .critical, let since = criticalSince, time - since >= delay {
      next = .critical
    } else if level < .warning, let since = warningSince, time - since >= delay {
      next = .warning
    } else if let since = clearSince, time - since >= Self.clearing {
      next = target
    }
    guard next != level else { return false }
    defer { level = next }
    isAcknowledged = false
    clearSince = nil
    return next > level
  }

  public mutating func acknowledge() {
    if level != .normal { isAcknowledged = true }
  }
}
