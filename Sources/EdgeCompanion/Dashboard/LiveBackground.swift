import AppKit
import EdgeCore
import Metal
import QuartzCore
import SwiftUI

/// What the dashboard stands on: the theme's background, moving if the theme has a live one. It
/// stands still if the user prefers that, here or in macOS's Reduce Motion, and in Low Power Mode.
struct DashboardBackground: View {
  /// Whether the page leaves nothing of it to see but the gaps; it then stands still.
  var isCovered = false
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @State private var isSavingPower = ProcessInfo.processInfo.isLowPowerModeEnabled

  var body: some View {
    let store = ThemeStore.shared, theme = store.palette.theme
    ZStack {
      // Also shows until the live one is ready, and if it can't be drawn.
      ThemeBackground(palette: store.palette)
      if let scene = theme.live, store.isLive, !reduceMotion, !isSavingPower {
        LiveBackground(theme: theme, scene: scene, isCovered: isCovered).id(theme.id)
      }
    }
    .accessibilityHidden(true)
    .onReceive(NotificationCenter.default.publisher(for: .NSProcessInfoPowerStateDidChange).receive(on: RunLoop.main)) { _ in
      isSavingPower = ProcessInfo.processInfo.isLowPowerModeEnabled
    }
  }
}

private struct LiveBackground: NSViewRepresentable {
  let theme: DashboardTheme
  let scene: LiveScene
  let isCovered: Bool

  func makeNSView(context: Context) -> LiveBackgroundNSView {
    let view = LiveBackgroundNSView(theme: theme, scene: scene)
    view.isCovered = isCovered
    return view
  }

  func updateNSView(_ view: LiveBackgroundNSView, context: Context) { view.isCovered = isCovered }

  static func dismantleNSView(_ view: LiveBackgroundNSView, coordinator: ()) { view.stop() }
}

/// Draws a live scene with Metal, only while the dashboard can be seen.
final class LiveBackgroundNSView: NSView, CAMetalDisplayLinkDelegate {
  /// Compiled off the main thread when the first live theme is shown, and kept.
  private static let renderer = Task.detached(priority: .userInitiated) { () -> LiveRenderer? in
    guard let url = Bundle.main.url(forResource: "Live", withExtension: "metal", subdirectory: "Themes"),
          let source = try? String(contentsOf: url, encoding: .utf8), let device = MTLCreateSystemDefaultDevice()
    else { return nil }
    do { return try LiveRenderer(device: device, source: source) } catch {
      NSLog("Live backgrounds can't be drawn: \(error)")
      return nil
    }
  }

  private let scene: LiveScene
  private let metalLayer = CAMetalLayer()
  private var loading: Task<Void, Never>?
  private var drawing: (renderer: LiveRenderer, scene: LiveRenderer.Loaded)?
  private var link: CAMetalDisplayLink?
  private var observer: NSObjectProtocol?
  /// Seconds the scene has moved for. It starts anywhere, so it isn't the same view every morning.
  private var elapsed = Double.random(in: 0 ..< LiveScene.loop)
  private var lastFrame: CFTimeInterval?
  var isCovered = false {
    didSet { if isCovered != oldValue { update() } }
  }

  init(theme: DashboardTheme, scene: LiveScene) {
    self.scene = scene
    super.init(frame: .zero)
    metalLayer.pixelFormat = LiveRenderer.pixelFormat
    metalLayer.colorspace = CGColorSpace(name: CGColorSpace.sRGB)
    metalLayer.drawableSize = CGSize(width: scene.pixelWidth, height: scene.pixelHeight)
    metalLayer.contentsGravity = .resizeAspectFill
    metalLayer.masksToBounds = true
    metalLayer.opacity = 0
    layer = CALayer()
    wantsLayer = true
    layer?.addSublayer(metalLayer)
    observer = NotificationCenter.default.addObserver(forName: .edgeDashboardSuspensionChanged, object: nil, queue: .main) { [weak self] _ in
      self?.update()
    }
    // Already decoded for the background behind this one.
    let image = scene.base == .image
      ? theme.image.flatMap { ThemeImages.image(named: $0, maxPixels: LiveScene.width) }?.cgImage(forProposedRect: nil, context: nil, hints: nil) : nil
    loading = Task { @MainActor [weak self] in
      guard let renderer = await Self.renderer.value else { return }
      let loaded = await Task.detached { try? renderer.load(theme) { image } }.value
      guard let self, let loaded, !Task.isCancelled else { return }
      drawing = (renderer, loaded)
      metalLayer.device = renderer.device
      update()
    }
  }

  required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

  deinit {
    if let observer { NotificationCenter.default.removeObserver(observer) }
  }

  func stop() {
    loading?.cancel()
    drawing = nil
    update()
  }

  override func hitTest(_ point: NSPoint) -> NSView? { nil }

  override func layout() {
    super.layout()
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    metalLayer.frame = bounds
    CATransaction.commit()
  }

  override func viewDidMoveToWindow() {
    super.viewDidMoveToWindow()
    update()
  }

  private func update() {
    guard drawing != nil, window != nil else {
      link?.invalidate()
      link = nil
      return
    }
    if link == nil {
      let new = CAMetalDisplayLink(metalLayer: metalLayer)
      let rate = Float(scene.framesPerSecond)
      new.preferredFrameRateRange = CAFrameRateRange(minimum: rate, maximum: rate, preferred: rate)
      new.delegate = self
      new.add(to: .main, forMode: .common)
      link = new
    }
    // Covered, it still draws its first frame for the gaps.
    let isPaused = TelemetryHub.shared.isSuspended || (isCovered && metalLayer.opacity > 0)
    if isPaused { lastFrame = nil }
    link?.isPaused = isPaused
  }

  func metalDisplayLink(_ link: CAMetalDisplayLink, needsUpdate update: CAMetalDisplayLink.Update) {
    guard let drawing, let commands = drawing.renderer.queue.makeCommandBuffer() else { return }
    let now = update.targetPresentationTimestamp
    // Goes on from where it stopped after a pause.
    if let lastFrame { elapsed += min(max(now - lastFrame, 0), 0.2) }
    lastFrame = now
    if elapsed >= LiveScene.loop { elapsed -= LiveScene.loop }
    drawing.renderer.draw(drawing.scene, at: elapsed, into: update.drawable.texture, with: commands)
    commands.present(update.drawable)
    commands.commit()
    if metalLayer.opacity == 0 {
      CATransaction.begin()
      CATransaction.setAnimationDuration(0.8)
      metalLayer.opacity = 1
      CATransaction.commit()
      if isCovered { self.update() }
    }
  }
}
