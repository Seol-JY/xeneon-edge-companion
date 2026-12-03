import EdgeCore
import SwiftUI

/// Current weather and forecast for the place chosen in Settings. A 1×1 shows the current weather and
/// the next hours; wider cards add the coming days as columns, two-row cards list the week with temperature ranges.
struct WeatherWidget: View {
  @ObservedObject private var store = SettingsStore.shared

  var body: some View {
    let s = store.settings
    if let place = s.weatherPlace {
      // A new identity for another place, so each forecast is released by the view that retained it.
      PlaceWeather(place: place, fahrenheit: s.weatherUnit.isFahrenheit, showsSky: s.weatherSky, model: .at(place)).id(place)
    } else {
      WidgetCard {
        WeatherMessage(text: tr("설정 → 대시보드 → 날씨에서 지역을 골라 주세요", "Choose a place in Settings → Dashboard → Weather"))
      }
    }
  }
}

private struct PlaceWeather: View {
  let place: WeatherPlace
  let fahrenheit: Bool
  let showsSky: Bool
  @ObservedObject var model: WeatherModel
  @Environment(\.cardOpacity) private var cardOpacity

  var body: some View {
    let sky = showsSky ? model.forecast?.current : nil
    WidgetCard {
      if let sky { WeatherSky(place: place, current: sky) }
    } content: {
      if let forecast = model.forecast {
        WeatherContent(place: place, forecast: forecast, fahrenheit: fahrenheit,
                       outdated: model.failed && model.isStale, now: Date(), style: sky == nil ? .card : .sky)
      } else {
        WeatherMessage(text: model.failed
          ? tr("날씨를 불러오지 못했어요. 곧 다시 시도해요.", "Couldn't load the weather. Trying again soon.")
          : tr("날씨를 불러오는 중", "Loading the weather"))
      }
    }
    // The sky covers the card however clear that is, and brings its own text colours.
    .environment(\.cardOpacity, sky == nil ? cardOpacity : nil)
    .onAppear { model.retain() }
    .onDisappear { model.release() }
  }
}

/// The colours of a weather widget on the theme's card or on the sky.
struct WeatherStyle {
  let primary: Color
  let secondary: Color
  let tertiary: Color
  let track: Color
  let rain: Color
  let low: Color
  let high: Color
  let warning: Color
  var isSky = false

  static var card: WeatherStyle {
    WeatherStyle(primary: Theme.textPrimary, secondary: Theme.textSecondary, tertiary: Theme.textTertiary, track: Theme.track,
                 rain: Theme.netIn, low: Theme.netIn, high: Theme.heat, warning: Theme.warning)
  }

  static let sky = WeatherStyle(
    primary: Color(WeatherInk.primary), secondary: Color(WeatherInk.secondary), tertiary: Color(WeatherInk.tertiary),
    track: Color(WeatherInk.track), rain: Color(WeatherInk.rain), low: Color(WeatherInk.rain), high: Color(WeatherInk.warm),
    warning: Color(WeatherInk.warm), isSky: true)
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
  let now: Date
  let style: WeatherStyle

  var body: some View {
    let hours = forecast.hours(from: now), days = forecast.days(from: now)
    GeometryReader { geo in
      let w = geo.size.width, h = geo.size.height
      Group {
        switch WeatherLayout(content: geo.size) {
        case .tall: tall(hours, days, w: w)
        case .wide: wide(hours, days, w: w)
        case .compact: compact(hours, days, w: w)
        }
      }
      .frame(width: w, height: h, alignment: .topLeading)
    }
    .shadow(color: .black.opacity(style.isSky ? 0.4 : 0), radius: style.isSky ? 2 : 0, y: style.isSky ? 1 : 0)
    // Multicolour symbols are drawn for what is behind them.
    .environment(\.colorScheme, style.isSky ? .dark : Theme.colorScheme)
  }

  // MARK: Layouts

  private func compact(_ hours: [WeatherForecast.Hour], _ days: [WeatherForecast.Day], w: CGFloat) -> some View {
    VStack(alignment: .leading, spacing: 0) {
      placeName
      currentLine(size: 64)
      summary(days.first)
      Spacer(minLength: 8)
      hourStrip(hours, count: 4)
    }
  }

  /// One row high, two or more columns wide: now on the left, hours over days on the right.
  private func wide(_ hours: [WeatherForecast.Hour], _ days: [WeatherForecast.Day], w: CGFloat) -> some View {
    HStack(spacing: 28) {
      VStack(alignment: .leading, spacing: 0) {
        placeName
        currentLine(size: 64)
        summary(days.first)
        Spacer(minLength: 8)
        details
      }
      .frame(width: 200, alignment: .leading)
      VStack(spacing: 0) {
        hourStrip(hours, count: slots(w - 228))
        Spacer(minLength: 10)
        Rectangle().fill(style.track).frame(height: 1)
        Spacer(minLength: 10)
        dayStrip(days, count: min(slots(w - 228), 7))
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
          summary(days.first)
        }
        if w >= 560 {
          Spacer(minLength: 0)
          details.padding(.top, 16)
        }
      }
      if w < 560 { details.padding(.top, 12) }
      Spacer(minLength: 16)
      hourStrip(hours, count: slots(w))
      Spacer(minLength: 16)
      dayList(days)
    }
  }

  /// Forecast columns that fit at a readable width.
  private func slots(_ width: CGFloat) -> Int { max(4, Int(width / 62)) }

  // MARK: Parts

  private var placeName: some View {
    HStack(spacing: 7) {
      Text(place.name)
        .font(Theme.text(16, weight: .medium))
        .foregroundStyle(style.secondary)
        .lineLimit(1)
      if outdated {
        Circle().fill(style.warning).frame(width: 5, height: 5)
          .help(tr("날씨를 갱신하지 못했어요", "The weather hasn't updated"))
      }
    }
  }

  private func currentLine(size: CGFloat) -> some View {
    HStack(spacing: 14) {
      Text(degrees(forecast.current.temperature))
        .font(Theme.number(size, weight: .bold))
        .foregroundStyle(style.primary)
        .lineLimit(1)
        .minimumScaleFactor(0.7)
      WeatherIcon(condition: forecast.current.condition, isDay: forecast.current.isDay, size: size * 0.62, style: style)
    }
  }

  private func summary(_ today: WeatherForecast.Day?) -> some View {
    VStack(alignment: .leading, spacing: 4) {
      if let condition = forecast.current.condition {
        Text(condition.title)
          .font(Theme.text(18, weight: .semibold))
          .foregroundStyle(style.primary)
      }
      if let today {
        HStack(spacing: 12) {
          extremum(today.high, symbol: "arrow.up", tint: style.high)
          extremum(today.low, symbol: "arrow.down", tint: style.low)
        }
      }
    }
    .lineLimit(1)
  }

  private func extremum(_ celsius: Double, symbol: String, tint: Color) -> some View {
    HStack(spacing: 4) {
      Image(systemName: symbol).font(.system(size: 11, weight: .bold)).foregroundStyle(tint)
      Text(degrees(celsius)).font(Theme.number(16, weight: .medium)).foregroundStyle(style.secondary)
    }
  }

  private var details: some View {
    let c = forecast.current
    return VStack(alignment: .leading, spacing: 5) {
      if let apparent = c.apparent { detail("thermometer.medium", tr("체감 \(degrees(apparent))", "Feels like \(degrees(apparent))")) }
      if let humidity = c.humidity { detail("humidity.fill", tr("습도 \(Int(humidity.rounded()))%", "Humidity \(Int(humidity.rounded()))%")) }
      if let wind = c.wind { detail("wind", "\(WeatherUnits.wind(wind, fahrenheit: fahrenheit)) \(fahrenheit ? "mph" : "km/h")") }
    }
  }

  private func detail(_ symbol: String, _ text: String) -> some View {
    HStack(spacing: 8) {
      Image(systemName: symbol).font(.system(size: 13)).frame(width: 18)
      Text(text).font(Theme.text(14, weight: .medium)).monospacedDigit().lineLimit(1)
    }
    .foregroundStyle(style.secondary)
  }

  private func hourStrip(_ hours: [WeatherForecast.Hour], count: Int) -> some View {
    HStack(spacing: 0) {
      ForEach(Array(hours.prefix(count).enumerated()), id: \.element.date) { i, hour in
        column(title: i == 0 ? tr("지금", "Now") : WeatherDates.hour(hour.date, in: forecast.timeZone),
               condition: hour.condition, isDay: hour.isDay, precipitation: hour.precipitation) {
          Text(degrees(hour.temperature)).foregroundStyle(style.primary)
        }
      }
    }
  }

  private func dayStrip(_ days: [WeatherForecast.Day], count: Int) -> some View {
    HStack(spacing: 0) {
      ForEach(Array(days.prefix(count).enumerated()), id: \.element.date) { i, day in
        column(title: dayName(day, index: i), condition: day.condition, isDay: true, precipitation: day.precipitation) {
          HStack(spacing: 5) {
            Text(degrees(day.high)).foregroundStyle(style.primary)
            Text(degrees(day.low)).foregroundStyle(style.tertiary)
          }
        }
      }
    }
  }

  private func column<Value: View>(title: String, condition: WeatherCondition?, isDay: Bool, precipitation: Double?,
                                   @ViewBuilder value: () -> Value) -> some View {
    VStack(spacing: 5) {
      Text(title).font(Theme.text(13, weight: .medium)).foregroundStyle(style.secondary)
      WeatherIcon(condition: condition, isDay: isDay, size: 24, style: style).frame(height: 30)
      // Always takes its line, so the columns stay aligned.
      Text(chance(precipitation) ?? " ").font(Theme.number(12, weight: .medium)).foregroundStyle(style.rain)
      value().font(Theme.number(16, weight: .semibold))
    }
    .lineLimit(1)
    .minimumScaleFactor(0.7)
    .frame(maxWidth: .infinity)
  }

  private func dayList(_ days: [WeatherForecast.Day]) -> some View {
    let low = days.map(\.low).min() ?? 0, high = days.map(\.high).max() ?? 1
    return VStack(spacing: 0) {
      ForEach(Array(days.enumerated()), id: \.element.date) { i, day in
        HStack(spacing: 8) {
          Text(dayName(day, index: i))
            .font(Theme.text(15, weight: .medium)).foregroundStyle(style.primary)
            .frame(width: 46, alignment: .leading)
          VStack(spacing: 0) {
            WeatherIcon(condition: day.condition, isDay: true, size: 19, style: style)
            if let chance = chance(day.precipitation) {
              Text(chance).font(Theme.number(11, weight: .medium)).foregroundStyle(style.rain)
            }
          }
          .frame(width: 38)
          Text(degrees(day.low)).font(Theme.number(15, weight: .medium)).foregroundStyle(style.tertiary)
            .frame(width: 40, alignment: .trailing)
          TemperatureRange(low: day.low, high: day.high, in: low ... max(high, low + 1), style: style)
          Text(degrees(day.high)).font(Theme.number(15, weight: .semibold)).foregroundStyle(style.primary)
            .frame(width: 40, alignment: .trailing)
        }
        .lineLimit(1)
        .minimumScaleFactor(0.7)
        .frame(height: 40)
      }
    }
  }

  // MARK: Text

  private func degrees(_ celsius: Double) -> String { "\(WeatherUnits.degrees(celsius, fahrenheit: fahrenheit))°" }

  /// Small chances are left out to keep dry days quiet.
  private func chance(_ precipitation: Double?) -> String? {
    precipitation.flatMap { $0 >= 10 ? "\(Int($0.rounded()))%" : nil }
  }

  private func dayName(_ day: WeatherForecast.Day, index: Int) -> String {
    index == 0 ? tr("오늘", "Today") : WeatherDates.weekday(day.date, in: forecast.timeZone)
  }
}

private struct WeatherIcon: View {
  let condition: WeatherCondition?
  let isDay: Bool
  let size: CGFloat
  let style: WeatherStyle

  var body: some View {
    Image(systemName: condition?.symbol(isDay: isDay) ?? "questionmark")
      .symbolRenderingMode(.multicolor)
      .font(.system(size: size))
      .foregroundStyle(style.secondary)
      .accessibilityLabel(condition?.title ?? "")
  }
}

/// A day's low to high, placed within the whole week's range.
private struct TemperatureRange: View {
  let low: Double
  let high: Double
  let range: ClosedRange<Double>
  let style: WeatherStyle

  init(low: Double, high: Double, in range: ClosedRange<Double>, style: WeatherStyle) {
    self.low = low
    self.high = high
    self.range = range
    self.style = style
  }

  var body: some View {
    GeometryReader { geo in
      let scale = geo.size.width / (range.upperBound - range.lowerBound)
      let width = max(6, (high - low) * scale)
      ZStack(alignment: .leading) {
        Capsule().fill(style.track)
        Capsule()
          .fill(LinearGradient(colors: [style.low, style.high], startPoint: .leading, endPoint: .trailing))
          .frame(width: width)
          .offset(x: min((low - range.lowerBound) * scale, geo.size.width - width))
      }
    }
    .frame(height: 6)
  }
}

/// Hour and weekday labels in the place's own time zone.
private enum WeatherDates {
  private static let hourFormatter = formatter("j")
  private static let weekdayFormatter = formatter("EEE")

  static func hour(_ date: Date, in timeZone: TimeZone) -> String { string(date, hourFormatter, timeZone) }
  static func weekday(_ date: Date, in timeZone: TimeZone) -> String { string(date, weekdayFormatter, timeZone) }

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
