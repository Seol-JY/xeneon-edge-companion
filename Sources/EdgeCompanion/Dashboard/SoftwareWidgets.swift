import EdgeCore
import SwiftUI

// The monitors of what the Mac is busy with: memory pressure, storage, network, apps, and a list of checks.

// MARK: - Memory pressure

struct MemoryPressureWidget: View {
  let slot: WidgetSlot
  private var hub: TelemetryHub { TelemetryHub.shared }
  private var memory: MemoryModel { hub.memory }

  var body: some View {
    MonitorCard(slot: slot) { size in
      if slot.size == .small {
        VStack(spacing: 10) {
          dial.frame(height: size.height - 92)
          swap
          figures(0 ..< 2, size: 15)
        }
      } else if slot.size.rows == 1 {
        HStack(spacing: 18) {
          dial.frame(width: min(size.height * 0.8, 200))
          details
          if slot.size.columns > 2 { Panel { pressureChart } }
          if slot.size.columns > 3 { Panel(title: appsTitle) { apps } }
        }
      } else if slot.size.columns == 1 {
        VStack(spacing: 14) {
          dial.frame(height: 190)
          details.frame(height: 160)
          pressureChart
        }
      } else {
        VStack(spacing: 14) {
          HStack(spacing: 18) {
            dial.frame(width: 200)
            details
          }
          .frame(height: 200)
          HStack(spacing: 12) {
            VStack(spacing: 12) {
              Panel { pressureChart }
              Panel { swapChart }
            }
            Panel(title: appsTitle) { apps }
          }
        }
      }
    }
    .retaining([.memory, .gpu])
  }

  private var appsTitle: String { tr("메모리를 많이 쓰는 앱", "Top apps by memory") }

  private var dial: some View {
    Dial(value: memory.shortage, text: memory.shortage.map { "\(Int(($0 * 100).rounded()))" } ?? "—", unit: memory.shortage == nil ? "" : "%",
         label: tr("압박", "Pressure"), detail: pressureName, tint: Theme.memory,
         marks: LimitMarks(slot, .memoryPressure, scale: 0 ... 100), level: AlarmCenter.shared.level(slot.id, .memoryPressure))
  }

  /// The kernel's own verdict.
  private var pressureName: String {
    switch memory.pressure {
    case .normal: return tr("정상", "normal")
    case .warning: return tr("주의", "warning")
    case .critical: return tr("위험", "critical")
    }
  }

  private var swap: some View {
    let top = ChartScale.roundTop(max(Double(memory.total) / 1e9, Double(memory.swapUsed) / 1e9, 1))
    return Meter(label: tr("스왑", "Swap"), text: Format.bytes(Double(memory.swapUsed)),
                 detail: slot.size.columns > 1 ? tr("파일 크기", "file") + " " + Format.bytes(Double(memory.swapTotal)) : nil,
                 value: Double(memory.swapUsed) / 1e9 / top, tint: Theme.memory,
                 marks: LimitMarks(slot, .swapUsed, scale: 0 ... top), level: AlarmCenter.shared.level(slot.id, .swapUsed))
  }

  private var details: some View {
    let isWide = slot.size.columns > 1
    return VStack(alignment: .leading, spacing: 0) {
      swap
      Spacer(minLength: 8)
      figures(isWide ? 0 ..< 3 : 0 ..< 2, size: isWide ? 19 : 17)
      Spacer(minLength: 8)
      figures(isWide ? 3 ..< 6 : 2 ..< 4, size: isWide ? 19 : 17)
      if slot.size.columns == 2, slot.size.rows == 1 {
        Spacer(minLength: 8)
        pressureChart.frame(height: 108)
      }
    }
    .padding(.bottom, 4)
  }

  private func figures(_ range: Range<Int>, size: CGFloat) -> some View {
    let all: [(String, String)] = [
      (tr("압축률", "Compression"), memory.compressionRatio.map { String(format: "%.1f×", $0) } ?? "—"),
      (tr("스왑 쓰기", "Swap out"), Format.bytes(memory.swapOutPerSecond, perSecond: true)),
      (tr("스왑 읽기", "Swap in"), Format.bytes(memory.swapInPerSecond, perSecond: true)),
      (tr("GPU가 사용", "Used by GPU"), hub.gpu.memoryInUse.map { Format.bytes(Double($0)) } ?? "—"),
      (tr("캐시된 파일", "Cached files"), Format.bytes(Double(memory.cached))),
      (tr("빈 메모리", "Free"), Format.bytes(Double(memory.free))),
    ]
    return HStack(spacing: 10) {
      ForEach(range, id: \.self) { Figure(label: all[$0].0, value: all[$0].1, size: size) }
    }
  }

  private var pressureChart: some View {
    TrendChart(series: [TrendSeries(tr("메모리 압박", "Memory pressure"), memory.shortage.map(Format.percent) ?? "—", Theme.memory, memory.historyShortage)],
               scale: 0 ... 1, axis: Format.percent, marks: LimitMarks(slot, .memoryPressure, scale: 0 ... 100))
  }

  private var swapChart: some View {
    let top = ChartScale.roundTop(GraphScale.robustTop(memory.historySwap, floor: 1_000_000))
    return TrendChart(series: [TrendSeries(tr("스왑 활동", "Swap activity"), Format.bytes(memory.swapInPerSecond + memory.swapOutPerSecond, perSecond: true), Theme.disk, memory.historySwap)],
                      scale: 0 ... top, axis: { Format.bytes($0, perSecond: true) })
  }

  private var apps: some View { MemoryApps(slot: slot, processes: hub.processes) }
}

private struct MemoryApps: View {
  let slot: WidgetSlot
  let processes: ProcessModel

  var body: some View {
    GeometryReader { geo in
      AppBars(apps: processes.byMemory, limit: AppBars.rows(in: geo.size.height), tint: Theme.memory, amount: { Double($0.memory) }) { Format.bytes(Double($0.memory)) }
    }
    .retaining([.processes])
  }
}

// MARK: - Storage

struct StorageWidget: View {
  let slot: WidgetSlot
  private let storage = TelemetryHub.shared.storage
  private let disk = TelemetryHub.shared.disk
  private let sensors = TelemetryHub.shared.sensors

  var body: some View {
    MonitorCard(slot: slot) { size in
      if slot.size == .small {
        VStack(alignment: .leading, spacing: 12) {
          volumes(limit: 1)
          figures([0, 1], size: 16)
          figures([4, 5], size: 16)
          operationsChart
        }
      } else if slot.size.rows == 1 {
        HStack(spacing: 20) {
          VStack(alignment: .leading, spacing: 14) {
            volumes(limit: 3)
            if slot.size.columns == 2 { operationsChart } else { Spacer(minLength: 0) }
          }
          VStack(alignment: .leading, spacing: 0) {
            figures([0, 1, 2], size: 18)
            Spacer(minLength: 8)
            figures([3, 4, 5], size: 18)
            Spacer(minLength: 8)
            figures([6, 7, 8], size: 18)
            Spacer(minLength: 8)
            figures([9, 10], size: 18)
          }
          .padding(.bottom, 4)
          if slot.size.columns > 2 { Panel { operationsChart } }
          if slot.size.columns > 3 { Panel { latencyChart } }
        }
      } else {
        VStack(alignment: .leading, spacing: 16) {
          volumes(limit: slot.size.columns == 1 ? 4 : 3)
          if slot.size.columns == 1 {
            figures([0, 1], size: 17)
            figures([2, 3], size: 17)
            figures([4, 5], size: 17)
            operationsChart
          } else {
            HStack(spacing: 12) {
              Panel { operationsChart }
              Panel { latencyChart }
            }
            Panel(title: tr("SSD 상태 (SMART)", "SSD health (SMART)")) {
              VStack(spacing: 14) {
                figures([3, 4, 5, 6], size: 19)
                figures([7, 8, 9, 10], size: 19)
              }
            }
            .frame(height: 148)
          }
        }
      }
    }
    .retaining([.storage, .disk, .sensors])
  }

  private func volumes(limit: Int) -> some View {
    VStack(spacing: 12) {
      ForEach(storage.volumes.prefix(limit)) { v in
        let isStartup = v.path == "/"
        Meter(label: v.name, text: Format.bytes(Double(v.free)) + tr(" 남음", " free"), detail: slot.size.columns > 1 ? Format.percent(v.used) + tr(" 사용", " used") : nil,
              value: v.used, tint: Theme.disk, marks: isStartup ? MonitorDial.usedMarks(slot) : nil,
              level: isStartup ? AlarmCenter.shared.level(slot.id, .diskFree) : .normal, height: 9)
      }
    }
  }

  private func figures(_ which: [Int], size: CGFloat) -> some View {
    HStack(spacing: 10) { ForEach(which, id: \.self) { figure($0, size: size) } }
  }

  @ViewBuilder
  private func figure(_ i: Int, size: CGFloat) -> some View {
    let smart = storage.smart
    let center = AlarmCenter.shared
    switch i {
    case 0: Figure(label: tr("읽기/초", "Reads/s"), value: Format.count(disk.readsPerSecond), dot: Theme.disk, size: size)
    case 1: Figure(label: tr("쓰기/초", "Writes/s"), value: Format.count(disk.writesPerSecond), dot: Theme.memory, size: size)
    case 2: Figure(label: tr("지연", "Latency"), value: disk.latency.map(Format.milliseconds) ?? "—", level: center.level(slot.id, .diskLatency), size: size)
    case 3: Figure(label: tr("SSD 상태", "SSD status"), value: smart.map { $0.criticalWarning == 0 ? tr("정상", "Good") : tr("점검 필요", "Failing") } ?? "—",
                   level: smart.map { $0.criticalWarning == 0 ? .normal : .critical } ?? .normal, size: size)
    case 4: Figure(label: tr("SSD 마모", "SSD wear"), value: smart.map { "\($0.wear)%" } ?? "—", level: center.level(slot.id, .ssdWear), size: size)
    case 5: Figure(label: tr("SSD 온도", "SSD temp"), value: AlarmMetric.ssdTemperature.reading(slot.options).map { String(format: "%.0f°", $0) } ?? "—",
                   level: center.level(slot.id, .ssdTemperature), size: size)
    case 6: Figure(label: tr("총 쓰기", "Written"), value: smart.map { Format.bytes($0.bytesWritten) } ?? "—", size: size)
    case 7: Figure(label: tr("총 읽기", "Read"), value: smart.map { Format.bytes($0.bytesRead) } ?? "—", size: size)
    case 8: Figure(label: tr("매체 오류", "Media errors"), value: smart.map { Format.count($0.mediaErrors) } ?? "—", level: (smart?.mediaErrors ?? 0) > 0 ? .warning : .normal, size: size)
    case 9: Figure(label: tr("예비 블록", "Spare blocks"), value: smart.map { "\($0.spare)%" } ?? "—", size: size)
    default: Figure(label: tr("비정상 종료", "Unsafe shutdowns"), value: smart.map { Format.count($0.unsafeShutdowns) } ?? "—", size: size)
    }
  }

  private var operationsChart: some View {
    let top = ChartScale.roundTop(GraphScale.robustTop(disk.historyOperations, floor: 100))
    return TrendChart(series: [TrendSeries(tr("작업/초", "Operations/s"), Format.count(disk.readsPerSecond + disk.writesPerSecond), Theme.disk, disk.historyOperations)],
                      scale: 0 ... top, axis: Format.count)
  }

  private var latencyChart: some View {
    let top = ChartScale.roundTop(max(disk.historyLatency.max() ?? 0, 1))
    return TrendChart(series: [TrendSeries(tr("평균 지연", "Average latency"), disk.latency.map(Format.milliseconds) ?? "—", Theme.memory, disk.historyLatency)],
                      scale: 0 ... top, axis: Format.milliseconds, marks: LimitMarks(slot, .diskLatency, scale: 0 ... top))
  }
}

// MARK: - Network quality

struct NetworkQualityWidget: View {
  let slot: WidgetSlot
  private let network = TelemetryHub.shared.network
  private let wifi = TelemetryHub.shared.wifi

  private var probe: PingProbe? { PingProbe.of(slot.options.pingTarget) }

  var body: some View {
    MonitorCard(slot: slot, detail: connection) { size in
      if slot.size == .small {
        VStack(alignment: .leading, spacing: 12) {
          if probe == nil { chooser.frame(maxHeight: .infinity) } else { pingFigures([0, 1, 2], size: 17); chart }
          linkFigures([0, 1], size: 16)
        }
      } else if slot.size.rows == 1 {
        HStack(spacing: 18) {
          VStack(alignment: .leading, spacing: 14) {
            if probe == nil { chooser.frame(maxHeight: .infinity) } else { pingFigures([0, 1, 2], size: 22); chart }
          }
          VStack(alignment: .leading, spacing: 16) {
            signal
            linkFigures([0, 2, 3], size: 18)
            linkFigures([1, 4, 5], size: 18)
            if slot.size.columns > 3 { Spacer(minLength: 0) } else { MonitorChart(slot: slot, part: .network) }
          }
          if slot.size.columns > 3 { Panel { MonitorChart(slot: slot, part: .network) } }
        }
      } else {
        VStack(alignment: .leading, spacing: 16) {
          if probe == nil { chooser.frame(height: 190) } else { pingFigures([0, 1, 2], size: slot.size.columns == 1 ? 19 : 30); Panel { chart } }
          signal
          if slot.size.columns == 1 {
            linkFigures([0, 1], size: 17)
            linkFigures([2, 3], size: 17)
            linkFigures([4, 5], size: 17)
          } else {
            linkFigures([0, 1, 2], size: 19)
            linkFigures([3, 4, 5], size: 19)
            Panel { MonitorChart(slot: slot, part: .network) }
          }
        }
      }
    }
    .retaining([.network, .wifi])
    .watchingPing(slot.options.pingTarget)
  }

  private var connection: String {
    guard network.isConnected else { return tr("오프라인", "Offline") }
    return network.interfaceType == .wifi ? "Wi-Fi" : network.interfaceType == .wired ? tr("유선", "Wired") : network.interfaceName ?? ""
  }

  /// Nothing is pinged until the user says what to.
  private var chooser: some View {
    VStack(spacing: 12) {
      Text(tr("핑을 보낼 곳을 고르면 지연과 손실을 재요", "Choose where to ping to measure latency and loss"))
        .font(Theme.text(13.5, weight: .medium)).foregroundStyle(Theme.textSecondary).multilineTextAlignment(.center)
      HStack(spacing: 8) {
        ForEach([PingTarget.router, .internet], id: \.self) { target in
          Button { SettingsStore.shared.settings[widget: slot.id].pingTarget = target } label: {
            Text(target.title).font(Theme.text(17, weight: .semibold)).foregroundStyle(Theme.textPrimary).lineLimit(1)
              .padding(.horizontal, 18)
              .frame(height: 46)
              .background(Capsule().fill(Color.white.opacity(0.08)))
              .contentShape(Capsule())
          }
          .buttonStyle(PressableStyle())
        }
      }
      .fixedSize()
    }
    .frame(maxWidth: .infinity)
  }

  private func pingFigures(_ which: [Int], size: CGFloat) -> some View {
    let history = probe?.history ?? PingHistory()
    let center = AlarmCenter.shared
    return HStack(spacing: 10) {
      ForEach(which, id: \.self) { i in
        switch i {
        case 0: Figure(label: tr("핑", "Ping") + " · " + slot.options.pingTarget.title, value: history.latency.map(Format.milliseconds) ?? "—", level: center.level(slot.id, .pingLatency), size: size)
        case 1: Figure(label: tr("지터", "Jitter"), value: history.jitter.map(Format.milliseconds) ?? "—", size: size)
        default: Figure(label: tr("손실", "Loss"), value: history.loss.map { String(format: "%.0f%%", $0) } ?? "—", level: center.level(slot.id, .packetLoss), size: size)
        }
      }
    }
  }

  @ViewBuilder
  private var chart: some View {
    let history = probe?.history ?? PingHistory()
    if probe?.hasHost == false {
      MonitorMessage(text: tr("공유기를 찾을 수 없어요", "There is no router to ask"))
    } else if !history.hasAnswered, history.samples.count >= 5 {
      MonitorMessage(text: slot.options.pingTarget == .router
        ? tr("공유기가 응답하지 않아요. 시스템 설정 → 개인정보 보호 및 보안 → 로컬 네트워크에서 EdgeCompanion을 허용했는지 확인해 주세요.",
             "No answer from the router. Check that EdgeCompanion is allowed in System Settings → Privacy & Security → Local Network.")
        : tr("응답이 없어요", "No answer"))
    } else {
      let top = ChartScale.roundTop(max(history.samples.compactMap { $0 }.max() ?? 0, 1))
      TrendChart(series: [TrendSeries(tr("핑", "Ping"), history.latency.map(Format.milliseconds) ?? "—", Theme.netIn, history.samples)],
                 scale: 0 ... top, axis: Format.milliseconds, marks: LimitMarks(slot, .pingLatency, scale: 0 ... top), showsLegend: false)
    }
  }

  /// −90 dBm is barely usable, −30 is next to the access point.
  @ViewBuilder
  private var signal: some View {
    if let dBm = wifi.signal {
      let scale = -95.0 ... -30.0
      Meter(label: tr("Wi-Fi 신호", "Wi-Fi signal"), text: "\(dBm) dBm", detail: wifi.noise.map { "SNR \(dBm - $0) dB" },
            value: (Double(dBm) - scale.lowerBound) / (scale.upperBound - scale.lowerBound), tint: Theme.netIn,
            marks: LimitMarks(slot, .wifiSignal, scale: scale), level: AlarmCenter.shared.level(slot.id, .wifiSignal), height: 9)
    }
  }

  private func linkFigures(_ which: [Int], size: CGFloat) -> some View {
    HStack(spacing: 10) {
      ForEach(which, id: \.self) { i in
        switch i {
        case 0:
          let speed = network.interfaceType == .wifi ? wifi.linkRate.map { $0 * 1e6 } : network.linkSpeed.map { Double($0) }
          Figure(label: tr("링크 속도", "Link speed"), value: network.isConnected ? speed.map(Format.linkSpeed) ?? "—" : "—", size: size)
        case 1: Figure(label: tr("패킷 ↓ ↑", "Packets ↓ ↑"), value: "\(Format.count(network.packetsInPerSecond)) · \(Format.count(network.packetsOutPerSecond))", unit: "/s", size: size)
        case 2: Figure(label: tr("오류", "Errors"), value: Format.count(Double(network.errors)), size: size)
        case 3: Figure(label: tr("버린 패킷", "Dropped"), value: Format.count(Double(network.drops)), size: size)
        case 4:
          if let channel = wifi.channel {
            Figure(label: tr("채널", "Channel"), value: "\(channel)", unit: wifi.band ?? "", size: size)
          } else {
            Figure(label: tr("총 받음", "Total received"), value: Format.bytes(Double(network.totalIn)), size: size)
          }
        default: Figure(label: tr("총 보냄", "Total sent"), value: Format.bytes(Double(network.totalOut)), size: size)
        }
      }
    }
  }
}

extension PingTarget {
  var title: String {
    switch self {
    case .off: return tr("끔", "Off")
    case .router: return tr("공유기", "Router")
    case .internet: return tr("인터넷", "Internet")
    }
  }
}

// MARK: - Apps

extension ActivitySort {
  var title: String {
    switch self {
    case .cpu: return "CPU"
    case .memory: return tr("메모리", "Memory")
    case .disk: return tr("디스크", "Disk")
    case .energy: return tr("전력", "Power")
    }
  }
}

struct ActivityWidget: View {
  let slot: WidgetSlot
  private let processes = TelemetryHub.shared.processes

  var body: some View {
    MonitorCard(slot: slot, detail: totals) { size in
      let sort = slot.options.activitySort
      let list = apps(sort)
      if slot.size.columns == 1 {
        VStack(alignment: .leading, spacing: 10) {
          HStack(spacing: 6) { ForEach(ActivitySort.allCases, id: \.self) { header($0, sort) } }
          AppBars(apps: list, limit: AppBars.rows(in: size.height - 40), tint: color(sort), amount: { Self.amount($0, sort) }) { Self.text($0, sort) }
        }
      } else {
        let width: CGFloat = min(max((size.width - 190) / 4, 84), 150)
        VStack(alignment: .leading, spacing: 4) {
          HStack(spacing: 6) {
            Text(tr("앱", "App")).font(Theme.text(12.5, weight: .semibold)).foregroundStyle(Theme.textTertiary)
            Spacer(minLength: 0)
            ForEach(ActivitySort.allCases, id: \.self) { header($0, sort).frame(width: width) }
          }
          .frame(height: 30)
          if list.isEmpty { MonitorMessage(text: tr("측정 중…", "Measuring…")) }
          let rows = max(Int((size.height - 34) / 29), 1)
          ForEach(list.prefix(rows)) { app in
            HStack(spacing: 6) {
              Text(app.name).font(Theme.text(14, weight: .medium)).foregroundStyle(Theme.textPrimary).lineLimit(1)
              if app.processes > 1 { Text("×\(app.processes)").font(Theme.number(12, weight: .medium)).foregroundStyle(Theme.textTertiary) }
              Spacer(minLength: 0)
              ForEach(ActivitySort.allCases, id: \.self) { column in
                Text(Self.text(app, column))
                  .font(Theme.number(13.5, weight: column == sort ? .semibold : .regular))
                  .foregroundStyle(column == sort ? Theme.textPrimary : Theme.textSecondary)
                  .lineLimit(1)
                  .padding(.trailing, 8)
                  .frame(width: width, height: 25, alignment: .trailing)
                  .background(alignment: .leading) {
                    if column == sort, let first = list.first {
                      RoundedRectangle(cornerRadius: 5, style: .continuous).fill(color(sort).opacity(0.22))
                        .frame(width: max(width * Self.amount(app, sort) / max(Self.amount(first, sort), 0.000_001), 2))
                    }
                  }
              }
            }
            .frame(height: 25)
          }
        }
      }
    }
    .retaining([.processes])
  }

  private var totals: String? {
    guard let all = processes.processCount, let threads = processes.threadCount else { return nil }
    return tr("프로세스 \(all)개 · 스레드 \(threads)개", "\(all) processes · \(threads) threads")
  }

  private func apps(_ sort: ActivitySort) -> [AppActivity] {
    switch sort {
    case .cpu: return processes.byCPU
    case .memory: return processes.byMemory
    case .disk: return processes.byDisk
    case .energy: return processes.byEnergy
    }
  }

  private func color(_ sort: ActivitySort) -> Color {
    switch sort {
    case .cpu: return Theme.cpu
    case .memory: return Theme.memory
    case .disk: return Theme.disk
    case .energy: return Theme.heat
    }
  }

  private func header(_ column: ActivitySort, _ sort: ActivitySort) -> some View {
    Button { SettingsStore.shared.settings[widget: slot.id].activitySort = column } label: {
      HStack(spacing: 3) {
        Text(column.title).font(Theme.text(12.5, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.8)
        if column == sort, slot.size.columns > 1 { Image(systemName: "chevron.down").font(.system(size: 9, weight: .bold)) }
      }
      .foregroundStyle(column == sort ? Theme.textPrimary : Theme.textTertiary)
      .frame(maxWidth: .infinity, minHeight: 30)
      .background(Capsule().fill(Color.white.opacity(column == sort ? 0.10 : 0.04)))
      .contentShape(Capsule())
    }
    .buttonStyle(PressableStyle())
  }

  private static func amount(_ app: AppActivity, _ sort: ActivitySort) -> Double {
    switch sort {
    case .cpu: return app.cpu
    case .memory: return Double(app.memory)
    case .disk: return app.disk
    case .energy: return app.watts
    }
  }

  private static func text(_ app: AppActivity, _ sort: ActivitySort) -> String {
    switch sort {
    case .cpu: return String(format: "%.1f%%", app.cpu * 100)
    case .memory: return Format.bytes(Double(app.memory))
    case .disk: return Format.bytes(app.disk, perSecond: true)
    case .energy: return String(format: "%.2f W", app.watts)
    }
  }
}

// MARK: - Diagnostics

/// Every check on one list, each against its limit.
struct DiagnosticsWidget: View {
  let slot: WidgetSlot
  private var hub: TelemetryHub { TelemetryHub.shared }

  var body: some View {
    MonitorCard(slot: slot, detail: tr("가동 시간", "Up") + " " + Format.duration(ProcessInfo.processInfo.systemUptime)) { size in
      let metrics = slot.kind.alarmMetrics
      let isTall = slot.size.rows == 2
      let columns = slot.size.columns == 1 ? 1 : slot.size.columns == 2 ? (isTall ? 1 : 2) : slot.size.columns < 6 ? 2 : 3
      let summaryHeight: CGFloat = isTall ? 60 : 34
      let reportsHeight: CGFloat = !isTall ? 0 : slot.size.columns == 1 ? 228 : 122
      let listHeight = size.height - summaryHeight - 10 - (isTall ? reportsHeight + 10 : 0)
      VStack(alignment: .leading, spacing: 10) {
        summary(metrics).frame(height: summaryHeight)
        // Problems come first, so a small widget leaves out only what is fine.
        let sorted = metrics.enumerated().sorted { a, b in
          let x = level(a.element), y = level(b.element)
          return x != y ? x > y : a.offset < b.offset
        }.map(\.element)
        let perColumn = min((sorted.count + columns - 1) / columns, max(Int(listHeight / 25), 1))
        let rowHeight = min(listHeight / CGFloat(perColumn), 52)
        let showsLimits = size.width / CGFloat(columns) > 440
        HStack(alignment: .top, spacing: 26) {
          ForEach(0 ..< columns, id: \.self) { column in
            VStack(spacing: 0) {
              ForEach(Array(sorted.dropFirst(column * perColumn).prefix(perColumn)), id: \.self) { row($0, showsLimits: showsLimits).frame(height: rowHeight) }
            }
            .frame(maxWidth: .infinity)
          }
        }
        if isTall {
          Spacer(minLength: 0)
          Panel(title: tr("지난 7일의 문제 보고", "Problem reports, last 7 days")) { reports }.frame(height: reportsHeight)
        }
      }
    }
    .retaining([.sensors, .memory, .disk, .storage, .batteryPower, .reports])
  }

  /// At once and without the alarms' delay: this is a list of how things are.
  private func level(_ metric: AlarmMetric) -> AlarmLevel {
    guard slot.options.alarms.isOn, let value = metric.reading(slot.options) else { return .normal }
    return slot.options.alarms[metric].level(of: value, rule: metric.rule)
  }

  private func summary(_ metrics: [AlarmMetric]) -> some View {
    let levels = metrics.map(level)
    let worst = levels.max() ?? .normal
    let count = levels.filter { $0 != .normal }.count
    let checked = metrics.filter { slot.options.alarms.isOn && slot.options.alarms[$0].isOn && $0.reading(slot.options) != nil }.count
    let large = slot.size.rows > 1
    return HStack(spacing: large ? 14 : 8) {
      Image(systemName: worst.symbol).font(.system(size: large ? 38 : 20, weight: .semibold)).foregroundStyle(worst.color)
      VStack(alignment: .leading, spacing: 2) {
        Text(count == 0 ? tr("모두 정상", "All clear") : tr("확인할 항목 \(count)개", count == 1 ? "1 thing to check" : "\(count) things to check"))
          .font(Theme.text(large ? 26 : 18, weight: .bold)).foregroundStyle(Theme.textPrimary)
        if large {
          Text(tr("\(checked)개 항목을 한도와 비교 중", "\(checked) readings checked against their limits"))
            .font(Theme.text(13, weight: .medium)).foregroundStyle(Theme.textTertiary)
        }
      }
      .lineLimit(1)
    }
  }

  private func row(_ metric: AlarmMetric, showsLimits: Bool) -> some View {
    let value = metric.reading(slot.options)
    let isWatched = slot.options.alarms.isOn && slot.options.alarms[metric].isOn
    let level = level(metric)
    return HStack(spacing: 8) {
      Image(systemName: value == nil || !isWatched ? "minus.circle" : level.symbol)
        .font(.system(size: 13, weight: .semibold))
        .foregroundStyle(value == nil || !isWatched ? Theme.textTertiary : level.color)
        .frame(width: 18)
      Text(metric.title).font(Theme.text(13.5, weight: .medium)).foregroundStyle(Theme.textSecondary).minimumScaleFactor(0.85)
      Spacer(minLength: 4)
      if showsLimits, isWatched {
        let limit = slot.options.alarms[metric]
        Text(metric.formatLimit(limit.warning) + "   " + metric.formatLimit(limit.critical))
          .font(Theme.number(12.5, weight: .medium)).foregroundStyle(Theme.textTertiary)
      }
      Text(value.map(metric.format) ?? "—").font(Theme.number(13.5, weight: .semibold)).foregroundStyle(Theme.textPrimary)
        .frame(minWidth: showsLimits ? 72 : 0, alignment: .trailing).layoutPriority(1)
    }
    .lineLimit(1)
  }

  private var reports: some View {
    let model = hub.reports
    return VStack(alignment: .leading, spacing: 12) {
      let kinds = ProblemReport.allCases
      let columns = slot.size.columns == 1 ? 2 : 5
      ForEach(Array(stride(from: 0, to: kinds.count, by: columns)), id: \.self) { start in
        HStack(spacing: 10) {
          ForEach(kinds[start ..< min(start + columns, kinds.count)], id: \.self) { kind in
            Figure(label: kind.title, value: "\(model.week[kind] ?? 0)", size: 20)
          }
        }
      }
      if let latest = model.latest {
        Text(tr("최근: ", "Latest: ") + [latest.name, latest.kind.singular].compactMap { $0 }.joined(separator: " · ") + " · " + latest.date.formatted(date: .abbreviated, time: .shortened))
          .font(Theme.text(12.5, weight: .medium)).foregroundStyle(Theme.textTertiary).lineLimit(2)
      }
    }
  }
}

extension ProblemReport {
  var title: String {
    switch self {
    case .panic: return tr("커널 패닉", "Kernel panics")
    case .crash: return tr("앱 충돌", "App crashes")
    case .hang: return tr("앱 멈춤", "App hangs")
    case .memoryKill: return tr("메모리 부족 종료", "Out of memory")
    case .shutdownStall: return tr("종료 지연", "Shutdown stalls")
    }
  }

  var singular: String {
    switch self {
    case .panic: return tr("커널 패닉", "kernel panic")
    case .crash: return tr("충돌", "crash")
    case .hang: return tr("멈춤", "hang")
    case .memoryKill: return tr("메모리 부족", "out of memory")
    case .shutdownStall: return tr("종료 지연", "shutdown stall")
    }
  }
}
