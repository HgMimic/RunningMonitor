import AppKit

@MainActor
final class RunnerView: NSView {
  private let strip = CALayer()
  private var color = false
  override init(frame: CGRect) {
    super.init(frame: frame)
    wantsLayer = true
  }
  func show(_ runner: Runner) {
    let frames =
      runner.frames.compactMap { data -> CGImage? in
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        return CGImageSourceCreateImageAtIndex(source, 0, nil)
      }
    guard !frames.isEmpty else { return }
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    defer { CATransaction.commit() }
    layer?.mask = nil
    strip.removeFromSuperlayer()
    color = runner.color
    let w = CGFloat(runner.width) / 2
    let h: CGFloat = 18
    strip.frame = CGRect(x: (bounds.width - w) / 2, y: (bounds.height - h) / 2, width: w, height: h)
    if color { layer?.addSublayer(strip) } else { layer?.mask = strip }
    recolor()
    strip.contents = frames[0]
    let loop = CAKeyframeAnimation(keyPath: "contents")
    loop.values = frames
    loop.duration = 1
    loop.calculationMode = .discrete
    loop.repeatCount = .infinity
    strip.add(loop, forKey: "stride")
  }
  required init?(coder: NSCoder) { fatalError() }
  override func hitTest(_ point: NSPoint) -> NSView? { nil }
  override func viewDidMoveToWindow() {
    super.viewDidMoveToWindow()
    recolor()
  }
  override func viewDidChangeEffectiveAppearance() {
    super.viewDidChangeEffectiveAppearance()
    recolor()
  }
  private func recolor() {
    // The frame mask already supplies edge transparency. Label colors fade it a second time.
    let appearance = window?.effectiveAppearance ?? effectiveAppearance
    appearance.performAsCurrentDrawingAppearance {
      layer?.backgroundColor = color ? nil : NSColor.textColor.cgColor
    }
  }
  #if DEBUG
    var frameID: ObjectIdentifier? {
      guard let contents = strip.presentation()?.contents else { return nil }
      return ObjectIdentifier(contents as AnyObject)
    }
  #endif
  var cycles: Double { strip.convertTime(CACurrentMediaTime(), from: nil) }
  func play(_ rate: Double) {
    guard strip.speed != Float(rate) else { return }
    let now = CACurrentMediaTime()
    let phase = strip.convertTime(now, from: nil)
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    strip.beginTime = layer!.convertTime(now, from: nil)
    strip.timeOffset = phase
    strip.speed = Float(rate)
    CATransaction.commit()
  }
}
