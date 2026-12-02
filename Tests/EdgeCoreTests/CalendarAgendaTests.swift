import Foundation
import Testing
@testable import EdgeCore

@Suite struct CalendarAgendaTests {
  private let calendar: Calendar = {
    var c = Calendar(identifier: .gregorian)
    c.timeZone = TimeZone(identifier: "America/New_York")!
    c.firstWeekday = 1
    return c
  }()

  private func date(_ year: Int, _ month: Int, _ day: Int, _ hour: Int = 0, _ minute: Int = 0) -> Date {
    calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour, minute: minute))!
  }

  private func event(_ title: String, _ start: Date, _ end: Date, allDay: Bool = false) -> AgendaEvent {
    AgendaEvent(id: title, title: title, start: start, end: end, isAllDay: allDay, color: AgendaColor(red: 1, green: 0, blue: 0))
  }

  // MARK: Days

  @Test func sortsAllDayEventsFirst() {
    let events = [
      event("late", date(2026, 12, 2, 15), date(2026, 12, 2, 16)),
      event("early", date(2026, 12, 2, 9), date(2026, 12, 2, 10)),
      event("holiday", date(2026, 12, 2), date(2026, 12, 2, 23, 59), allDay: true),
      event("tomorrow", date(2026, 12, 3, 9), date(2026, 12, 3, 10)),
    ]
    #expect(CalendarAgenda.events(on: date(2026, 12, 2, 12), from: events, calendar: calendar).map(\.title) == ["holiday", "early", "late"])
  }

  @Test func eventsSpanningMidnightAreOnBothDaysButNotTheNext() {
    let overnight = [event("flight", date(2026, 12, 2, 22), date(2026, 12, 3, 6))]
    #expect(CalendarAgenda.events(on: date(2026, 12, 2), from: overnight, calendar: calendar).count == 1)
    #expect(CalendarAgenda.events(on: date(2026, 12, 3), from: overnight, calendar: calendar).count == 1)
    let untilMidnight = [event("party", date(2026, 12, 2, 20), date(2026, 12, 3))]
    #expect(CalendarAgenda.events(on: date(2026, 12, 3), from: untilMidnight, calendar: calendar).isEmpty)
  }

  @Test func eventsWithoutDurationCountAtTheirStart() {
    let reminder = [event("midnight", date(2026, 12, 3), date(2026, 12, 3))]
    #expect(CalendarAgenda.events(on: date(2026, 12, 2), from: reminder, calendar: calendar).isEmpty)
    #expect(CalendarAgenda.events(on: date(2026, 12, 3), from: reminder, calendar: calendar).count == 1)
  }

  @Test func upcomingDropsWhatIsOverAndEmptyDays() {
    let events = [
      event("over", date(2026, 12, 2, 9), date(2026, 12, 2, 10)),
      event("running", date(2026, 12, 2, 11), date(2026, 12, 2, 13)),
      event("friday", date(2026, 12, 4, 9), date(2026, 12, 4, 10)),
      event("far", date(2026, 12, 20, 9), date(2026, 12, 20, 10)),
    ]
    let days = CalendarAgenda.upcoming(from: events, now: date(2026, 12, 2, 12), days: 7, calendar: calendar)
    #expect(days.map(\.date) == [date(2026, 12, 2), date(2026, 12, 4)])
    #expect(days[0].events.map(\.title) == ["running"])
    #expect(days[0].events[0].isRunning(at: date(2026, 12, 2, 12)))
  }

  @Test func upcomingKeepsAnEmptyToday() {
    let days = CalendarAgenda.upcoming(from: [], now: date(2026, 12, 2, 12), days: 7, calendar: calendar)
    #expect(days == [AgendaDay(date: date(2026, 12, 2), events: [])])
  }

  // MARK: Fitting

  private func day(_ offset: Int, _ count: Int) -> AgendaDay {
    let start = date(2026, 12, 2 + offset, 9)
    return AgendaDay(date: date(2026, 12, 2 + offset), events: (0 ..< count).map { event("\(offset)-\($0)", start, start.addingTimeInterval(60)) })
  }

  private func fit(_ days: [AgendaDay], _ height: Double) -> (counts: [Int], hidden: Int) {
    let result = CalendarAgenda.fit(days, height: height, title: 20, row: 40, more: 20)
    return (result.days.map(\.events.count), result.hidden)
  }

  @Test func fitsWholeDaysThenPartOfOne() {
    #expect(fit([day(0, 2), day(1, 1)], 160).counts == [2, 1])
    let cut = fit([day(0, 2), day(1, 3)], 180)
    #expect(cut.counts == [2, 1])
    #expect(cut.hidden == 2)
  }

  @Test func leavesOutADayWithNoRoomForARow() {
    let result = fit([day(0, 2), day(1, 1)], 130)
    #expect(result.counts == [2])
    #expect(result.hidden == 0)
  }

  @Test func alwaysShowsTheFirstDay() {
    let result = fit([day(0, 5)], 30)
    #expect(result.counts == [1])
    #expect(result.hidden == 4)
    #expect(fit([day(0, 0)], 30).counts == [0])
  }

  // MARK: Month

  @Test func monthStartsOnTheFirstWeekday() {
    // December 2026 starts on a Tuesday.
    let sunday = MonthGrid(containing: date(2026, 12, 15), calendar: calendar)
    #expect(sunday.month == date(2026, 12, 1))
    #expect(sunday.weeks.count == 5)
    #expect(sunday.weeks[0][0] == date(2026, 11, 29))
    #expect(sunday.weeks[4][6] == date(2027, 1, 2))
    var monday = calendar
    monday.firstWeekday = 2
    #expect(MonthGrid(containing: date(2026, 12, 15), calendar: monday).weeks[0][0] == date(2026, 11, 30))
    #expect(MonthGrid.weekdays(calendar: monday) == [1, 2, 3, 4, 5, 6, 0])
  }

  @Test func monthTakesFourToSixWeeks() {
    // February 2026 starts on a Sunday; August 2026 starts on a Saturday.
    #expect(MonthGrid(containing: date(2026, 2, 10), calendar: calendar).weeks.count == 4)
    #expect(MonthGrid(containing: date(2026, 8, 10), calendar: calendar).weeks.count == 6)
  }

  @Test func daysStartAtMidnightAcrossDaylightSaving() {
    for month in [3, 11] {
      let grid = MonthGrid(containing: date(2026, month, 15), calendar: calendar)
      #expect(grid.weeks.joined().allSatisfy { calendar.startOfDay(for: $0) == $0 })
      #expect(grid.interval(calendar: calendar).start == grid.weeks[0][0])
    }
  }
}
