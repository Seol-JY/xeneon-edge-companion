import Darwin
import EdgeCore
import Foundation
import IOKit

// Volumes from getfsstat (never blocks on an unreachable server) every 30 s, and the internal
// drive's SMART log every 5 minutes through IOKit's NVMe SMART plug-in, which needs no privileges.

final class StorageReader: TelemetryReader {
  private let model: StorageModel

  init(model: StorageModel) { self.model = model }

  func reset() {}
  func deactivate() {}

  func sample(tick: Int, now: UInt64) {
    guard tick % 30 == 0 else { return }
    let volumes = Self.volumes()
    let smart = tick % 300 == 0 ? Self.smartLog() : nil
    let model = self.model
    publishOnMain {
      model.update(\.volumes, volumes)
      if let smart { model.update(\.smart, smart) }
    }
  }

  private static func volumes() -> [StorageVolume] {
    var result: [StorageVolume] = []
    let root = try? URL(fileURLWithPath: "/").resourceValues(forKeys: [
      .volumeAvailableCapacityForImportantUsageKey, .volumeTotalCapacityKey, .volumeLocalizedNameKey,
    ])
    if let total = root?.volumeTotalCapacity, total > 0 {
      result.append(StorageVolume(path: "/", name: root?.volumeLocalizedName ?? "/", total: UInt64(total),
                                  free: UInt64(max(0, root?.volumeAvailableCapacityForImportantUsage ?? 0)), isLocal: true))
    }
    let count = getfsstat(nil, 0, MNT_NOWAIT)
    guard count > 0 else { return result }
    var mounts = Array(repeating: statfs(), count: Int(count) + 4)
    let filled = getfsstat(&mounts, Int32(mounts.count * MemoryLayout<statfs>.stride), MNT_NOWAIT)
    for var fs in mounts.prefix(Int(max(filled, 0))) {
      let path = withUnsafeBytes(of: &fs.f_mntonname) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
      // Finder's own rule, less disk images and other read-only volumes, which are always full.
      guard path.hasPrefix("/Volumes/"), fs.f_flags & UInt32(MNT_DONTBROWSE | MNT_RDONLY) == 0, fs.f_blocks > 0 else { continue }
      let block = UInt64(fs.f_bsize)
      result.append(StorageVolume(path: path, name: (path as NSString).lastPathComponent, total: fs.f_blocks * block,
                                  free: fs.f_bavail * block, isLocal: fs.f_flags & UInt32(MNT_LOCAL) != 0))
    }
    return result
  }

  // MARK: SMART

  private static func uuid(_ text: String) -> CFUUID { CFUUIDCreateFromString(nil, text as CFString) }
  // From IOKit/storage/nvme/NVMeSMARTLibExternal.h and IOKit/IOCFPlugIn.h, which Swift can't import.
  private static let userClient = uuid("AA0FA6F9-C2D6-457F-B10B-59A13253292F")
  private static let interface = uuid("CCD1DB19-FD9A-4DAF-BF95-12454B230AB6")
  private static let plugIn = uuid("C244E858-109C-11D4-91D4-0050E4C6426F")

  private static func smartLog() -> SMARTLog? {
    var iterator: io_iterator_t = 0
    let matching = ["IOPropertyMatch": ["NVMe SMART Capable": true]] as CFDictionary
    guard IOServiceGetMatchingServices(kIOMainPortDefault, matching, &iterator) == KERN_SUCCESS else { return nil }
    defer { IOObjectRelease(iterator) }
    while case let service = IOIteratorNext(iterator), service != 0 {
      defer { IOObjectRelease(service) }
      if let log = smartLog(of: service) { return log }
    }
    return nil
  }

  private static func smartLog(of service: io_service_t) -> SMARTLog? {
    var plug: UnsafeMutablePointer<UnsafeMutablePointer<IOCFPlugInInterface>?>?
    var score: Int32 = 0
    guard IOCreatePlugInInterfaceForService(service, userClient, plugIn, &plug, &score) == KERN_SUCCESS,
          let plug, let functions = plug.pointee else { return nil }
    defer { IODestroyPlugInInterface(plug) }
    var raw: LPVOID?
    guard functions.pointee.QueryInterface(plug, CFUUIDGetUUIDBytes(interface), &raw) == 0, let raw else { return nil }
    // IONVMeSMARTInterface: four pointers (reserved, QueryInterface, AddRef, Release), two 16-bit
    // versions padded to 8 bytes, then SMARTReadData.
    typealias ReleaseFunction = @convention(c) (UnsafeMutableRawPointer) -> UInt32
    typealias ReadFunction = @convention(c) (UnsafeMutableRawPointer, UnsafeMutableRawPointer) -> IOReturn
    let table = raw.assumingMemoryBound(to: UnsafeRawPointer.self).pointee
    let word = MemoryLayout<UnsafeRawPointer>.size
    let release = unsafeBitCast(table.load(fromByteOffset: 3 * word, as: UnsafeRawPointer.self), to: ReleaseFunction.self)
    let read = unsafeBitCast(table.load(fromByteOffset: 5 * word, as: UnsafeRawPointer.self), to: ReadFunction.self)
    defer { _ = release(raw) }
    var page = [UInt8](repeating: 0, count: 512)
    guard page.withUnsafeMutableBytes({ read(raw, $0.baseAddress!) }) == kIOReturnSuccess else { return nil }
    return SMARTLog(page)
  }
}
