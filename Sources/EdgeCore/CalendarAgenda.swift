import Foundation

/// A calendar's colour in sRGB, 0–1.
public struct AgendaColor: Hashable, Sendable {
  public let red: Double
  public let green: Double
  public let blue: Double

  public init(red: Double, green: Double, blue: Double) {
    self.red = red
    self.green = green
    self.blue = blue
  }
}

/// One occurrence of an event, as the calendar widget shows it.
public struct AgendaEvent: Equatable, Identifiable, Sendable {
  /// Unique per occurrence; a repeating event shares its identifier between them.
  public let id: String
  public let title: String
  public let start: Date
  public let end: Date
  public let isAllDay: Bool
  public let location: String?
  public let color: AgendaColor

  public init(id: String, title: String, start: Date, end: Date, isAllDay: Bool = false, location: String? = nil, color: AgendaColor) {
    self.id = id
    self.title = title
    self.start = start
    self.end = end
    self.isAllDay = isAllDay
    self.location = location
    self.color = color
  }

  /// Whether any part of the event falls in the interval. An event without a duration counts at its start.
  public func overlaps(_ interval: DateInterval) -> Bool {
    start < interval.end && (end > interval.start || start >= interval.start)
  }

  public func isRunning(at now: Date) -> Bool { !isAllDay && start <= now && now < end }
}

/// A day with its events.
public struct AgendaDay: Equatable, Identifiable, Sendable {
  /// Start of the day.
  public let date: Date
  public let events: [AgendaEvent]
  public var id: Date { date }

  public init(date: Date, events: [AgendaEvent]) {
    self.date = date
    self.events = events
  }
}

public enum CalendarAgenda {
  /// The events of one day: all-day events first, then by start time. Events spanning several days
  /// are on each of them.
  public static func events(on day: Date, from events: [AgendaEvent], calendar: Calendar) -> [AgendaEvent] {
    guard let interval = calendar.dateInterval(of: .day, for: day) else { return [] }
    return events.filter { $0.overlaps(interval) }.sorted {
      if $0.isAllDay != $1.isAllDay { return $0.isAllDay }
      if $0.start != $1.start { return $0.start < $1.start }
      return $0.title < $1.title
    }
  }

  /// Today, always, without what is already over, then each of the coming days that has events.
  public static func upcoming(from events: [AgendaEvent], now: Date, days: Int, calendar: Calendar) -> [AgendaDay] {
    let today = calendar.startOfDay(for: now)
    return (0 ..< max(days, 1)).compactMap { offset in
      guard let date = calendar.date(byAdding: .day, value: offset, to: today) else { return nil }
      var list = self.events(on: date, from: events, calendar: calendar)
      if offset == 0 { list.removeAll { !$0.isAllDay && $0.end <= now } }
      return offset == 0 || !list.isEmpty ? AgendaDay(date: date, events: list) : nil
    }
  }

  /// What fits in `height`: whole rows only, and no day title without a row under it. An empty day
  /// takes one row for its message. `hidden` counts the events left out of the last day shown, and
  /// room for the line saying so is kept.
  public static func fit(_ days: [AgendaDay], height: Double, title: Double, row: Double, more: Double) -> (days: [AgendaDay], hidden: Int) {
    var shown: [AgendaDay] = []
    var left = height
    for day in days {
      let needed = title + Double(max(day.events.count, 1)) * row
      if left >= needed {
        left -= needed
        shown.append(day)
        continue
      }
      let room = Int((left - title - more) / row)
      // The first day is always there, even cut down to a single event.
      let count = shown.isEmpty ? max(room, 1) : room
      guard count > 0 else { break }
      shown.append(AgendaDay(date: day.date, events: Array(day.events.prefix(count))))
      return (shown, max(day.events.count - count, 0))
    }
    return (shown, 0)
  }
}

/// The weeks a month's page shows, with the neighbouring months' days filling the first and last.
public struct MonthGrid: Equatable, Sendable {
  /// Start of the month.
  public let month: Date
  /// Starts of the days, seven per week.
  public let weeks: [[Date]]

  public init(containing date: Date, calendar: Calendar) {
    let month = calendar.dateInterval(of: .month, for: date)?.start ?? calendar.startOfDay(for: date)
    self.month = month
    let lead = (calendar.component(.weekday, from: month) - calendar.firstWeekday + 7) % 7
    let count = calendar.range(of: .day, in: .month, for: month)?.count ?? 30
    weeks = (0 ..< (lead + count + 6) / 7).map { week in
      (0 ..< 7).compactMap { calendar.date(byAdding: .day, value: week * 7 + $0 - lead, to: month) }
    }
  }

  /// From the first day shown to the end of the last.
  public func interval(calendar: Calendar) -> DateInterval {
    let first = weeks.first?.first ?? month
    let last = weeks.last?.last ?? month
    return DateInterval(start: first, end: calendar.date(byAdding: .day, value: 1, to: last) ?? last)
  }

  /// Weekday indices (0 = Sunday) in the order of the columns.
  public static func weekdays(calendar: Calendar) -> [Int] {
    (0 ..< 7).map { (calendar.firstWeekday - 1 + $0) % 7 }
  }
}
