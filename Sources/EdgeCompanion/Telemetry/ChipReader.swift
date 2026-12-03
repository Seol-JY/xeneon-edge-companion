import EdgeCore
import Foundation
import IOKit

// Clock speeds and energy of the chip from IOReport, every 2 s. The library is private, so it is
// looked up at run time; without it the model stays empty. Channel groups and the pmgr clock tables
// follow vladkens/macmon src/sources.rs (MIT).

/// The IOReport functions used here.
private struct IOReport {
  typealias CopyChannels = @convention(c) (CFString, CFString?, UInt64, UInt64, UInt64) -> Unmanaged<CFDictionary>?
  typealias Merge = @convention(c) (CFDictionary, CFDictionary, CFTypeRef?) -> Void
  typealias Subscribe = @convention(c) (UnsafeRawPointer?, CFMutableDictionary, UnsafeMutablePointer<Unmanaged<CFMutableDictionary>?>, UInt64, CFTypeRef?) -> Unmanaged<AnyObject>?
  typealias Sample = @convention(c) (AnyObject, CFMutableDictionary, CFTypeRef?) -> Unmanaged<CFDictionary>?
  typealias Delta = @convention(c) (CFDictionary, CFDictionary, CFTypeRef?) -> Unmanaged<CFDictionary>?
  typealias Text = @convention(c) (CFDictionary) -> Unmanaged<CFString>?
  typealias Value = @convention(c) (CFDictionary, Int32) -> Int64
  typealias Count = @convention(c) (CFDictionary) -> Int32
  typealias StateText = @convention(c) (CFDictionary, Int32) -> Unmanaged<CFString>?

  let copyChannels: CopyChannels
  let merge: Merge
  let subscribe: Subscribe
  let sample: Sample
  let delta: Delta
  let group: Text
  let name: Text
  let unit: Text
  let integer: Value
  let stateCount: Count
  let stateName: StateText
  let residency: Value

  init?() {
    guard let library = dlopen("/usr/lib/libIOReport.dylib", RTLD_NOW) else { return nil }
    func symbol<T>(_ name: String, _ type: T.Type) -> T? { dlsym(library, name).map { unsafeBitCast($0, to: type) } }
    guard let copyChannels = symbol("IOReportCopyChannelsInGroup", CopyChannels.self),
          let merge = symbol("IOReportMergeChannels", Merge.self),
          let subscribe = symbol("IOReportCreateSubscription", Subscribe.self),
          let sample = symbol("IOReportCreateSamples", Sample.self),
          let delta = symbol("IOReportCreateSamplesDelta", Delta.self),
          let group = symbol("IOReportChannelGetGroup", Text.self),
          let name = symbol("IOReportChannelGetChannelName", Text.self),
          let unit = symbol("IOReportChannelGetUnitLabel", Text.self),
          let integer = symbol("IOReportSimpleGetIntegerValue", Value.self),
          let stateCount = symbol("IOReportStateGetCount", Count.self),
          let stateName = symbol("IOReportStateGetNameForIndex", StateText.self),
          let residency = symbol("IOReportStateGetResidency", Value.self) else { return nil }
    self.copyChannels = copyChannels
    self.merge = merge
    self.subscribe = subscribe
    self.sample = sample
    self.delta = delta
    self.group = group
    self.name = name
    self.unit = unit
    self.integer = integer
    self.stateCount = stateCount
    self.stateName = stateName
    self.residency = residency
  }
}

final class ChipReader: TelemetryReader {
  private let model: ChipModel
  private var report: IOReport?
  private var subscription: (object: AnyObject, channels: CFMutableDictionary)?
  private var opened = false
  private var previous: (samples: CFDictionary, time: UInt64)?
  /// `voltage-states…` tables of the power manager in MHz, by property name.
  private var tables: [String: [Double]] = [:]
  private var histories: [String: HistoryBuffer] = [:]
  private var gpuPower = HistoryBuffer()
  /// Counters that have moved since the app started: one that never does isn't reported to apps.
  private var reporting: Set<String> = []

  init(model: ChipModel) { self.model = model }

  func reset() { previous = nil }
  func deactivate() { previous = nil }

  func sample(tick: Int, now: UInt64) {
    guard tick % 2 == 0 else { return }
    if !opened {
      opened = true
      open()
    }
    guard let report, let subscription,
          let samples = report.sample(subscription.object, subscription.channels, nil)?.takeRetainedValue() else { return }
    defer { previous = (samples, now) }
    guard let previous, let delta = report.delta(previous.samples, samples, nil)?.takeRetainedValue(),
          let channels = (delta as NSDictionary)["IOReportChannels"] as? [NSDictionary] else { return }
    let dt = seconds(from: previous.time, to: now)
    guard dt > 0.2 else { return }

    var clusters: [String: (tally: ClockTally, top: Double?)] = [:]
    var joules: [String: Double] = [:]
    for channel in channels {
      let c = channel as CFDictionary
      let name = report.name(c)?.takeUnretainedValue() as String? ?? ""
      if report.group(c)?.takeUnretainedValue() as String? == "Energy Model" {
        guard let part = Self.energyPart(name) else { continue }
        let unit = (report.unit(c)?.takeUnretainedValue() as String? ?? "").trimmingCharacters(in: .whitespaces)
        let scale = ["mJ": 1e-3, "uJ": 1e-6, "µJ": 1e-6, "nJ": 1e-9][unit] ?? 1e-3
        joules[part, default: 0] += Double(max(report.integer(c, 0), 0)) * scale
      } else if let id = Self.cluster(name) {
        let states = (0 ..< report.stateCount(c)).map { i in
          (name: report.stateName(c, i)?.takeUnretainedValue() as String? ?? "", time: Double(report.residency(c, i)))
        }
        let running = states.filter { !ClockTally.idleNames.contains($0.name) }.count
        let clocks = table(for: id, states: running)
        var entry = clusters[id] ?? (ClockTally(), nil)
        // Without a table the busy share is still right; the clock isn't shown then.
        entry.tally.add(states, clocks: clocks ?? Array(repeating: 1, count: running))
        entry.top = clocks?.max()
        clusters[id] = entry
      }
    }

    func reading(_ id: String) -> ClockReading? {
      guard let entry = clusters[id], let busy = entry.tally.busy else { return nil }
      let clock = entry.top == nil ? nil : entry.tally.clock
      var history = histories[id] ?? HistoryBuffer()
      if let top = entry.top { history.append((clock ?? 0) / top) }
      histories[id] = history
      return ClockReading(id: id, megahertz: clock.map { $0.rounded() }, top: entry.top, busy: (busy * 1000).rounded() / 1000, history: history.values)
    }
    let order = ["superCore", "performance", "efficiency"]
    let cpu = clusters.keys.filter { $0 != "gpu" }
      .sorted { (order.firstIndex(of: $0) ?? order.count, $0) < (order.firstIndex(of: $1) ?? order.count, $1) }
      .compactMap(reading)
    let gpu = reading("gpu")

    for (part, value) in joules where value > 0 { reporting.insert(part) }
    // The Neural Engine and memory idle at zero, so they count as reported once the CPU is.
    func watts(_ part: String, provenBy proof: String) -> Double? {
      reporting.contains(proof) ? joules[part].map { ($0 / dt * 100).rounded() / 100 } : nil
    }
    let cpuWatts = watts("cpu", provenBy: "cpu"), gpuWatts = watts("gpu", provenBy: "gpu")
    let neuralWatts = watts("neural", provenBy: "cpu"), memoryWatts = watts("memory", provenBy: "cpu")
    if let gpuWatts { gpuPower.append(gpuWatts) }
    let gpuHistory = gpuPower.values
    let model = self.model
    publishOnMain {
      model.update(\.cpuClocks, cpu)
      model.update(\.gpuClock, gpu)
      model.update(\.cpuWatts, cpuWatts)
      model.update(\.gpuWatts, gpuWatts)
      model.update(\.neuralWatts, neuralWatts)
      model.update(\.memoryWatts, memoryWatts)
      model.update(\.historyGPUWatts, gpuHistory)
    }
  }

  private func open() {
    guard let report = IOReport() else { return }
    var channels: CFDictionary?
    for (group, subgroup) in [("Energy Model", nil), ("CPU Stats", "CPU Core Performance States"), ("GPU Stats", "GPU Performance States")] {
      guard let found = report.copyChannels(group as CFString, subgroup as CFString?, 0, 0, 0)?.takeRetainedValue() else { continue }
      if let channels { report.merge(channels, found, nil) } else { channels = found }
    }
    guard let channels, let wanted = CFDictionaryCreateMutableCopy(kCFAllocatorDefault, 0, channels) else { return }
    var subscribed: Unmanaged<CFMutableDictionary>?
    guard let object = report.subscribe(nil, wanted, &subscribed, 0, nil)?.takeRetainedValue() else { return }
    // Sampling what was subscribed to rather than what was asked for leaves out refused channels.
    subscription = (object, subscribed?.takeRetainedValue() ?? wanted)
    self.report = report
    tables = Self.clockTables()
  }

  /// "ECPU3" and "EACC_CPU3" are efficiency cores, and so on; the GPU has one channel.
  private static func cluster(_ channel: String) -> String? {
    if channel == "GPUPH" { return "gpu" }
    guard channel.contains("CPU"), !channel.hasPrefix("GPU") else { return nil }
    switch channel.first {
    case "E": return "efficiency"
    case "P": return "performance"
    case "S": return "superCore"
    default: return channel.first.map { "cluster \($0)" }
    }
  }

  private static func energyPart(_ channel: String) -> String? {
    if channel.hasSuffix("CPU Energy") { return "cpu" }
    if channel == "GPU Energy" { return "gpu" }
    // "ANE", or one per die: "ANE0", "ANE0_1".
    if channel.hasPrefix("ANE") { return "neural" }
    if channel.hasPrefix("DRAM") { return "memory" }
    return nil
  }

  /// The cluster's usual table when its length fits the channel, else the only one that does.
  private func table(for cluster: String, states: Int) -> [Double]? {
    let usual = ["efficiency": ["voltage-states1-sram"], "performance": ["voltage-states5-sram"],
                 "gpu": ["voltage-states9-sram", "voltage-states9"]][cluster] ?? []
    for name in usual { if let t = tables[name], t.count == states { return t } }
    let fitting = Set(tables.values.filter { $0.count == states })
    return fitting.count == 1 ? fitting.first : nil
  }

  private static func clockTables() -> [String: [Double]] {
    var iterator: io_iterator_t = 0
    guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("AppleARMIODevice"), &iterator) == KERN_SUCCESS else { return [:] }
    defer { IOObjectRelease(iterator) }
    var result: [String: [Double]] = [:]
    while case let entry = IOIteratorNext(iterator), entry != 0 {
      defer { IOObjectRelease(entry) }
      var name = [CChar](repeating: 0, count: 128)
      guard IORegistryEntryGetName(entry, &name) == KERN_SUCCESS, String(cString: name) == "pmgr" else { continue }
      var properties: Unmanaged<CFMutableDictionary>?
      guard IORegistryEntryCreateCFProperties(entry, &properties, kCFAllocatorDefault, 0) == KERN_SUCCESS,
            let all = properties?.takeRetainedValue() as? [String: Any] else { continue }
      for (key, value) in all where key.hasPrefix("voltage-states") {
        guard let data = value as? Data else { continue }
        let clocks = ClockTable.megahertz(data)
        if ClockTable.isPlausible(clocks) { result[key] = clocks }
      }
    }
    return result
  }
}
