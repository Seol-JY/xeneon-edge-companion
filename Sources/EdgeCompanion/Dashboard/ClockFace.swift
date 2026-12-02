import EdgeCore
import SwiftUI

/// The clock widget's own page: the time in the style picked in Settings, the date, and as many
/// world clocks and details as the card has room for.
struct ClockFace: View {
  @ObservedObject private var store = SettingsStore.shared
  @ObservedObject private var weather = WeatherModel.shared

  var body: some View {
    let options = store.settings.clock
    let place = store.settings.weatherPlace
    // Aligned to the minute, so a clock without seconds still turns on time.
    let start = Date(timeIntervalSince1970: (Date().timeIntervalSince1970 / 60).rounded(.down) * 60)
    TimelineView(.periodic(from: start, by: options.showSeconds ? 1 : 60)) { context in
      ClockContent(options: options, now: context.date, place: place, forecast: weather.forecast,
                   fahrenheit: store.settings.weatherUnit.isFahrenheit, outdated: weather.failed && weather.isStale)
    }
    .background {
      // The forecast is only fetched while something on the clock uses it.
      if place != nil, options.details.contains(.weather) {
        Color.clear
          .onAppear { weather.retain() }
          .onDisappear { weather.release() }
      }
    }
  }
}

struct ClockContent: View {
  let options: ClockOptions
  let now: Date
  var place: WeatherPlace?
  var forecast: WeatherForecast?
  var fahrenheit = false
  /// The forecast is too old to show.
  var outdated = false

  private var twelveHour: Bool { options.hours.isTwelveHour() }

  var body: some View {
    let time = ClockTime(now)
    let items = ClockItem.items(options: options, now: now, twelveHour: twelveHour, place: place,
                                forecast: outdated ? nil : forecast, fahrenheit: fahrenheit)
    GeometryReader { geo in
      let w = geo.size.width, h = geo.size.height
      Group {
        if options.style == .analog, w >= h * 1.4 { sideBySide(time, items, w: w, h: h) }
        else { stacked(time, items, w: w, h: h) }
      }
      .frame(width: w, height: h, alignment: .leading)
    }
  }

  // MARK: Layouts

  /// The face over the date and the details.
  private func stacked(_ time: ClockTime, _ items: [ClockItem], w: CGFloat, h: CGFloat) -> some View {
    let grid = ClockItemGrid.Metrics(width: w, height: h * (options.style == .analog ? 0.36 : 0.46), count: items.count)
    let dateSize = options.showDate ? min(max(18, w * 0.034), h * 0.08, 40) : 0
    let spacing = min(20, h * 0.035)
    let used = (grid.height > 0 ? grid.height + spacing : 0) + (options.showDate ? dateSize * 1.3 + spacing : 0)
    return VStack(alignment: .leading, spacing: spacing) {
      face(time, w: w, h: max(0, h - used))
        .frame(maxWidth: options.style == .analog ? .infinity : nil)
      if options.showDate { dateLine(dateSize) }
      if grid.height > 0 { ClockItemGrid(items: items, metrics: grid) }
    }
  }

  /// A wide card's dial on the left, everything else beside it.
  private func sideBySide(_ time: ClockTime, _ items: [ClockItem], w: CGFloat, h: CGFloat) -> some View {
    let dial = min(h, w * 0.5)
    let gap = min(48, w * 0.05)
    let side = w - dial - gap
    let dateSize = options.showDate ? min(max(18, side * 0.06), h * 0.12, 40) : 0
    let spacing = min(24, h * 0.06)
    let grid = ClockItemGrid.Metrics(width: side, height: h - (options.showDate ? dateSize * 1.3 + spacing : 0), count: items.count)
    return HStack(spacing: gap) {
      AnalogDial(time: time, showSeconds: options.showSeconds).frame(width: dial, height: dial)
      VStack(alignment: .leading, spacing: spacing) {
        if options.showDate { dateLine(dateSize) }
        if grid.height > 0 { ClockItemGrid(items: items, metrics: grid) }
      }
      .frame(width: side, alignment: .leading)
    }
  }

  // MARK: Parts

  @ViewBuilder
  private func face(_ time: ClockTime, w: CGFloat, h: CGFloat) -> some View {
    let period = twelveHour ? (time.isPM ? Calendar.current.pmSymbol : Calendar.current.amSymbol) : nil
    switch options.style {
    case .digital: DigitalFace(time: time, period: period, showSeconds: options.showSeconds, width: w, height: h)
    case .flip: FlipFace(time: time, period: period, showSeconds: options.showSeconds, width: w, height: h)
    case .binary: BinaryFace(time: time, twelveHour: twelveHour, showSeconds: options.showSeconds, width: w, height: h)
    case .analog:
      let dial = min(w, h)
      AnalogDial(time: time, showSeconds: options.showSeconds).frame(width: dial, height: dial)
    }
  }

  private static let date: DateFormatter = {
    let f = DateFormatter()
    f.timeZone = .autoupdatingCurrent
    f.setLocalizedDateFormatFromTemplate("EEEE MMMM d")
    return f
  }()

  private func dateLine(_ size: CGFloat) -> some View {
    Text(Self.date.string(from: now))
      .font(Theme.text(size, weight: .medium))
      .foregroundStyle(Theme.textSecondary)
      .lineLimit(1)
      .minimumScaleFactor(0.7)
  }
}

// MARK: - Faces

private struct DigitalFace: View {
  let time: ClockTime
  let period: String?
  let showSeconds: Bool
  let width: CGFloat
  let height: CGFloat

  var body: some View {
    // "HH:mm" is about 2.9 em wide in SF Rounded bold; the small column beside it takes one more.
    let hasColumn = showSeconds || period != nil
    let size = min(width / (hasColumn ? 3.9 : 2.95), height / 1.2, 260)
    HStack(alignment: .firstTextBaseline, spacing: 6) {
      Text(time.text(twelveHour: period != nil))
        .font(Theme.number(size, weight: .bold))
        .foregroundStyle(Theme.textPrimary)
      if hasColumn {
        VStack(alignment: .leading, spacing: 0) {
          if let period {
            Text(period)
              .font(Theme.text(size * 0.2, weight: .semibold))
              .foregroundStyle(Theme.textSecondary)
          }
          if showSeconds {
            Text(time.secondText)
              .font(Theme.number(size * 0.34, weight: .medium))
              .foregroundStyle(Theme.textTertiary)
          }
        }
        .alignmentGuide(.firstTextBaseline) { $0[.lastTextBaseline] }
      }
    }
    .lineLimit(1)
    .fixedSize()
  }
}

/// Split-flap tiles for hours, minutes and seconds.
private struct FlipFace: View {
  let time: ClockTime
  let period: String?
  let showSeconds: Bool
  let width: CGFloat
  let height: CGFloat

  var body: some View {
    let parts = [time.hourText(twelveHour: period != nil), time.minuteText] + (showSeconds ? [time.secondText] : [])
    let gap = max(6, width * 0.014)
    let tile = min((width - gap * CGFloat(parts.count - 1)) / CGFloat(parts.count), height / 0.86, 340)
    HStack(spacing: gap) {
      ForEach(parts.indices, id: \.self) { i in
        FlipTile(text: parts[i], corner: i == 0 ? period : nil, width: max(0, tile))
      }
    }
  }
}

private struct FlipTile: View {
  let text: String
  let corner: String?
  let width: CGFloat

  var body: some View {
    let height = width * 0.86
    let shape = RoundedRectangle(cornerRadius: width * 0.1, style: .continuous)
    Text(text)
      .font(Theme.number(width * 0.62, weight: .bold))
      .foregroundStyle(Theme.textPrimary)
      .lineLimit(1)
      .fixedSize()
      .frame(width: width, height: height)
      .background {
        VStack(spacing: 0) {
          Color.white.opacity(0.11)
          Color.white.opacity(0.06)
        }
      }
      .overlay { Rectangle().fill(Theme.card).frame(height: max(1, (width * 0.016).rounded())) }
      .overlay(alignment: .topLeading) {
        if let corner {
          Text(corner)
            .font(Theme.text(max(10, width * 0.1), weight: .semibold))
            .foregroundStyle(Theme.textSecondary)
            .padding(width * 0.06)
        }
      }
      .clipShape(shape)
      .overlay { shape.strokeBorder(Theme.cardBorder, lineWidth: 1) }
  }
}

/// Binary-coded decimal: one column of lights per digit, the lowest bit at the bottom.
private struct BinaryFace: View {
  let time: ClockTime
  let twelveHour: Bool
  let showSeconds: Bool
  let width: CGFloat
  let height: CGFloat

  var body: some View {
    let columns = time.binaryColumns(twelveHour: twelveHour, seconds: showSeconds)
    let digits = columns.map { $0.reduce(0) { $0 * 2 + ($1 ? 1 : 0) } }
    // Columns and the wider gaps between pairs, then four lights and the digit under them.
    let pairs = CGFloat(columns.count / 2)
    let unit = min(width / (CGFloat(columns.count) * 1.3 + (pairs - 1) * 0.5), height / 6.1, 110)
    HStack(alignment: .bottom, spacing: unit * 0.3) {
      ForEach(columns.indices, id: \.self) { i in
        VStack(spacing: unit * 0.3) {
          ForEach(columns[i].indices, id: \.self) { bit in
            Circle()
              .fill(columns[i][bit] ? (i < 2 ? Color(red: 0.55, green: 0.95, blue: 0.85) : i < 4 ? Theme.netIn : Theme.heat) : Theme.track)
              .frame(width: unit, height: unit)
          }
          Text(String(digits[i]))
            .font(Theme.number(unit * 0.6, weight: .semibold))
            .foregroundStyle(Theme.textSecondary)
            .frame(height: unit * 0.7)
        }
        .padding(.leading, i > 0 && i.isMultiple(of: 2) ? unit * 0.5 : 0)
      }
    }
  }
}

private struct AnalogDial: View {
  let time: ClockTime
  let showSeconds: Bool

  var body: some View {
    let ink = Color.white, primary = Theme.textPrimary, secondary = Theme.textSecondary, accent = Theme.heat
    let time = time, showSeconds = showSeconds
    Canvas { ctx, size in
      let radius = min(size.width, size.height) / 2
      let center = CGPoint(x: size.width / 2, y: size.height / 2)
      func point(_ degrees: Double, _ distance: CGFloat) -> CGPoint {
        let a = (degrees - 90) * .pi / 180
        return CGPoint(x: center.x + CGFloat(cos(a)) * distance, y: center.y + CGFloat(sin(a)) * distance)
      }
      func line(_ degrees: Double, from: CGFloat, to: CGFloat, _ color: Color, _ width: CGFloat) {
        var path = Path()
        path.move(to: point(degrees, from * radius))
        path.addLine(to: point(degrees, to * radius))
        ctx.stroke(path, with: .color(color), style: StrokeStyle(lineWidth: max(1, width * radius), lineCap: .round))
      }
      ctx.fill(Path(ellipseIn: CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2)),
               with: .color(ink.opacity(0.05)))
      for tick in 0 ..< 60 {
        if tick.isMultiple(of: 5) { line(Double(tick) * 6, from: 0.86, to: 0.93, secondary, 0.022) }
        else if radius >= 90 { line(Double(tick) * 6, from: 0.91, to: 0.93, ink.opacity(0.25), 0.008) }
      }
      let font = Theme.number(radius * 0.17, weight: .semibold)
      for hour in 1 ... 12 where radius >= 90 || hour.isMultiple(of: 3) {
        ctx.draw(Text(String(hour)).font(font).foregroundColor(secondary), at: point(Double(hour) * 30, radius * 0.73))
      }
      line(time.hourAngle, from: 0, to: 0.48, primary, 0.06)
      line(time.minuteAngle, from: 0, to: 0.74, primary, 0.04)
      if showSeconds { line(time.secondAngle, from: -0.14, to: 0.84, accent, 0.015) }
      let hub = radius * 0.05
      ctx.fill(Path(ellipseIn: CGRect(x: center.x - hub, y: center.y - hub, width: hub * 2, height: hub * 2)),
               with: .color(showSeconds ? accent : primary))
    }
  }
}

// MARK: - Details

/// One line of extra information: an icon, what it is, and its value.
struct ClockItem: Identifiable {
  let id: String
  let symbol: String
  let label: String
  let value: String

  /// World clocks first, as the user picked those one by one, then the details in a fixed order.
  static func items(options: ClockOptions, now: Date, twelveHour: Bool, place: WeatherPlace?,
                    forecast: WeatherForecast?, fahrenheit: Bool) -> [ClockItem] {
    func clock(_ date: Date, _ zone: TimeZone) -> String {
      let time = ClockTime(date, timeZone: zone)
      guard twelveHour else { return time.text(twelveHour: false) }
      return time.text(twelveHour: true) + " " + (time.isPM ? Calendar.current.pmSymbol : Calendar.current.amSymbol)
    }

    var items: [ClockItem] = options.zones.compactMap { id in
      guard let zone = TimeZone(identifier: id) else { return nil }
      let days = ClockCalendar.dayDifference(zone, at: now)
      let suffix = days == 0 ? "" : days > 0 ? " +\(days)" : " \u{2212}\(-days)"
      return ClockItem(id: "zone." + id, symbol: "globe", label: ClockCalendar.city(id), value: clock(now, zone) + suffix)
    }
    for detail in ClockDetail.allCases where options.details.contains(detail) {
      switch detail {
      case .week:
        items.append(ClockItem(id: "week", symbol: "calendar", label: tr("주차", "Week"), value: String(ClockCalendar.week(now))))
      case .dayOfYear:
        let day = ClockCalendar.dayOfYear(now)
        items.append(ClockItem(id: "day", symbol: "chart.bar.fill", label: tr("올해", "Day"), value: "\(day.day) / \(day.total)"))
      case .timeZone:
        let zone = TimeZone.current
        let offset = ClockCalendar.offset(zone, at: now)
        items.append(ClockItem(id: "timeZone", symbol: "clock", label: tr("시간대", "Time zone"), value: offset))
      case .weather:
        guard let place, let forecast else { continue }
        let current = forecast.current
        items.append(ClockItem(id: "weather", symbol: current.condition?.symbol(isDay: current.isDay) ?? "thermometer.medium",
                               label: place.name, value: "\(WeatherUnits.degrees(current.temperature, fahrenheit: fahrenheit))°"))
      case .sun:
        guard let place else { continue }
        let zone = forecast?.timeZone ?? .current
        let value = switch SunTimes(on: now, latitude: place.latitude, longitude: place.longitude, timeZone: zone) {
        // Without AM and PM, which go without saying here and would push the label out.
        case let .day(sunrise, sunset):
          ClockTime(sunrise, timeZone: zone).text(twelveHour: twelveHour) + " – " + ClockTime(sunset, timeZone: zone).text(twelveHour: twelveHour)
        case .alwaysUp: tr("종일 해가 떠 있음", "Up all day")
        case .alwaysDown: tr("종일 해가 뜨지 않음", "Down all day")
        }
        items.append(ClockItem(id: "sun", symbol: "sun.horizon.fill", label: tr("해", "Sun"), value: value))
      case .moon:
        let phase = MoonPhase(at: now)
        items.append(ClockItem(id: "moon", symbol: phase.symbol, label: tr("달", "Moon"), value: phase.title))
      }
    }
    return items
  }
}

private struct ClockItemGrid: View {
  /// Columns and rows that fit; items past them are left out.
  struct Metrics {
    let columns: Int
    let rows: Int
    let fontSize: CGFloat
    let columnGap: CGFloat = 28

    var rowHeight: CGFloat { (fontSize * 1.65).rounded(.down) }
    var height: CGFloat { CGFloat(rows) * rowHeight }

    init(width: CGFloat, height: CGFloat, count: Int) {
      let columns = max(1, min(Int((width + 28) / 288), 4, count))
      let wanted = (count + columns - 1) / columns
      let size = wanted == 0 ? 15 : min(max(15, height / CGFloat(wanted) / 1.65), 22)
      self.columns = columns
      fontSize = size
      rows = min(wanted, max(0, Int(height / (size * 1.65).rounded(.down))))
    }
  }

  let items: [ClockItem]
  let metrics: Metrics

  var body: some View {
    HStack(alignment: .top, spacing: metrics.columnGap) {
      ForEach(0 ..< metrics.columns, id: \.self) { column in
        VStack(spacing: 0) {
          ForEach(items.prefix(metrics.columns * metrics.rows).dropFirst(column * metrics.rows).prefix(metrics.rows)) { row($0) }
        }
        .frame(maxWidth: .infinity, alignment: .top)
      }
    }
  }

  private func row(_ item: ClockItem) -> some View {
    HStack(spacing: 8) {
      Image(systemName: item.symbol)
        .font(.system(size: metrics.fontSize * 0.88))
        .foregroundStyle(Theme.textTertiary)
        .frame(width: metrics.fontSize * 1.5)
      Text(item.label)
        .font(Theme.text(metrics.fontSize, weight: .medium))
        .foregroundStyle(Theme.textSecondary)
        .minimumScaleFactor(0.75)
      Spacer(minLength: 4)
      Text(item.value)
        .font(Theme.number(metrics.fontSize, weight: .semibold))
        .foregroundStyle(Theme.textPrimary)
        .minimumScaleFactor(0.75)
        .layoutPriority(1)
    }
    .lineLimit(1)
    .frame(height: metrics.rowHeight)
  }
}

extension MoonPhase {
  var title: String {
    switch self {
    case .new: return tr("삭", "New")
    case .waxingCrescent: return tr("초승달", "Waxing crescent")
    case .firstQuarter: return tr("상현달", "First quarter")
    case .waxingGibbous: return tr("차오르는 달", "Waxing gibbous")
    case .full: return tr("보름달", "Full")
    case .waningGibbous: return tr("기우는 달", "Waning gibbous")
    case .lastQuarter: return tr("하현달", "Last quarter")
    case .waningCrescent: return tr("그믐달", "Waning crescent")
    }
  }
}
