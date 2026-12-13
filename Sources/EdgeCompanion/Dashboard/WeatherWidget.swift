import EdgeCore
import SwiftUI

/// Current weather and forecast for the place chosen in Settings. A 1×1 shows the current weather and
/// the next hours; wider cards draw the hours as a curve over the coming days, two-row cards list the week.
struct WeatherWidget: View {
  @ObservedObject private var model = WeatherModel.shared
  @ObservedObject private var store = SettingsStore.shared

  var body: some View {
    WidgetCard {
      WeatherBackdrop(current: store.settings.weatherPlace == nil ? nil : model.forecast?.current)
    } content: {
      if let place = store.settings.weatherPlace {
        if let forecast = model.forecast {
          WeatherContent(place: place, forecast: forecast, fahrenheit: store.settings.weatherUnit.isFahrenheit,
                         outdated: model.failed && model.isStale, updated: model.updated, now: Date())
        } else {
          WeatherMessage(text: Self.message(model.problem))
        }
      } else {
        WeatherMessage(text: tr("설정 → 대시보드 → 날씨에서 지역을 골라 주세요", "Choose a place in Settings → Dashboard → Weather"))
      }
    }
    .onAppear { model.retain() }
    .onDisappear { model.release() }
  }

  private static func message(_ problem: WeatherModel.Problem?) -> String {
    switch problem {
    case nil: return tr("날씨를 불러오는 중", "Loading the weather")
    case .network: return tr("날씨를 불러오지 못했어요. 곧 다시 시도해요.", "Couldn't load the weather. Trying again soon.")
    case .missingKey: return tr("설정 → 대시보드 → 날씨에 기상청 인증키를 넣어 주세요", "Enter the KMA service key in Settings → Dashboard → Weather")
    case .refusedKey: return tr("기상청이 인증키를 받지 않았어요. 키와 활용신청 상태를 확인해 주세요", "KMA refused the service key. Check the key and that the service is approved")
    case .outsideKorea: return tr("기상청 예보는 한국 지역만 볼 수 있어요. 설정에서 예보 출처를 바꿔 주세요", "KMA covers Korea only. Pick another forecast source in Settings")
    }
  }
}

private struct WeatherMessage: View {
  let text: String

  var body: some View {
    VStack(spacing: 14) {
      Image(systemName: "cloud.sun.fill")
        .font(.system(size: 40))
        .foregroundStyle(Theme.textTertiary)
      Text(text)
        .font(Theme.text(15, weight: .medium))
        .foregroundStyle(Theme.textSecondary)
        .multilineTextAlignment(.center)
        .fixedSize(horizontal: false, vertical: true)
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity)
  }
}

struct WeatherContent: View {
  let place: WeatherPlace
  let forecast: WeatherForecast
  let fahrenheit: Bool
  /// Requests keep failing and the values shown are over an hour old.
  let outdated: Bool
  /// When the values shown were received.
  var updated: Date?
  let now: Date

  var body: some View {
    let hours = forecast.hours(from: now), days = forecast.days(from: now)
    GeometryReader { geo in
      let w = geo.size.width, h = geo.size.height
      Group {
        if h >= 480 { tall(hours, days, w: w) }
        else if w >= 560 { wide(hours, days, w: w) }
        else { compact(hours, days) }
      }
      .frame(width: w, height: h, alignment: .topLeading)
    }
  }

  // MARK: Layouts

  private func compact(_ hours: [WeatherForecast.Hour], _ days: [WeatherForecast.Day]) -> some View {
    VStack(alignment: .leading, spacing: 0) {
      placeName
      currentLine(size: 64)
      conditionLine(days.first)
      outlookLine
      Spacer(minLength: 8)
      hourStrip(hours, count: 4)
    }
  }

  /// One row high, two or more columns wide: now on the left, the hours' curve over the days on the right.
  private func wide(_ hours: [WeatherForecast.Hour], _ days: [WeatherForecast.Day], w: CGFloat) -> some View {
    let side: CGFloat = 244, gap: CGFloat = 28
    return HStack(spacing: gap) {
      VStack(alignment: .leading, spacing: 0) {
        placeName
        currentLine(size: 64)
        conditionLine(days.first)
        outlookLine
        Spacer(minLength: 8)
        stats
      }
      .frame(width: side, alignment: .leading)
      VStack(spacing: 0) {
        HourChart(hours: hours, timeZone: forecast.timeZone, fahrenheit: fahrenheit)
        Rectangle().fill(Theme.track).frame(height: 1).padding(.vertical, 10)
        dayStrip(days, count: min(max(4, Int((w - side - gap) / 62)), 7))
      }
    }
  }

  /// Two rows high.
  private func tall(_ hours: [WeatherForecast.Hour], _ days: [WeatherForecast.Day], w: CGFloat) -> some View {
    VStack(alignment: .leading, spacing: 0) {
      placeName
      HStack(alignment: .top, spacing: 28) {
        VStack(alignment: .leading, spacing: 0) {
          currentLine(size: 76)
          conditionLine(days.first)
          outlookLine
        }
        if w >= 560 {
          Spacer(minLength: 0)
          stats.frame(width: 264).padding(.top, 18)
        }
      }
      if w < 560 { stats.padding(.top, 12) }
      HourChart(hours: hours, timeZone: forecast.timeZone, fahrenheit: fahrenheit)
        .frame(minHeight: 96, maxHeight: 170)
        .padding(.vertical, 12)
      dayList(days)
    }
  }

  // MARK: Parts

  private var placeName: some View {
    HStack(spacing: 7) {
      Text(place.name)
        .font(Theme.text(16, weight: .medium))
        .foregroundStyle(Theme.textSecondary)
      if outdated {
        Text(age)
          .font(Theme.text(13, weight: .medium))
          .foregroundStyle(Theme.warning)
      }
    }
    .lineLimit(1)
  }

  /// How old the values are, once they are too old to pass as current.
  private var age: String {
    guard let updated else { return tr("갱신 안 됨", "Not updated") }
    let hours = max(1, Int(now.timeIntervalSince(updated) / 3600))
    return hours >= 24 ? tr("\(hours / 24)일 전", "\(hours / 24)d ago") : tr("\(hours)시간 전", "\(hours)h ago")
  }

  private func currentLine(size: CGFloat) -> some View {
    HStack(spacing: 14) {
      Text(degrees(forecast.current.temperature))
        .font(Theme.number(size, weight: .bold))
        .foregroundStyle(Theme.textPrimary)
        .lineLimit(1)
        .minimumScaleFactor(0.7)
      WeatherIcon(condition: forecast.current.condition, isDay: forecast.current.isDay, size: size * 0.62)
    }
  }

  /// The sky in words, then today's high and low.
  private func conditionLine(_ today: WeatherForecast.Day?) -> some View {
    HStack(spacing: 12) {
      if let condition = forecast.current.condition {
        Text(condition.title)
          .font(Theme.text(18, weight: .semibold))
          .foregroundStyle(Theme.textPrimary)
      }
      if let today {
        extremum(today.high, symbol: "arrow.up", tint: Theme.heat)
        extremum(today.low, symbol: "arrow.down", tint: Theme.netIn)
      }
    }
    .lineLimit(1)
    .minimumScaleFactor(0.8)
  }

  private func extremum(_ celsius: Double, symbol: String, tint: Color) -> some View {
    HStack(spacing: 4) {
      Image(systemName: symbol).font(.system(size: 11, weight: .bold)).foregroundStyle(tint)
      Text(degrees(celsius)).font(Theme.number(16, weight: .medium)).foregroundStyle(Theme.textSecondary)
    }
  }

  /// What changes next, when there is something to say.
  @ViewBuilder
  private var outlookLine: some View {
    if let text = outlookText {
      Text(text)
        .font(Theme.text(16, weight: .medium))
        .foregroundStyle(Theme.textSecondary)
        .lineLimit(1)
        .minimumScaleFactor(0.75)
        .padding(.top, 6)
    }
  }

  private var outlookText: String? {
    switch forecast.outlook(from: now) {
    case nil: return nil
    case let .starts(condition, at: date):
      let hour = WeatherDates.hour(date, from: now, in: forecast.timeZone)
      return tr("\(hour)부터 \(condition.title)", "\(condition.title) from \(hour)")
    case let .clears(at: date):
      let hour = WeatherDates.hour(date, from: now, in: forecast.timeZone)
      return tr("\(hour)쯤 그쳐요", "Clearing around \(hour)")
    case let .tomorrow(warmerBy: change):
      let degrees = Int(abs(fahrenheit ? change * 9 / 5 : change).rounded())
      return change > 0
        ? tr("내일은 \(degrees)° 더 따뜻해요", "\(degrees)° warmer tomorrow")
        : tr("내일은 \(degrees)° 더 추워요", "\(degrees)° colder tomorrow")
    }
  }

  /// Feels-like, humidity and wind, side by side.
  private var stats: some View {
    let c = forecast.current
    return HStack(alignment: .top, spacing: 8) {
      if let apparent = c.apparent { stat(tr("체감", "Feels like"), degrees(apparent)) }
      if let humidity = c.humidity { stat(tr("습도", "Humidity"), "\(Int(humidity.rounded()))", unit: "%") }
      if let wind = c.wind { stat(tr("바람", "Wind"), "\(WeatherUnits.wind(wind, fahrenheit: fahrenheit))", unit: fahrenheit ? "mph" : "km/h") }
    }
  }

  private func stat(_ label: String, _ value: String, unit: String? = nil) -> some View {
    VStack(alignment: .leading, spacing: 2) {
      Text(label).font(Theme.text(13, weight: .medium)).foregroundStyle(Theme.textSecondary)
      HStack(alignment: .firstTextBaseline, spacing: 2) {
        Text(value).font(Theme.number(20, weight: .semibold)).foregroundStyle(Theme.textPrimary)
        if let unit { Text(unit).font(Theme.text(12, weight: .medium)).foregroundStyle(Theme.textSecondary) }
      }
    }
    .lineLimit(1)
    .minimumScaleFactor(0.75)
    .frame(maxWidth: .infinity, alignment: .leading)
  }

  private func hourStrip(_ hours: [WeatherForecast.Hour], count: Int) -> some View {
    let shown = Array(hours.prefix(count))
    let rainy = shown.contains { chance($0.precipitation) != nil }
    return HStack(spacing: 0) {
      ForEach(Array(shown.enumerated()), id: \.element.date) { i, hour in
        VStack(spacing: 5) {
          Text(i == 0 ? tr("지금", "Now") : WeatherDates.hour(hour.date, in: forecast.timeZone))
            .font(Theme.text(13, weight: .medium)).foregroundStyle(Theme.textSecondary)
          WeatherIcon(condition: hour.condition, isDay: hour.isDay, size: 24).frame(height: 30)
          // Takes its line in every column once any of them has one, so they stay aligned.
          if rainy { chanceText(hour.precipitation) }
          Text(degrees(hour.temperature)).font(Theme.number(17, weight: .semibold)).foregroundStyle(Theme.textPrimary)
        }
        .lineLimit(1)
        .minimumScaleFactor(0.7)
        .frame(maxWidth: .infinity)
      }
    }
  }

  /// The coming days as columns, each with its low to high placed within the range of all of them.
  private func dayStrip(_ days: [WeatherForecast.Day], count: Int) -> some View {
    let shown = Array(days.prefix(count))
    let low = shown.map(\.low).min() ?? 0, high = shown.map(\.high).max() ?? 1
    let rainy = shown.contains { chance($0.precipitation) != nil }
    return HStack(spacing: 0) {
      ForEach(Array(shown.enumerated()), id: \.element.date) { i, day in
        VStack(spacing: 4) {
          Text(dayName(day, index: i))
            .font(Theme.text(13, weight: .medium))
            .foregroundStyle(i == 0 ? Theme.textPrimary : Theme.textSecondary)
          WeatherIcon(condition: day.condition, isDay: true, size: 22).frame(height: 27)
          if rainy { chanceText(day.precipitation) }
          HStack(spacing: 7) {
            TemperatureRange(low: day.low, high: day.high, in: low ... max(high, low + 1), axis: .vertical)
            VStack(alignment: .trailing, spacing: 1) {
              Text(degrees(day.high)).font(Theme.number(15, weight: .semibold)).foregroundStyle(Theme.textPrimary)
              Text(degrees(day.low)).font(Theme.number(15, weight: .medium)).foregroundStyle(Theme.textTertiary)
            }
          }
          .frame(height: 38)
        }
        .lineLimit(1)
        .minimumScaleFactor(0.7)
        .frame(maxWidth: .infinity)
      }
    }
  }

  private func dayList(_ days: [WeatherForecast.Day]) -> some View {
    let low = days.map(\.low).min() ?? 0, high = days.map(\.high).max() ?? 1
    return VStack(spacing: 0) {
      ForEach(Array(days.enumerated()), id: \.element.date) { i, day in
        HStack(spacing: 8) {
          Text(dayName(day, index: i))
            .font(Theme.text(15, weight: .medium)).foregroundStyle(Theme.textPrimary)
            .frame(width: 46, alignment: .leading)
          HStack(spacing: 5) {
            WeatherIcon(condition: day.condition, isDay: true, size: 19).frame(width: 28)
            chanceText(day.precipitation)
          }
          .frame(width: 70, alignment: .leading)
          Text(degrees(day.low)).font(Theme.number(15, weight: .medium)).foregroundStyle(Theme.textTertiary)
            .frame(width: 40, alignment: .trailing)
          TemperatureRange(low: day.low, high: day.high, in: low ... max(high, low + 1))
          Text(degrees(day.high)).font(Theme.number(15, weight: .semibold)).foregroundStyle(Theme.textPrimary)
            .frame(width: 40, alignment: .trailing)
        }
        .lineLimit(1)
        .minimumScaleFactor(0.7)
        .frame(height: 40)
      }
    }
  }

  private func chanceText(_ precipitation: Double?) -> some View {
    Text(chance(precipitation) ?? " ").font(Theme.number(12, weight: .medium)).foregroundStyle(Theme.netIn)
  }

  // MARK: Text

  private func degrees(_ celsius: Double) -> String { "\(WeatherUnits.degrees(celsius, fahrenheit: fahrenheit))°" }

  /// Only chances worth planning around; the rest would be a row of small numbers on every dry day.
  private func chance(_ precipitation: Double?) -> String? {
    precipitation.flatMap { $0 >= 30 ? "\(Int($0.rounded()))%" : nil }
  }

  private func dayName(_ day: WeatherForecast.Day, index: Int) -> String {
    index == 0 ? tr("오늘", "Today") : WeatherDates.weekday(day.date, in: forecast.timeZone)
  }
}

/// The coming hours as one temperature curve, with the chance of rain as bars under it. An icon
/// appears only where the sky changes, so a steady afternoon is not a row of the same cloud.
private struct HourChart: View {
  let hours: [WeatherForecast.Hour]
  let timeZone: TimeZone
  let fahrenheit: Bool

  var body: some View {
    GeometryReader { geo in
      let shown = Array(hours.prefix(min(24, max(6, Int(geo.size.width / 38)))))
      if shown.count > 1 {
        let metrics = Metrics(hours: shown, size: geo.size)
        ZStack(alignment: .topLeading) {
          Canvas { ctx, _ in draw(shown, metrics, in: &ctx) }
          ForEach(metrics.icons, id: \.self) { i in
            WeatherIcon(condition: shown[i].condition, isDay: shown[i].isDay, size: 20)
              .position(x: metrics.x(i), y: Metrics.iconRow / 2)
          }
        }
      }
    }
  }

  struct Metrics {
    static let iconRow: CGFloat = 28
    static let labelRow: CGFloat = 22
    static let timeRow: CGFloat = 20
    static let rainRow: CGFloat = 24

    let step: CGFloat
    let size: CGSize
    /// Every how many hours a temperature and a time are written.
    let every: Int
    let hasRain: Bool
    let low: Double
    let high: Double
    let icons: [Int]

    init(hours: [WeatherForecast.Hour], size: CGSize) {
      self.size = size
      step = size.width / CGFloat(hours.count)
      every = max(1, Int((58 / step).rounded(.up)))
      hasRain = hours.contains { ($0.precipitation ?? 0) >= 10 }
      // At least four degrees from top to bottom, so a steady day draws as a calm line.
      let lowest = hours.map(\.temperature).min() ?? 0, highest = hours.map(\.temperature).max() ?? 0
      let span = max(highest - lowest, 4), middle = (highest + lowest) / 2
      low = middle - span / 2
      high = middle + span / 2
      var icons = [0], last = hours[0].condition?.symbol(isDay: hours[0].isDay)
      for i in hours.indices.dropFirst() {
        let symbol = hours[i].condition?.symbol(isDay: hours[i].isDay)
        guard symbol != last, CGFloat(i - (icons.last ?? 0)) * step >= 40 else { continue }
        icons.append(i)
        last = symbol
      }
      self.icons = icons
    }

    var plotTop: CGFloat { Self.iconRow + Self.labelRow }
    var plotBottom: CGFloat { max(plotTop + 8, size.height - Self.timeRow - (hasRain ? Self.rainRow : 6)) }
    func x(_ i: Int) -> CGFloat { (CGFloat(i) + 0.5) * step }
    func y(_ temperature: Double) -> CGFloat {
      plotBottom - CGFloat((temperature - low) / (high - low)) * (plotBottom - plotTop)
    }
  }

  private func draw(_ hours: [WeatherForecast.Hour], _ m: Metrics, in ctx: inout GraphicsContext) {
    let points = hours.indices.map { CGPoint(x: m.x($0), y: m.y(hours[$0].temperature)) }
    var line = Path()
    line.move(to: points[0])
    for i in points.indices.dropFirst() {
      let middle = (points[i - 1].x + points[i].x) / 2
      line.addCurve(to: points[i], control1: CGPoint(x: middle, y: points[i - 1].y), control2: CGPoint(x: middle, y: points[i].y))
    }
    let floor = m.size.height - Metrics.timeRow
    var fill = line
    fill.addLine(to: CGPoint(x: points[points.count - 1].x, y: floor))
    fill.addLine(to: CGPoint(x: points[0].x, y: floor))
    fill.closeSubpath()
    ctx.fill(fill, with: .linearGradient(Gradient(colors: [.white.opacity(0.13), .white.opacity(0)]),
                                         startPoint: CGPoint(x: 0, y: m.plotTop), endPoint: CGPoint(x: 0, y: floor)))

    if m.hasRain {
      let width = min(m.step * 0.5, 14)
      for (i, hour) in hours.enumerated() {
        guard let chance = hour.precipitation, chance >= 10 else { continue }
        let height = max(2, CGFloat(chance / 100) * (Metrics.rainRow - 4))
        let bar = CGRect(x: m.x(i) - width / 2, y: floor - 2 - height, width: width, height: height)
        ctx.fill(Path(roundedRect: bar, cornerRadius: min(3, width / 2)), with: .color(Theme.netIn.opacity(0.35 + 0.6 * chance / 100)))
      }
      // The highest chance in figures, beside its bar; the bars alone say when.
      if let peak = hours.indices.max(by: { (hours[$0].precipitation ?? 0) < (hours[$1].precipitation ?? 0) }),
         let chance = hours[peak].precipitation, chance >= 30 {
        let trailing = peak < hours.count - 2
        ctx.draw(Text("\(Int(chance.rounded()))%").font(Theme.number(12, weight: .semibold)).foregroundColor(Theme.netIn),
                 at: CGPoint(x: m.x(peak) + (trailing ? 1 : -1) * (width / 2 + 5), y: floor - 3), anchor: trailing ? .bottomLeading : .bottomTrailing)
      }
    }

    ctx.stroke(line, with: .color(.white.opacity(0.85)), style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
    for i in hours.indices where i.isMultiple(of: m.every) {
      let dot = CGRect(x: points[i].x - 3.5, y: points[i].y - 3.5, width: 7, height: 7)
      ctx.fill(Path(ellipseIn: dot.insetBy(dx: -2, dy: -2)), with: .color(Theme.card))
      ctx.fill(Path(ellipseIn: dot), with: .color(.white.opacity(0.93)))
      ctx.draw(Text("\(WeatherUnits.degrees(hours[i].temperature, fahrenheit: fahrenheit))°")
        .font(Theme.number(16, weight: .semibold)).foregroundColor(.white.opacity(0.93)),
        at: CGPoint(x: points[i].x, y: points[i].y - 8), anchor: .bottom)
      ctx.draw(Text(i == 0 ? tr("지금", "Now") : WeatherDates.hour(hours[i].date, in: timeZone))
        .font(Theme.text(13, weight: .medium)).foregroundColor(.white.opacity(0.55)),
        at: CGPoint(x: points[i].x, y: m.size.height), anchor: .bottom)
    }
  }
}

/// A faint wash of the sky's colour behind the card.
private struct WeatherBackdrop: View {
  let current: WeatherForecast.Current?

  var body: some View {
    if let tint {
      LinearGradient(colors: [tint, tint.opacity(0)], startPoint: .topLeading, endPoint: UnitPoint(x: 0.75, y: 1))
    }
  }

  private var tint: Color? {
    guard let current, let condition = current.condition else { return nil }
    let night = Color(red: 0.40, green: 0.38, blue: 0.92).opacity(0.17)
    switch condition {
    case .clear: return current.isDay ? Color(red: 0.98, green: 0.66, blue: 0.22).opacity(0.15) : night
    case .partlyCloudy: return current.isDay ? Color(red: 0.36, green: 0.62, blue: 0.98).opacity(0.15) : night
    case .cloudy, .fog: return Color.white.opacity(0.05)
    case .drizzle, .rain, .heavyRain, .thunderstorm: return Color(red: 0.22, green: 0.50, blue: 0.95).opacity(0.20)
    case .sleet, .snow: return Color(red: 0.72, green: 0.86, blue: 1).opacity(0.13)
    }
  }
}

private struct WeatherIcon: View {
  let condition: WeatherCondition?
  let isDay: Bool
  let size: CGFloat

  var body: some View {
    Image(systemName: condition?.symbol(isDay: isDay) ?? "questionmark")
      .symbolRenderingMode(.multicolor)
      .font(.system(size: size))
      .foregroundStyle(Theme.textSecondary)
      .accessibilityLabel(condition?.title ?? "")
  }
}

/// A day's low to high, placed within the whole week's range.
private struct TemperatureRange: View {
  let low: Double
  let high: Double
  let range: ClosedRange<Double>
  let axis: Axis

  init(low: Double, high: Double, in range: ClosedRange<Double>, axis: Axis = .horizontal) {
    self.low = low
    self.high = high
    self.range = range
    self.axis = axis
  }

  var body: some View {
    GeometryReader { geo in
      let length = axis == .horizontal ? geo.size.width : geo.size.height
      let scale = length / (range.upperBound - range.lowerBound)
      let filled = max(6, (high - low) * scale)
      let start = min((low - range.lowerBound) * scale, length - filled)
      if axis == .horizontal {
        ZStack(alignment: .leading) {
          Capsule().fill(Theme.track)
          Capsule()
            .fill(LinearGradient(colors: [Theme.netIn, Theme.heat], startPoint: .leading, endPoint: .trailing))
            .frame(width: filled)
            .offset(x: start)
        }
      } else {
        ZStack(alignment: .bottom) {
          Capsule().fill(Theme.track)
          Capsule()
            .fill(LinearGradient(colors: [Theme.netIn, Theme.heat], startPoint: .bottom, endPoint: .top))
            .frame(height: filled)
            .offset(y: -start)
        }
      }
    }
    .frame(width: axis == .vertical ? 6 : nil, height: axis == .horizontal ? 6 : nil)
  }
}

/// Hour and weekday labels in the place's own time zone.
private enum WeatherDates {
  private static let hourFormatter = formatter("j")
  private static let weekdayFormatter = formatter("EEE")

  static func hour(_ date: Date, in timeZone: TimeZone) -> String { string(date, hourFormatter, timeZone) }
  static func weekday(_ date: Date, in timeZone: TimeZone) -> String { string(date, weekdayFormatter, timeZone) }

  /// The hour, with "tomorrow" in front once it is past midnight.
  static func hour(_ date: Date, from now: Date, in timeZone: TimeZone) -> String {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = timeZone
    let text = hour(date, in: timeZone)
    return calendar.isDate(date, inSameDayAs: now) ? text : tr("내일 \(text)", "\(text) tomorrow")
  }

  private static func formatter(_ template: String) -> DateFormatter {
    let f = DateFormatter()
    f.setLocalizedDateFormatFromTemplate(template)
    return f
  }

  private static func string(_ date: Date, _ formatter: DateFormatter, _ timeZone: TimeZone) -> String {
    if formatter.timeZone != timeZone { formatter.timeZone = timeZone }
    return formatter.string(from: date)
  }
}

extension WeatherCondition {
  var title: String {
    switch self {
    case .clear: return tr("맑음", "Clear")
    case .partlyCloudy: return tr("구름 조금", "Partly cloudy")
    case .cloudy: return tr("흐림", "Cloudy")
    case .fog: return tr("안개", "Fog")
    case .drizzle: return tr("이슬비", "Drizzle")
    case .rain: return tr("비", "Rain")
    case .heavyRain: return tr("강한 비", "Heavy rain")
    case .sleet: return tr("어는 비", "Freezing rain")
    case .snow: return tr("눈", "Snow")
    case .thunderstorm: return tr("뇌우", "Thunderstorm")
    }
  }
}
