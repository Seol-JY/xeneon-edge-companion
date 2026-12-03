import EdgeCore
import SwiftUI

// The monitors of the hardware itself: temperatures, clocks, energy and the battery.

// MARK: - Temperatures

struct TemperaturesWidget: View {
  let slot: WidgetSlot
  private let sensors = TelemetryHub.shared.sensors

  var body: some View {
    MonitorCard(slot: slot) { size in
      let zones = sensors.zones
      if slot.size.rows == 1 {
        HStack(spacing: 18) {
          if slot.size.columns > 1 {
            hottest.frame(width: min(size.height * 0.9, 190))
          }
          ZoneList(slot: slot, zones: zones, columns: slot.size.columns >= 4 ? 2 : 1, height: size.height)
          if slot.size.columns >= 3 { Panel { chart } }
        }
      } else {
        VStack(spacing: 14) {
          if slot.size.columns == 1 {
            hottest.frame(height: 170)
            ZoneList(slot: slot, zones: zones, columns: 1, height: 290).frame(height: 290)
            chart
          } else {
            HStack(spacing: 18) {
              hottest.frame(width: 220)
              ZoneList(slot: slot, zones: zones, columns: slot.size.columns >= 3 ? 2 : 1, height: 300)
            }
            .frame(height: 300)
            Panel { chart }
          }
        }
      }
    }
    .retaining([.sensors])
  }

  private var hottest: some View {
    let zone = sensors.zones.max { $0.hottest < $1.hottest }
    let scale = MonitorDial.temperatureScale
    return Dial(value: zone.map { ($0.hottest - scale.lowerBound) / (scale.upperBound - scale.lowerBound) },
                text: zone.map { String(format: "%.0f", $0.hottest) } ?? "—", unit: zone == nil ? "" : "°", label: tr("가장 뜨거운 곳", "Hottest sensor"),
                detail: zone?.kind.shortTitle, tint: Theme.heat)
  }

  private var chart: some View {
    let shown: [(ThermalZone.Kind, Color)] = [(.performanceCores, Theme.cpu), (.gpu, Theme.gpu), (.ssd, Theme.disk)]
    return TrendChart(series: shown.compactMap { kind, color in
      sensors.zones.first { $0.kind == kind }.map { TrendSeries(kind.shortTitle, String(format: "%.0f°", $0.average), color, $0.history) }
    }, scale: MonitorDial.temperatureScale, axis: { String(format: "%.0f°", $0) }, interval: 5)
  }
}

/// Every zone with its average on a common scale and its hottest sensor.
private struct ZoneList: View {
  let slot: WidgetSlot
  let zones: [ThermalZone]
  let columns: Int
  let height: CGFloat

  var body: some View {
    let shown = fitting(columns * max(Int(height / 33), 1))
    let perColumn = max((shown.count + columns - 1) / max(columns, 1), 1)
    HStack(alignment: .top, spacing: 20) {
      ForEach(0 ..< columns, id: \.self) { column in
        VStack(spacing: 0) {
          ForEach(Array(shown.dropFirst(column * perColumn).prefix(perColumn))) { zone in
            row(zone).frame(height: min(height / CGFloat(perColumn), 56), alignment: .top)
          }
        }
      }
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
  }

  /// Where not all have room, the zones with limits stay.
  private func fitting(_ count: Int) -> [ThermalZone] {
    let kept = Set((zones.filter { $0.kind.metric != nil } + zones.filter { $0.kind.metric == nil }).prefix(count).map(\.id))
    return zones.filter { kept.contains($0.id) }
  }

  private func row(_ zone: ThermalZone) -> some View {
    let scale = MonitorDial.temperatureScale
    let metric = zone.kind.metric
    return Meter(label: zone.kind.title, text: String(format: "%.0f°", zone.average),
                 detail: zone.hottest - zone.average >= 1 ? tr("최고", "max") + String(format: " %.0f°", zone.hottest) : nil,
                 value: (zone.average - scale.lowerBound) / (scale.upperBound - scale.lowerBound), tint: Theme.heat,
                 marks: metric.flatMap { LimitMarks(slot, $0, scale: scale) }, level: metric.map { AlarmCenter.shared.level(slot.id, $0) } ?? .normal, height: 6)
  }
}

extension ThermalZone.Kind {
  var title: String {
    switch self {
    case .performanceCores: return tr("성능 코어", "Performance cores")
    case .efficiencyCores: return tr("효율 코어", "Efficiency cores")
    case .gpu: return "GPU"
    case .memory: return tr("메모리", "Memory")
    case .ssd: return "SSD"
    case .wifi: return "Wi-Fi"
    case .charger: return tr("충전 회로", "Charger")
    case .airflow: return tr("공기 흐름", "Airflow")
    case .battery: return tr("배터리", "Battery")
    case .enclosure: return tr("케이스", "Case")
    }
  }

  var shortTitle: String {
    switch self {
    case .performanceCores: return tr("성능 코어", "P-cores")
    case .efficiencyCores: return tr("효율 코어", "E-cores")
    default: return title
    }
  }

  /// The limit that covers the zone's reading. The CPU's is on the average of all its cores.
  fileprivate var metric: AlarmMetric? {
    switch self {
    case .performanceCores, .efficiencyCores: return .cpuTemperature
    case .gpu: return .gpuTemperature
    case .ssd: return .ssdTemperature
    case .battery: return .batteryTemperature
    case .enclosure: return .caseTemperature
    case .memory, .wifi, .charger, .airflow: return nil
    }
  }
}

// MARK: - Clocks

struct ChipClocksWidget: View {
  let slot: WidgetSlot
  private let chip = TelemetryHub.shared.chip
  private let cpu = TelemetryHub.shared.cpu
  private let gpu = TelemetryHub.shared.gpu

  var body: some View {
    MonitorCard(slot: slot, detail: cpu.chipName) { size in
      let clocks = chip.cpuClocks + [chip.gpuClock].compactMap { $0 }
      if clocks.isEmpty {
        MonitorMessage(text: tr("클럭을 읽는 중…", "Reading the clocks…"))
      } else if slot.size == .small {
        VStack(spacing: 14) {
          HStack(spacing: 8) { ForEach(clocks.prefix(2)) { dial($0) } }.frame(height: 136)
          ForEach(clocks.dropFirst(2)) { meter($0) }
          figures
          Spacer(minLength: 0)
        }
      } else if slot.size.rows == 1 {
        HStack(spacing: 14) {
          HStack(spacing: 8) { ForEach(clocks) { dial($0) } }
            .frame(width: slot.size.columns == 2 ? size.width : min(size.width * 0.5, 620))
          if slot.size.columns > 2 { Panel(title: chartTitle) { chart(clocks) } }
        }
      } else if slot.size.columns == 1 {
        VStack(spacing: 14) {
          HStack(spacing: 8) { ForEach(clocks.prefix(2)) { dial($0) } }.frame(height: 130)
          ForEach(clocks.dropFirst(2)) { meter($0) }
          chart(clocks)
          figures
        }
      } else {
        VStack(spacing: 14) {
          HStack(spacing: 12) { ForEach(clocks) { dial($0) } }.frame(height: min(size.width / CGFloat(max(clocks.count, 1)), 220))
          Panel(title: chartTitle) { chart(clocks) }
          figures
        }
      }
    }
    .retaining([.chip, .cpu, .gpu])
  }

  private func dial(_ clock: ClockReading) -> some View {
    Dial(value: Self.fraction(clock), text: clock.megahertz.map(Format.gigahertz) ?? "—", unit: clock.megahertz == nil ? "" : "GHz",
         label: Self.title(clock), detail: Format.percent(clock.busy) + tr(" 동작", " active"), tint: Self.color(clock))
  }

  private func meter(_ clock: ClockReading) -> some View {
    Meter(label: Self.title(clock), text: clock.megahertz.map { Format.gigahertz($0) + " GHz" } ?? "—", detail: Format.percent(clock.busy) + tr(" 동작", " active"),
          value: Self.fraction(clock), tint: Self.color(clock))
  }

  private func chart(_ clocks: [ClockReading]) -> some View {
    TrendChart(series: clocks.filter { $0.top != nil }.map { c in
      TrendSeries(Self.title(c), Self.fraction(c).map(Format.percent) ?? "—", Self.color(c), GraphScale.smoothed(c.history))
    }, scale: 0 ... 1, axis: Format.percent)
  }

  private var chartTitle: String { tr("최고 클럭 대비", "Share of the top clock") }

  private var figures: some View {
    HStack(spacing: 12) {
      Figure(label: tr("CPU 사용률", "CPU load"), value: Format.percent(cpu.usage), level: AlarmCenter.shared.level(slot.id, .cpuUsage), size: 18)
      Figure(label: tr("GPU 사용률", "GPU load"), value: gpu.utilization.map(Format.percent) ?? "—", level: AlarmCenter.shared.level(slot.id, .gpuUsage), size: 18)
      if slot.size.columns > 1 {
        Figure(label: tr("GPU 전력", "GPU power"), value: chip.gpuWatts.map(Format.watts) ?? "—", size: 18)
        Figure(label: tr("열 상태", "Thermal state"), value: AlarmMetric.thermalStateName(ProcessInfo.processInfo.thermalState.rawValue),
               level: AlarmCenter.shared.level(slot.id, .thermalState), size: 18)
      }
    }
  }

  private static func fraction(_ clock: ClockReading) -> Double? {
    clock.megahertz.flatMap { mhz in clock.top.map { mhz / $0 } }
  }

  private static func title(_ clock: ClockReading) -> String {
    clock.id == "gpu" ? "GPU" : CPUCluster.Kind.allNamed[clock.id]?.title ?? clock.id.capitalized
  }

  private static func color(_ clock: ClockReading) -> Color {
    clock.id == "gpu" ? Theme.gpu : clock.id == "efficiency" ? Theme.cpuEfficiency : Theme.cpu
  }
}

private extension CPUCluster.Kind {
  static let allNamed: [String: CPUCluster.Kind] = ["efficiency": .efficiency, "performance": .performance, "superCore": .superCore]
}

/// Takes the place of a monitor's content while there is nothing to show.
struct MonitorMessage: View {
  let text: String
  var body: some View {
    Text(text).font(Theme.text(14, weight: .medium)).foregroundStyle(Theme.textTertiary).multilineTextAlignment(.center)
      .frame(maxWidth: .infinity, maxHeight: .infinity)
  }
}

// MARK: - Energy

struct EnergyWidget: View {
  let slot: WidgetSlot
  private var hub: TelemetryHub { TelemetryHub.shared }

  var body: some View {
    MonitorCard(slot: slot) { size in
      if slot.size == .small {
        VStack(spacing: 10) {
          dial.frame(height: size.height - 84)
          rows(limit: 2).frame(height: 74)
        }
      } else if slot.size.rows == 1 {
        HStack(spacing: 18) {
          dial.frame(width: min(size.height * 0.85, 220))
          if slot.size.columns == 2 {
            VStack(spacing: 12) {
              rows(limit: 4)
              chart
            }
          } else {
            rows(limit: 6).frame(maxHeight: .infinity, alignment: .top)
            Panel { chart }
          }
          if slot.size.columns > 3 { Panel(title: appsTitle) { apps } }
        }
      } else if slot.size.columns == 1 {
        VStack(spacing: 14) {
          dial.frame(height: 190)
          rows(limit: 6)
          chart
        }
      } else {
        VStack(spacing: 14) {
          HStack(spacing: 18) {
            dial.frame(width: 210)
            rows(limit: 6)
          }
          .frame(height: 210)
          HStack(spacing: 12) {
            Panel { chart }
            Panel(title: appsTitle) { apps }
          }
        }
      }
    }
    .retaining([.sensors, .chip, .batteryPower, .battery])
  }

  private var appsTitle: String { tr("에너지를 많이 쓰는 앱", "Top apps by energy") }

  private var dial: some View { MonitorDial(slot: slot, kind: .power) }

  private var chart: some View { MonitorChart(slot: slot, part: .power) }

  private var apps: some View { EnergyApps(processes: hub.processes) }

  private struct Row: Identifiable {
    var id: String { label }
    let label: String
    let watts: Double
    let tint: Color
    var detail: String?
  }

  /// Where power comes from and where it goes, as far as the Mac reports it, on the dial's scale.
  private func rows(limit: Int) -> some View {
    let top = MonitorDial.powerTop(hub.sensors, hub.battery)
    var rows: [Row] = []
    if let watts = hub.sensors.adapterPowerWatts, hub.battery.isPluggedIn {
      rows.append(Row(label: tr("어댑터에서", "From the adapter"), watts: watts, tint: Theme.battery, detail: hub.battery.adapterWatts.map { tr("최대", "of") + " \($0) W" }))
    }
    if let watts = hub.batteryPower.watts, hub.batteryPower.hasBattery {
      rows.append(Row(label: watts > 0.05 ? tr("배터리로", "Into the battery") : tr("배터리에서", "From the battery"), watts: abs(watts), tint: Theme.battery))
    }
    if let watts = hub.chip.cpuWatts { rows.append(Row(label: "CPU", watts: watts, tint: Theme.cpu)) }
    if let watts = hub.chip.gpuWatts { rows.append(Row(label: "GPU", watts: watts, tint: Theme.gpu)) }
    if let watts = hub.chip.neuralWatts { rows.append(Row(label: "Neural Engine", watts: watts, tint: Theme.netIn)) }
    if let watts = hub.chip.memoryWatts { rows.append(Row(label: tr("메모리", "Memory"), watts: watts, tint: Theme.memory)) }
    return VStack(spacing: 12) {
      ForEach(rows.prefix(limit)) { row in
        Meter(label: row.label, text: Format.watts(row.watts), detail: slot.size.columns > 1 ? row.detail : nil, value: row.watts / top, tint: row.tint)
      }
    }
  }
}

private struct EnergyApps: View {
  let processes: ProcessModel

  var body: some View {
    GeometryReader { geo in
      AppBars(apps: processes.byEnergy, limit: AppBars.rows(in: geo.size.height), tint: Theme.heat, amount: \.watts) { String(format: "%.2f W", $0.watts) }
    }
    .retaining([.processes])
  }
}

// MARK: - Battery

struct BatteryDetailWidget: View {
  let slot: WidgetSlot
  private let battery = TelemetryHub.shared.battery
  private let power = TelemetryHub.shared.batteryPower
  private let sensors = TelemetryHub.shared.sensors

  var body: some View {
    MonitorCard(slot: slot, detail: state) { size in
      if !power.hasBattery {
        MonitorMessage(text: tr("이 Mac에는 배터리가 없어요", "This Mac has no battery"))
      } else if slot.size == .small {
        VStack(spacing: 10) {
          dial.frame(height: size.height - 98)
          health
          figureRow(0, size: 16)
        }
      } else if slot.size.rows == 1 {
        HStack(spacing: 18) {
          dial.frame(width: min(size.height * 0.85, 200))
          details.frame(maxWidth: 560)
          if slot.size.columns > 2 { Panel { chart } }
        }
      } else if slot.size.columns == 1 {
        VStack(spacing: 14) {
          dial.frame(height: 190)
          details.frame(height: 220)
          chart
        }
      } else {
        VStack(spacing: 14) {
          HStack(spacing: 18) {
            dial.frame(width: 220)
            details
          }
          .frame(height: 220)
          Panel { chart }
        }
      }
    }
    .retaining([.battery, .batteryPower, .sensors])
  }

  private var level: (_ metric: AlarmMetric) -> AlarmLevel { { AlarmCenter.shared.level(slot.id, $0) } }

  private var state: String {
    if battery.isCharging { return battery.timeRemaining.map { tr("충전 중", "Charging") + " · " + Format.duration(Double($0) * 60) } ?? tr("충전 중", "Charging") }
    if battery.isPluggedIn { return tr("전원 연결됨", "Plugged in") }
    return battery.timeRemaining.map { Format.duration(Double($0) * 60) + tr(" 남음", " left") } ?? tr("배터리 사용 중", "On battery")
  }

  private var dial: some View {
    Dial(value: battery.percent.map { Double($0) / 100 }, text: battery.percent.map(String.init) ?? "—", unit: battery.percent == nil ? "" : "%",
         label: tr("충전량", "Charge"), detail: power.watts.map { abs($0) < 0.05 ? tr("대기", "idle") : Format.watts($0) }, tint: Theme.battery,
         marks: LimitMarks(slot, .batteryLevel, scale: 0 ... 100), level: level(.batteryLevel))
  }

  private var health: some View {
    Meter(label: tr("성능 상태", "Health"), text: power.healthPercent.map { String(format: "%.0f%%", $0) } ?? "—",
          detail: power.fullCapacity.flatMap { full in power.designCapacity.map { "\(full) / \($0) mAh" } },
          value: power.healthPercent.map { $0 / 100 }, tint: Theme.battery,
          marks: LimitMarks(slot, .batteryHealth, scale: 0 ... 100), level: level(.batteryHealth))
  }

  private var details: some View {
    VStack(alignment: .leading, spacing: 0) {
      health
      Spacer(minLength: 8)
      if let cycles = power.cycleCount {
        Meter(label: tr("충전 사이클", "Charge cycles"), text: "\(cycles)", detail: power.designCycles.map { tr("설계", "of") + " \($0)" },
              value: power.designCycles.map { Double(cycles) / Double($0) }, tint: Theme.disk)
        Spacer(minLength: 8)
      }
      figureRow(0, size: 18)
      Spacer(minLength: 8)
      figureRow(1, size: 18)
    }
    .padding(.bottom, 4)
  }

  private func figureRow(_ row: Int, size: CGFloat) -> some View {
    let temperature = sensors.zones.first { $0.kind == .battery }?.hottest
    return HStack(spacing: 10) {
      if row == 0 {
        Figure(label: tr("전압", "Voltage"), value: power.volts.map { String(format: "%.2f", $0) } ?? "—", unit: "V", size: size)
        Figure(label: tr("전류", "Current"), value: power.amps.map { String(format: "%.2f", $0) } ?? "—", unit: "A", size: size)
        Figure(label: tr("온도", "Temp"), value: temperature.map { String(format: "%.0f°", $0) } ?? "—", level: level(.batteryTemperature), size: size)
      } else {
        Figure(label: tr("남은 용량", "Charge left"), value: power.remainingCapacity.map(String.init) ?? "—", unit: "mAh", size: size)
        Figure(label: tr("어댑터", "Adapter"), value: power.adapterWatts.map(String.init) ?? "—", unit: power.adapterWatts == nil ? "" : "W", size: size)
        Figure(label: tr("어댑터 전압", "Adapter volts"), value: power.adapterVolts.map { String(format: "%.0f", $0) } ?? "—", unit: power.adapterVolts == nil ? "" : "V", size: size)
      }
    }
  }

  private var chart: some View {
    let top = ChartScale.roundTop(max(power.history.map(abs).max() ?? 0, 5))
    return TrendChart(series: [TrendSeries(tr("배터리 전력 (+ 충전)", "Battery power (+ charging)"), power.watts.map(Format.watts) ?? "—", Theme.battery, power.history)],
                      scale: -top ... top, axis: Format.axisWatts, capacity: 60, interval: 5)
  }
}
