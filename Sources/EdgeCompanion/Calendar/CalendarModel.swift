import Combine
import EdgeCore
import EventKit

/// Events for the calendar widget from the Mac's Calendar accounts, read through EventKit and never
/// changed. They are read again when EventKit reports a change, when the day turns and when another
/// month is shown, only while the widget is on screen.
@MainActor final class CalendarModel: ObservableObject {
  static let shared = CalendarModel()

  enum Access { case undecided, allowed, denied }

  /// A calendar that can be left out in Settings.
  struct Source: Identifiable, Equatable, Sendable {
    let id: String
    let title: String
    let account: String
    let color: AgendaColor
  }

  /// Days the agenda looks ahead.
  static let agendaDays = 14

  @Published private(set) var access = CalendarModel.currentAccess()
  @Published private(set) var events: [AgendaEvent] = []
  @Published private(set) var sources: [Source] = []
  /// Any date in the month shown.
  @Published private(set) var month = Date()
  /// The day tapped in the month; nil shows what is coming up.
  @Published private(set) var selected: Date?

  /// Follows the system's first weekday, time zone and calendar.
  var calendar: Calendar { .autoupdatingCurrent }

  private let store = EKEventStore()
  /// Reading events can take a while with many accounts; one queue keeps the reads in order.
  private let queue = DispatchQueue(label: "EdgeCompanion.calendar", qos: .userInitiated)
  private var users = 0
  private var generation = 0
  private var resetWork: DispatchWorkItem?
  private var cancellables = Set<AnyCancellable>()

  private init() {
    let center = NotificationCenter.default
    Publishers.MergeMany(
      center.publisher(for: .EKEventStoreChanged),
      center.publisher(for: .NSCalendarDayChanged),
      center.publisher(for: .NSSystemTimeZoneDidChange),
      center.publisher(for: .edgeDashboardSuspensionChanged)
    )
    // A sync posts many changes in a row.
    .debounce(for: .milliseconds(400), scheduler: RunLoop.main)
    .sink { [weak self] _ in MainActor.assumeIsolated { self?.refresh() } }
    .store(in: &cancellables)
    // `$settings` publishes before the change is stored, so the read waits for the next turn.
    SettingsStore.shared.$settings.map(\.hiddenCalendars).removeDuplicates().dropFirst()
      .receive(on: RunLoop.main)
      .sink { [weak self] _ in MainActor.assumeIsolated { self?.refresh() } }
      .store(in: &cancellables)
  }

  /// The widget calls this on appear/disappear.
  func retain() {
    users += 1
    if users == 1 { refresh() }
  }

  func release() {
    users = max(0, users - 1)
  }

  // MARK: Access

  /// Asks macOS the first time; once refused, only System Settings can allow it.
  func requestAccess() {
    access = Self.currentAccess()
    switch access {
    case .allowed:
      refresh()
    case .denied:
      Permissions.openCalendarSettings()
    case .undecided:
      store.requestFullAccessToEvents { [weak self] _, error in
        if let error { Log.info(.dashboard, "calendar access: \(error.localizedDescription)") }
        DispatchQueue.main.async {
          guard let self else { return }
          self.access = Self.currentAccess()
          // What the store read before access was given stays empty otherwise.
          self.store.reset()
          self.refresh()
          self.loadSources()
        }
      }
    }
  }

  private static func currentAccess() -> Access {
    switch EKEventStore.authorizationStatus(for: .event) {
    case .fullAccess: return .allowed
    case .notDetermined: return .undecided
    default: return .denied   // write-only access shows no events either
    }
  }

  // MARK: Month

  func showMonth(offset: Int) {
    guard let next = calendar.date(byAdding: .month, value: offset, to: MonthGrid(containing: month, calendar: calendar).month) else { return }
    month = next
    selected = nil
    refresh()
    scheduleReset()
  }

  /// Tapping the selected day, or today, goes back to what is coming up.
  func select(_ day: Date) {
    selected = calendar.isDateInToday(day) || selected == day ? nil : day
    if !calendar.isDate(day, equalTo: month, toGranularity: .month) {
      month = day
      refresh()
    }
    scheduleReset()
  }

  func showToday() {
    resetWork?.cancel()
    resetWork = nil
    if selected != nil { selected = nil }
    guard !calendar.isDate(month, equalTo: Date(), toGranularity: .month) else { return }
    month = Date()
    refresh()
  }

  /// The dashboard is glanced at, so it returns to today by itself.
  private func scheduleReset() {
    resetWork?.cancel()
    let work = DispatchWorkItem { [weak self] in MainActor.assumeIsolated { self?.showToday() } }
    resetWork = work
    DispatchQueue.main.asyncAfter(deadline: .now() + 60, execute: work)
  }

  // MARK: Reading

  private func refresh() {
    let now = Self.currentAccess()
    if access != now { access = now }
    guard users > 0, !TelemetryHub.shared.isSuspended else { return }
    // The month left behind by the day turning; a month being browsed returns by itself.
    if resetWork == nil, !calendar.isDate(month, equalTo: Date(), toGranularity: .month) { month = Date() }
    guard access == .allowed else {
      if !events.isEmpty { events = [] }
      return
    }
    let today = calendar.startOfDay(for: Date())
    let ahead = DateInterval(start: today, end: calendar.date(byAdding: .day, value: Self.agendaDays, to: today) ?? today)
    let shown = MonthGrid(containing: month, calendar: calendar).interval(calendar: calendar)
    let hidden = Set(SettingsStore.shared.settings.hiddenCalendars)
    let store = UncheckedStore(store)
    generation += 1
    let current = generation
    queue.async { [weak self] in
      let loaded = Self.load([ahead, shown], hidden: hidden, from: store.value)
      DispatchQueue.main.async {
        guard let self, self.generation == current, self.events != loaded else { return }
        self.events = loaded
      }
    }
  }

  /// The calendars for Settings.
  func loadSources() {
    let now = Self.currentAccess()
    if access != now { access = now }
    guard access == .allowed else { return }
    let store = UncheckedStore(store)
    queue.async { [weak self] in
      let sources = store.value.calendars(for: .event)
        .map { Source(id: $0.calendarIdentifier, title: $0.title, account: $0.source?.title ?? "", color: Self.color($0)) }
        .sorted { ($0.account, $0.title) < ($1.account, $1.title) }
      DispatchQueue.main.async {
        guard let self, self.sources != sources else { return }
        self.sources = sources
      }
    }
  }

  /// EKEventStore may be used off the main thread; it just isn't marked Sendable.
  private struct UncheckedStore: @unchecked Sendable {
    let value: EKEventStore
    init(_ value: EKEventStore) { self.value = value }
  }

  nonisolated private static func load(_ intervals: [DateInterval], hidden: Set<String>, from store: EKEventStore) -> [AgendaEvent] {
    let calendars = store.calendars(for: .event).filter { !hidden.contains($0.calendarIdentifier) }
    // No calendars in a predicate would mean all of them.
    guard !calendars.isEmpty else { return [] }
    var seen = Set<String>()
    var loaded: [AgendaEvent] = []
    for interval in intervals {
      for event in store.events(matching: store.predicateForEvents(withStart: interval.start, end: interval.end, calendars: calendars)) {
        guard event.status != .canceled, !declined(event), let start = event.startDate, let end = event.endDate else { continue }
        let id = "\(event.calendarItemIdentifier)@\(start.timeIntervalSinceReferenceDate)"
        guard seen.insert(id).inserted else { continue }
        // Only the first line: calendar apps put whole addresses and links here.
        let location = event.location?.split(whereSeparator: \.isNewline).first.map { $0.trimmingCharacters(in: .whitespaces) }
        loaded.append(AgendaEvent(id: id, title: event.title ?? "", start: start, end: max(start, end), isAllDay: event.isAllDay,
                                  location: location?.isEmpty == false ? location : nil, color: color(event.calendar)))
      }
    }
    return loaded.sorted { ($0.start, $0.id) < ($1.start, $1.id) }
  }

  nonisolated private static func declined(_ event: EKEvent) -> Bool {
    event.attendees?.contains { $0.isCurrentUser && $0.participantStatus == .declined } ?? false
  }

  nonisolated private static func color(_ calendar: EKCalendar?) -> AgendaColor {
    guard let color = calendar?.color?.usingColorSpace(.sRGB) else { return AgendaColor(red: 0.38, green: 0.65, blue: 0.98) }
    return AgendaColor(red: color.redComponent, green: color.greenComponent, blue: color.blueComponent)
  }
}
