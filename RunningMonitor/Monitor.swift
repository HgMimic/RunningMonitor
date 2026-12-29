import AppKit
import IOKit.ps
import Observation

@MainActor @Observable
final class Monitor {
  let library = Library()
  var lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
  @objc func powerChanged() {
    let active = ProcessInfo.processInfo.isLowPowerModeEnabled
    guard active != lowPower else { return }
    lowPower = active
    restart(keepSample: true)
  }
  var settings =
    (UserDefaults.standard.data(forKey: "settings").flatMap {
      try? JSONDecoder().decode(Settings.self, from: $0)
    }) ?? Settings()
  {
    didSet {
      if !CommandLine.arguments.contains("--verify") && !CommandLine.arguments.contains("--inspect")
      {
        UserDefaults.standard.set(try? JSONEncoder().encode(settings), forKey: "settings")
      }
      restart()
    }
  }
  var mock = false {
    didSet {
      if !mock && !hasBattery && settings.selected == .battery { settings.selected = .cpu }
      restart()
    }
  }
  var demo: [Metric: Double] = [.cpu: 0.2, .memory: 0.8, .disk: 0.5, .battery: 0.1]
  var visible = false { didSet { restart(keepSample: true) } }
  var hasBattery = Sampler.battery() != nil
  var readings = [Metric: Reading]()
  var clock: (() -> Double)?
  var speed = 0.5
  var engine = Engine()
  var onSpeed: ((Double, String) -> Void)?
  private let sampler = Sampler()
  @ObservationIgnored private var task: Task<Void, Never>?
  @ObservationIgnored private var power: CFRunLoopSource?
  func start() {
    NotificationCenter.default.addObserver(
      self, selector: #selector(powerChanged), name: .NSProcessInfoPowerStateDidChange, object: nil)
    if !hasBattery && settings.selected == .battery { settings.selected = .cpu }
    power = IOPSNotificationCreateRunLoopSource(
      { context in
        guard let context else { return }
        MainActor.assumeIsolated {
          let m = Unmanaged<Monitor>.fromOpaque(context).takeUnretainedValue()
          if !m.mock && (m.visible || m.settings.selected == .battery) {
            let reading = Sampler.battery()
            guard reading != m.readings[.battery] else { return }
            m.readings[.battery] = reading
            if m.settings.selected == .battery { m.reschedule(keepSample: true) }
          }
        }
      }, Unmanaged.passUnretained(self).toOpaque())?.takeRetainedValue()
    if let power { CFRunLoopAddSource(CFRunLoopGetMain(), power, .commonModes) }
    restart()
  }
  func setDemo(_ key: Metric, _ x: Double) {
    demo[key] = x
    readings[key] = Reading(fraction: x)
    if key == settings.selected { reschedule(keepSample: true) }
  }
  struct Row: Identifiable, Equatable {
    let id: String
    let value: String
  }
  struct Identity {
    let name: String
    let icon: NSImage
  }
  @ObservationIgnored private var cache = [String: Identity]()
  func identity(_ path: String) -> Identity {
    if let item = cache[path] { return item }
    let item = Identity(
      name: FileManager.default.displayName(atPath: path),
      icon: NSWorkspace.shared.icon(forFile: path))
    cache[path] = item
    return item
  }
  var cpuRows = [Row]()
  var memoryRows = [Row]()
  private func publish(_ sample: [String: Usage]) {
    func top(cpu: Bool) -> [Row] {
      let values = sample.compactMapValues { cpu ? $0.cpu : Double($0.bytes) }
      return values.sorted { $0.value == $1.value ? $0.key < $1.key : $0.value > $1.value }.prefix(
        3
      ).map {
        Row(
          id: $0.key,
          value: cpu
            ? String(format: "%.1f%%", $0.value)
            : ByteCountFormatter.string(fromByteCount: Int64($0.value), countStyle: .memory))
      }
    }
    if !settings.hidden.contains("CPU Top 3") {
      let next = top(cpu: true)
      if cpuRows != next { cpuRows = next }
    }
    if !settings.hidden.contains("内存 Top 3") {
      let next = top(cpu: false)
      if memoryRows != next { memoryRows = next }
    }
    cache = cache.filter { sample[$0.key] != nil }
  }
  var rankStatus = "采样中…"
  @ObservationIgnored private var rankingTask: Task<Void, Never>?
  func sleep() {
    task?.cancel()
    rankingTask?.cancel()
  }
  private func updateRankings() {
    rankingTask?.cancel()
    cpuRows = []
    memoryRows = []
    if !visible { cache.removeAll() }
    rankStatus = "采样中…"
    guard visible,
      settings.order.contains(where: { $0.hasSuffix("Top 3") && !settings.hidden.contains($0) })
    else { return }
    rankingTask = Task {
      let source = Ranking()
      var first = true
      while !Task.isCancelled {
        let paths = Set(
          NSWorkspace.shared.runningApplications.compactMap {
            $0.activationPolicy == .regular ? $0.bundleURL?.path : nil
          })
        let sample = await source.sample(paths)
        guard !Task.isCancelled else { return }
        publish(sample)
        if !first && rankStatus == "采样中…" { rankStatus = "暂无可读取的应用" }
        first = false
        try? await Task.sleep(
          for: .seconds(settings.rankingInterval(lowPower: lowPower)), tolerance: .milliseconds(100)
        )
      }
    }
  }
  func restart(keepSample: Bool = false) {
    updateRankings()
    reschedule(keepSample: keepSample)
  }
  private func reschedule(keepSample: Bool) {
    task?.cancel()
    if !keepSample { engine = Engine() }
    if mock && !keepSample {
      readings = demo.mapValues { Reading(fraction: $0) }
      apply()
    }
    task = Task {
      var due = [Metric: Double]()
      if keepSample && !mock {
        due[settings.selected] =
          ProcessInfo.processInfo.systemUptime
          + min(1, settings.selected.interval(lowPower: lowPower))
      } else if !mock {
        await sampler.reset()
        guard !Task.isCancelled else { return }
        readings = [:]
      }
      while !Task.isCancelled {
        let now = ProcessInfo.processInfo.systemUptime
        let key = settings.selected
        if !mock {
          for k in [key]
            + Metric.allCases.filter({
              $0 != key && visible && !settings.hidden.contains($0.rawValue)
            })
          {
            guard now >= due[k, default: 0] else { continue }
            let r = await sampler.sample(k)
            guard !Task.isCancelled else { return }
            if readings[k] != r { readings[k] = r }
            due[k] = now + k.interval(lowPower: lowPower)
          }
        }
        apply()
        let smoothing =
          settings.smooth && abs((engine.filtered ?? 0) - (readings[key]?.fraction ?? 0)) > 0.001
        let next =
          due.values.min().map { max(0.01, $0 - ProcessInfo.processInfo.systemUptime) } ?? 300
        let delay = smoothing ? min(next, lowPower ? 2 : 1) : next
        try? await Task.sleep(for: .seconds(delay), tolerance: .milliseconds(50))
      }
    }
  }
  func apply() {
    let next = settings.playback(engine.update(readings, settings), lowPower: lowPower)
    if speed != next { speed = next }
    let key = settings.selected
    let value = readings[key].map { String(format: "%.1f%%", $0.fraction * 100) } ?? "—"
    onSpeed?(speed, key.rawValue + " " + value)
  }
}
