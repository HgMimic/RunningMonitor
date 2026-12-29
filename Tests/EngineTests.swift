import AppKit
import Foundation
import Testing

@testable import MonitorCore

@Test func binding() throws {
  var s = Settings()
  s.smooth = false
  var engine = Engine()
  for key in Metric.allCases {
    s.selected = key
    for x in [0.0, 0.25, 0.5, 0.75, 1] {
      for other in [0.0, 1] {
        let readings = Dictionary(
          uniqueKeysWithValues: Metric.allCases.map {
            ($0, Reading(fraction: $0 == key ? x : other))
          })
        let rate = engine.update(readings, s)
        #expect(rate == 0.5 + 1.5 * (key == .battery ? 1 - x : x))
      }
    }
  }
  let copy = try JSONDecoder().decode(Settings.self, from: JSONEncoder().encode(s))
  #expect(copy.selected == .battery && !copy.smooth)
}
@Test func smoothing() {
  var e = Engine()
  var s = Settings()
  #expect(e.update([.cpu: Reading(fraction: -1)], s) == 0.5)
  #expect(e.update([.cpu: Reading(fraction: 2)], s) == 0.95)
  s.selected = .disk
  #expect(e.update([.disk: Reading(fraction: 1)], s) == 2)
  #expect(e.update([:], s) == 0.5)
  #expect(e.update([.disk: Reading(fraction: .nan)], s) == 0.5)
}
@Test func live() async throws {
  let source = Sampler()
  _ = await source.sample(.cpu)
  try await Task.sleep(for: .milliseconds(500))
  for key in Metric.allCases {
    let sample = await source.sample(key)
    print(key.rawValue, sample as Any)
    if key != .battery || sample != nil {
      #expect((0...1).contains(try #require(sample).fraction))
    }
  }
}

@Test func ranking() async throws {
  let source = Ranking()
  let paths = Set(
    await MainActor.run {
      NSWorkspace.shared.runningApplications.compactMap {
        $0.activationPolicy == .regular ? $0.bundleURL?.path : nil
      }
    })
  guard !paths.isEmpty else { return }
  let first = await source.sample(paths)
  try await Task.sleep(for: .seconds(1))
  let second = await source.sample(paths)
  print("ranked", first.count, second.count)
  #expect(first.values.allSatisfy { $0.cpu == nil })
  #expect(second.values.contains { $0.cpu != nil && $0.bytes > 0 })
}

@Test func runnerImport() throws {
  let fm = FileManager.default
  let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
  let frames = root.appendingPathComponent("frames")
  try fm.createDirectory(at: frames, withIntermediateDirectories: true)
  defer { try? fm.removeItem(at: root) }
  let metadata = #"{"type":"color","author":"test","displayName":{"en":"Test","zh-Hans":"测试"}}"#
  try Data(metadata.utf8).write(to: root.appendingPathComponent("metadata.json"))
  var expected = [Data]()
  for i in 0..<12 {
    let bitmap = try #require(
      NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: 40, pixelsHigh: 36, bitsPerSample: 8, samplesPerPixel: 4,
        hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
      ))
    bitmap.bitmapData?[0] = UInt8(i)
    bitmap.bitmapData?[3] = 255
    let bytes = try #require(bitmap.representation(using: .png, properties: [:]))
    expected.append(bytes)
    try bytes.write(to: frames.appendingPathComponent("test-frame-\(i).png"))
  }
  let runner = try Runner.load(root)
  #expect(runner.name == "测试" && runner.color && runner.width == 40)
  #expect(runner.frames == expected)
  let zip = Process()
  zip.currentDirectoryURL = root
  zip.executableURL = URL(fileURLWithPath: "/usr/bin/zip")
  zip.arguments = ["-qr", "test.zip", "metadata.json", "frames"]
  try zip.run()
  zip.waitUntilExit()
  let archived = try Runner.load(root.appendingPathComponent("test.zip"))
  #expect(archived.frames == expected)
  try fm.removeItem(at: frames.appendingPathComponent("test-frame-3.png"))
  #expect(throws: Runner.Failure.self) { try Runner.load(root) }
}

@Test func energyPolicy() throws {
  let old = Data(
    #"{"selected":"内存","reversed":["电池"],"smooth":true,"minimum":0.45,"maximum":2,"order":["内存"],"hidden":[]}"#
      .utf8)
  var s = try JSONDecoder().decode(Settings.self, from: old)
  #expect(s.selected == .memory && s.minimum == 0.45 && s.rankingSeconds == 2)
  for interval in Settings.refreshOptions {
    s.rankingSeconds = interval
    let saved = try JSONDecoder().decode(Settings.self, from: JSONEncoder().encode(s))
    #expect(saved.rankingInterval(lowPower: true) == 5)
    #expect(saved.rankingInterval(lowPower: false) == Double(interval))
  }
  #expect(Metric.allCases.map { $0.interval(lowPower: true) } == [2, 5, 120, 300])
  #expect(Metric.allCases.map { $0.interval(lowPower: false) } == [1, 2, 60, 300])
  #expect(s.playback(2, lowPower: true) == 1)
  #expect(s.playback(0.45, lowPower: true) == 0.45)
  #expect(s.playback(2, lowPower: false) == 2)
}

@Test func bundledRunners() throws {
  let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
    .deletingLastPathComponent().appendingPathComponent("RunningMonitor")
  for (key, count, name) in [("narrow-snake", 15, "像素蛇"), ("square-wave", 30, "方形波形")] {
    let data = try Data(contentsOf: root.appendingPathComponent(key + ".plist"))
    let runner = try PropertyListDecoder().decode(Runner.self, from: data)
    #expect(runner.id == ":" + key)
    #expect(runner.name == name)
    #expect(!runner.color && runner.width == 36 && runner.frames.count == count)
    for frame in runner.frames {
      let bitmap = try #require(NSBitmapImageRep(data: frame))
      #expect(bitmap.pixelsWide == 36 && bitmap.pixelsHigh == 36 && bitmap.hasAlpha)
    }
  }
}
