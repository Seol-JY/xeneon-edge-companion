import Foundation

/// The Korea Meteorological Administration's short-term forecast from data.go.kr: hourly for about
/// three days on a 5 km grid, for places in Korea, with the service key each user is issued.
public enum KMA {
  public enum Failure: Error, Equatable {
    /// The place is off the forecast grid.
    case outsideKorea
    /// The key was refused.
    case key
    /// Nothing has been published for the requested time yet.
    case noData
  }

  /// When a forecast or observation was issued, in the form the API takes.
  public struct Base: Equatable, Sendable {
    public var date: String
    public var time: String
  }

  /// One forecast value.
  public struct Item: Equatable, Sendable {
    public var category: String
    public var date: Date
    public var value: Double
  }

  public static let timeZone = TimeZone(identifier: "Asia/Seoul") ?? TimeZone(secondsFromGMT: 9 * 3600)!

  private static var calendar: Calendar {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = timeZone
    return calendar
  }

  // MARK: Grid

  /// The forecast grid cell holding a coordinate (Lambert conformal conic, as KMA defines it), or
  /// nil off the grid.
  public static func grid(latitude: Double, longitude: Double) -> (x: Int, y: Int)? {
    let rad = Double.pi / 180
    let re = 6371.00877 / 5.0
    let slat1 = 30.0 * rad, slat2 = 60.0 * rad, olon = 126.0 * rad, olat = 38.0 * rad
    var sn = tan(.pi * 0.25 + slat2 * 0.5) / tan(.pi * 0.25 + slat1 * 0.5)
    sn = log(cos(slat1) / cos(slat2)) / log(sn)
    var sf = tan(.pi * 0.25 + slat1 * 0.5)
    sf = pow(sf, sn) * cos(slat1) / sn
    let ro = re * sf / pow(tan(.pi * 0.25 + olat * 0.5), sn)
    let ra = re * sf / pow(tan(.pi * 0.25 + latitude * rad * 0.5), sn)
    var theta = longitude * rad - olon
    if theta > .pi { theta -= 2 * .pi }
    if theta < -.pi { theta += 2 * .pi }
    theta *= sn
    let x = Int((ra * sin(theta) + 43 + 0.5).rounded(.down))
    let y = Int((ro - ra * cos(theta) + 136 + 0.5).rounded(.down))
    guard (1...149).contains(x), (1...253).contains(y) else { return nil }
    return (x, y)
  }

  // MARK: Requests

  /// The newest forecast: issued at 02, 05, … 23 KST and served ten minutes later.
  public static func forecastBase(at now: Date) -> Base {
    let parts = calendar.dateComponents([.hour, .minute], from: now)
    let minutes = (parts.hour ?? 0) * 60 + (parts.minute ?? 0)
    if let hour = stride(from: 23, through: 2, by: -3).first(where: { minutes >= $0 * 60 + 10 }) {
      return base(now, hour: hour)
    }
    return base(now.addingTimeInterval(-86400), hour: 23)
  }

  /// The forecast holding today's low and high: today's 02:00 one, once it is out.
  public static func dayBase(at now: Date) -> Base {
    let parts = calendar.dateComponents([.hour, .minute], from: now)
    return (parts.hour ?? 0) * 60 + (parts.minute ?? 0) >= 130 ? base(now, hour: 2) : forecastBase(at: now)
  }

  /// The newest observation: on the hour, served a quarter of an hour later.
  public static func observationBase(at now: Date) -> Base {
    let moment = now.addingTimeInterval(-15 * 60)
    return base(moment, hour: calendar.component(.hour, from: moment))
  }

  private static func base(_ date: Date, hour: Int) -> Base {
    let parts = calendar.dateComponents([.year, .month, .day], from: date)
    return Base(date: String(format: "%04d%02d%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0),
                time: String(format: "%02d00", hour))
  }

  public static func forecastURL(key: String, base: Base, x: Int, y: Int) -> URL? {
    url("getVilageFcst", key: key, base: base, x: x, y: y, rows: 1500)
  }

  public static func observationURL(key: String, base: Base, x: Int, y: Int) -> URL? {
    url("getUltraSrtNcst", key: key, base: base, x: x, y: y, rows: 30)
  }

  private static func url(_ operation: String, key: String, base: Base, x: Int, y: Int, rows: Int) -> URL? {
    let key = key.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !key.isEmpty else { return nil }
    // data.go.kr hands out the key both raw and already percent-encoded; either may be pasted in.
    var plain = CharacterSet.alphanumerics
    plain.insert(charactersIn: "-_.~")
    let encoded = key.contains("%") ? key : key.addingPercentEncoding(withAllowedCharacters: plain) ?? key
    var components = URLComponents(string: "https://apis.data.go.kr/1360000/VilageFcstInfoService_2.0/\(operation)")
    components?.percentEncodedQuery = "serviceKey=\(encoded)&pageNo=1&numOfRows=\(rows)&dataType=JSON"
      + "&base_date=\(base.date)&base_time=\(base.time)&nx=\(x)&ny=\(y)"
    return components?.url
  }

  // MARK: Replies

  private struct Reply: Decodable {
    struct Response: Decodable {
      struct Header: Decodable { let resultCode: String }
      struct Body: Decodable {
        struct Items: Decodable { let item: [Row] }
        let items: Items
      }
      let header: Header
      let body: Body?
    }
    struct Row: Decodable {
      let category: String
      let fcstDate: String?
      let fcstTime: String?
      let fcstValue: String?
      let obsrValue: String?
    }
    let response: Response
  }

  private static func rows(from data: Data) throws -> [Reply.Row] {
    guard let reply = try? JSONDecoder().decode(Reply.self, from: data) else {
      // A refused key is answered in XML or plain text whatever format was asked for.
      let text = String(decoding: data.prefix(600), as: UTF8.self)
      if text.contains("SERVICE_KEY") || text.contains("SERVICE KEY") || text.contains("Unauthorized") { throw Failure.key }
      throw URLError(.cannotParseResponse)
    }
    switch reply.response.header.resultCode {
    case "00": return reply.response.body?.items.item ?? []
    case "03": throw Failure.noData
    case "20", "30", "31", "32", "33": throw Failure.key
    default: throw URLError(.badServerResponse)
    }
  }

  /// Forecast values that are numbers; "강수없음" and the like are passed over.
  public static func items(from data: Data) throws -> [Item] {
    let formatter = DateFormatter()
    formatter.locale = Locale(identifier: "en_US_POSIX")
    formatter.timeZone = timeZone
    formatter.dateFormat = "yyyyMMddHHmm"
    return try rows(from: data).compactMap { row in
      guard let day = row.fcstDate, let time = row.fcstTime, let date = formatter.date(from: day + time),
            let value = row.fcstValue.flatMap({ Double($0.trimmingCharacters(in: .whitespaces)) }), value.isFinite else { return nil }
      return Item(category: row.category, date: date, value: value)
    }
  }

  /// Observed values by category (T1H, REH, WSD, PTY, …).
  public static func observation(from data: Data) throws -> [String: Double] {
    var values: [String: Double] = [:]
    for row in try rows(from: data) {
      if let value = row.obsrValue.flatMap({ Double($0.trimmingCharacters(in: .whitespaces)) }), value.isFinite { values[row.category] = value }
    }
    return values
  }

  // MARK: Forecast

  /// Sky (1 clear, 3 mostly cloudy, 4 overcast) and precipitation type (1 rain, 2 rain and snow,
  /// 3 snow, 4 shower; observations add 5 drops, 6 drops and flurries, 7 flurries).
  static func condition(sky: Double?, precipitation: Double?) -> WeatherCondition? {
    switch precipitation.map({ Int($0) }) ?? 0 {
    case 1, 4: return .rain
    case 2, 6: return .sleet
    case 3, 7: return .snow
    case 5: return .drizzle
    default: break
    }
    switch sky.map({ Int($0) }) {
    case 1: return .clear
    case 3: return .partlyCloudy
    case 4: return .cloudy
    default: return nil
    }
  }

  private static func rank(_ condition: WeatherCondition) -> Int {
    WeatherCondition.allCases.firstIndex(of: condition) ?? 0
  }

  /// Wind chill in the cold, heat index in humid heat, the temperature itself otherwise. KMA's
  /// short-term forecast carries no "feels like" value of its own.
  static func apparent(temperature t: Double, wind kilometersPerHour: Double, humidity: Double) -> Double {
    if t <= 10, kilometersPerHour >= 4.8 {
      let v = pow(kilometersPerHour, 0.16)
      return 13.12 + 0.6215 * t - 11.37 * v + 0.3965 * v * t
    }
    if t >= 27, humidity >= 40 {
      let f = t * 9 / 5 + 32, h = humidity
      let index = -42.379 + 2.04901523 * f + 10.14333127 * h - 0.22475541 * f * h - 6.83783e-3 * f * f
        - 5.481717e-2 * h * h + 1.22874e-3 * f * f * h + 8.5282e-4 * f * h * h - 1.99e-6 * f * f * h * h
      return (index - 32) * 5 / 9
    }
    return t
  }

  /// Puts the newest forecast, the one with today's low and high, and the latest observation
  /// together. The observation and `day` may be empty; the forecast then stands in for them.
  public static func forecast(latest: [Item], day: [Item], observed: [String: Double], place: WeatherPlace, now: Date) throws -> WeatherForecast {
    var table: [Date: [String: Double]] = [:]
    for item in latest { table[item.date, default: [:]][item.category] = item.value }
    let times = table.keys.sorted()
    // The hour now is in, or the first one published.
    guard let slot = times.last(where: { $0 <= now }) ?? times.first, let values = table[slot],
          let temperature = observed["T1H"] ?? values["TMP"] else { throw Failure.noData }

    func isDay(_ date: Date) -> Bool {
      switch SunTimes(on: date, latitude: place.latitude, longitude: place.longitude, timeZone: timeZone) {
      case let .day(sunrise, sunset): return date >= sunrise && date < sunset
      case .alwaysUp: return true
      case .alwaysDown: return false
      }
    }

    let humidity = observed["REH"] ?? values["REH"]
    let wind = (observed["WSD"] ?? values["WSD"]).map { $0 * 3.6 }
    let current = WeatherForecast.Current(
      temperature: temperature,
      apparent: apparent(temperature: temperature, wind: wind ?? 0, humidity: humidity ?? 0),
      humidity: humidity, wind: wind,
      condition: condition(sky: values["SKY"], precipitation: observed["PTY"] ?? values["PTY"]),
      isDay: isDay(now))

    let hours: [WeatherForecast.Hour] = times.compactMap { time in
      guard let values = table[time], let temperature = values["TMP"] else { return nil }
      return WeatherForecast.Hour(date: time, temperature: temperature,
                                  condition: condition(sky: values["SKY"], precipitation: values["PTY"]),
                                  precipitation: values["POP"], isDay: isDay(time))
    }

    let calendar = calendar
    let today = calendar.startOfDay(for: now)
    var lows: [Date: Double] = [:], highs: [Date: Double] = [:]
    // The newest forecast wins; today's own low and high are only in the early one.
    for item in day + latest {
      let start = calendar.startOfDay(for: item.date)
      if item.category == "TMN" { lows[start] = item.value }
      if item.category == "TMX" { highs[start] = item.value }
    }
    let byDay = Dictionary(grouping: hours) { calendar.startOfDay(for: $0.date) }
    let days: [WeatherForecast.Day] = Set(byDay.keys).union([today]).sorted().compactMap { start in
      let hours = byDay[start] ?? []
      // The last day usually ends after an hour or two; without a low and high it says nothing.
      guard start == today || (lows[start] != nil && highs[start] != nil) || hours.count >= 8 else { return nil }
      var temperatures = hours.map(\.temperature)
      if start == today { temperatures.append(temperature) }
      guard let low = lows[start] ?? temperatures.min(), let high = highs[start] ?? temperatures.max() else { return nil }
      let daytime = hours.filter { (6..<21).contains(calendar.component(.hour, from: $0.date)) }
      let shown = daytime.isEmpty ? hours : daytime
      let chance = shown.compactMap(\.precipitation).max()
      let wet = shown.compactMap(\.condition).filter { [.rain, .sleet, .snow, .drizzle].contains($0) }
      let pool = (chance ?? 0) >= 60 && !wet.isEmpty ? wet : shown.compactMap(\.condition)
      // The commonest one; a tie goes to the worse weather.
      let condition = Dictionary(grouping: pool) { $0 }.max { ($0.value.count, rank($0.key)) < ($1.value.count, rank($1.key)) }?.key
      return WeatherForecast.Day(date: start, low: min(low, high), high: max(low, high),
                                 condition: start == today && shown.isEmpty ? current.condition : condition,
                                 precipitation: chance)
    }
    return WeatherForecast(timeZone: timeZone, current: current, hours: hours, days: days)
  }
}
