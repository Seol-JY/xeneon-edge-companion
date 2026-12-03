import Darwin
import EdgeCore
import Foundation
import Observation

/// Round trips to one host every two seconds, with unprivileged ICMP, while someone is watching and
/// the dashboard is visible.
@MainActor @Observable final class PingProbe {
  private static let probes: [PingTarget: PingProbe] = [.router: PingProbe(.router), .internet: PingProbe(.internet)]
  static func of(_ target: PingTarget) -> PingProbe? { probes[target] }

  private(set) var history = PingHistory()
  /// Whether there is a host to ask: there is no router while offline.
  private(set) var hasHost = true

  @ObservationIgnored private let target: PingTarget
  @ObservationIgnored private var users = 0
  @ObservationIgnored private var timer: Timer?
  @ObservationIgnored private var isWaiting = false
  @ObservationIgnored private let pinger = Pinger()

  private init(_ target: PingTarget) { self.target = target }

  func retain() {
    users += 1
    guard timer == nil else { return }
    let t = Timer(timeInterval: 2, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.ping() } }
    t.tolerance = 0.3
    RunLoop.main.add(t, forMode: .common)
    timer = t
    ping()
  }

  func release() {
    users = max(users - 1, 0)
    guard users == 0 else { return }
    timer?.invalidate()
    timer = nil
  }

  private func ping() {
    guard !isWaiting, !TelemetryHub.shared.isSuspended else { return }
    isWaiting = true
    pinger.ping(target) { [weak self] result in
      DispatchQueue.main.async {
        MainActor.assumeIsolated {
          guard let self else { return }
          self.isWaiting = false
          self.update(\.hasHost, result != .noHost)
          switch result {
          case .noHost: break
          case .lost: self.history.add(nil)
          case let .answered(ms): self.history.add(ms)
          }
        }
      }
    }
  }
}

/// Sends the packets. Its own queue waits for the answers, so the telemetry queue doesn't.
private final class Pinger: @unchecked Sendable {
  enum Result: Equatable { case noHost, lost, answered(Double) }

  private let queue = DispatchQueue(label: "EdgeCompanion.ping", qos: .userInitiated)
  private let id = UInt16.random(in: 1 ... .max)
  private var sequence: UInt16 = 0

  func ping(_ target: PingTarget, done: @escaping @Sendable (Result) -> Void) {
    queue.async { done(self.ping(target)) }
  }

  private func ping(_ target: PingTarget) -> Result {
    // Cloudflare's public resolver, which answers pings.
    guard let host = target == .router ? Self.router() : in_addr(s_addr: inet_addr("1.1.1.1")) else { return .noHost }
    let fd = socket(AF_INET, SOCK_DGRAM, IPPROTO_ICMP)
    guard fd >= 0 else { return .lost }
    defer { close(fd) }
    var address = sockaddr_in()
    address.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
    address.sin_family = sa_family_t(AF_INET)
    address.sin_addr = host
    sequence &+= 1
    let packet = EchoPacket.request(id: id, sequence: sequence)
    let start = DispatchTime.now().uptimeNanoseconds
    let sent = withUnsafePointer(to: &address) {
      $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { sendto(fd, packet, packet.count, 0, $0, socklen_t(MemoryLayout<sockaddr_in>.size)) }
    }
    guard sent == packet.count else { return .lost }
    var buffer = [UInt8](repeating: 0, count: 512)
    while true {
      let waited = Double(DispatchTime.now().uptimeNanoseconds - start) / 1e9
      let left = 1.5 - waited
      guard left > 0.001 else { return .lost }
      var timeout = timeval(tv_sec: Int(left), tv_usec: Int32((left - floor(left)) * 1e6))
      setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &timeout, socklen_t(MemoryLayout<timeval>.size))
      let n = recv(fd, &buffer, buffer.count, 0)
      guard n > 0 else { return .lost }
      if EchoPacket.isReply(Array(buffer.prefix(n)), id: id, sequence: sequence) {
        return .answered(Double(DispatchTime.now().uptimeNanoseconds - start) / 1e6)
      }
    }
  }

  /// The IPv4 default gateway from the routing table.
  private static func router() -> in_addr? {
    var mib: [Int32] = [CTL_NET, PF_ROUTE, 0, AF_INET, NET_RT_FLAGS, RTF_GATEWAY]
    var size = 0
    guard sysctl(&mib, u_int(mib.count), nil, &size, nil, 0) == 0, size > 0 else { return nil }
    var buffer = [UInt8](repeating: 0, count: size)
    guard sysctl(&mib, u_int(mib.count), &buffer, &size, nil, 0) == 0 else { return nil }
    return buffer.withUnsafeBytes { raw in
      var offset = 0
      while offset + MemoryLayout<rt_msghdr>.size <= size {
        let header = raw.loadUnaligned(fromByteOffset: offset, as: rt_msghdr.self)
        guard header.rtm_msglen > 0 else { return nil }
        let end = min(offset + Int(header.rtm_msglen), size)
        // The destination, then the gateway; each takes its own length, rounded up to 4 bytes.
        var p = offset + MemoryLayout<rt_msghdr>.size
        var destination: in_addr_t?
        for bit in [RTA_DST, RTA_GATEWAY] where header.rtm_addrs & bit != 0 && p + MemoryLayout<sockaddr_in>.size <= end {
          if raw[p + 1] == UInt8(AF_INET) {
            let found = raw.loadUnaligned(fromByteOffset: p, as: sockaddr_in.self).sin_addr
            if bit == RTA_DST { destination = found.s_addr } else if destination == 0 { return found }
          }
          p += raw[p] > 0 ? (Int(raw[p]) + 3) & ~3 : 4
        }
        offset += Int(header.rtm_msglen)
      }
      return nil
    }
  }
}
