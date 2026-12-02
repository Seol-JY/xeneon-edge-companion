import EdgeCore
import SwiftUI

/// Upcoming events and a month. A 1×1 pages between the two; larger cards show both. Tapping a day
/// lists its events, tapping an event opens Calendar.
struct CalendarWidget: View {
  let id: UUID
  var size: WidgetSize = .small
  @ObservedObject private var model = CalendarModel.shared

  var body: some View {
    PagedCard(id: id, count: size == .small ? 2 : 1) { page in
      // Once a minute is enough for the day, finished events and the running one.
      TimelineView(.everyMinute) { context in
        if size != .small {
          CalendarSpread(model: model, now: context.date)
        } else if page == 0 {
          AgendaPane(model: model, now: context.date)
        } else {
          // The day's events are on the other page.
          MonthPane(model: model, now: context.date) { TilePager.shared.select(id, page: 0) }
        }
      }
    }
    .onAppear { model.retain() }
    .onDisappear { model.release() }
  }
}

/// Month and agenda together, side by side or stacked depending on the card's shape.
private struct CalendarSpread: View {
  let model: CalendarModel
  let now: Date

  var body: some View {
    GeometryReader { geo in
      let w = geo.size.width, h = geo.size.height
      if h >= 480, w < 800 {
        VStack(spacing: 20) {
          MonthPane(model: model, now: now).frame(height: min(h * 0.48, 330))
          AgendaPane(model: model, now: now)
        }
      } else {
        HStack(spacing: 28) {
          MonthPane(model: model, now: now).frame(width: h >= 480 ? min(w * 0.5, 620) : 270)
          AgendaPane(model: model, now: now)
        }
      }
    }
  }
}

// MARK: - Month

private struct MonthPane: View {
  @ObservedObject var model: CalendarModel
  let now: Date
  /// Called after a day was tapped.
  var onSelect: () -> Void = {}

  var body: some View {
    let calendar = model.calendar
    let grid = MonthGrid(containing: model.month, calendar: calendar)
    let colors = dotColors(grid, calendar: calendar)
    VStack(spacing: 4) {
      header(grid.month)
      HStack(spacing: 0) {
        let symbols = calendar.veryShortStandaloneWeekdaySymbols
        ForEach(MonthGrid.weekdays(calendar: calendar), id: \.self) { i in
          Text(symbols.indices.contains(i) ? symbols[i] : "")
            .font(Theme.text(12, weight: .semibold))
            .foregroundStyle(Theme.textTertiary)
            .frame(maxWidth: .infinity)
        }
      }
      VStack(spacing: 0) {
        ForEach(grid.weeks, id: \.first) { week in
          HStack(spacing: 0) {
            ForEach(week, id: \.self) { day in
              DayCell(number: calendar.component(.day, from: day),
                      isToday: calendar.isDate(day, inSameDayAs: now),
                      isSelected: model.selected == day,
                      inMonth: calendar.isDate(day, equalTo: grid.month, toGranularity: .month),
                      colors: colors[day] ?? []) {
                model.select(day)
                onSelect()
              }
            }
          }
        }
      }
    }
  }

  private func header(_ month: Date) -> some View {
    HStack(spacing: 0) {
      Text(CalendarDates.month(month))
        .font(Theme.text(17, weight: .semibold))
        .foregroundStyle(Theme.textPrimary)
        .lineLimit(1)
        .minimumScaleFactor(0.7)
        .contentShape(Rectangle().inset(by: -8))
        .onTapGesture { model.showToday() }
      Spacer(minLength: 8)
      arrow("chevron.left", offset: -1)
      arrow("chevron.right", offset: 1)
    }
  }

  private func arrow(_ symbol: String, offset: Int) -> some View {
    Button { model.showMonth(offset: offset) } label: {
      Image(systemName: symbol)
        .font(.system(size: 14, weight: .bold))
        .foregroundStyle(Theme.textSecondary)
        .frame(width: 44, height: 30)
        .contentShape(Rectangle())
    }
    .buttonStyle(PressableStyle())
  }

  /// Up to three different calendar colours per day.
  private func dotColors(_ grid: MonthGrid, calendar: Calendar) -> [Date: [AgendaColor]] {
    var result: [Date: [AgendaColor]] = [:]
    for day in grid.weeks.joined() {
      var colors: [AgendaColor] = []
      for event in CalendarAgenda.events(on: day, from: model.events, calendar: calendar) where colors.count < 3 {
        if !colors.contains(event.color) { colors.append(event.color) }
      }
      result[day] = colors
    }
    return result
  }
}

private struct DayCell: View {
  let number: Int
  let isToday: Bool
  let isSelected: Bool
  let inMonth: Bool
  let colors: [AgendaColor]
  let action: () -> Void

  var body: some View {
    Button(action: action) {
      GeometryReader { geo in
        let circle = min(geo.size.width, geo.size.height - 7, 46)
        VStack(spacing: 2) {
          Text("\(number)")
            .font(Theme.number(max(13, circle * 0.5), weight: isToday ? .bold : .medium))
            .foregroundStyle(isToday ? Theme.background : inMonth ? Theme.textPrimary : Theme.textTertiary.opacity(0.6))
            .frame(width: circle, height: circle)
            .background {
              if isToday { Circle().fill(Theme.heat) }
              else if isSelected { Circle().fill(Color.white.opacity(0.16)) }
            }
            .overlay { if isToday, isSelected { Circle().strokeBorder(Theme.textPrimary, lineWidth: 2) } }
          HStack(spacing: 3) {
            ForEach(colors, id: \.self) { Circle().fill(Color($0)).frame(width: 5, height: 5) }
          }
          .frame(height: 5)
          .opacity(inMonth ? 1 : 0.4)
        }
        .frame(width: geo.size.width, height: geo.size.height)
        .contentShape(Rectangle())
      }
    }
    .buttonStyle(PressableStyle())
  }
}

// MARK: - Agenda

private struct AgendaPane: View {
  @ObservedObject var model: CalendarModel
  let now: Date

  private static let titleHeight: CGFloat = 30
  private static let rowHeight: CGFloat = 46
  private static let moreHeight: CGFloat = 20

  var body: some View {
    if model.access == .allowed {
      GeometryReader { geo in
        let fitted = CalendarAgenda.fit(days, height: geo.size.height, title: Self.titleHeight, row: Self.rowHeight, more: Self.moreHeight)
        VStack(alignment: .leading, spacing: 0) {
          ForEach(fitted.days) { day in
            dayTitle(day.date)
            if day.events.isEmpty {
              Text(tr("일정 없음", "No events"))
                .font(Theme.text(15, weight: .medium))
                .foregroundStyle(Theme.textTertiary)
                .frame(height: Self.rowHeight, alignment: .leading)
            }
            ForEach(day.events) { event in
              EventRow(event: event, day: day.date, now: now, calendar: model.calendar).frame(height: Self.rowHeight)
            }
          }
          if fitted.hidden > 0 {
            Text(tr("외 \(fitted.hidden)개", "\(fitted.hidden) more"))
              .font(Theme.text(13, weight: .medium))
              .foregroundStyle(Theme.textTertiary)
              .frame(height: Self.moreHeight)
          }
        }
        .frame(width: geo.size.width, height: geo.size.height, alignment: .topLeading)
      }
    } else {
      AccessPrompt(denied: model.access == .denied) { model.requestAccess() }
    }
  }

  private var days: [AgendaDay] {
    if let day = model.selected {
      return [AgendaDay(date: day, events: CalendarAgenda.events(on: day, from: model.events, calendar: model.calendar))]
    }
    return CalendarAgenda.upcoming(from: model.events, now: now, days: CalendarModel.agendaDays, calendar: model.calendar)
  }

  private func dayTitle(_ date: Date) -> some View {
    let offset = model.calendar.dateComponents([.day], from: model.calendar.startOfDay(for: now), to: date).day
    return HStack(spacing: 7) {
      if offset == 0 { Text(tr("오늘", "Today")).foregroundStyle(Theme.heat) }
      if offset == 1 { Text(tr("내일", "Tomorrow")).foregroundStyle(Theme.textPrimary) }
      Text(CalendarDates.day(date)).foregroundStyle(Theme.textSecondary)
    }
    .font(Theme.text(15, weight: .semibold))
    .lineLimit(1)
    .minimumScaleFactor(0.8)
    .frame(height: Self.titleHeight, alignment: .leading)
    .contentShape(Rectangle())
    .onTapGesture { model.showToday() }
  }
}

private struct EventRow: View {
  let event: AgendaEvent
  let day: Date
  let now: Date
  let calendar: Calendar

  var body: some View {
    let running = event.isRunning(at: now)
    Button {
      Launcher.open(LauncherItem(title: "Calendar", target: "com.apple.iCal"))
    } label: {
      HStack(spacing: 10) {
        Capsule().fill(Color(event.color)).frame(width: 4, height: 34)
        VStack(alignment: .leading, spacing: 2) {
          Text(event.title.isEmpty ? tr("제목 없음", "Untitled") : event.title)
            .font(Theme.text(15, weight: .semibold))
            .foregroundStyle(Theme.textPrimary)
          Text(([time] + [event.location].compactMap { $0 }).joined(separator: " · "))
            .font(Theme.text(13, weight: .medium))
            .monospacedDigit()
            .foregroundStyle(running ? Theme.heat : Theme.textSecondary)
        }
        .lineLimit(1)
        Spacer(minLength: 0)
      }
      .contentShape(Rectangle())
    }
    .buttonStyle(PressableStyle())
  }

  /// The part of the event that is on this day.
  private var time: String {
    guard !event.isAllDay, let interval = calendar.dateInterval(of: .day, for: day) else { return tr("종일", "All day") }
    let startsBefore = event.start < interval.start, endsAfter = event.end > interval.end
    if startsBefore, endsAfter { return tr("종일", "All day") }
    if startsBefore { return tr("\(CalendarDates.time(event.end))까지", "Until \(CalendarDates.time(event.end))") }
    if endsAfter || event.end == event.start { return CalendarDates.time(event.start) }
    return CalendarDates.time(event.start, to: event.end)
  }
}

private struct AccessPrompt: View {
  let denied: Bool
  let action: () -> Void

  var body: some View {
    VStack(spacing: 14) {
      Image(systemName: "calendar")
        .font(.system(size: 36))
        .foregroundStyle(Theme.textTertiary)
      Text(denied
        ? tr("시스템 설정에서 캘린더 전체 접근을 허용해 주세요", "Allow full calendar access in System Settings")
        : tr("일정을 보려면 캘린더 접근을 허용해 주세요", "Allow calendar access to see your events"))
        .font(Theme.text(15, weight: .medium))
        .foregroundStyle(Theme.textSecondary)
        .multilineTextAlignment(.center)
        .fixedSize(horizontal: false, vertical: true)
      Button(action: action) {
        Text(denied ? tr("설정 열기", "Open Settings") : tr("허용하기", "Allow"))
          .font(Theme.text(14, weight: .semibold))
          .foregroundStyle(Theme.textPrimary)
          .padding(.horizontal, 20)
          .frame(height: 40)
          .background(Capsule().fill(Color.white.opacity(0.08)))
          .contentShape(Capsule())
      }
      .buttonStyle(PressableStyle())
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity)
  }
}

// MARK: - Text

/// Labels in the system's language and 12 or 24-hour clock.
private enum CalendarDates {
  private static let monthFormatter = formatter("yMMMM")
  private static let dayFormatter = formatter("EEEMMMd")
  private static let timeFormatter = formatter("jmm")
  private static let rangeFormatter: DateIntervalFormatter = {
    let f = DateIntervalFormatter()
    f.dateTemplate = "jmm"
    return f
  }()

  static func month(_ date: Date) -> String { monthFormatter.string(from: date) }
  static func day(_ date: Date) -> String { dayFormatter.string(from: date) }
  static func time(_ date: Date) -> String { timeFormatter.string(from: date) }
  static func time(_ start: Date, to end: Date) -> String { rangeFormatter.string(from: start, to: end) }

  private static func formatter(_ template: String) -> DateFormatter {
    let f = DateFormatter()
    f.setLocalizedDateFormatFromTemplate(template)
    return f
  }
}

extension Color {
  init(_ color: AgendaColor) {
    self.init(.sRGB, red: color.red, green: color.green, blue: color.blue)
  }
}
