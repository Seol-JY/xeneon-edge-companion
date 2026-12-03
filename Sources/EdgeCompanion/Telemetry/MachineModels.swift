import EdgeCore
import Foundation
import Observation

// Models behind the machine monitors, following the rules of TelemetryModels.swift: assigned on the
// main thread, only when changed, and nil when a reading isn't available.

// MARK: Thermal zones

/// One part of the Mac with temperature sensors.
struct ThermalZone: Equatable, Identifiable {
  enum Kind: String, CaseIterable { case performanceCores, efficiencyCores, gpu, memory, ssd, wifi, charger, airflow, battery, enclosure }
  var kind: Kind
  /// °C.
  var average: Double
  var hottest: Double
  /// Last averages, one per sensor read (~5 s).
  var history: [Double]
  var id: Kind { kind }
}

// MARK: Chip

/// The clock of a CPU cluster or the GPU.
struct ClockReading: Equatable, Identifiable {
  /// "efficiency", "performance", … or "gpu".
  var id: String
  /// Average while running, MHz; nil while it didn't run or the chip's clock table is unknown.
  var megahertz: Double?
  /// The fastest state in the table, MHz.
  var top: Double?
  /// Share of the time it was running, 0...1.
  var busy: Double
  /// Last clocks as a fraction of `top`, one per 2 s; 0 while it didn't run.
  var history: [Double]
}

@MainActor @Observable final class ChipModel {
  var cpuClocks: [ClockReading] = []
  var gpuClock: ClockReading?
  /// Watts over the last 2 s. macOS 27 reports only the GPU's to apps; the others are nil there.
  var cpuWatts: Double?
  var gpuWatts: Double?
  var neuralWatts: Double?
  var memoryWatts: Double?
  var historyGPUWatts: [Double] = []
}

// MARK: Processes

/// An app with all its helpers, or the processes of one name.
struct AppActivity: Equatable, Identifiable {
  var id: String { name }
  var name: String
  var processes: Int
  /// CPU time share; 1.0 == one fully busy core.
  var cpu: Double
  /// Physical footprint (Activity Monitor's Memory column), bytes.
  var memory: UInt64
  /// Bytes read and written per second.
  var disk: Double
  /// Average power attributed to its processes, watts.
  var watts: Double
}

@MainActor @Observable final class ProcessModel {
  /// The busiest apps of this user by each measure, refreshed every 5 s.
  var byCPU: [AppActivity] = []
  var byMemory: [AppActivity] = []
  var byDisk: [AppActivity] = []
  var byEnergy: [AppActivity] = []
  /// All processes and threads, of every user.
  var processCount: Int?
  var threadCount: Int?
  /// Sum of the visible processes' power.
  var totalWatts: Double?
  /// Whether a first interval has passed.
  var isMeasured = false
}

// MARK: Storage

struct StorageVolume: Equatable, Identifiable {
  var id: String { path }
  var path: String
  var name: String
  var total: UInt64
  var free: UInt64
  var isLocal: Bool
  var used: Double { total > 0 ? 1 - min(Double(free) / Double(total), 1) : 0 }
}

@MainActor @Observable final class StorageModel {
  /// The startup disk first, then other writable volumes shown in Finder.
  var volumes: [StorageVolume] = []
  /// The internal drive's own health log.
  var smart: SMARTLog?
}

// MARK: Wi-Fi

@MainActor @Observable final class WiFiModel {
  var isOn = false
  /// dBm; nil without a connection.
  var signal: Int?
  var noise: Int?
  /// Mbit/s.
  var linkRate: Double?
  var channel: Int?
  /// "2.4 GHz", "5 GHz" or "6 GHz".
  var band: String?
  /// Last signal readings (dBm, 5 s apart).
  var history: [Double] = []
}

// MARK: Battery power

@MainActor @Observable final class BatteryPowerModel {
  var hasBattery = false
  var volts: Double?
  /// Positive while charging, negative while discharging.
  var amps: Double?
  var watts: Double? { volts.flatMap { v in amps.map { v * $0 } } }
  /// mAh.
  var designCapacity: Int?
  var fullCapacity: Int?
  var remainingCapacity: Int?
  var healthPercent: Double? {
    guard let full = fullCapacity, let design = designCapacity, design > 0 else { return nil }
    return min(Double(full) / Double(design) * 100, 100)
  }
  var cycleCount: Int?
  var designCycles: Int?
  var adapterName: String?
  var adapterWatts: Int?
  var adapterVolts: Double?
  var adapterAmps: Double?
  /// Last battery power readings (W, 5 s apart), positive while charging.
  var history: [Double] = []
}

// MARK: Problem reports

@MainActor @Observable final class ReportsModel {
  struct Entry: Equatable {
    var kind: ProblemReport
    /// What crashed or hung.
    var name: String?
    var date: Date
  }

  /// Reports macOS wrote in the last 24 hours and 7 days; nil until read.
  var today: Int?
  var week: [ProblemReport: Int] = [:]
  var weekTotal: Int { week.values.reduce(0, +) }
  var latest: Entry?
}
