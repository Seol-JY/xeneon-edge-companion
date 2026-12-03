import CoreWLAN
import EdgeCore
import Foundation
import IOKit

// MARK: - Wi-Fi
// The Wi-Fi link from CoreWLAN every 5 s. Signal, noise and rate need no permission; the network's
// name would need Location, so it isn't read.

final class WiFiReader: TelemetryReader {
  private let model: WiFiModel
  private var history = HistoryBuffer()

  init(model: WiFiModel) { self.model = model }

  func reset() {}
  func deactivate() {}

  func sample(tick: Int, now: UInt64) {
    guard tick % 5 == 0 else { return }
    let wifi = CWWiFiClient.shared().interface()
    let isOn = wifi?.powerOn() ?? false
    let signal = isOn ? wifi.map { $0.rssiValue() }.flatMap { $0 < 0 ? $0 : nil } : nil
    let noise = signal == nil ? nil : wifi.map { $0.noiseMeasurement() }.flatMap { $0 < 0 ? $0 : nil }
    let rate = signal == nil ? nil : wifi.map { $0.transmitRate() }.flatMap { $0 > 0 ? $0 : nil }
    let channel = signal == nil ? nil : wifi?.wlanChannel()
    let band: String? = switch channel?.channelBand {
    case .band2GHz: "2.4 GHz"
    case .band5GHz: "5 GHz"
    case .band6GHz: "6 GHz"
    default: nil
    }
    let number = channel?.channelNumber
    if let signal { history.append(Double(signal)) }
    let values = history.values
    let model = self.model
    publishOnMain {
      model.update(\.isOn, isOn)
      model.update(\.signal, signal)
      model.update(\.noise, noise)
      model.update(\.linkRate, rate)
      model.update(\.channel, number)
      model.update(\.band, band)
      model.update(\.history, values)
    }
  }
}

// MARK: - Battery power
// Voltage, current and capacities from AppleSmartBattery every 5 s. macOS 27 moved the capacities
// into the BatteryData dictionary.

final class BatteryPowerReader: TelemetryReader {
  private let model: BatteryPowerModel
  private var service: io_service_t = 0
  private var resolved = false
  private var history = HistoryBuffer()

  init(model: BatteryPowerModel) { self.model = model }

  func reset() {}
  func deactivate() {}

  func sample(tick: Int, now: UInt64) {
    guard tick % 5 == 0 else { return }
    if !resolved {
      service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceNameMatching("AppleSmartBattery"))
      resolved = true
    }
    guard service != 0 else { return }
    func property(_ key: String) -> Any? {
      IORegistryEntryCreateCFProperty(service, key as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue()
    }
    // Negative currents come back as unsigned 64-bit numbers.
    func int(_ value: Any?) -> Int? { (value as? NSNumber)?.intValue }
    let data = property("BatteryData") as? [String: Any] ?? [:]
    func either(_ keys: String...) -> Int? {
      for key in keys { if let v = int(property(key)) ?? int(data[key]), v > 0 { return v } }
      return nil
    }
    let installed = (property("BatteryInstalled") as? Bool) ?? false
    let volts = either("Voltage").map { Double($0) / 1000 }
    let amps = (int(property("InstantAmperage")) ?? int(property("Amperage"))).map { Double($0) / 1000 }
    let design = either("DesignCapacity")
    let full = either("NominalChargeCapacity", "AppleRawMaxCapacity")
    let remaining = either("AppleRawCurrentCapacity")
    let cycles = int(property("CycleCount")), designCycles = either("DesignCycleCount9C")
    let connected = (property("ExternalConnected") as? Bool) ?? false
    let adapter = connected ? property("AdapterDetails") as? [String: Any] ?? [:] : [:]
    if let volts, let amps { history.append((volts * amps * 100).rounded() / 100) }
    let values = history.values
    let name = adapter["Name"] as? String ?? adapter["Description"] as? String
    let model = self.model
    publishOnMain {
      model.update(\.hasBattery, installed)
      model.update(\.volts, volts)
      model.update(\.amps, amps)
      model.update(\.designCapacity, design)
      model.update(\.fullCapacity, full)
      model.update(\.remainingCapacity, remaining)
      model.update(\.cycleCount, cycles)
      model.update(\.designCycles, designCycles)
      model.update(\.adapterName, name)
      model.update(\.adapterWatts, int(adapter["Watts"]))
      model.update(\.adapterVolts, int(adapter["AdapterVoltage"]).map { Double($0) / 1000 })
      model.update(\.adapterAmps, int(adapter["Current"]).map { Double($0) / 1000 })
      model.update(\.history, values)
    }
  }
}

// MARK: - Problem reports
// Counts what macOS wrote to the DiagnosticReports folders. Only file names and dates are read.

final class ReportsReader: TelemetryReader {
  private let model: ReportsModel
  private static let folders = [
    URL(fileURLWithPath: "/Library/Logs/DiagnosticReports"),
    FileManager.default.homeDirectoryForCurrentUser.appending(path: "Library/Logs/DiagnosticReports"),
  ]

  init(model: ReportsModel) { self.model = model }

  func reset() {}
  func deactivate() {}

  func sample(tick: Int, now: UInt64) {
    guard tick % 60 == 0 else { return }
    let now = Date()
    var today = 0
    var week: [ProblemReport: Int] = [:]
    var latest: ReportsModel.Entry?
    for folder in Self.folders {
      let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.contentModificationDateKey])) ?? []
      for file in files {
        let name = file.lastPathComponent
        guard let kind = ProblemReport(fileName: name),
              let date = try? file.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate else { continue }
        let age = now.timeIntervalSince(date)
        guard age < 7 * 86400 else { continue }
        week[kind, default: 0] += 1
        if age < 86400 { today += 1 }
        if date > latest?.date ?? .distantPast {
          latest = ReportsModel.Entry(kind: kind, name: ProblemReport.subject(ofFile: name), date: date)
        }
      }
    }
    let result = (today, week, latest)
    let model = self.model
    publishOnMain {
      model.update(\.today, result.0)
      model.update(\.week, result.1)
      model.update(\.latest, result.2)
    }
  }
}
