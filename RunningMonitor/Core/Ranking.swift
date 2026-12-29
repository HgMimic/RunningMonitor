import Darwin
import Foundation

struct Usage: Sendable {
  var cpu: Double?
  var bytes: UInt64 = 0
}

actor Ranking {
  private struct Snapshot {
    let start: UInt64
    let ticks: UInt64
    let time: UInt64
  }
  private var last = [Int32: Snapshot]()
  func sample(_ paths: Set<String>) -> [String: Usage] {
    var result = [String: Usage]()
    var next = [Int32: Snapshot]()
    let size = proc_listpids(UInt32(PROC_UID_ONLY), getuid(), nil, 0)
    guard size > 0 else { return [:] }
    var pids = [Int32](repeating: 0, count: Int(size) / 4 + 64)
    let n = pids.withUnsafeMutableBytes {
      proc_listpids(UInt32(PROC_UID_ONLY), getuid(), $0.baseAddress, Int32($0.count))
    }
    var buffer = [UInt8](repeating: 0, count: 4096)
    for pid in pids.prefix(max(0, Int(n) / 4)) where pid > 0 {
      let length = proc_pidpath(pid, &buffer, 4096)
      guard length > 0 else { continue }
      let path = String(decoding: buffer.prefix(Int(length)), as: UTF8.self)
      guard let end = path.range(of: ".app/")?.upperBound else { continue }
      let app = String(path[..<path.index(before: end)])
      guard paths.contains(app) else { continue }
      var info = rusage_info_v2()
      let code = withUnsafeMutablePointer(to: &info) {
        $0.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) {
          proc_pid_rusage(pid, RUSAGE_INFO_V2, $0)
        }
      }
      guard code == 0 else { continue }
      let current = Snapshot(
        start: info.ri_proc_start_abstime, ticks: info.ri_user_time + info.ri_system_time,
        time: mach_absolute_time())
      next[pid] = current
      var usage = result[app, default: Usage()]
      usage.bytes += info.ri_phys_footprint
      if let prev = last[pid], current.start == prev.start, current.time > prev.time,
        current.ticks >= prev.ticks
      {
        usage.cpu =
          (usage.cpu ?? 0) + 100 * Double(current.ticks - prev.ticks)
          / Double(current.time - prev.time)
      }
      result[app] = usage
    }
    last = next
    return result
  }
}
