import AppKit
import EdgeCore
import Metal
import SwiftUI

/// The sky over a place as it is now, filling the weather widget's card: rain and snow fall, clouds
/// drift, and the sun and moon go their way. It stands still when the dashboard's backgrounds do.
struct WeatherSky: View {
  let place: WeatherPlace
  let current: WeatherForecast.Current

  var body: some View {
    LiveMotion { moves in
      // The light changes between forecasts, too.
      TimelineView(.periodic(from: .now, by: 60)) { context in
        let scene = WeatherScene(current.condition, wind: current.wind, latitude: place.latitude, longitude: place.longitude, at: context.date)
        ZStack {
          LinearGradient(colors: scene.plainSky.map { Color($0) }, startPoint: .top, endPoint: .bottom)
          WeatherSkyDrawing(scene: scene, moves: moves, corners: Theme.cardFrame.corners)
        }
      }
    }
    .allowsHitTesting(false)
    .accessibilityHidden(true)
  }
}

private struct WeatherSkyDrawing: NSViewRepresentable {
  let scene: WeatherScene
  let moves: Bool
  let corners: CardFrame.Corners

  func makeNSView(context: Context) -> WeatherSkyNSView { WeatherSkyNSView(scene) }

  func updateNSView(_ view: WeatherSkyNSView, context: Context) {
    view.corners = corners
    view.show(scene, moves: moves)
  }

  static func dismantleNSView(_ view: WeatherSkyNSView, coordinator: ()) { view.stop() }
}

final class WeatherSkyNSView: LiveMetalView {
  private var scene: WeatherScene

  init(_ scene: WeatherScene) {
    self.scene = scene
    super.init(framesPerSecond: scene.framesPerSecond)
    load { try? $0.loadWeather() }
  }

  required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

  func show(_ scene: WeatherScene, moves: Bool) {
    var scene = scene
    // A stroke of lightning would stay.
    if !moves { scene.hasLightning = false }
    guard scene != self.scene || moves != self.moves else { return }
    self.scene = scene
    framesPerSecond = scene.framesPerSecond
    self.moves = moves
    redraw()
  }

  override func layout() {
    super.layout()
    let scale = window?.backingScaleFactor ?? 1
    let size = CGSize(width: (bounds.width * scale).rounded(), height: (bounds.height * scale).rounded())
    guard size.width > 0, size.height > 0, size != metalLayer.drawableSize else { return }
    metalLayer.drawableSize = size
    redraw()
  }

  override func draw(_ sky: LiveRenderer.Loaded, with renderer: LiveRenderer, at seconds: Double, into target: MTLTexture, commands: MTLCommandBuffer) {
    renderer.draw(sky, scene, size: bounds.size, at: seconds, into: target, with: commands)
  }
}
