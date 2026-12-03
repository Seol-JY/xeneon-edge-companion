import AppKit
import EdgeCore
import Metal
import QuartzCore
import SwiftUI

/// What the dashboard stands on: the sky as it is now if the user wants that, or else the theme's
/// background, moving if the theme has a live one.
struct DashboardBackground: View {
  /// Whether the page leaves nothing of it to see but the gaps; it then stands still.
  var isCovered = false

  var body: some View {
    let store = ThemeStore.shared, theme = store.palette.theme
    ZStack {
      if let place = store.skyPlace {
        // A new identity for another place, so each forecast is released by the view that retained it.
        SkyBackground(place: place, isLight: theme.isLight, isCovered: isCovered, model: .at(place)).id(place)
      } else {
        // Also shows until the live one is ready, and if it can't be drawn.
        ThemeBackground(palette: store.palette)
        if let scene = theme.live {
          LiveMotion { moves in
            if moves { LiveBackground(theme: theme, scene: scene, isCovered: isCovered).id(theme.id) }
          }
        }
      }
    }
    .accessibilityHidden(true)
  }
}

/// Tells its content whether backgrounds may move. They stand still if the user prefers that, here
/// or in macOS's Reduce Motion, and in Low Power Mode.
struct LiveMotion<Content: View>: View {
  @ViewBuilder let content: (_ moves: Bool) -> Content
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @State private var isSavingPower = ProcessInfo.processInfo.isLowPowerModeEnabled

  var body: some View {
    // In a stack, as the content may be empty, and an empty view receives nothing.
    ZStack { content(ThemeStore.shared.isLive && !reduceMotion && !isSavingPower) }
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

/// A theme's live scene.
final class LiveBackgroundNSView: LiveMetalView {
  init(theme: DashboardTheme, scene: LiveScene) {
    super.init(framesPerSecond: scene.framesPerSecond)
    metalLayer.drawableSize = CGSize(width: scene.pixelWidth, height: scene.pixelHeight)
    // Already decoded for the background behind this one.
    let image = scene.base == .image
      ? theme.image.flatMap { ThemeImages.image(named: $0, maxPixels: LiveScene.width) }?.cgImage(forProposedRect: nil, context: nil, hints: nil) : nil
    load { try? $0.load(theme) { image } }
  }

  required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

  override func draw(_ scene: LiveRenderer.Loaded, with renderer: LiveRenderer, at seconds: Double, into target: MTLTexture, commands: MTLCommandBuffer) {
    renderer.draw(scene, at: seconds, into: target, with: commands)
  }
}

/// Draws with Metal, only while the dashboard can be seen. Subclasses call `load` and override `draw`.
class LiveMetalView: CardMaskedView, CAMetalDisplayLinkDelegate {
  /// Compiled off the main thread when something live is first shown, and kept.
  private static let renderer = Task.detached(priority: .userInitiated) { () -> LiveRenderer? in
    guard let folder = Bundle.main.resourceURL?.appendingPathComponent("Themes"),
          let source = try? LiveRenderer.source(in: folder), let device = MTLCreateSystemDefaultDevice()
    else { return nil }
    do { return try LiveRenderer(device: device, source: source) } catch {
      NSLog("Live backgrounds can't be drawn: \(error)")
      return nil
    }
  }

  let metalLayer = CAMetalLayer()
  var framesPerSecond: Int { didSet { if framesPerSecond != oldValue { setRate() } } }
  /// Otherwise it is drawn once, and again after `redraw`.
  var moves = true
  private var needsFrame = true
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

  init(framesPerSecond: Int) {
    self.framesPerSecond = framesPerSecond
    super.init(frame: .zero)
    metalLayer.pixelFormat = LiveRenderer.pixelFormat
    metalLayer.colorspace = CGColorSpace(name: CGColorSpace.sRGB)
    metalLayer.contentsGravity = .resizeAspectFill
    metalLayer.masksToBounds = true
    metalLayer.opacity = 0
    layer?.addSublayer(metalLayer)
    observer = NotificationCenter.default.addObserver(forName: .edgeDashboardSuspensionChanged, object: nil, queue: .main) { [weak self] _ in
      self?.update()
    }
  }

  required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

  deinit {
    if let observer { NotificationCenter.default.removeObserver(observer) }
  }

  /// `prepare` runs off the main thread.
  final func load(_ prepare: @escaping @Sendable (LiveRenderer) -> LiveRenderer.Loaded?) {
    loading = Task { @MainActor [weak self] in
      guard let renderer = await Self.renderer.value else { return }
      let loaded = await Task.detached { prepare(renderer) }.value
      guard let self, let loaded, !Task.isCancelled else { return }
      drawing = (renderer, loaded)
      metalLayer.device = renderer.device
      update()
    }
  }

  func draw(_ scene: LiveRenderer.Loaded, with renderer: LiveRenderer, at seconds: Double, into target: MTLTexture, commands: MTLCommandBuffer) {}

  final func redraw() {
    needsFrame = true
    update()
  }

  final func stop() {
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

  private func setRate() {
    let rate = Float(framesPerSecond)
    link?.preferredFrameRateRange = CAFrameRateRange(minimum: rate, maximum: rate, preferred: rate)
  }

  private func update() {
    guard drawing != nil, window != nil else {
      link?.invalidate()
      link = nil
      return
    }
    if link == nil {
      let new = CAMetalDisplayLink(metalLayer: metalLayer)
      link = new
      setRate()
      new.delegate = self
      new.add(to: .main, forMode: .common)
    }
    // Covered, it still draws its first frame for the gaps, and another after `redraw`.
    let isPaused = TelemetryHub.shared.isSuspended || ((isCovered || !moves) && !needsFrame)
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
    draw(drawing.scene, with: drawing.renderer, at: elapsed, into: update.drawable.texture, commands: commands)
    commands.present(update.drawable)
    commands.commit()
    if metalLayer.opacity == 0 {
      CATransaction.begin()
      CATransaction.setAnimationDuration(0.8)
      metalLayer.opacity = 1
      CATransaction.commit()
    }
    needsFrame = false
    if isCovered || !moves { self.update() }
  }
}
