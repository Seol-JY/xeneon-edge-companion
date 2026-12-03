import Foundation

// Parsing and arithmetic behind the machine monitors, free of IOKit so they can be tested.

/// Clock speed of a cluster from the time its cores spent in each performance state.
public struct ClockTally: Equatable, Sendable {
  /// Time with a clock running, weighted by frequency, and the plain times.
  private var weighted = 0.0
  private var active = 0.0
  private var total = 0.0

  public init() {}

  /// Adds one channel: residencies by state name in order, and the clock of each running state in
  /// MHz. False, adding nothing, when the table doesn't belong to this channel.
  @discardableResult
  public mutating func add(_ states: [(name: String, time: Double)], clocks: [Double]) -> Bool {
    let running = states.filter { !Self.idleNames.contains($0.name) }
    guard running.count == clocks.count else { return false }
    for (state, mhz) in zip(running, clocks) {
      weighted += state.time * mhz
      active += state.time
    }
    total += states.reduce(0) { $0 + $1.time }
    return true
  }

  public static let idleNames: Set<String> = ["IDLE", "DOWN", "OFF"]

  /// Average clock while running, in MHz; nil without any running time.
  public var clock: Double? { active > 0 ? weighted / active : nil }
  /// Share of the time a clock was running, 0 to 1.
  public var busy: Double? { total > 0 ? active / total : nil }
}

public enum ClockTable {
  /// Clocks in MHz from a `voltage-states` property: pairs of 32-bit frequency and voltage. The
  /// frequency is in Hz up to M3 and in kHz from M4 on. States without one (off) are left out.
  public static func megahertz(_ data: Data) -> [Double] {
    stride(from: 0, to: data.count - 7, by: 8).compactMap { i -> Double? in
      let b = data.index(data.startIndex, offsetBy: i)
      let raw = (0 ..< 4).reduce(UInt32(0)) { $0 | UInt32(data[b + $1]) << (8 * UInt32($1)) }
      guard raw > 0 else { return nil }
      return raw >= 100_000_000 ? Double(raw) / 1e6 : Double(raw) / 1e3
    }
  }

  /// Whether the values can be clocks: a chip's tables also hold other units.
  public static func isPlausible(_ clocks: [Double]) -> Bool {
    clocks.count > 1 && clocks.allSatisfy { (100 ... 10_000).contains($0) }
  }
}

/// The parts of an NVMe SMART log page (512 bytes) worth showing.
public struct SMARTLog: Equatable, Sendable {
  /// Bits set by the drive itself when something is wrong.
  public var criticalWarning: UInt8
  public var temperature: Double?
  /// Spare blocks left and the level the drive calls too low, percent.
  public var spare: Int
  public var spareThreshold: Int
  /// Share of the rated life used, percent; can pass 100.
  public var wear: Int
  public var bytesRead: Double
  public var bytesWritten: Double
  public var powerCycles: Double
  public var hours: Double
  public var unsafeShutdowns: Double
  public var mediaErrors: Double

  public init?(_ bytes: [UInt8]) {
    guard bytes.count >= 192 else { return nil }
    // 128-bit little-endian counters.
    func counter(_ offset: Int) -> Double {
      (0 ..< 16).reversed().reduce(0.0) { $0 * 256 + Double(bytes[offset + $1]) }
    }
    let kelvin = Int(bytes[1]) | Int(bytes[2]) << 8
    criticalWarning = bytes[0]
    temperature = (200 ... 450).contains(kelvin) ? Double(kelvin) - 273 : nil
    spare = Int(bytes[3])
    spareThreshold = Int(bytes[4])
    wear = Int(bytes[5])
    // Data units are thousands of 512-byte blocks.
    bytesRead = counter(32) * 512_000
    bytesWritten = counter(48) * 512_000
    powerCycles = counter(112)
    hours = counter(128)
    unsafeShutdowns = counter(144)
    mediaErrors = counter(160)
    // An empty page is no answer.
    guard hours > 0 || bytesWritten > 0 || spare > 0 else { return nil }
  }
}

/// What a network quality widget measures round trips to. Off until the user picks one: the router
/// needs macOS's Local Network permission, and the internet one sends packets out of the house.
public enum PingTarget: String, Codable, CaseIterable, Sendable {
  case off, router, internet
}

/// ICMP echo packets.
public enum EchoPacket {
  public static func request(id: UInt16, sequence: UInt16) -> [UInt8] {
    var packet: [UInt8] = [8, 0, 0, 0, UInt8(id >> 8), UInt8(id & 0xff), UInt8(sequence >> 8), UInt8(sequence & 0xff)]
    packet += (0 ..< 16).map { UInt8($0) }
    let sum = checksum(packet)
    packet[2] = UInt8(sum >> 8)
    packet[3] = UInt8(sum & 0xff)
    return packet
  }

  public static func checksum(_ bytes: [UInt8]) -> UInt16 {
    var sum: UInt32 = 0
    for i in stride(from: 0, to: bytes.count, by: 2) {
      sum += UInt32(bytes[i]) << 8 | (i + 1 < bytes.count ? UInt32(bytes[i + 1]) : 0)
    }
    while sum >> 16 != 0 { sum = sum & 0xffff + sum >> 16 }
    return ~UInt16(truncatingIfNeeded: sum)
  }

  /// Whether `bytes`, an IPv4 packet as received, answers the request.
  public static func isReply(_ bytes: [UInt8], id: UInt16, sequence: UInt16) -> Bool {
    guard let first = bytes.first, first >> 4 == 4 else { return false }
    let o = Int(first & 0x0f) * 4
    guard bytes.count >= o + 8, bytes[o] == 0 else { return false }
    return UInt16(bytes[o + 4]) << 8 | UInt16(bytes[o + 5]) == id && UInt16(bytes[o + 6]) << 8 | UInt16(bytes[o + 7]) == sequence
  }
}

/// The last round trips to one host; a lost one is nil.
public struct PingHistory: Equatable, Sendable {
  public static let capacity = 120
  public private(set) var samples: [Double?] = []
  /// Whether the host ever answered. Some routers never do, which isn't packet loss.
  public private(set) var hasAnswered = false

  public init() {}

  public mutating func add(_ milliseconds: Double?) {
    if milliseconds != nil { hasAnswered = true }
    samples.append(milliseconds)
    if samples.count > Self.capacity { samples.removeFirst(samples.count - Self.capacity) }
  }

  private var recent: [Double] { samples.suffix(5).compactMap { $0 } }

  /// The middle of the last five round trips, so one slow answer doesn't count as a slow line.
  public var latency: Double? {
    let sorted = recent.sorted()
    return sorted.isEmpty ? nil : sorted[sorted.count / 2]
  }

  /// Average difference between neighbouring round trips of the last minute.
  public var jitter: Double? {
    let recent = samples.suffix(30).compactMap { $0 }
    guard recent.count > 1 else { return nil }
    return zip(recent, recent.dropFirst()).map { abs($0 - $1) }.reduce(0, +) / Double(recent.count - 1)
  }

  /// Share of the last minute's packets that were lost, percent. Nil until there are enough.
  public var loss: Double? {
    let recent = samples.suffix(30)
    guard hasAnswered, recent.count >= 10 else { return nil }
    return Double(recent.filter { $0 == nil }.count) / Double(recent.count) * 100
  }
}

/// What a file in a DiagnosticReports folder stands for.
public enum ProblemReport: String, CaseIterable, Sendable {
  case panic, crash, hang, memoryKill, shutdownStall

  /// Nil for reports about resource use and analytics, which aren't failures.
  public init?(fileName: String) {
    let name = fileName.lowercased()
    if name.hasPrefix("kernel") && name.hasSuffix(".panic") || name.hasPrefix("panic-full") {
      self = .panic
    } else if name.hasPrefix("excuserfault") {
      return nil  // a fault the process survived ("is_simulated")
    } else if name.hasPrefix("jetsamevent") {
      self = .memoryKill
    } else if name.hasSuffix(".shutdownstall") {
      self = .shutdownStall
    } else if name.hasSuffix(".hang") || name.hasSuffix(".spin") {
      self = .hang
    } else if name.hasSuffix(".crash") || name.hasSuffix(".ips") {
      self = .crash
    } else {
      return nil
    }
  }
}

extension ProblemReport {
  /// The app or process a crash or hang report is about: what precedes the date in its name.
  public static func subject(ofFile name: String) -> String? {
    guard let kind = ProblemReport(fileName: name), kind == .crash || kind == .hang,
          let date = name.range(of: #"[-_]\d{4}-\d{2}-\d{2}"#, options: .regularExpression), date.lowerBound > name.startIndex else { return nil }
    return String(name[..<date.lowerBound])
  }
}

/// What the apps list is ordered by.
public enum ActivitySort: String, Codable, CaseIterable, Sendable {
  case cpu, memory, disk, energy
}

/// Names processes the way people know them.
public enum ProcessNaming {
  /// The outermost app a process belongs to ("Google Chrome" for its helpers), from its path.
  public static func app(path: String) -> String? {
    path.split(separator: "/").first { $0.hasSuffix(".app") && $0.count > 4 }.map { String($0.dropLast(4)) }
  }

  /// Tools that install one binary per version are named after it ("…/claude/versions/2.1.3"); the
  /// folder says what they are. Nil for other paths.
  public static func versioned(path: String) -> String? {
    func isVersion(_ s: Substring) -> Bool { s.contains(".") && s.allSatisfy { $0.isNumber || $0 == "." } }
    let parts = path.split(separator: "/")
    guard let last = parts.last, isVersion(last) else { return nil }
    return parts.dropLast().last { !isVersion($0) && !["versions", "bin"].contains($0) }.map(String.init)
  }

  /// "com.apple.WebKit.WebContent" reads better without the reversed domain.
  public static func short(_ name: String) -> String {
    let parts = name.split(separator: ".")
    guard parts.count > 3, ["com", "org", "net", "io"].contains(parts[0]) else { return name }
    return parts.dropFirst(2).joined(separator: " ")
  }
}

public enum ChartScale {
  /// A round upper bound at or above `value`: 1, 2, 2.5 or 5 times a power of ten.
  public static func roundTop(_ value: Double) -> Double {
    guard value > 0, value.isFinite else { return 1 }
    let magnitude = pow(10, floor(log10(value)))
    for step in [1, 2, 2.5, 5, 10] where step * magnitude >= value * 0.999_999 { return step * magnitude }
    return value
  }
}
