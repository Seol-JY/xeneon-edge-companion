import EdgeCore
import SwiftUI

extension Notification.Name {
  /// Posted with a `DashboardSwipe` when a horizontal swipe lands on the dashboard.
  static let edgeDashboardSwipe = Notification.Name("EdgeDashboardSwipe")
  /// Posted with the start point (dashboard top-left coordinates) of an upward swipe.
  static let edgeDashboardSwipeUp = Notification.Name("EdgeDashboardSwipeUp")
  /// Posted with the point (dashboard top-left coordinates) a finger has rested on for two seconds.
  static let edgeDashboardHold = Notification.Name("EdgeDashboardHold")
  /// Posted with the id of a widget whose settings should open on the main display.
  static let edgeOpenWidgetSettings = Notification.Name("EdgeOpenWidgetSettings")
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
  /// The page on show is found by its id, so reordering pages doesn't turn it. Once it is deleted,
  /// whichever page took its place shows.
  @State private var page = 0
  @State private var pageID: UUID?
  @State private var forward = true
  /// The page dots appear only briefly after a page change, so they never sit over content.
  @State private var showDots = false
  @State private var hideDots: DispatchWorkItem?

  var body: some View {
    let s = store.settings
    let current = index(in: s.pages)
    GeometryReader { geo in
      pages(s, current: current, width: geo.size.width)
        .onReceive(NotificationCenter.default.publisher(for: .edgeDashboardHold)) { note in
          guard let point = note.object as? CGPoint, s.pages.indices.contains(current) else { return }
          openSettings(at: point, on: s.pages[current], in: geo.size)
        }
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
        go(to: current + swipe.step, in: s.pages)
      }
    }
    .onChange(of: s.pages.map(\.id), initial: true) { _, _ in
      page = current
      pageID = s.pages.indices.contains(current) ? s.pages[current].id : nil
    }
  }

  private func index(in pages: [DashboardPage]) -> Int {
    pages.firstIndex { $0.id == pageID } ?? min(page, max(pages.count - 1, 0))
  }

  @ViewBuilder
  private func pages(_ s: AppSettings, current: Int, width: CGFloat) -> some View {
    let count = s.pages.count
    ZStack {
      if count > 0 {
        PageGrid(page: s.pages[current])
          .padding(Theme.pagePadding)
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
        PageDots(count: count, current: current) { go(to: $0, in: s.pages) }
          .padding(.horizontal, 10).padding(.vertical, 3)
          .background(Capsule().fill(Color.black.opacity(0.55)))
          .padding(.bottom, 1)
          .transition(.opacity)
      }
    }
  }

  /// Holding a widget opens its settings on the main display. The terminal and a web page are
  /// left alone: a finger resting there is reading or selecting.
  private func openSettings(at point: CGPoint, on page: DashboardPage, in size: CGSize) {
    let inset = Theme.pagePadding
    let cells = EdgeGrid.Cells(in: CGSize(width: size.width - inset.leading - inset.trailing, height: size.height - inset.top - inset.bottom), gap: Theme.gap)
    let local = CGPoint(x: point.x - inset.leading, y: point.y - inset.top)
    guard let placement = page.placements.first(where: { cells.frame($0.spot, $0.size).contains(local) }) else { return }
    let slot = page.slots[placement.index]
    guard slot.kind != .terminal, slot.kind != .web else { return }
    NotificationCenter.default.post(name: .edgeOpenWidgetSettings, object: slot.id)
  }

  private func go(to target: Int, in pages: [DashboardPage]) {
    guard !pages.isEmpty else { return }
    let next = min(max(target, 0), pages.count - 1)
    let current = index(in: pages)
    guard next != current else { return }
    forward = next > current
    // Commit the new direction before removing the old page, which owns its previous transition.
    DispatchQueue.main.async {
      withAnimation(.easeInOut(duration: 0.28)) {
        page = next
        pageID = pages[next].id
        showDots = true
      }
    }
    hideDots?.cancel()
    let work = DispatchWorkItem { withAnimation(.easeOut(duration: 0.3)) { showDots = false } }
    hideDots = work
    DispatchQueue.main.asyncAfter(deadline: .now() + 1.5, execute: work)
  }

}

/// One page: its widgets on the fixed grid. Every cell gets an exact frame, so a value changing
/// inside a widget never makes the rest of the page lay out again.
struct PageGrid: View {
  let page: DashboardPage

  var body: some View {
    GeometryReader { geo in
      let cells = EdgeGrid.Cells(in: geo.size, gap: Theme.gap)
      ZStack(alignment: .topLeading) {
        ForEach(page.placements, id: \.index) { p in
          let frame = cells.frame(p.spot, p.size)
          WidgetHost(slot: page.slots[p.index])
            .frame(width: floor(frame.width), height: floor(frame.height))
            .clipped()
            .offset(x: floor(frame.minX), y: floor(frame.minY))
            .id(page.slots[p.index].id)
        }
      }
      .frame(width: geo.size.width, height: geo.size.height, alignment: .topLeading)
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
    case .clock: ClockWidget(id: slot.id, size: slot.size, options: slot.clockOptions, place: slot.options.place)
    case .launcher: LauncherWidget(items: slot.launcherItems)
    case .aiUsage: UsageWidget()
    case .timer: TimerWidget()
    case .volume: VolumeWidget(id: slot.id)
    case .sleep: SleepWidget()
    case .weather: WeatherWidget(place: slot.options.place, source: slot.weatherSource)
    case .discord: DiscordWidget(id: slot.id)
    case .spotify: SpotifyWidget()
    case .homeTemperature: HomeTemperatureWidget()
    case .calendar: CalendarWidget(id: slot.id, size: slot.size)
    case .web: WebWidget()
    case .media: MediaWidget(slotID: slot.id)
    case .spacer: Color.clear
    default: TelemetryWidget(kind: slot.kind, slotID: slot.id)
    }
  }
}
