import AppKit
import EdgeCore
import Metal
import SwiftUI

/// The sky over a place as it is now, behind the whole dashboard in place of the theme's background.
/// It follows the time every minute and the weather with each forecast, also while it stands still.
struct SkyBackground: View {
  let place: WeatherPlace
  let isLight: Bool
  let isCovered: Bool
  @ObservedObject var model: WeatherModel

  var body: some View {
    let current = model.forecast?.current
    LiveMotion { moves in
      TimelineView(.periodic(from: .now, by: 60)) { context in
        // Until the first forecast arrives, the sky is clear.
        let sky = SkyBackdrop(current?.condition, wind: current?.wind, latitude: place.latitude, longitude: place.longitude, at: context.date)
        ZStack {
          LinearGradient(colors: sky.plain(isLight: isLight).map { Color($0) }, startPoint: .top, endPoint: .bottom)
          SkyDrawing(sky: sky, isLight: isLight, moves: moves, isCovered: isCovered)
        }
      }
    }
    .onAppear { model.retain() }
    .onDisappear { model.release() }
  }
}

private struct SkyDrawing: NSViewRepresentable {
  let sky: SkyBackdrop
  let isLight: Bool
  let moves: Bool
  let isCovered: Bool

  func makeNSView(context: Context) -> SkyBackgroundNSView { SkyBackgroundNSView(sky, isLight: isLight) }

  func updateNSView(_ view: SkyBackgroundNSView, context: Context) {
    view.isCovered = isCovered
    view.show(sky, isLight: isLight, moves: moves)
  }

  static func dismantleNSView(_ view: SkyBackgroundNSView, coordinator: ()) { view.stop() }
}

final class SkyBackgroundNSView: LiveMetalView {
  /// Seconds new weather takes to come.
  private static let change = 8.0

  private var sky: SkyBackdrop
  private var isLight: Bool
  /// The sky when `sky` began to take its place, and when that was.
  private var previous: SkyBackdrop
  private var changed = -SkyBackgroundNSView.change

  init(_ sky: SkyBackdrop, isLight: Bool) {
    self.sky = sky
    self.isLight = isLight
    previous = sky
    super.init(framesPerSecond: sky.weather.framesPerSecond)
    metalLayer.drawableSize = CGSize(width: LiveScene.width, height: LiveScene.height)
    load { try? $0.loadSky() }
  }

  required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

  func show(_ new: SkyBackdrop, isLight: Bool, moves: Bool) {
    var new = new
    // A stroke of lightning would stay.
    if !moves { new.weather.hasLightning = false }
    guard new != sky || isLight != self.isLight || moves != self.moves else { return }
    // With a single frame to be drawn, it has to be the new sky.
    previous = moves && !isCovered ? current : new
    changed = CACurrentMediaTime()
    sky = new
    self.isLight = isLight
    self.moves = moves
    framesPerSecond = max(previous.weather.framesPerSecond, new.weather.framesPerSecond)
    redraw()
  }

  private var current: SkyBackdrop {
    let t = min(max((CACurrentMediaTime() - changed) / Self.change, 0), 1)
    return previous.mixed(with: sky, t * t * (3 - 2 * t))
  }

  override func draw(_ scene: LiveRenderer.Loaded, with renderer: LiveRenderer, at seconds: Double, into target: MTLTexture, commands: MTLCommandBuffer) {
    renderer.draw(scene, current, isLight: isLight, at: seconds, into: target, with: commands)
  }
}
