import AppKit
import EdgeCore
import SwiftUI

/// The alarm of a widget with a reading past its limit: the whole card flashes in the level's colour
/// until tapped, then only its edge stays lit.
struct AlarmEdge: View {
  let slotID: UUID

  var body: some View {
    if let state = AlarmCenter.shared.summary(slotID) {
      AlarmGlow(color: NSColor(state.level.color), period: state.isAcknowledged ? nil : state.level == .critical ? 0.5 : 0.8)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
  }
}

/// Drawn and animated by Core Animation, so the window server does the flashing and the app doesn't
/// redraw anything meanwhile.
private struct AlarmGlow: NSViewRepresentable {
  let color: NSColor
  /// Seconds from bright to dim; nil lights only the edge, steadily.
  let period: Double?

  func makeNSView(context: Context) -> GlowView { GlowView() }

  func updateNSView(_ view: GlowView, context: Context) { view.show(color: color, period: period) }

  final class GlowView: NSView {
    /// Colours the whole card while it flashes, thin enough to read through.
    private let fill = CAShapeLayer()
    /// Ever narrower strokes, whose sum fades towards the middle of the card.
    private let glow = (0 ..< 5).map { _ in CAShapeLayer() }
    private let line = CAShapeLayer()
    private var period: Double?

    override init(frame: NSRect) {
      super.init(frame: frame)
      wantsLayer = true
      layer?.addSublayer(fill)
      // Strokes are centred on the edge and clipped to the card, so half their width shows.
      for (i, stroke) in (glow + [line]).enumerated() {
        stroke.fillColor = nil
        stroke.lineWidth = CGFloat(26 - i * 4)
        layer?.addSublayer(stroke)
      }
      layer?.masksToBounds = true
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    override var isFlipped: Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    func show(color: NSColor, period: Double?) {
      for stroke in glow { stroke.strokeColor = color.withAlphaComponent(0.11).cgColor }
      line.strokeColor = color.cgColor
      fill.fillColor = color.withAlphaComponent(0.34).cgColor
      fill.isHidden = period == nil
      guard period != self.period || layer?.animation(forKey: "pulse") == nil else { return }
      self.period = period
      pulse()
    }

    override func layout() {
      super.layout()
      CATransaction.begin()
      CATransaction.setDisableActions(true)
      let path = RoundedRectangle(cornerRadius: Theme.cornerRadius, style: .continuous).path(in: bounds).cgPath
      let mask = CAShapeLayer()
      mask.path = path
      layer?.mask = mask
      for sublayer in [fill] + glow + [line] {
        sublayer.frame = bounds
        sublayer.path = path
      }
      CATransaction.commit()
    }

    /// Layers lose their animations when the view leaves its window, as when a page is turned.
    override func viewDidMoveToWindow() {
      super.viewDidMoveToWindow()
      pulse()
    }

    private func pulse() {
      layer?.removeAnimation(forKey: "pulse")
      guard let period, window != nil, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else { return }
      let animation = CABasicAnimation(keyPath: "opacity")
      animation.fromValue = 1
      animation.toValue = 0.08
      animation.duration = period
      animation.autoreverses = true
      animation.repeatCount = .infinity
      animation.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
      layer?.add(animation, forKey: "pulse")
    }
  }
}

/// Announces a crossed limit across the top while the widget's page isn't showing. A tap turns to it.
struct AlarmBanner: View {
  /// The widgets on the page that is showing.
  let visible: [WidgetSlot]
  let open: (UUID) -> Void
  @State private var shown: AlarmCenter.Announcement?
  @State private var hideWork: DispatchWorkItem?

  private static let duration: TimeInterval = 8

  var body: some View {
    ZStack(alignment: .top) {
      if let shown {
        Button {
          open(shown.slotID)
          hide()
        } label: {
          HStack(spacing: 14) {
            Image(systemName: shown.level.symbol).font(.system(size: 24, weight: .bold)).foregroundStyle(shown.level.color)
            Text(shown.level.title).font(Theme.text(22, weight: .bold)).foregroundStyle(Theme.textPrimary)
            Text(shown.text).font(Theme.text(22, weight: .medium)).foregroundStyle(Theme.textPrimary)
            Text(shown.kind.title).font(Theme.text(18, weight: .medium)).foregroundStyle(Theme.textSecondary)
            Image(systemName: "chevron.right").font(.system(size: 16, weight: .bold)).foregroundStyle(Theme.textTertiary)
          }
          .lineLimit(1)
          .padding(.horizontal, 26)
          .frame(height: 64)
          .background(Capsule().fill(Theme.card))
          .overlay(Capsule().strokeBorder(shown.level.color, lineWidth: 2))
          .shadow(color: .black.opacity(0.4), radius: 18, y: 6)
          .contentShape(Capsule())
        }
        .buttonStyle(PressableStyle())
        .padding(.top, 22)
        .transition(.move(edge: .top).combined(with: .opacity))
      }
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    .onChange(of: AlarmCenter.shared.announcement) { _, next in
      guard let next, !visible.contains(where: { $0.id == next.slotID }) else { return }
      show(next)
    }
    .onDisappear { hideWork?.cancel() }
  }

  private func show(_ next: AlarmCenter.Announcement) {
    withAnimation(.spring(response: 0.42, dampingFraction: 0.84)) { shown = next }
    hideWork?.cancel()
    let work = DispatchWorkItem { hide() }
    hideWork = work
    DispatchQueue.main.asyncAfter(deadline: .now() + Self.duration, execute: work)
  }

  private func hide() {
    hideWork?.cancel()
    hideWork = nil
    withAnimation(.easeInOut(duration: 0.3)) { shown = nil }
  }
}
