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

/// Swipeable dashboard pages.
struct DashboardView: View {
  @ObservedObject var store: SettingsStore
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
    .overlay {
      AlarmBanner(visible: s.pages.indices.contains(page) ? s.pages[page].slots : s.pages.last?.slots ?? []) { id in
        if let target = s.pages.firstIndex(where: { $0.slots.contains { $0.id == id } }) { go(to: target, count: s.pages.count) }
      }
    }
    .overlay { NotificationOverlay() }
    .background(Theme.background)
    .preferredColorScheme(.dark)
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

  var body: some View {
    GeometryReader { geo in
      let cells = GridLayout.Cells(in: geo.size, gap: Theme.gap)
      ZStack(alignment: .topLeading) {
        // Identified by widget, so one that changes places keeps its state and never takes over
        // that of another widget of its kind.
        ForEach((GridLayout.pack(page.slots.map(\.size)) ?? []).map { (slot: page.slots[$0.index], placement: $0) }, id: \.slot.id) { slot, p in
          let frame = cells.frame(p)
          WidgetHost(slot: slot)
            .frame(width: floor(frame.width), height: floor(frame.height))
            .clipped()
            .overlay { if !slot.kind.alarmMetrics.isEmpty { AlarmEdge(slotID: slot.id) } }
            .offset(x: floor(frame.minX), y: floor(frame.minY))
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
    case .terminal: TerminalCard(session: .of(slot))
    case .clock: ClockWidget(id: slot.id, size: slot.size)
    case .launcher: LauncherWidget(items: slot.options.launcherItems)
    case .aiUsage: UsageWidget()
    case .timer: TimerWidget(timer: .of(slot.id))
    case .volume: VolumeWidget(id: slot.id)
    case .sleep: SleepWidget()
    case .discord: DiscordWidget(id: slot.id)
    case .homeTemperature: HomeTemperatureWidget()
    case .web: WebWidget(address: slot.options.webURL, zoom: slot.options.webZoom, web: .of(slot.id))
    case .media: MediaWidget(slotID: slot.id)
    case .monitor: MonitorWidget(slot: slot)
    case .temperatures: TemperaturesWidget(slot: slot)
    case .chipClocks: ChipClocksWidget(slot: slot)
    case .energy: EnergyWidget(slot: slot)
    case .memoryPressure: MemoryPressureWidget(slot: slot)
    case .storage: StorageWidget(slot: slot)
    case .networkQuality: NetworkQualityWidget(slot: slot)
    case .activity: ActivityWidget(slot: slot)
    case .batteryDetail: BatteryDetailWidget(slot: slot)
    case .diagnostics: DiagnosticsWidget(slot: slot)
    case .spacer: Color.clear
    default: TelemetryWidget(kind: slot.kind, slotID: slot.id)
    }
  }
}
