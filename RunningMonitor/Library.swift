import SwiftUI
import UniformTypeIdentifiers

@MainActor @Observable
final class Library {
  static let defaultID = ":narrow-snake"
  static let presets: [Runner] = ["narrow-snake", "square-wave"].map { key in
    guard let url = Bundle.main.url(forResource: key, withExtension: "plist"),
      let data = try? Data(contentsOf: url),
      let runner = try? PropertyListDecoder().decode(Runner.self, from: data)
    else { preconditionFailure("Missing bundled animation: " + key) }
    return runner
  }
  private static func matchingPreset(_ item: Runner) -> Runner? {
    presets.first { $0.frames == item.frames && $0.color == item.color }
  }
  private let folder = URL.applicationSupportDirectory.appending(
    path: "RunningMonitor/Runners", directoryHint: .isDirectory)
  private(set) var items: [Runner] = []
  var selected = UserDefaults.standard.string(forKey: "runner") ?? Library.defaultID {
    didSet {
      UserDefaults.standard.set(selected, forKey: "runner")
      changed?(current)
    }
  }
  var current: Runner {
    Self.presets.first { $0.id == selected } ?? items.first { $0.id == selected } ?? Self.presets[0]
  }
  var isImported: Bool { items.contains { $0.id == selected } }
  var changed: ((Runner) -> Void)?
  var loading = false
  var message = ""
  init() {
    let files =
      (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil))
      ?? []
    items = files.filter { $0.pathExtension == "plist" }.compactMap {
      try? PropertyListDecoder().decode(Runner.self, from: Data(contentsOf: $0))
    }.sorted { $0.name < $1.name }
    // Previous versions could have imported either bundled ZIP.
    for item in items where item.id == selected {
      if let preset = Self.matchingPreset(item) { selected = preset.id }
    }
    items.removeAll { Self.matchingPreset($0) != nil }
    if current.id != selected { selected = Self.defaultID }
  }
  func choose() {
    let panel = NSOpenPanel()
    panel.canChooseDirectories = true
    panel.allowedContentTypes = [.zip, .folder]
    panel.prompt = "导入"
    panel.message = "选择 Runner Gallery 的 ZIP 或解压后的动画文件夹"
    guard panel.runModal() == .OK, let url = panel.url else { return }
    Task { await install(url) }
  }
  func install(_ url: URL) async {
    loading = true
    defer { loading = false }
    do {
      let runner = try await Task.detached(priority: .userInitiated) { try Runner.load(url) }.value
      if let preset = Self.matchingPreset(runner) {
        selected = preset.id
        return
      }
      try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
      try PropertyListEncoder().encode(runner).write(
        to: folder.appendingPathComponent(runner.id + ".plist"), options: .atomic)
      items.removeAll { $0.id == runner.id }
      items.append(runner)
      selected = runner.id
    } catch { message = error.localizedDescription }
  }
  func remove() {
    guard isImported else { return }
    let runner = current
    do {
      try FileManager.default.removeItem(at: folder.appendingPathComponent(runner.id + ".plist"))
      selected = Self.defaultID
      items.removeAll { $0.id == runner.id }
    } catch { message = error.localizedDescription }
  }
}

struct RunnerPicker: View {
  @Bindable var library: Library
  @State private var confirm = false
  var body: some View {
    Picker("动画造型", selection: $library.selected) {
      ForEach(Library.presets) { item in Text(item.name).tag(item.id) }
      if !library.items.isEmpty { Divider() }
      ForEach(library.items) { item in Text(item.name).tag(item.id) }
    }
    HStack {
      Button(library.loading ? "导入中…" : "导入动画…") { library.choose() }.disabled(library.loading)
      Link(
        "Runner Gallery ↗", destination: URL(string: "https://runcat-dev.github.io/RunnerGallery/")!
      )
      Spacer()
      Text(library.current.author).font(.caption).foregroundStyle(.secondary).lineLimit(1)
      if library.isImported {
        Button {
          confirm = true
        } label: {
          Image(systemName: "trash")
        }.help("移除当前造型")
      }
    }
    .alert("移除当前动画？", isPresented: $confirm) {
      Button("取消", role: .cancel) {}
      Button("移除", role: .destructive) { library.remove() }
    } message: {
      Text("仅移除本机导入的副本，保留原文件。")
    }
    .alert(
      "导入或移除失败",
      isPresented: Binding(
        get: { !library.message.isEmpty }, set: { if !$0 { library.message = "" } })
    ) {
      Button("好") { library.message = "" }
    } message: {
      Text(library.message)
    }
  }
}
