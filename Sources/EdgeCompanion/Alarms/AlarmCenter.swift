import AppKit
import EdgeCore
import Observation

/// Watches the limits of every placed widget, whichever page is showing, while the dashboard is
/// visible. It keeps the readers running that the limits need and checks them once a second.
@MainActor @Observable final class AlarmCenter {
  static let shared = AlarmCenter()

  struct State: Equatable {
    var level: AlarmLevel
    var isAcknowledged: Bool
  }

  /// A limit that was just crossed, for the banner.
  struct Announcement: Equatable, Identifiable {
    var id = UUID()
    var slotID: UUID
    var kind: WidgetKind
    var metric: AlarmMetric
    var level: AlarmLevel
    /// The reading as it was, with the limit it crossed.
    var text: String
  }

  /// Metrics past a limit, by widget. Readings aren't kept here, so views only follow the changes.
  private(set) var states: [UUID: [AlarmMetric: State]] = [:]
  private(set) var announcement: Announcement?

  @ObservationIgnored private var slots: [WidgetSlot] = []
  @ObservationIgnored private var trackers: [UUID: [AlarmMetric: AlarmTracker]] = [:]
  @ObservationIgnored private var retained: Set<MetricKind> = []
  @ObservationIgnored private var pinged: Set<PingTarget> = []
  @ObservationIgnored private var timer: Timer?
  @ObservationIgnored private var lastSound: Double = -.infinity

  /// How often an unacknowledged critical alarm sounds again.
  private static let soundInterval = 30.0

  private init() {}

  // MARK: What to watch

  func update(for settings: AppSettings) {
    let watched = settings.pages.flatMap(\.slots).filter { !$0.watchedMetrics.isEmpty }
    guard watched != slots else { return }
    slots = watched

    let placed = Dictionary(watched.map { ($0.id, Set($0.watchedMetrics)) }, uniquingKeysWith: { a, _ in a })
    trackers = trackers.reduce(into: [:]) { result, entry in
      if let metrics = placed[entry.key] { result[entry.key] = entry.value.filter { metrics.contains($0.key) } }
    }
    publish()

    let kinds = Set(watched.flatMap(\.watchedMetrics).compactMap(\.source))
    kinds.subtracting(retained).forEach(TelemetryHub.shared.retain)
    retained.subtracting(kinds).forEach(TelemetryHub.shared.release)
    retained = kinds
    let targets = Set(watched.filter { $0.watchedMetrics.contains { $0 == .pingLatency || $0 == .packetLoss } }.map(\.options.pingTarget))
    targets.subtracting(pinged).forEach { PingProbe.of($0)?.retain() }
    pinged.subtracting(targets).forEach { PingProbe.of($0)?.release() }
    pinged = targets

    if watched.isEmpty {
      timer?.invalidate()
      timer = nil
    } else if timer == nil {
      let t = Timer(timeInterval: 1, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.check() } }
      t.tolerance = 0.2
      RunLoop.main.add(t, forMode: .common)
      timer = t
    }
  }

  // MARK: Checking

  func check() {
    guard !TelemetryHub.shared.isSuspended else { return }
    let now = ProcessInfo.processInfo.systemUptime
    var risen: (slot: WidgetSlot, metric: AlarmMetric, level: AlarmLevel)?
    var rising: AlarmLevel?
    for slot in slots {
      let alarms = slot.options.alarms
      for metric in slot.watchedMetrics {
        var tracker = trackers[slot.id]?[metric] ?? AlarmTracker()
        let rose = tracker.update(metric.reading(slot.options), limit: alarms[metric], rule: metric.rule, delay: alarms.delay, at: now)
        trackers[slot.id, default: [:]][metric] = tracker
        guard rose else { continue }
        Log.info(.app, "alarm: \(slot.kind.rawValue) \(metric.rawValue) \(tracker.level)")
        if alarms.banner, tracker.level > risen?.level ?? .normal { risen = (slot, metric, tracker.level) }
        if alarms.sound { rising = max(rising ?? .normal, tracker.level) }
      }
    }
    publish()
    if let risen { announce(risen.slot, risen.metric, risen.level) }
    sound(rising: rising, at: now)
  }

  private func publish() {
    let next = trackers.compactMapValues { metrics -> [AlarmMetric: State]? in
      let active = metrics.compactMapValues { $0.level == .normal ? nil : State(level: $0.level, isAcknowledged: $0.isAcknowledged) }
      return active.isEmpty ? nil : active
    }
    if next != states { states = next }
  }

  private func announce(_ slot: WidgetSlot, _ metric: AlarmMetric, _ level: AlarmLevel) {
    guard let value = metric.reading(slot.options) else { return }
    let limit = slot.options.alarms[metric]
    let crossed = metric.format(level == .critical ? limit.critical : limit.warning)
    let text = "\(metric.title) \(metric.format(value)) · " + tr("한도 \(crossed)", "limit \(crossed)")
    announcement = Announcement(slotID: slot.id, kind: slot.kind, metric: metric, level: level, text: text)
  }

  private func sound(rising: AlarmLevel?, at now: Double) {
    let nagging = slots.contains { slot in
      slot.options.alarms.sound && (states[slot.id]?.values.contains { $0.level == .critical && !$0.isAcknowledged } ?? false)
    }
    guard rising != nil || (nagging && now - lastSound >= Self.soundInterval) else { return }
    lastSound = now
    NSSound(named: nagging || rising == .critical ? "Sosumi" : "Ping")?.play()
  }

  // MARK: For the widgets

  func level(_ id: UUID, _ metric: AlarmMetric) -> AlarmLevel { states[id]?[metric]?.level ?? .normal }

  /// The worst level of a widget, and whether any alarm at it still waits for a tap.
  func summary(_ id: UUID) -> State? {
    guard let all = states[id], let worst = all.values.map(\.level).max() else { return nil }
    return State(level: worst, isAcknowledged: all.values.allSatisfy(\.isAcknowledged))
  }

  /// A widget's metrics past a limit, worst first, in the order of its settings.
  func active(_ slot: WidgetSlot) -> [AlarmMetric] {
    guard let all = states[slot.id] else { return [] }
    let metrics = slot.kind.alarmMetrics.filter { all[$0] != nil }
    return metrics.filter { all[$0]?.level == .critical } + metrics.filter { all[$0]?.level == .warning }
  }

  /// Stops a widget's flashing and sound until something about its alarms changes.
  func acknowledge(_ id: UUID) {
    guard var metrics = trackers[id] else { return }
    for key in metrics.keys { metrics[key]?.acknowledge() }
    trackers[id] = metrics
    publish()
  }
}

extension WidgetSlot {
  /// The metrics this widget has limits for that are switched on.
  var watchedMetrics: [AlarmMetric] {
    guard !kind.alarmMetrics.isEmpty, options.alarms.isOn else { return [] }
    return kind.alarmMetrics.filter { options.alarms[$0].isOn }
  }
}

extension WidgetKind {
  /// The readings a widget can have limits for, in the order its settings list them.
  var alarmMetrics: [AlarmMetric] {
    switch self {
    case .monitor: return [.cpuUsage, .cpuTemperature, .gpuUsage, .gpuTemperature, .memoryPressure, .swapUsed, .thermalState, .systemPower, .diskFree, .batteryLevel]
    case .temperatures: return [.cpuTemperature, .gpuTemperature, .ssdTemperature, .batteryTemperature, .caseTemperature, .thermalState]
    case .chipClocks: return [.cpuUsage, .gpuUsage, .thermalState]
    case .energy: return [.systemPower, .batteryLevel]
    case .memoryPressure: return [.memoryPressure, .swapUsed, .appMemory]
    case .storage: return [.diskFree, .diskLatency, .ssdTemperature, .ssdWear]
    case .networkQuality: return [.pingLatency, .packetLoss, .wifiSignal]
    case .activity: return [.appCPU, .appMemory]
    case .batteryDetail: return [.batteryLevel, .batteryTemperature, .batteryHealth]
    case .diagnostics: return [.thermalState, .cpuTemperature, .memoryPressure, .swapUsed, .diskFree, .ssdWear, .ssdTemperature, .batteryHealth, .problemReports]
    default: return []
    }
  }
}

@MainActor extension AlarmMetric {
  /// The reader its value comes from; nil when it has no reader of its own.
  nonisolated var source: MetricKind? {
    switch self {
    case .cpuUsage: return .cpu
    case .gpuUsage: return .gpu
    case .memoryPressure, .swapUsed: return .memory
    case .cpuTemperature, .gpuTemperature, .ssdTemperature, .batteryTemperature, .caseTemperature, .systemPower: return .sensors
    case .diskFree, .diskLatency: return .disk
    case .ssdWear: return .storage
    case .wifiSignal: return .wifi
    case .batteryLevel: return .battery
    case .batteryHealth: return .batteryPower
    case .appCPU, .appMemory: return .processes
    case .problemReports: return .reports
    case .thermalState, .pingLatency, .packetLoss: return nil
    }
  }

  /// The current value in the rule's unit; nil while there is none.
  func reading(_ options: WidgetOptions) -> Double? {
    let hub = TelemetryHub.shared
    func zone(_ kind: ThermalZone.Kind) -> Double? { hub.sensors.zones.first { $0.kind == kind }?.hottest }
    switch self {
    case .cpuUsage: return hub.cpu.history.isEmpty ? nil : hub.cpu.usage * 100
    case .gpuUsage: return hub.gpu.utilization.map { $0 * 100 }
    case .memoryPressure: return hub.memory.shortage.map { $0 * 100 }
    case .swapUsed: return hub.memory.total > 0 ? Double(hub.memory.swapUsed) / 1e9 : nil
    case .cpuTemperature: return hub.sensors.cpuTemperature
    case .gpuTemperature: return hub.sensors.gpuTemperature
    case .ssdTemperature: return zone(.ssd) ?? hub.storage.smart?.temperature
    case .batteryTemperature: return zone(.battery)
    case .caseTemperature: return zone(.enclosure)
    case .thermalState: return Double(ProcessInfo.processInfo.thermalState.rawValue)
    case .systemPower: return hub.sensors.systemPowerWatts
    case .diskFree:
      guard let free = hub.disk.freeBytes, let total = hub.disk.totalBytes, total > 0 else { return nil }
      return Double(free) / Double(total) * 100
    case .diskLatency: return hub.disk.latency
    case .ssdWear: return hub.storage.smart.map { Double($0.wear) }
    case .pingLatency: return PingProbe.of(options.pingTarget)?.history.latency
    case .packetLoss: return PingProbe.of(options.pingTarget)?.history.loss
    case .wifiSignal: return hub.wifi.signal.map { Double($0) }
    // On the charger a low battery is on its way up.
    case .batteryLevel: return hub.battery.isPluggedIn ? nil : hub.battery.percent.map { Double($0) }
    case .batteryHealth: return hub.batteryPower.healthPercent
    case .appCPU: return hub.processes.byCPU.first.map { $0.cpu * 100 }
    case .appMemory: return hub.processes.byMemory.first.map { Double($0.memory) / 1e9 }
    case .problemReports: return hub.reports.today.map { Double($0) }
    }
  }
}

extension AlarmMetric {
  var title: String {
    switch self {
    case .cpuUsage: return tr("CPU 사용률", "CPU load")
    case .gpuUsage: return tr("GPU 사용률", "GPU load")
    case .memoryPressure: return tr("메모리 압박", "Memory pressure")
    case .swapUsed: return tr("스왑 사용량", "Swap used")
    case .cpuTemperature: return tr("CPU 온도", "CPU temperature")
    case .gpuTemperature: return tr("GPU 온도", "GPU temperature")
    case .ssdTemperature: return tr("SSD 온도", "SSD temperature")
    case .batteryTemperature: return tr("배터리 온도", "Battery temperature")
    case .caseTemperature: return tr("케이스 온도", "Case temperature")
    case .thermalState: return tr("열 상태", "Thermal state")
    case .systemPower: return tr("시스템 전력", "System power")
    case .diskFree: return tr("시동 디스크 여유", "Startup disk free")
    case .diskLatency: return tr("디스크 지연", "Disk latency")
    case .ssdWear: return tr("SSD 마모", "SSD wear")
    case .pingLatency: return tr("핑", "Ping")
    case .packetLoss: return tr("패킷 손실", "Packet loss")
    case .wifiSignal: return tr("Wi-Fi 신호", "Wi-Fi signal")
    case .batteryLevel: return tr("배터리 잔량 (충전기 없을 때)", "Battery level (unplugged)")
    case .batteryHealth: return tr("배터리 성능 상태", "Battery health")
    case .appCPU: return tr("한 앱의 CPU", "One app's CPU")
    case .appMemory: return tr("한 앱의 메모리", "One app's memory")
    case .problemReports: return tr("24시간 문제 보고", "Problem reports, 24 h")
    }
  }

  /// For badges next to a reading, where room is short.
  var shortTitle: String {
    switch self {
    case .cpuUsage, .cpuTemperature: return "CPU"
    case .gpuUsage, .gpuTemperature: return "GPU"
    case .memoryPressure: return tr("압박", "Pressure")
    case .swapUsed: return tr("스왑", "Swap")
    case .ssdTemperature, .ssdWear: return "SSD"
    case .batteryTemperature, .batteryLevel, .batteryHealth: return tr("배터리", "Battery")
    case .caseTemperature: return tr("케이스", "Case")
    case .thermalState: return tr("열", "Thermal")
    case .systemPower: return tr("전력", "Power")
    case .diskFree: return tr("디스크 여유", "Disk free")
    case .diskLatency: return tr("지연", "Latency")
    case .pingLatency: return tr("핑", "Ping")
    case .packetLoss: return tr("손실", "Loss")
    case .wifiSignal: return "Wi-Fi"
    case .appCPU, .appMemory: return tr("앱", "App")
    case .problemReports: return tr("보고", "Reports")
    }
  }

  func format(_ value: Double) -> String {
    switch rule.unit {
    case .percent: return String(format: "%.0f%%", value)
    case .celsius: return String(format: "%.0f °C", value)
    case .watts: return String(format: "%.0f W", value)
    case .gigabytes: return String(format: value < 10 && value != value.rounded() ? "%.1f GB" : "%.0f GB", value)
    case .milliseconds: return Format.milliseconds(value)
    case .decibels: return String(format: "%.0f dBm", value)
    case .count: return String(format: "%.0f", value)
    case .thermalState: return Self.thermalStateName(Int(value))
    }
  }

  static func thermalStateName(_ raw: Int) -> String {
    switch raw {
    case 0: return tr("정상", "Normal")
    case 1: return tr("약간 높음", "Fair")
    case 2: return tr("높음", "Serious")
    default: return tr("위험", "Critical")
    }
  }
}

extension AlarmLevel {
  var title: String {
    switch self {
    case .normal: return tr("정상", "Normal")
    case .warning: return tr("주의", "Warning")
    case .critical: return tr("위험", "Critical")
    }
  }

  /// Shown with every use of the colours below, so a level never depends on telling them apart.
  var symbol: String {
    switch self {
    case .normal: return "checkmark.circle.fill"
    case .warning: return "exclamationmark.triangle.fill"
    case .critical: return "exclamationmark.octagon.fill"
    }
  }
}
