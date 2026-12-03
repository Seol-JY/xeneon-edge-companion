import Darwin
import EdgeCore
import Foundation

// CPU, memory, disk and energy from proc_pid_rusage, every 5 s, added up per app. Processes of other
// users return EPERM and are skipped; the process and thread totals cover everything.

final class ProcessReader: TelemetryReader {
  private struct Counters {
    var cpu: UInt64  // ns
    var disk: UInt64
    var energy: UInt64  // nJ
    var memory: UInt64
  }

  private let model: ProcessModel
  private var previous: [Int32: Counters] = [:]
  private var previousTime: UInt64 = 0
  private var names: [Int32: String] = [:]
  private var pids = [Int32](repeating: 0, count: 2048)
  private let timebase: (numer: UInt64, denom: UInt64) = {
    var tb = mach_timebase_info_data_t()
    mach_timebase_info(&tb)
    return (UInt64(tb.numer), UInt64(max(tb.denom, 1)))
  }()

  /// Rows kept per list: what the largest widget can show.
  private static let limit = 20

  init(model: ProcessModel) { self.model = model }

  func reset() { previous = [:]; previousTime = 0 }
  func deactivate() { previous = [:]; previousTime = 0; names = [:] }

  func sample(tick: Int, now: UInt64) {
    // Baseline at activation, a first result 2 s later, then every 5 s.
    guard tick % 5 == 0 || tick == 2 else { return }
    let totals = Self.totals()
    let activity = measure(now: now)
    var lists: [[AppActivity]] = []
    var watts = 0.0
    if let activity {
      func top(_ value: (AppActivity) -> Double, above floor: Double) -> [AppActivity] {
        Array(activity.filter { value($0) > floor }.sorted { value($0) > value($1) }.prefix(Self.limit))
      }
      lists = [top({ $0.cpu }, above: 0.0005), top({ Double($0.memory) }, above: 0),
               top({ $0.disk }, above: 1000), top({ $0.watts }, above: 0.0005)]
      watts = activity.reduce(0) { $0 + $1.watts }
      names = names.filter { previous[$0.key] != nil }
    }
    let model = self.model
    publishOnMain {
      model.update(\.processCount, totals?.processes)
      model.update(\.threadCount, totals?.threads)
      guard lists.count == 4 else { return }
      model.update(\.byCPU, lists[0])
      model.update(\.byMemory, lists[1])
      model.update(\.byDisk, lists[2])
      model.update(\.byEnergy, lists[3])
      model.update(\.totalWatts, watts)
      model.update(\.isMeasured, true)
    }
  }

  private func measure(now: UInt64) -> [AppActivity]? {
    var count = Int(proc_listallpids(&pids, Int32(pids.count * MemoryLayout<Int32>.size)))
    if count >= pids.count {  // grow and retry once
      pids = [Int32](repeating: 0, count: count * 2)
      count = Int(proc_listallpids(&pids, Int32(pids.count * MemoryLayout<Int32>.size)))
    }
    guard count > 0 else { return nil }
    var current: [Int32: Counters] = [:]
    current.reserveCapacity(count)
    var info = rusage_info_v6()
    for pid in pids.prefix(count) where pid > 0 {
      let rc = withUnsafeMutablePointer(to: &info) {
        $0.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) { proc_pid_rusage(pid, RUSAGE_INFO_V6, $0) }
      }
      guard rc == 0 else { continue }
      // ri_*_time is in mach absolute time units on Apple silicon.
      current[pid] = Counters(cpu: (info.ri_user_time &+ info.ri_system_time) &* timebase.numer / timebase.denom,
                              disk: info.ri_diskio_bytesread &+ info.ri_diskio_byteswritten,
                              energy: info.ri_energy_nj, memory: info.ri_phys_footprint)
    }
    defer { previous = current; previousTime = now }
    guard previousTime != 0, now > previousTime else { return nil }
    let dt = seconds(from: previousTime, to: now)
    var apps: [String: AppActivity] = [:]
    for (pid, c) in current {
      guard let p = previous[pid] else { continue }
      // A process id can be reused, which makes counters go back.
      func rate(_ a: UInt64, _ b: UInt64) -> Double { b > a ? Double(b - a) / dt : 0 }
      let name = name(of: pid)
      var app = apps[name] ?? AppActivity(name: name, processes: 0, cpu: 0, memory: 0, disk: 0, watts: 0)
      app.processes += 1
      app.cpu += rate(p.cpu, c.cpu) / 1e9
      app.memory += c.memory
      app.disk += rate(p.disk, c.disk)
      app.watts += rate(p.energy, c.energy) / 1e9
      apps[name] = app
    }
    return Array(apps.values)
  }

  private static func totals() -> (processes: Int, threads: Int)? {
    var set = processor_set_name_t()
    guard processor_set_default(mach_host_self(), &set) == KERN_SUCCESS else { return nil }
    defer { mach_port_deallocate(mach_task_self_, set) }
    var info = processor_set_load_info()
    var count = mach_msg_type_number_t(MemoryLayout<processor_set_load_info>.size / MemoryLayout<integer_t>.size)
    let kr = withUnsafeMutablePointer(to: &info) {
      $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { processor_set_statistics(set, PROCESSOR_SET_LOAD_INFO, $0, &count) }
    }
    return kr == KERN_SUCCESS ? (Int(info.task_count), Int(info.thread_count)) : nil
  }

  private func name(of pid: Int32) -> String {
    if let n = names[pid] { return n }
    let n = Self.processName(pid)
    names[pid] = n
    return n
  }

  private static func processName(_ pid: Int32) -> String {
    var buffer = [CChar](repeating: 0, count: 4 * Int(MAXPATHLEN))
    let path = proc_pidpath(pid, &buffer, UInt32(buffer.count)) > 0 ? String(cString: buffer) : ""
    if let app = ProcessNaming.app(path: path) ?? ProcessNaming.versioned(path: path) { return app }
    if proc_name(pid, &buffer, UInt32(buffer.count)) > 0 {
      let name = String(cString: buffer)
      if !name.isEmpty { return ProcessNaming.short(name) }
    }
    let name = (path as NSString).lastPathComponent
    return name.isEmpty ? "pid \(pid)" : name
  }
}
