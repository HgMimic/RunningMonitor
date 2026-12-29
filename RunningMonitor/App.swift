import SwiftUI

@main
struct RunningMonitorApp: App {
  @NSApplicationDelegateAdaptor(Delegate.self) var delegate
  var body: some Scene { SwiftUI.Settings { EmptyView() } }
}

@MainActor
final class Delegate: NSObject, NSApplicationDelegate, NSPopoverDelegate, NSWindowDelegate {
  private let model = Monitor()
  private let pop = NSPopover()
  private var item: NSStatusItem!
  private var window: NSWindow?
  private let runnerView = RunnerView(frame: CGRect(x: 3, y: 1, width: 26, height: 20))
  func applicationDidFinishLaunching(_ notification: Notification) {
    item = NSStatusBar.system.statusItem(withLength: 32)
    let button = item.button!
    button.addSubview(runnerView)
    model.library.changed = { [weak self] runner in
      guard let self else { return }
      let width = max(26, CGFloat(runner.width) / 2)
      item.length = width + 6
      runnerView.frame = CGRect(x: 3, y: 1, width: width, height: 20)
      runnerView.show(runner)
    }
    model.library.changed?(model.library.current)
    button.setAccessibilityLabel("Running Monitor")
    button.target = self
    button.action = #selector(toggle)
    pop.behavior = .transient
    pop.delegate = self
    model.onSpeed = { [weak self] speed, tip in
      self?.runnerView.play(speed)
      if self?.item.button?.toolTip != tip { self?.item.button?.toolTip = tip }
    }
    let center = NSWorkspace.shared.notificationCenter
    center.addObserver(
      self, selector: #selector(sleep), name: NSWorkspace.willSleepNotification, object: nil)
    center.addObserver(
      self, selector: #selector(wake), name: NSWorkspace.didWakeNotification, object: nil)
    model.clock = { [weak self] in self?.runnerView.cycles ?? 0 }
    model.start()
    #if DEBUG
      if CommandLine.arguments.contains("--inspect") {
        Task {
          model.settings = Settings()
          model.mock = true
          try? await Task.sleep(for: .seconds(1))
          toggle()
          var ids = Set<ObjectIdentifier>()
          for _ in 0..<120 {
            if let id = runnerView.frameID { ids.insert(id) }
            try? await Task.sleep(for: .milliseconds(20))
          }
          print("distinct frames", ids.count)
          if let appearance = runnerView.window?.effectiveAppearance {
            appearance.performAsCurrentDrawingAppearance {
              print(
                "menu tint", appearance.name.rawValue, "label", NSColor.labelColor.cgColor.alpha,
                "rendered", runnerView.layer?.backgroundColor?.alpha as Any)
            }
          }
          if let view = pop.contentViewController?.view,
            let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds)
          {
            view.cacheDisplay(in: view.bounds, to: rep)
            try? rep.representation(using: .png, properties: [:])?.write(
              to: URL(fileURLWithPath: ".build/panel.png"))
          }
          model.mock = false
          try? await Task.sleep(for: .seconds(2))
          print("base panel", pop.contentSize)
          model.settings.hidden = []
          try? await Task.sleep(for: .seconds(3))
          print(
            "panel", pop.isShown, model.cpuRows.count, model.memoryRows.count, pop.contentSize,
            pop.contentViewController!.view.bounds)
          preferences()
          try? await Task.sleep(for: .seconds(1))
          print("settings", window?.isVisible as Any)
          if let view = window?.contentView,
            let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds)
          {
            view.cacheDisplay(in: view.bounds, to: rep)
            try? rep.representation(using: .png, properties: [:])?.write(
              to: URL(fileURLWithPath: ".build/settings.png"))
          }
          NSApp.terminate(nil)
        }
      }
      if CommandLine.arguments.contains("--verify") { verify() }
    #endif
  }
  @objc func sleep() {
    model.sleep()
    runnerView.play(0)
  }
  @objc func wake() { model.restart() }
  @objc func toggle() {
    if pop.isShown {
      pop.performClose(nil)
      return
    }
    model.visible = true
    pop.contentViewController = NSHostingController(
      rootView: Dashboard(m: model) { [weak self] in self?.preferences() }
        .onGeometryChange(for: CGSize.self) {
          $0.size
        } action: { [weak self] size in
          if size.height > 0 { self?.pop.contentSize = size }
        })
    pop.contentSize = pop.contentViewController!.view.fittingSize
    pop.show(relativeTo: item.button!.bounds, of: item.button!, preferredEdge: .minY)
  }
  func popoverDidClose(_ notification: Notification) {
    pop.contentViewController = nil
    model.visible = false
  }
  func windowWillClose(_ notification: Notification) { window = nil }
  func preferences() {
    pop.performClose(nil)
    if window == nil {
      let w = NSWindow(contentViewController: NSHostingController(rootView: Preferences(m: model)))
      w.delegate = self
      w.title = "Running Monitor · 设置"
      w.isReleasedWhenClosed = false
      w.center()
      window = w
    }
    NSApp.activate(ignoringOtherApps: true)
    window?.makeKeyAndOrderFront(nil)
  }
  #if DEBUG
    func verify() {
      Task {
        model.settings = Settings()
        model.mock = true
        model.settings.smooth = false
        for k in Metric.allCases {
          model.settings.selected = k
          let start = runnerView.cycles
          let time = CACurrentMediaTime()
          try? await Task.sleep(for: .seconds(20))
          let count = runnerView.cycles - start
          let rate = count / (CACurrentMediaTime() - time)
          print(k.rawValue, model.speed, count, rate)
          precondition(abs(rate - model.speed) < 0.05)
        }
        NSApp.terminate(nil)
      }
    }
  #endif
}
