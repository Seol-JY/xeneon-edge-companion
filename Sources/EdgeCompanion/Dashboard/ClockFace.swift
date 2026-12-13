import EdgeCore
import SwiftUI

/// The clock widget's own page: the time in the style picked for this clock, the date, and as many
/// world clocks and details as the card has room for.
struct ClockFace: View {
  let options: ClockOptions
  let place: WeatherPlace?
  @ObservedObject private var store = SettingsStore.shared

  var body: some View {
    // The forecast is only fetched while something on the clock uses it.
    if let place, options.details.contains(.weather) {
      let model = WeatherModel.of(place, source: store.settings.weatherSource(for: place))
      Forecast(model: model) { forecast, outdated in face(forecast: forecast, outdated: outdated) }
        .id(ObjectIdentifier(model))
    } else {
      face(forecast: nil, outdated: false)
    }
  }

  private func face(forecast: WeatherForecast?, outdated: Bool) -> some View {
    // Aligned to the minute, so a clock without seconds still turns on time.
    let start = Date(timeIntervalSince1970: (Date().timeIntervalSince1970 / 60).rounded(.down) * 60)
    return TimelineView(.periodic(from: start, by: options.showSeconds ? 1 : 60)) { context in
      ClockContent(options: options, now: context.date, place: place, forecast: forecast,
                   fahrenheit: store.settings.weatherUnit.isFahrenheit, outdated: outdated)
    }
  }

  /// Keeps a forecast in use while the clock showing it is on screen.
  private struct Forecast<Content: View>: View {
    @ObservedObject var model: WeatherModel
    @ViewBuilder let content: (WeatherForecast?, Bool) -> Content

    var body: some View {
      content(model.forecast, model.failed && model.isStale)
        .onAppear { model.retain() }
        .onDisappear { model.release() }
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
        if let face = besideSize(w: w, h: h, hasMore: options.showDate || !items.isEmpty) {
          sideBySide(time, items, face: face, w: w, h: h)
        } else {
          stacked(time, items, w: w, h: h)
        }
      }
      .frame(width: w, height: h, alignment: options.style == .digital ? .leading : .center)
    }
  }

  // MARK: Layouts

  /// Digital reads from the left like a line of text; the other faces are objects and sit centred.
  private var centred: Bool { options.style != .digital }

  /// The face's size when a wide card has room to put the date and the details beside it.
  private func besideSize(w: CGFloat, h: CGFloat, hasMore: Bool) -> CGSize? {
    guard options.style != .digital, hasMore, w >= h * 1.4 else { return nil }
    let face = faceSize(w: w * (options.style == .analog ? 0.5 : 0.62), h: h)
    return w - face.width - min(48, w * 0.05) >= 200 ? face : nil
  }

  private func faceSize(w: CGFloat, h: CGFloat) -> CGSize {
    switch options.style {
    case .digital: return CGSize(width: w, height: h)
    case .analog: return CGSize(width: min(w, h), height: min(w, h))
    case .flip: return FlipFace.size(tiles: options.showSeconds ? 3 : 2, width: w, height: h)
    case .binary: return BinaryFace.size(columns: options.showSeconds ? 6 : 4, width: w, height: h)
    }
  }

  /// The face over the date and the details.
  private func stacked(_ time: ClockTime, _ items: [ClockItem], w: CGFloat, h: CGFloat) -> some View {
    let grid = ClockItemGrid.Metrics(width: w, height: h * (options.style == .analog ? 0.36 : 0.46), count: items.count)
    let dateSize = options.showDate ? min(max(18, w * 0.034), h * 0.08, 40) : 0
    let spacing = min(20, h * 0.035)
    let used = (grid.height > 0 ? grid.height + spacing : 0) + (options.showDate ? dateSize * 1.3 + spacing : 0)
    return VStack(alignment: centred ? .center : .leading, spacing: spacing) {
      face(time, w: w, h: max(0, h - used))
      if options.showDate { dateLine(dateSize) }
      if grid.height > 0 { ClockItemGrid(items: items, metrics: grid) }
    }
    .frame(maxWidth: centred ? .infinity : nil)
  }

  /// A wide card's face on the left, everything else beside it.
  private func sideBySide(_ time: ClockTime, _ items: [ClockItem], face size: CGSize, w: CGFloat, h: CGFloat) -> some View {
    let gap = min(48, w * 0.05)
    let side = w - size.width - gap
    let dateSize = options.showDate ? min(max(18, side * 0.06), h * 0.12, 40) : 0
    let spacing = min(24, h * 0.06)
    let dateHeight = options.showDate ? dateSize * 1.3 + spacing : 0
    // A dial has room beside it for the time in figures, as long as no detail is pushed out for it.
    let figures = min(side * 0.24, h * 0.3, 96)
    let withFigures = ClockItemGrid.Metrics(width: side, height: h - dateHeight - figures * 1.1 - spacing, count: items.count)
    let showsFigures = options.style == .analog && withFigures.shown >= items.count
    let grid = showsFigures ? withFigures : ClockItemGrid.Metrics(width: side, height: h - dateHeight, count: items.count)
    return HStack(spacing: gap) {
      face(time, w: size.width, h: size.height).frame(width: size.width, height: size.height)
      VStack(alignment: .leading, spacing: spacing) {
        if showsFigures { figuresLine(time, size: figures) }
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
      AnalogDial(style: options.analogStyle, time: time, showSeconds: options.showSeconds).frame(width: dial, height: dial)
    }
  }

  private func figuresLine(_ time: ClockTime, size: CGFloat) -> some View {
    HStack(alignment: .firstTextBaseline, spacing: 6) {
      Text(time.text(twelveHour: twelveHour))
        .font(Theme.number(size, weight: .bold))
        .foregroundStyle(Theme.textPrimary)
      if twelveHour {
        Text(time.isPM ? Calendar.current.pmSymbol : Calendar.current.amSymbol)
          .font(Theme.text(size * 0.26, weight: .semibold))
          .foregroundStyle(Theme.textSecondary)
      }
    }
    .lineLimit(1)
    .minimumScaleFactor(0.6)
    .frame(height: size * 1.1)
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

  private static func gap(_ width: CGFloat) -> CGFloat { max(6, width * 0.014) }

  private static func tile(_ count: Int, width: CGFloat, height: CGFloat) -> CGFloat {
    max(0, min((width - gap(width) * CGFloat(count - 1)) / CGFloat(count), height / 0.86, 340))
  }

  /// What the tiles take up of the room offered.
  static func size(tiles count: Int, width: CGFloat, height: CGFloat) -> CGSize {
    let tile = tile(count, width: width, height: height)
    return CGSize(width: tile * CGFloat(count) + gap(width) * CGFloat(count - 1), height: tile * 0.86)
  }

  var body: some View {
    let parts = [time.hourText(twelveHour: period != nil), time.minuteText] + (showSeconds ? [time.secondText] : [])
    let gap = Self.gap(width)
    let tile = Self.tile(parts.count, width: width, height: height)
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

  /// A light's width, and its height: the lights grow taller to use a card that is higher than wide.
  private static func light(columns: Int, width: CGFloat, height: CGFloat) -> CGSize {
    let pairs = CGFloat(columns / 2)
    let unit = max(0, min(width / (CGFloat(columns) * 1.3 - 0.3 + (pairs - 1) * 0.5), height / 6.1, 110))
    return CGSize(width: unit, height: min(unit * 1.7, max(unit, (height - unit * 1.9) / 4)))
  }

  /// What the lights and the digits under them take up of the room offered.
  static func size(columns: Int, width: CGFloat, height: CGFloat) -> CGSize {
    let light = light(columns: columns, width: width, height: height)
    let pairs = CGFloat(columns / 2)
    return CGSize(width: light.width * (CGFloat(columns) * 1.3 - 0.3 + (pairs - 1) * 0.5), height: light.height * 4 + light.width * 1.9)
  }

  var body: some View {
    let columns = time.binaryColumns(twelveHour: twelveHour, seconds: showSeconds)
    let digits = columns.map { $0.reduce(0) { $0 * 2 + ($1 ? 1 : 0) } }
    let light = Self.light(columns: columns.count, width: width, height: height)
    let unit = light.width
    HStack(alignment: .bottom, spacing: unit * 0.3) {
      ForEach(columns.indices, id: \.self) { i in
        VStack(spacing: unit * 0.3) {
          ForEach(columns[i].indices, id: \.self) { bit in
            Capsule()
              .fill(columns[i][bit] ? Theme.cpu : Theme.track)
              .frame(width: unit, height: light.height)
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

// MARK: - Details

/// One line of extra information: an icon, what it is, and its value.
struct ClockItem: Identifiable {
  let id: String
  let symbol: String
  let label: String
  let value: String
  var gauge: Gauge?

  /// A small picture of the value, beside its label.
  enum Gauge {
    /// How much of something has passed, 0–1.
    case progress(Double)
    /// How far the sun is from rising to setting, 0–1; nil while it is down.
    case sun(Double?)
  }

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
      // A sun or a moon says at a glance whether it is a good hour to call.
      let daytime = (6 ..< 18).contains(ClockTime(now, timeZone: zone).hour)
      return ClockItem(id: "zone." + id, symbol: daytime ? "sun.max.fill" : "moon.fill", label: ClockCalendar.city(id), value: clock(now, zone) + suffix)
    }
    for detail in ClockDetail.allCases where options.details.contains(detail) {
      switch detail {
      case .week:
        items.append(ClockItem(id: "week", symbol: "calendar", label: tr("주차", "Week"), value: String(ClockCalendar.week(now))))
      case .dayOfYear:
        let day = ClockCalendar.dayOfYear(now)
        items.append(ClockItem(id: "day", symbol: "chart.bar.fill", label: tr("올해", "Day"), value: "\(day.day) / \(day.total)",
                               gauge: .progress(Double(day.day) / Double(max(day.total, 1)))))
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
        let times = SunTimes(on: now, latitude: place.latitude, longitude: place.longitude, timeZone: zone)
        let passed: Double? = switch times {
        case let .day(sunrise, sunset) where now >= sunrise && now <= sunset && sunset > sunrise:
          now.timeIntervalSince(sunrise) / sunset.timeIntervalSince(sunrise)
        case .alwaysUp: 0.5
        default: nil
        }
        let value = switch times {
        // Without AM and PM, which go without saying here and would push the label out.
        case let .day(sunrise, sunset):
          ClockTime(sunrise, timeZone: zone).text(twelveHour: twelveHour) + " – " + ClockTime(sunset, timeZone: zone).text(twelveHour: twelveHour)
        case .alwaysUp: tr("종일 해가 떠 있음", "Up all day")
        case .alwaysDown: tr("종일 해가 뜨지 않음", "Down all day")
        }
        items.append(ClockItem(id: "sun", symbol: "sun.horizon.fill", label: tr("해", "Sun"), value: value, gauge: .sun(passed)))
      case .moon:
        let phase = MoonPhase(at: now)
        items.append(ClockItem(id: "moon", symbol: phase.symbol, label: tr("달", "Moon"), value: phase.title))
      }
    }
    return items
  }
}

/// The details as tiles: what it is in small type, its value under it, filled row by row from the left.
private struct ClockItemGrid: View {
  /// Columns and rows that fit; items past them are left out.
  struct Metrics {
    let columns: Int
    let rows: Int
    let rowHeight: CGFloat
    let columnGap: CGFloat = 20

    var height: CGFloat { CGFloat(rows) * rowHeight }
    var shown: Int { columns * rows }
    var valueSize: CGFloat { (rowHeight * 0.42).rounded() }
    var labelSize: CGFloat { max(13, (rowHeight * 0.27).rounded()) }

    init(width: CGFloat, height: CGFloat, count: Int) {
      let columns = max(1, min(Int((width + 20) / 180), 6, count))
      let wanted = (count + columns - 1) / columns
      let rows = min(wanted, max(0, Int(height / 44)))
      self.columns = columns
      self.rows = rows
      rowHeight = rows == 0 ? 0 : min(max(44, (height / CGFloat(rows)).rounded(.down)), 58)
    }
  }

  let items: [ClockItem]
  let metrics: Metrics

  var body: some View {
    VStack(spacing: 0) {
      ForEach(0 ..< metrics.rows, id: \.self) { row in
        HStack(alignment: .top, spacing: metrics.columnGap) {
          ForEach(0 ..< metrics.columns, id: \.self) { column in
            let index = row * metrics.columns + column
            Group {
              if index < items.count { tile(items[index]) } else { Color.clear }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
          }
        }
        .frame(height: metrics.rowHeight)
      }
    }
  }

  private func tile(_ item: ClockItem) -> some View {
    VStack(alignment: .leading, spacing: 1) {
      HStack(spacing: 5) {
        Image(systemName: item.symbol)
          .font(.system(size: metrics.labelSize * 0.9))
          .foregroundStyle(Theme.textTertiary)
        Text(item.label)
          .font(Theme.text(metrics.labelSize, weight: .medium))
          .foregroundStyle(Theme.textSecondary)
        switch item.gauge {
        case nil: EmptyView()
        case let .progress(value): UsageBar(value: value, tint: Theme.textSecondary, height: 4).frame(width: 44).padding(.leading, 3)
        case let .sun(passed): SunArc(passed: passed).frame(width: metrics.labelSize * 1.9, height: metrics.labelSize).padding(.leading, 3)
        }
      }
      Text(item.value)
        .font(Theme.number(metrics.valueSize, weight: .semibold))
        .foregroundStyle(Theme.textPrimary)
        .minimumScaleFactor(0.7)
    }
    .lineLimit(1)
  }
}

/// The sun's path over the day as a low arc, with the sun where it is now.
private struct SunArc: View {
  let passed: Double?

  var body: some View {
    Canvas { ctx, size in
      let radius = min(size.width / 2, size.height) - 2
      let center = CGPoint(x: size.width / 2, y: size.height - 1)
      var arc = Path()
      arc.addArc(center: center, radius: radius, startAngle: .degrees(180), endAngle: .degrees(360), clockwise: false)
      ctx.stroke(arc, with: .color(.white.opacity(0.22)), style: StrokeStyle(lineWidth: 1.5, lineCap: .round))
      guard let passed else { return }
      let angle = Double.pi * (1 - min(max(passed, 0), 1))
      let sun = CGPoint(x: center.x + radius * cos(angle), y: center.y - radius * sin(angle))
      ctx.fill(Path(ellipseIn: CGRect(x: sun.x - 3, y: sun.y - 3, width: 6, height: 6)), with: .color(Theme.warning))
    }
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
