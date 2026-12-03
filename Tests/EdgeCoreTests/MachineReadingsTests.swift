import Foundation
import Testing
@testable import EdgeCore

@Suite struct MachineReadingsTests {
  private func table(_ frequencies: [UInt32]) -> Data {
    var data = Data()
    for f in frequencies {
      withUnsafeBytes(of: f.littleEndian) { data.append(contentsOf: $0) }
      withUnsafeBytes(of: UInt32(800).littleEndian) { data.append(contentsOf: $0) }
    }
    return data
  }

  @Test func clockTablesInEitherUnit() {
    #expect(ClockTable.megahertz(table([600_000_000, 2_064_000_000])) == [600, 2064])
    #expect(ClockTable.megahertz(table([900_000, 2_892_000])) == [900, 2892])
    #expect(ClockTable.megahertz(table([0, 338_000_000])) == [338])
    #expect(ClockTable.megahertz(Data([1, 2, 3])).isEmpty)
    // A slice doesn't start at index 0.
    #expect(ClockTable.megahertz((Data([9]) + table([900_000])).dropFirst()) == [900])
  }

  @Test func implausibleTables() {
    #expect(!ClockTable.isPlausible([72, 60, 44]))
    #expect(!ClockTable.isPlausible([]))
    #expect(ClockTable.isPlausible([900, 2892]))
  }

  @Test func averageClockIgnoresIdleTime() throws {
    var tally = ClockTally()
    #expect(tally.clock == nil && tally.busy == nil)
    let added = tally.add([("IDLE", 50), ("V0P1", 25), ("V1P0", 25)], clocks: [1000, 3000])
    #expect(added)
    #expect(tally.clock == 2000)
    #expect(tally.busy == 0.5)
    let mismatched = tally.add([("IDLE", 50), ("V0P1", 25)], clocks: [1000, 3000])
    #expect(!mismatched)
    #expect(tally.clock == 2000)
    let off = tally.add([("OFF", 100), ("P1", 0), ("P2", 0)], clocks: [1000, 3000])
    #expect(off)
    #expect(tally.clock == 2000)
    #expect(tally.busy == 0.25)
  }

  @Test func smartLog() throws {
    var page = [UInt8](repeating: 0, count: 512)
    #expect(SMARTLog(page) == nil)
    #expect(SMARTLog([1, 2]) == nil)
    page[1] = 0x3d; page[2] = 0x01  // 317 K
    page[3] = 100; page[4] = 99; page[5] = 1
    page[48] = 0x10; page[49] = 0x27  // 10 000 units
    page[128] = 42
    let log = try #require(SMARTLog(page))
    #expect(log.temperature == 44)
    #expect(log.wear == 1 && log.spare == 100 && log.spareThreshold == 99)
    #expect(log.bytesWritten == 5_120_000_000)
    #expect(log.hours == 42)
  }

  @Test func echoPackets() {
    let request = EchoPacket.request(id: 0x1234, sequence: 7)
    #expect(request.count == 24 && request[0] == 8)
    // The checksum of a packet including its checksum is zero.
    #expect(EchoPacket.checksum(request) == 0)
    var reply = [UInt8](repeating: 0, count: 20) + request
    reply[0] = 0x45
    reply[20] = 0
    #expect(EchoPacket.isReply(reply, id: 0x1234, sequence: 7))
    #expect(!EchoPacket.isReply(reply, id: 0x1234, sequence: 8))
    #expect(!EchoPacket.isReply(reply, id: 1, sequence: 7))
    reply[20] = 3  // unreachable
    #expect(!EchoPacket.isReply(reply, id: 0x1234, sequence: 7))
    #expect(!EchoPacket.isReply([0x45], id: 0x1234, sequence: 7))
    #expect(!EchoPacket.isReply([], id: 0x1234, sequence: 7))
  }

  @Test func pingStatistics() {
    var history = PingHistory()
    for _ in 0 ..< 20 { history.add(nil) }
    // A host that never answers isn't losing packets.
    #expect(history.loss == nil && history.latency == nil)
    for i in 0 ..< 30 { history.add(i % 2 == 0 ? 10 : 12) }
    #expect(history.loss == 0)
    #expect(history.jitter == 2)
    history.add(500)
    #expect(history.latency == 12)
    for _ in 0 ..< 3 { history.add(nil) }
    #expect(abs((history.loss ?? 0) - 10) < 0.001)
    for _ in 0 ..< 200 { history.add(1) }
    #expect(history.samples.count == PingHistory.capacity)
  }

  @Test func problemReports() {
    #expect(ProblemReport(fileName: "Safari-2026-12-01-101010.ips") == .crash)
    #expect(ProblemReport(fileName: "JetsamEvent-2026-12-01-201803.ips") == .memoryKill)
    #expect(ProblemReport(fileName: "panic-full-2026-12-01-201803.0002.ips") == .panic)
    #expect(ProblemReport(fileName: "Kernel_2026-12-01-201803_Mac.panic") == .panic)
    #expect(ProblemReport(fileName: "shutdown_stall_2026-12-01-122443_Mac.shutdownStall") == .shutdownStall)
    #expect(ProblemReport(fileName: "App_2026-12-01-122443_Mac.hang") == .hang)
    #expect(ProblemReport(fileName: "mds_stores_2026-12-01-122147_Mac.cpu_resource.diag") == nil)
    #expect(ProblemReport(fileName: "Retired") == nil)
    #expect(ProblemReport(fileName: "ExcUserFault_textunderstandingd-2026-12-02-175108.ips") == nil)
    #expect(ProblemReport.subject(ofFile: "swift-frontend-2026-12-02-162250.ips") == "swift-frontend")
    #expect(ProblemReport.subject(ofFile: "My App_2026-12-01-122443_Mac.hang") == "My App")
    #expect(ProblemReport.subject(ofFile: "JetsamEvent-2026-12-01-201803.ips") == nil)
    #expect(ProblemReport.subject(ofFile: "odd.ips") == nil)
  }

  @Test func processNames() {
    #expect(ProcessNaming.app(path: "/Applications/Google Chrome.app/Contents/Frameworks/X.framework/Helpers/Google Chrome Helper.app/Contents/MacOS/Google Chrome Helper") == "Google Chrome")
    #expect(ProcessNaming.app(path: "/usr/libexec/xpcproxy") == nil)
    #expect(ProcessNaming.app(path: "/odd/.app/x") == nil)
    #expect(ProcessNaming.short("com.apple.WebKit.WebContent") == "WebKit WebContent")
    #expect(ProcessNaming.short("com.apple.dock") == "com.apple.dock")
    #expect(ProcessNaming.versioned(path: "/Users/me/.local/share/claude/versions/2.1.335") == "claude")
    #expect(ProcessNaming.versioned(path: "/opt/tool/1.2/bin/tool") == nil)
  }

  @Test func roundTops() {
    #expect(ChartScale.roundTop(0) == 1)
    #expect(ChartScale.roundTop(3) == 5)
    #expect(ChartScale.roundTop(21) == 25)
    #expect(ChartScale.roundTop(100) == 100)
    #expect(ChartScale.roundTop(130) == 200)
    #expect(abs(ChartScale.roundTop(0.7) - 1) < 1e-9)
  }
}
