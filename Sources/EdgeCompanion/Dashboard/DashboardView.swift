import EdgeCore
import SwiftUI

extension Notification.Name {
  /// Posted with a `DashboardSwipe` when a horizontal swipe lands on the dashboard.
  static let edgeDashboardSwipe = Notification.Name("EdgeDashboardSwipe")
  /// Posted with the start point (dashboard top-left coordinates) of an upward swipe.
  static let edgeDashboardSwipeUp = Notification.Name("EdgeDashboardSwipeUp")
}

struct DashboardSwipe {
  /// +1 next page, -1 previous.
  var step: Int
  /// Where the swipe started, in the dashboard's top-left coordinates.
  var start: CGPoint
}

/// Swipeable dashboard pages, including an optional full-height terminal widget.
struct DashboardView: View {
  @ObservedObject var store: SettingsStore
  @ObservedObject var terminal: TerminalSession
  @State private var page = 0
  @State private var forward = true
  /// The page dots appear only briefly after a page change, so they never sit over content.
  @State private var showDots = false
  @State private var hideDots: DispatchWorkItem?

  var body: some View {
    let s = store.settings
    GeometryReader { geo in
      pages(s, width: geo.size.width)
    }
    .overlay { NotificationOverlay() }
    .background(Theme.background)
    .preferredColorScheme(.dark)
    .onAppear { terminal.configure(fontSize: s.terminalFontSize, useTmux: s.terminalUseTmux) }
    .onChange(of: s.terminalFontSize) { _, size in terminal.configure(fontSize: size, useTmux: s.terminalUseTmux) }
    .onReceive(NotificationCenter.default.publisher(for: .edgeDashboardSwipe)) { note in
      guard let swipe = note.object as? DashboardSwipe else { return }
      // A widget with its own pages takes the swipe; otherwise turn the dashboard page.
      if !TilePager.shared.handleSwipe(step: swipe.step, at: swipe.start) {
        go(to: page + swipe.step, count: s.pages.count)
      }
    }
  }

  @ViewBuilder
  private func pages(_ s: AppSettings, width: CGFloat) -> some View {
    let count = s.pages.count
    let current = min(page, max(count - 1, 0))
    ZStack {
      if count > 0 {
        PageGrid(page: s.pages[current])
          .padding(Theme.padding)
          .frame(width: width)
          .compositingGroup()
          .id(s.pages[current].id)
          .transition(.asymmetric(
            insertion: .move(edge: forward ? .trailing : .leading),
            removal: .move(edge: forward ? .leading : .trailing)))
      }
    }
    // Clip only the sliding pages; the dots sit in the padding below them.
    .clipped()
    .overlay(alignment: .bottom) {
      if count > 1, showDots {
        PageDots(count: count, current: current) { go(to: $0, count: count) }
          .padding(.horizontal, 10).padding(.vertical, 3)
          .background(Capsule().fill(Color.black.opacity(0.55)))
          .padding(.bottom, 1)
          .transition(.opacity)
      }
    }
  }

  private func go(to target: Int, count: Int) {
    guard count > 0 else { return }
    let next = min(max(target, 0), count - 1)
    guard next != page else { return }
    forward = next > page
    // Commit the new direction before removing the old page, which owns its previous transition.
    DispatchQueue.main.async {
      withAnimation(.easeInOut(duration: 0.28)) {
        page = next
        showDots = true
      }
    }
    hideDots?.cancel()
    let work = DispatchWorkItem { withAnimation(.easeOut(duration: 0.3)) { showDots = false } }
    hideDots = work
    DispatchQueue.main.asyncAfter(deadline: .now() + 1.5, execute: work)
  }

}

/// One page: widgets on the 8 × 2 grid. Every cell gets an exact frame, so a value changing
/// inside a widget never makes the rest of the page lay out again.
struct PageGrid: View {
  let page: DashboardPage
  @ObservedObject private var flip = WidgetFlip.shared

  var body: some View {
    GeometryReader { geo in
      let cells = GridLayout.Cells(in: geo.size, gap: Theme.gap)
      let placements = GridLayout.pack(page.slots.map(\.size)) ?? []
      ZStack(alignment: .topLeading) {
        ForEach(placements, id: \.index) { p in
          let frame = cells.frame(p)
          let turned = page.slots[p.index].id == flip.slotID
          WidgetHost(slot: page.slots[p.index])
            .frame(width: floor(frame.width), height: floor(frame.height))
            .clipped()
            // Turned over, the widget stays in place behind its settings, so it keeps its state.
            .modifier(CardSide(angle: turned ? 180 : 0))
            .allowsHitTesting(!turned)
            .offset(x: floor(frame.minX), y: floor(frame.minY))
            .zIndex(turned ? 1 : 0)
        }
        if let p = placements.first(where: { page.slots[$0.index].id == flip.slotID }) {
          let slot = page.slots[p.index]
          let frame = cells.frame(WidgetFlip.settingsPlacement(of: p))
          WidgetSettingsSide(slot: slot)
            .frame(width: floor(frame.width), height: floor(frame.height))
            .offset(x: floor(frame.minX), y: floor(frame.minY))
            .id(slot.id)
            .transition(.settingsSide(widget: cells.frame(p), settings: frame))
            .zIndex(2)
        }
      }
      .frame(width: geo.size.width, height: geo.size.height, alignment: .topLeading)
      .onAppear { flip.show(page, gridSize: geo.size) }
      .onChange(of: page) { _, page in flip.show(page, gridSize: geo.size) }
      .onChange(of: geo.size) { _, size in flip.show(page, gridSize: size) }
    }
  }
}

struct PageDots: View {
  let count: Int
  let current: Int
  let select: (Int) -> Void

  var body: some View {
    HStack(spacing: 8) {
      ForEach(0 ..< count, id: \.self) { i in
        Capsule()
          .fill(i == current ? Theme.textSecondary : Theme.track)
          .frame(width: i == current ? 18 : 7, height: 7)
          .contentShape(Rectangle().inset(by: -8))
          .onTapGesture { select(i) }
      }
    }
  }
}

struct WidgetHost: View {
  let slot: WidgetSlot

  var body: some View {
    switch slot.kind {
    case .terminal: TerminalCard(session: TerminalSession.shared)
    case .clock: ClockWidget(id: slot.id, size: slot.size)
    case .launcher: LauncherWidget(items: SettingsStore.shared.settings.launcherItems)
    case .aiUsage: UsageWidget()
    case .timer: TimerWidget()
    case .volume: VolumeWidget(id: slot.id)
    case .sleep: SleepWidget()
    case .discord: DiscordWidget(id: slot.id)
    case .homeTemperature: HomeTemperatureWidget()
    case .web: WebWidget()
    case .media: MediaWidget(slotID: slot.id)
    case .spacer: Color.clear
    default: TelemetryWidget(kind: slot.kind, slotID: slot.id)
    }
  }
}
