import Foundation

enum Metric: String, CaseIterable, Codable, Identifiable {
  case cpu = "CPU"
  case memory = "内存"
  case disk = "磁盘"
  case battery = "电池"
  var id: Self { self }
  func interval(lowPower: Bool) -> Double {
    if lowPower {
      switch self {
      case .cpu: return 2
      case .memory: return 5
      case .disk: return 120
      case .battery: return 300
      }
    }
    return switch self {
    case .cpu: 1
    case .memory: 2
    case .disk: 60
    case .battery: 300
    }
  }
}

struct Reading: Sendable, Equatable {
  let fraction: Double
  var detail = ""
}

struct Settings: Codable {
  // Optional so configurations saved before 0.2 decode unchanged.
  private var refreshSeconds: Int?
  static let refreshOptions = [1, 2, 3, 5]
  var rankingSeconds: Int {
    get { refreshSeconds.flatMap { Self.refreshOptions.contains($0) ? $0 : nil } ?? 2 }
    set { refreshSeconds = newValue }
  }
  func rankingInterval(lowPower: Bool) -> Double { lowPower ? 5 : Double(rankingSeconds) }
  func playback(_ requested: Double, lowPower: Bool) -> Double {
    lowPower ? min(1, requested) : requested
  }
  var selected = Metric.cpu
  var reversed: Set<Metric> = [.battery]
  var smooth = true
  var minimum = 0.5
  var maximum = 2.0
  var order = Metric.allCases.map(\.rawValue) + ["CPU Top 3", "内存 Top 3"]
  var hidden: Set<String> = ["CPU Top 3", "内存 Top 3"]
}

struct Engine {
  private(set) var filtered: Double?
  private var previous: Metric?
  mutating func update(_ readings: [Metric: Reading], _ settings: Settings) -> Double {
    let key = settings.selected
    defer { previous = key }
    guard let raw = readings[key]?.fraction, raw.isFinite else {
      filtered = nil
      return settings.minimum
    }
    var x = min(1, max(0, raw))
    if settings.smooth, previous == key, let old = filtered {
      x = old + (x - old) * 0.3
    }
    filtered = x
    return settings.minimum + (settings.maximum - settings.minimum)
      * (settings.reversed.contains(key) ? 1 - x : x)
  }
}

struct Ticks {
  let user, system, idle, nice: UInt32
  func usage(since p: Ticks) -> Double? {
    let busy = Double(user &- p.user) + Double(system &- p.system) + Double(nice &- p.nice)
    let total = busy + Double(idle &- p.idle)
    return total > 0 ? busy / total : nil
  }
}
