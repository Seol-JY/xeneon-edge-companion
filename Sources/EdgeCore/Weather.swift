import Foundation

/// A place picked from Open-Meteo's geocoding search.
public struct WeatherPlace: Codable, Hashable, Sendable {
  public var name: String
  /// State and country, to tell apart places with the same name.
  public var region: String
  public var latitude: Double
  public var longitude: Double

  public init(name: String, region: String, latitude: Double, longitude: Double) {
    self.name = name
    self.region = region
    self.latitude = latitude
    self.longitude = longitude
  }
}

/// WMO weather interpretation codes, grouped into what the widget can tell apart.
public enum WeatherCondition: String, CaseIterable, Sendable {
  case clear, partlyCloudy, cloudy, fog, drizzle, rain, heavyRain, sleet, snow, thunderstorm

  public init?(wmoCode: Int) {
    switch wmoCode {
    case 0: self = .clear
    case 1, 2: self = .partlyCloudy
    case 3: self = .cloudy
    case 45, 48: self = .fog
    case 51, 53, 55: self = .drizzle
    case 61, 63, 80, 81: self = .rain
    case 65, 82: self = .heavyRain
    case 56, 57, 66, 67: self = .sleet   // freezing drizzle and rain
    case 71, 73, 75, 77, 85, 86: self = .snow
    case 95, 96, 99: self = .thunderstorm
    default: return nil
    }
  }

  /// SF Symbol for the condition; only a clear or partly cloudy sky looks different at night.
  public func symbol(isDay: Bool) -> String {
    switch self {
    case .clear: return isDay ? "sun.max.fill" : "moon.stars.fill"
    case .partlyCloudy: return isDay ? "cloud.sun.fill" : "cloud.moon.fill"
    case .cloudy: return "cloud.fill"
    case .fog: return "cloud.fog.fill"
    case .drizzle: return "cloud.drizzle.fill"
    case .rain: return "cloud.rain.fill"
    case .heavyRain: return "cloud.heavyrain.fill"
    case .sleet: return "cloud.sleet.fill"
    case .snow: return "cloud.snow.fill"
    case .thunderstorm: return "cloud.bolt.rain.fill"
    }
  }
}

/// Forecast values are kept in °C and km/h, so changing the unit never needs a new request.
public enum WeatherUnits {
  public static func degrees(_ celsius: Double, fahrenheit: Bool) -> Int {
    Int((fahrenheit ? celsius * 9 / 5 + 32 : celsius).rounded())
  }

  /// km/h, or mph alongside Fahrenheit.
  public static func wind(_ kilometersPerHour: Double, fahrenheit: Bool) -> Int {
    Int((fahrenheit ? kilometersPerHour / 1.609344 : kilometersPerHour).rounded())
  }
}

public struct WeatherForecast: Equatable, Sendable {
  public struct Current: Equatable, Sendable {
    public var temperature: Double
    public var apparent: Double?
    /// 0–100.
    public var humidity: Double?
    public var wind: Double?
    public var condition: WeatherCondition?
    public var isDay: Bool
  }

  public struct Hour: Equatable, Sendable {
    public var date: Date
    public var temperature: Double
    public var condition: WeatherCondition?
    /// Chance of precipitation, 0–100.
    public var precipitation: Double?
    public var isDay: Bool
  }

  public struct Day: Equatable, Sendable {
    /// Midnight in the place's time zone.
    public var date: Date
    public var low: Double
    public var high: Double
    public var condition: WeatherCondition?
    public var precipitation: Double?
  }

  public var timeZone: TimeZone
  public var current: Current
  public var hours: [Hour]
  public var days: [Day]

  /// The hour containing `now` and the ones after it; a forecast kept while offline ages otherwise.
  public func hours(from now: Date) -> [Hour] {
    hours.filter { $0.date.addingTimeInterval(3600) > now }
  }

  /// Today and the days after it, by the place's own calendar.
  public func days(from now: Date) -> [Day] {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = timeZone
    let today = calendar.startOfDay(for: now)
    return days.filter { $0.date >= today }
  }
}

/// The one thing worth saying about the coming hours, for a line under the current weather.
public enum WeatherOutlook: Equatable, Sendable {
  /// Dry now; rain, snow or the like starts in this hour.
  case starts(WeatherCondition, at: Date)
  /// Wet now; this is the first dry hour.
  case clears(at: Date)
  /// Tomorrow's high against today's, in °C, when they differ by two degrees or more.
  case tomorrow(warmerBy: Double)
}

extension WeatherCondition {
  /// Something is falling.
  public var isWet: Bool {
    switch self {
    case .drizzle, .rain, .heavyRain, .sleet, .snow, .thunderstorm: return true
    case .clear, .partlyCloudy, .cloudy, .fog: return false
    }
  }
}

extension WeatherForecast {
  public func outlook(from now: Date) -> WeatherOutlook? {
    let coming = hours(from: now)
    if current.condition?.isWet == true {
      // Still wet through every hour known: nothing to add to the current weather.
      if let dry = coming.dropFirst().first(where: { $0.condition?.isWet == false }) { return .clears(at: dry.date) }
    } else if let wet = coming.dropFirst().first(where: { $0.condition?.isWet == true }), let condition = wet.condition {
      return .starts(condition, at: wet.date)
    }
    let days = days(from: now)
    guard days.count > 1 else { return nil }
    let change = days[1].high - days[0].high
    return abs(change) >= 2 ? .tomorrow(warmerBy: change) : nil
  }
}

/// Where a forecast is taken from: one of the models Open-Meteo serves (only those covering the
/// whole globe for the widget's seven days), or KMA's own short-term forecast for Korea.
public enum WeatherSource: String, Codable, CaseIterable, Sendable {
  /// Open-Meteo's own pick of the best models for the place.
  case auto
  /// ECMWF IFS (Europe).
  case ecmwf
  /// NOAA GFS (United States).
  case gfs
  /// JMA (Japan). Gives no chance of rain.
  case jma
  /// DWD ICON (Germany).
  case icon
  /// GEM (Canada).
  case gem
  /// The Korea Meteorological Administration's short-term forecast, straight from data.go.kr with
  /// the user's service key: Korea only, about three days.
  case kma

  /// Open-Meteo's `models` value; nil leaves the choice to Open-Meteo.
  var parameter: String? {
    switch self {
    case .auto, .kma: return nil
    case .ecmwf: return "ecmwf_ifs025"
    case .gfs: return "gfs_seamless"
    case .jma: return "jma_seamless"
    case .icon: return "icon_seamless"
    case .gem: return "gem_seamless"
    }
  }
}

/// Requests to and replies from Open-Meteo (no account or key).
public enum OpenMeteo {
  public static func forecastURL(for place: WeatherPlace, source: WeatherSource = .auto) -> URL? {
    var query = forecastQuery(for: place)
    query["models"] = source.parameter
    return url("https://api.open-meteo.com/v1/forecast", query)
  }

  private static func forecastQuery(for place: WeatherPlace) -> [String: String] {
    [
      "latitude": String(place.latitude),
      "longitude": String(place.longitude),
      "current": "temperature_2m,apparent_temperature,relative_humidity_2m,weather_code,wind_speed_10m,is_day",
      "hourly": "temperature_2m,weather_code,precipitation_probability,is_day",
      "daily": "weather_code,temperature_2m_max,temperature_2m_min,precipitation_probability_max",
      "forecast_hours": "24",
      "forecast_days": "7",
      "timeformat": "unixtime",
      "timezone": "auto",
    ]
  }

  private static func url(_ base: String, _ query: [String: String]) -> URL? {
    var components = URLComponents(string: base)
    components?.queryItems = query.sorted { $0.key < $1.key }.map { URLQueryItem(name: $0.key, value: $0.value) }
    return components?.url
  }

  /// Hours and days without a temperature are dropped; other missing values stay nil.
  public static func forecast(from data: Data) throws -> WeatherForecast {
    struct Reply: Decodable {
      struct Current: Decodable {
        let temperature_2m: Double
        let apparent_temperature: Double?
        let relative_humidity_2m: Double?
        let weather_code: Int?
        let wind_speed_10m: Double?
        let is_day: Int?
      }
      struct Hourly: Decodable {
        let time: [Double]
        let temperature_2m: [Double?]
        let weather_code: [Int?]?
        let precipitation_probability: [Double?]?
        let is_day: [Int?]?
      }
      struct Daily: Decodable {
        let time: [Double]
        let temperature_2m_max: [Double?]
        let temperature_2m_min: [Double?]
        let weather_code: [Int?]?
        let precipitation_probability_max: [Double?]?
      }
      let timezone: String?
      let utc_offset_seconds: Int?
      let current: Current
      let hourly: Hourly
      let daily: Daily
    }
    func value<T>(_ list: [T?]?, _ i: Int) -> T? {
      guard let list, list.indices.contains(i) else { return nil }
      return list[i]
    }

    let reply = try JSONDecoder().decode(Reply.self, from: data)
    let c = reply.current
    let hours: [WeatherForecast.Hour] = reply.hourly.time.enumerated().compactMap { i, time in
      guard let temperature = value(reply.hourly.temperature_2m, i) else { return nil }
      return WeatherForecast.Hour(
        date: Date(timeIntervalSince1970: time), temperature: temperature,
        condition: value(reply.hourly.weather_code, i).flatMap { WeatherCondition(wmoCode: $0) },
        precipitation: value(reply.hourly.precipitation_probability, i), isDay: value(reply.hourly.is_day, i) != 0)
    }
    let days: [WeatherForecast.Day] = reply.daily.time.enumerated().compactMap { i, time in
      guard let low = value(reply.daily.temperature_2m_min, i), let high = value(reply.daily.temperature_2m_max, i) else { return nil }
      return WeatherForecast.Day(
        date: Date(timeIntervalSince1970: time), low: low, high: high,
        condition: value(reply.daily.weather_code, i).flatMap { WeatherCondition(wmoCode: $0) },
        precipitation: value(reply.daily.precipitation_probability_max, i))
    }
    return WeatherForecast(
      timeZone: reply.timezone.flatMap { TimeZone(identifier: $0) } ?? TimeZone(secondsFromGMT: reply.utc_offset_seconds ?? 0) ?? .gmt,
      current: WeatherForecast.Current(
        temperature: c.temperature_2m, apparent: c.apparent_temperature, humidity: c.relative_humidity_2m,
        wind: c.wind_speed_10m, condition: c.weather_code.flatMap { WeatherCondition(wmoCode: $0) }, isDay: c.is_day != 0),
      hours: hours, days: days)
  }
}
