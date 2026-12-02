import AppKit
import EdgeCore
import SwiftUI

/// Which widget is turned over to its settings. A two-second hold on a widget turns it, and another
/// hold on its settings, or Done, turns it back.
final class WidgetFlip: ObservableObject {
  static let shared = WidgetFlip()

  @Published private(set) var slotID: UUID?
  /// The page on screen and the size of its grid, which sits `Theme.padding` inside the dashboard.
  private var page = DashboardPage(slots: [])
  private var gridSize: CGSize = .zero

  private static let turn = Animation.easeInOut(duration: 0.5)

  /// Room for the settings whatever the widget's own size: a single cell is too small for fingers.
  static func settingsPlacement(of p: EdgeCore.GridLayout.Placement) -> EdgeCore.GridLayout.Placement { p.grown(to: .large) }

  func show(_ page: DashboardPage, gridSize: CGSize) {
    self.page = page
    self.gridSize = gridSize
    // Moved to another page, removed, or the page was turned.
    if let slotID, !page.slots.contains(where: { $0.id == slotID }) { close() }
  }

  /// A hold at `point`, in the dashboard's top-left coordinates. False when no widget is there.
  func hold(at point: CGPoint) -> Bool {
    if covers(point) {
      close()
      return true
    }
    guard let slot = placements.first(where: { frame($0.placement).contains(point) })?.slot else { return false }
    // The terminal would go on taking what is typed behind its settings.
    if slot.kind == .terminal { Self.releaseKeyboard() }
    withAnimation(Self.turn) { slotID = slot.id }
    return true
  }

  func close() {
    guard slotID != nil else { return }
    if Self.panel?.firstResponder is NSTextView { Self.releaseKeyboard() }
    withAnimation(Self.turn) { slotID = nil }
  }

  /// Whether the open settings are at `point`, in the dashboard's top-left coordinates.
  func covers(_ point: CGPoint) -> Bool {
    guard let slotID, let open = placements.first(where: { $0.slot.id == slotID }) else { return false }
    return frame(Self.settingsPlacement(of: open.placement)).contains(point)
  }

  private var placements: [(slot: WidgetSlot, placement: EdgeCore.GridLayout.Placement)] {
    (EdgeCore.GridLayout.pack(page.slots.map(\.size)) ?? []).map { (page.slots[$0.index], $0) }
  }

  private func frame(_ p: EdgeCore.GridLayout.Placement) -> CGRect {
    EdgeCore.GridLayout.Cells(in: gridSize, gap: Theme.gap).frame(p).offsetBy(dx: Theme.padding, dy: Theme.padding)
  }

  // MARK: Keyboard

  private static var panel: NSWindow? { NSApp.windows.first { $0 is KioskPanel } }

  /// Typing goes to the dashboard without activating the app, as for the terminal.
  static func takeKeyboard() { panel?.makeKey() }

  static func releaseKeyboard() {
    guard let panel, panel.isKeyWindow else { return }
    panel.makeFirstResponder(nil)
    panel.resignKey()
  }
}

/// One side of a turning card: rotated about its vertical axis and gone once it faces away.
struct CardSide: ViewModifier, Animatable {
  /// Degrees; 0 faces the viewer.
  var angle: Double
  var anchor: UnitPoint = .center

  var animatableData: Double {
    get { angle }
    set { angle = newValue }
  }

  func body(content: Content) -> some View {
    content
      .opacity(abs(angle) < 90 ? 1 : 0)
      .rotation3DEffect(.degrees(angle), axis: (x: 0, y: 1, z: 0), anchor: anchor, perspective: 0.2)
  }
}

/// The settings side, which grows out of the widget's own frame while it turns to face the viewer.
/// Its content is already offset to `settings`, so it turns about that frame's centre, not its own.
private struct SettingsSideTurn: ViewModifier, Animatable {
  /// 0 is the back of the widget, 1 the settings in place.
  var progress: Double
  let widget: CGRect
  let settings: CGRect

  var animatableData: Double {
    get { progress }
    set { progress = newValue }
  }

  func body(content: Content) -> some View {
    let center = UnitPoint(x: settings.midX / max(settings.width, 1), y: settings.midY / max(settings.height, 1))
    content
      .modifier(CardSide(angle: (progress - 1) * 180, anchor: center))
      .scaleEffect(x: between(widget.width / max(settings.width, 1), 1), y: between(widget.height / max(settings.height, 1), 1), anchor: center)
      .offset(x: between(widget.midX - settings.midX, 0), y: between(widget.midY - settings.midY, 0))
  }

  private func between(_ a: CGFloat, _ b: CGFloat) -> CGFloat { a + (b - a) * progress }
}

extension AnyTransition {
  static func settingsSide(widget: CGRect, settings: CGRect) -> AnyTransition {
    .modifier(active: SettingsSideTurn(progress: 0, widget: widget, settings: settings),
              identity: SettingsSideTurn(progress: 1, widget: widget, settings: settings))
  }
}
