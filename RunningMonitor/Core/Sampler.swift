import Foundation
import IOKit.ps

actor Sampler {
  private var last: Ticks?
  func reset() { last = nil }
  func sample(_ metric: Metric) -> Reading? {
    switch metric {
    case .cpu:
      var data = host_cpu_load_info()
      guard statistics(&data, HOST_CPU_LOAD_INFO) else { return nil }
      let t = data.cpu_ticks
      let now = Ticks(user: t.0, system: t.1, idle: t.2, nice: t.3)
      defer { last = now }
      guard let last, let value = now.usage(since: last) else { return nil }
      return Reading(fraction: value)
    case .memory:
      var v = vm_statistics64()
      guard statistics(&v, HOST_VM_INFO64) else { return nil }
      let app =
        Double(v.active_count) + Double(v.inactive_count) + Double(v.speculative_count)
        - Double(v.external_page_count) - Double(v.purgeable_count)
      let pages = max(0, app) + Double(v.wire_count) + Double(v.compressor_page_count)
      return capacity(pages * Double(getpagesize()), Double(ProcessInfo.processInfo.physicalMemory))
    case .disk:
      guard
        let values = try? URL(fileURLWithPath: NSHomeDirectory()).resourceValues(
          forKeys: [.volumeTotalCapacityKey, .volumeAvailableCapacityKey]),
        let total = values.volumeTotalCapacity, let free = values.volumeAvailableCapacity
      else { return nil }
      return capacity(Double(total - free), Double(total))
    case .battery: return Self.battery()
    }
  }
  private func statistics<T>(_ data: inout T, _ flavor: Int32) -> Bool {
    let host = mach_host_self()
    defer { mach_port_deallocate(mach_task_self_, host) }
    var count = mach_msg_type_number_t(MemoryLayout<T>.size / MemoryLayout<integer_t>.size)
    return withUnsafeMutablePointer(to: &data) {
      $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
        host_statistics64(host, flavor, $0, &count) == KERN_SUCCESS
      }
    }
  }
  private func capacity(_ used: Double, _ total: Double) -> Reading? {
    guard total > 0 else { return nil }
    let amount = min(total, max(0, used))
    return Reading(
      fraction: amount / total, detail: String(format: "%.1f / %.1f GB", amount / 1e9, total / 1e9))
  }
  static func battery() -> Reading? {
    guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
      let list = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef]
    else { return nil }
    for item in list {
      guard
        let d = IOPSGetPowerSourceDescription(info, item)?.takeUnretainedValue() as? [String: Any],
        d[kIOPSTypeKey] as? String == kIOPSInternalBatteryType,
        let current = d[kIOPSCurrentCapacityKey] as? Double,
        let maximum = d[kIOPSMaxCapacityKey] as? Double, maximum > 0
      else { continue }
      return Reading(
        fraction: current / maximum, detail: d[kIOPSIsChargingKey] as? Bool == true ? "正在充电" : "")
    }
    return nil
  }
}
