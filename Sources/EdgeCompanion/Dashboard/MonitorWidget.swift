import EdgeCore
import SwiftUI

/// The whole machine in one widget: dials for what runs hot or full, then as many charts, lists and
/// figures as its size has room for.
struct MonitorWidget: View {
  let slot: WidgetSlot
  private var hub: TelemetryHub { TelemetryHub.shared }

  var body: some View {
    MonitorCard(slot: slot, detail: hub.cpu.chipName) { size in
      if slot.size.rows == 1 { short(size) } else { tall(size) }
    }
    .retaining([.cpu, .gpu, .memory, .sensors, .network, .disk, .battery])
  }

  // MARK: One row high

  @ViewBuilder
  private func short(_ size: CGSize) -> some View {
    switch slot.size.columns {
    case 1:
      VStack(spacing: 10) {
        dialGrid([.cpu, .cpuTemperature, .gpu, .memory], columns: 2, height: size.height - 50)
        MonitorFooter(lines: 2).frame(height: 40)
      }
    case 2:
      VStack(spacing: 12) {
        dialGrid([.cpu, .gpu, .memory, .cpuTemperature, .power], columns: 5, height: 112)
        HStack(spacing: 16) {
          MonitorChart(slot: slot, part: .load)
          MonitorVitals(slot: slot, rows: 3).frame(width: 196)
        }
      }
    default:
      let panels = Array([MonitorChart.Part.load, .network, .temperature, .disk, .power].prefix(slot.size.columns - 2))
      HStack(spacing: 14) {
        dialGrid([.cpu, .cpuTemperature, .gpu, .gpuTemperature, .memory, .power], columns: 3, height: size.height)
          .frame(width: min(size.width * 0.36, 430))
        ForEach(panels, id: \.self) { part in Panel { MonitorChart(slot: slot, part: part) } }
        Panel { MonitorVitals(slot: slot, rows: 5) }
      }
    }
  }

  // MARK: Two rows high

  @ViewBuilder
  private func tall(_ size: CGSize) -> some View {
    switch slot.size.columns {
    case 1:
      VStack(spacing: 14) {
        dialGrid([.cpu, .cpuTemperature, .gpu, .memory], columns: 2, height: 256)
        MonitorChart(slot: slot, part: .load)
        MonitorVitals(slot: slot, rows: 5).frame(height: 190)
      }
    case 2:
      VStack(spacing: 12) {
        dialGrid([.cpu, .cpuTemperature, .gpu, .memory], columns: 4, height: 142)
        panels([.load, .temperature, .network, .vitals], columns: 2)
      }
    case 3:
      VStack(spacing: 12) {
        dialGrid([.cpu, .cpuTemperature, .gpu, .gpuTemperature, .memory, .power], columns: 6, height: 146)
        panels([.load, .temperature, .cores, .network, .disk, .vitals], columns: 3)
      }
    default:
      VStack(spacing: 14) {
        dialGrid([.cpu, .cpuTemperature, .gpu, .gpuTemperature, .memory, .power, .storage], columns: 7, height: 168)
        panels([.load, .temperature, .power, .cores, .network, .disk, .apps, .vitals], columns: 4)
      }
    }
  }

  private enum Piece: Hashable { case load, temperature, network, disk, power, cores, apps, vitals }

  private func panels(_ pieces: [Piece], columns: Int) -> some View {
    VStack(spacing: 12) {
      ForEach(Array(stride(from: 0, to: pieces.count, by: columns)), id: \.self) { start in
        HStack(spacing: 12) {
          ForEach(pieces[start ..< min(start + columns, pieces.count)], id: \.self) { piece in
            Panel(title: piece == .apps ? tr("CPU를 많이 쓰는 앱", "Top apps by CPU") : nil) { view(piece) }
          }
        }
      }
    }
  }

  @ViewBuilder
  private func view(_ piece: Piece) -> some View {
    switch piece {
    case .load: MonitorChart(slot: slot, part: .load)
    case .temperature: MonitorChart(slot: slot, part: .temperature)
    case .network: MonitorChart(slot: slot, part: .network)
    case .disk: MonitorChart(slot: slot, part: .disk)
    case .power: MonitorChart(slot: slot, part: .power)
    case .cores: MonitorCores(cpu: hub.cpu)
    case .apps: MonitorApps(processes: hub.processes)
    case .vitals: MonitorVitals(slot: slot, rows: 5)
    }
  }

  private func dialGrid(_ dials: [MonitorDial.Kind], columns: Int, height: CGFloat) -> some View {
    let rows = (dials.count + columns - 1) / columns
    return VStack(spacing: 8) {
      ForEach(0 ..< rows, id: \.self) { row in
        HStack(spacing: 8) {
          ForEach(dials[(row * columns) ..< min((row + 1) * columns, dials.count)], id: \.self) { MonitorDial(slot: slot, kind: $0) }
        }
      }
    }
    .frame(height: height)
  }
}

/// One dial of the master widget. Each is its own view, so a reading redraws only its dial.
struct MonitorDial: View {
  enum Kind: Hashable { case cpu, gpu, memory, cpuTemperature, gpuTemperature, power, storage }
  let slot: WidgetSlot
  let kind: Kind

  static let temperatureScale = 20.0 ... 110.0

  var body: some View {
    let hub = TelemetryHub.shared
    let center = AlarmCenter.shared
    switch kind {
    case .cpu:
      Dial(value: hub.cpu.usage, text: "\(Int((hub.cpu.usage * 100).rounded()))", unit: "%", label: "CPU",
           detail: tr("부하", "load") + String(format: " %.1f", hub.cpu.loadAverage.one), tint: Theme.cpu,
           marks: LimitMarks(slot, .cpuUsage, scale: 0 ... 100), level: center.level(slot.id, .cpuUsage))
    case .gpu:
      Dial(value: hub.gpu.utilization, text: hub.gpu.utilization.map { "\(Int(($0 * 100).rounded()))" } ?? "—", unit: hub.gpu.utilization == nil ? "" : "%", label: "GPU",
           detail: hub.gpu.memoryInUse.map { Format.bytes(Double($0)) }, tint: Theme.gpu,
           marks: LimitMarks(slot, .gpuUsage, scale: 0 ... 100), level: center.level(slot.id, .gpuUsage))
    case .memory:
      // The scale is what is in use; the limits are on the pressure, so they aren't marked here.
      Dial(value: hub.memory.usage, text: "\(Int((hub.memory.usage * 100).rounded()))", unit: "%", label: tr("메모리", "Memory"),
           detail: Format.bytes(Double(hub.memory.used)), tint: Theme.memory, level: center.level(slot.id, .memoryPressure))
    case .cpuTemperature:
      temperature(hub.sensors.cpuTemperature, hottest: hub.sensors.cpuTemperatureMax, tr("CPU 온도", "CPU temp"), .cpuTemperature, Theme.cpu)
    case .gpuTemperature:
      temperature(hub.sensors.gpuTemperature, hottest: nil, tr("GPU 온도", "GPU temp"), .gpuTemperature, Theme.gpu)
    case .power:
      let watts = hub.sensors.systemPowerWatts
      let top = Self.powerTop(hub.sensors, hub.battery)
      Dial(value: watts.map { $0 / top }, text: watts.map { String(format: "%.0f", $0) } ?? "—", unit: watts == nil ? "" : "W", label: tr("전력", "Power"),
           detail: hub.battery.adapterWatts.map { tr("어댑터 \($0) W", "\($0) W adapter") }, tint: Theme.heat,
           marks: LimitMarks(slot, .systemPower, scale: 0 ... top), level: center.level(slot.id, .systemPower))
    case .storage:
      let free = hub.disk.freeBytes.map { Double($0) }, total = hub.disk.totalBytes.map { Double($0) } ?? 0
      let used = free.flatMap { total > 0 ? 1 - min($0 / total, 1) : nil }
      Dial(value: used, text: used.map { "\(Int(($0 * 100).rounded()))" } ?? "—", unit: used == nil ? "" : "%", label: tr("디스크", "Disk"),
           detail: free.map { Format.bytes($0) + tr(" 남음", " free") }, tint: Theme.disk,
           marks: Self.usedMarks(slot), level: center.level(slot.id, .diskFree))
    }
  }

  private func temperature(_ value: Double?, hottest: Double?, _ label: String, _ metric: AlarmMetric, _ tint: Color) -> some View {
    let scale = Self.temperatureScale
    return Dial(value: value.map { ($0 - scale.lowerBound) / (scale.upperBound - scale.lowerBound) }, text: value.map { String(format: "%.0f", $0) } ?? "—",
                unit: value == nil ? "" : "°", label: label, detail: hottest.map { tr("최고", "max") + String(format: " %.0f°", $0) }, tint: tint,
                marks: LimitMarks(slot, metric, scale: scale), level: AlarmCenter.shared.level(slot.id, metric))
  }

  /// What the adapter can give, or a round number above the highest reading where that is more.
  static func powerTop(_ sensors: SensorsModel, _ battery: BatteryModel) -> Double {
    let highest = sensors.powerHistory.max() ?? 0
    if let rating = battery.adapterWatts.map({ Double($0) }), rating >= max(highest, 10) { return rating }
    return ChartScale.roundTop(max(highest, 40))
  }

  /// The free-space limits seen from the other end, on a gauge of what is used.
  static func usedMarks(_ slot: WidgetSlot) -> LimitMarks? {
    guard var marks = LimitMarks(slot, .diskFree, scale: 0 ... 100) else { return nil }
    marks.warning = 1 - marks.warning
    marks.critical = 1 - marks.critical
    marks.isBelow = false
    return marks
  }
}

/// One chart of the master widget.
struct MonitorChart: View {
  enum Part: Hashable { case load, temperature, network, disk, power }
  let slot: WidgetSlot
  let part: Part

  var body: some View {
    let hub = TelemetryHub.shared
    switch part {
    case .load:
      // The CPU is sampled twice as often; every other sample puts it on the same time axis.
      let cpu = GraphScale.everyOther(hub.cpu.history)
      TrendChart(series: [
        TrendSeries("CPU", Format.percent(hub.cpu.usage), Theme.cpu, cpu),
        TrendSeries("GPU", hub.gpu.utilization.map(Format.percent) ?? "—", Theme.gpu, Array(hub.gpu.history.suffix(60))),
        TrendSeries(tr("메모리", "Mem"), Format.percent(hub.memory.usage), Theme.memory, Array(hub.memory.history.suffix(60))),
      ], scale: 0 ... 1, axis: Format.percent, marks: LimitMarks(slot, .cpuUsage, scale: 0 ... 100), capacity: 60, interval: 2)
    case .temperature:
      TrendChart(series: [
        TrendSeries("CPU", hub.sensors.cpuTemperature.map { String(format: "%.0f°", $0) } ?? "—", Theme.cpu, hub.sensors.cpuTemperatureHistory),
        TrendSeries("GPU", hub.sensors.gpuTemperature.map { String(format: "%.0f°", $0) } ?? "—", Theme.gpu, hub.sensors.gpuTemperatureHistory),
      ], scale: MonitorDial.temperatureScale, axis: { String(format: "%.0f°", $0) },
      marks: LimitMarks(slot, .cpuTemperature, scale: MonitorDial.temperatureScale), capacity: 60, interval: 5)
    case .network:
      let down = GraphScale.smoothed(hub.network.historyIn), up = GraphScale.smoothed(hub.network.historyOut)
      let top = ChartScale.roundTop(GraphScale.robustTop(down + up, floor: 50_000))
      TrendChart(series: [
        TrendSeries("↓", Format.bytes(hub.network.bytesInPerSecond, perSecond: true), Theme.netIn, down),
        TrendSeries("↑", Format.bytes(hub.network.bytesOutPerSecond, perSecond: true), Theme.netOut, up),
      ], scale: 0 ... top, axis: { Format.bytes($0, perSecond: true) }, interval: 1)
    case .disk:
      let read = Array(GraphScale.smoothed(hub.disk.historyRead).suffix(60)), write = Array(GraphScale.smoothed(hub.disk.historyWrite).suffix(60))
      let top = ChartScale.roundTop(GraphScale.robustTop(read + write, floor: 1_000_000))
      TrendChart(series: [
        TrendSeries(tr("읽기", "Read"), Format.bytes(hub.disk.readBytesPerSecond, perSecond: true), Theme.disk, read),
        TrendSeries(tr("쓰기", "Write"), Format.bytes(hub.disk.writeBytesPerSecond, perSecond: true), Theme.memory, write),
      ], scale: 0 ... top, axis: { Format.bytes($0, perSecond: true) }, capacity: 60, interval: 2)
    case .power:
      let top = MonitorDial.powerTop(hub.sensors, hub.battery)
      TrendChart(series: [
        TrendSeries(tr("시스템 전력", "System power"), hub.sensors.systemPowerWatts.map(Format.watts) ?? "—", Theme.heat, hub.sensors.powerHistory),
      ], scale: 0 ... top, axis: Format.axisWatts, marks: LimitMarks(slot, .systemPower, scale: 0 ... top), capacity: 60, interval: 5)
    }
  }
}

/// Storage, swap, pressure, battery and heat as short rows.
private struct MonitorVitals: View {
  let slot: WidgetSlot
  let rows: Int

  var body: some View {
    let hub = TelemetryHub.shared
    let center = AlarmCenter.shared
    let shortage = hub.memory.shortage
    VStack(spacing: 0) {
      Meter(label: tr("메모리 압박", "Memory pressure"), text: shortage.map(Format.percent) ?? "—", value: shortage, tint: Theme.memory,
            marks: LimitMarks(slot, .memoryPressure, scale: 0 ... 100), level: center.level(slot.id, .memoryPressure))
      Spacer(minLength: 4)
      let free = hub.disk.freeBytes.map { Double($0) }, total = hub.disk.totalBytes.map { Double($0) } ?? 0
      Meter(label: tr("디스크", "Disk"), text: free.map { Format.bytes($0) + tr(" 남음", " free") } ?? "—",
            value: free.flatMap { total > 0 ? 1 - min($0 / total, 1) : nil }, tint: Theme.disk,
            marks: MonitorDial.usedMarks(slot), level: center.level(slot.id, .diskFree))
      Spacer(minLength: 4)
      let swap = Double(hub.memory.swapUsed) / 1e9
      let swapTop = Self.swapTop(slot, hub.memory)
      Meter(label: tr("스왑", "Swap"), text: Format.bytes(Double(hub.memory.swapUsed)), value: swap / swapTop, tint: Theme.memory,
            marks: LimitMarks(slot, .swapUsed, scale: 0 ... swapTop), level: center.level(slot.id, .swapUsed))
      if rows > 3 {
        Spacer(minLength: 4)
        if hub.battery.hasBattery, let percent = hub.battery.percent {
          Meter(label: tr("배터리", "Battery"), text: "\(percent)%", detail: hub.battery.isCharging ? tr("충전 중", "Charging") : hub.battery.isPluggedIn ? tr("전원 연결됨", "Plugged in") : nil,
                value: Double(percent) / 100, tint: Theme.battery,
                marks: LimitMarks(slot, .batteryLevel, scale: 0 ... 100), level: center.level(slot.id, .batteryLevel))
          Spacer(minLength: 4)
        }
        ThermalStateRow(level: center.level(slot.id, .thermalState))
      }
      Spacer(minLength: 0)
    }
  }

  /// The memory's size, or past it once swap has outgrown it.
  static func swapTop(_ slot: WidgetSlot, _ memory: MemoryModel) -> Double {
    ChartScale.roundTop(max(Double(memory.total) / 1e9, Double(memory.swapUsed) / 1e9, 1))
  }
}

/// macOS's own verdict on the heat.
struct ThermalStateRow: View {
  let level: AlarmLevel

  var body: some View {
    // The system monitor needn't run for this: the state is read when the sensors update.
    let _ = TelemetryHub.shared.sensors.cpuTemperatureHistory
    let state = ProcessInfo.processInfo.thermalState.rawValue
    HStack(spacing: 6) {
      if level != .normal { Image(systemName: level.symbol).font(.system(size: 11, weight: .bold)).foregroundStyle(level.color) }
      Text(tr("열 상태", "Thermal state")).font(Theme.text(13, weight: .medium)).foregroundStyle(Theme.textSecondary)
      Spacer(minLength: 4)
      HStack(spacing: 3) {
        ForEach(0 ..< 4, id: \.self) { i in
          Capsule().fill(i <= state ? [Theme.battery, Theme.warning, Theme.heat, Theme.critical][state] : Theme.track).frame(width: 14, height: 6)
        }
      }
      Text(AlarmMetric.thermalStateName(state)).font(Theme.text(13, weight: .semibold)).foregroundStyle(Theme.textPrimary)
    }
    .lineLimit(1)
  }
}

private struct MonitorCores: View {
  let cpu: CPUModel

  var body: some View {
    VStack(alignment: .leading, spacing: 10) {
      ForEach(cpu.clusters) { cluster in
        VStack(alignment: .leading, spacing: 4) {
          HStack(spacing: 6) {
            Text(cluster.kind.title ?? cluster.name).font(Theme.text(13, weight: .medium)).foregroundStyle(Theme.textSecondary)
            Text("\(cluster.cores.count)").font(Theme.number(12, weight: .medium)).foregroundStyle(Theme.textTertiary)
            Spacer()
            Text(Format.percent(cluster.usage)).font(Theme.number(13, weight: .semibold)).foregroundStyle(Theme.textPrimary)
          }
          CoreBars(values: cluster.cores.compactMap { cpu.perCore.indices.contains($0) ? cpu.perCore[$0] : nil },
                   tint: cluster.kind == .efficiency ? Theme.cpuEfficiency : Theme.cpu)
            .frame(maxHeight: .infinity)
        }
      }
    }
  }
}

private struct MonitorApps: View {
  let processes: ProcessModel

  var body: some View {
    GeometryReader { geo in
      AppBars(apps: processes.byCPU, limit: AppBars.rows(in: geo.size.height), tint: Theme.cpu, amount: \.cpu) { Format.percent($0.cpu) }
    }
    .retaining([.processes])
  }
}

/// Network, disk and power in two lines, for the smallest size.
private struct MonitorFooter: View {
  let lines: Int

  var body: some View {
    let hub = TelemetryHub.shared
    VStack(spacing: 5) {
      HStack {
        pair("arrow.down", Format.bytes(hub.network.bytesInPerSecond, perSecond: true))
        Spacer(minLength: 4)
        pair("arrow.up", Format.bytes(hub.network.bytesOutPerSecond, perSecond: true))
      }
      HStack {
        pair("internaldrive", hub.disk.freeBytes.map { Format.bytes(Double($0)) + tr(" 남음", " free") } ?? "—")
        Spacer(minLength: 4)
        pair("bolt.fill", hub.sensors.systemPowerWatts.map(Format.watts) ?? "—")
      }
    }
  }

  private func pair(_ symbol: String, _ text: String) -> some View {
    HStack(spacing: 5) {
      Image(systemName: symbol).font(.system(size: 11, weight: .bold)).foregroundStyle(Theme.textTertiary)
      Text(text).font(Theme.number(13, weight: .semibold)).foregroundStyle(Theme.textPrimary).lineLimit(1)
    }
  }
}

extension CPUCluster.Kind {
  /// Nil for kinds this version doesn't know; their own name is shown then.
  var title: String? {
    switch self {
    case .efficiency: return tr("효율 코어", "Efficiency")
    case .performance: return tr("성능 코어", "Performance")
    case .superCore: return tr("슈퍼 코어", "Super")
    case .unknown: return nil
    }
  }
}

extension GraphScale {
  /// The averages of neighbouring samples, counted from the newest.
  static func everyOther(_ values: [Double]) -> [Double] {
    stride(from: values.count, to: 1, by: -2).map { (values[$0 - 1] + values[$0 - 2]) / 2 }.reversed()
  }
}
