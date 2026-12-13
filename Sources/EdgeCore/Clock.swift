import Foundation

/// How the clock widget draws the time.
public enum ClockStyle: String, Codable, CaseIterable, Sendable {
  case digital, analog, flip, binary
}

/// The dial of the analog style.
public enum AnalogStyle: String, Codable, CaseIterable, Sendable {
  case classic, minimal, railway, roman, pilot, diver, sunburst, rings
}

public enum ClockHours: String, Codable, CaseIterable, Sendable {
  case system, twelve, twentyFour

  public func isTwelveHour(locale: Locale = .current) -> Bool {
    switch self {
    case .twelve: return true
    case .twentyFour: return false
    case .system:
      // "j" expands to the locale's own hour field; "a" is there only with a 12-hour clock.
      return DateFormatter.dateFormat(fromTemplate: "j", options: 0, locale: locale)?.contains("a") ?? false
    }
  }
}

/// Extra lines the clock can show under the time.
public enum ClockDetail: String, Codable, CaseIterable, Sendable {
  case week, dayOfYear, timeZone, weather, sun, moon
}

/// Clock options, stored leniently so a new field or a retired value never resets the others.
public struct ClockOptions: Codable, Equatable, Sendable {
  /// World clocks that can be shown at once.
  public static let zoneLimit = 4

  public var style: ClockStyle = .digital
  public var analogStyle: AnalogStyle = .classic
  public var hours: ClockHours = .twentyFour
  public var showSeconds = true
  public var showDate = true
  /// Off until picked in Settings, so the clock opens as the plain time and date.
  public var details: Set<ClockDetail> = []
  /// Time zone identifiers of the world clocks, in order.
  public var zones: [String] = []

  public init() {}

  public init(from decoder: Decoder) throws {
    self.init()
    let c = try decoder.container(keyedBy: CodingKeys.self)
    func v<T: Decodable>(_ key: CodingKeys, _ current: T) -> T { (try? c.decodeIfPresent(T.self, forKey: key)) ?? current }
    style = v(.style, style)
    analogStyle = v(.analogStyle, analogStyle)
    hours = v(.hours, hours)
    showSeconds = v(.showSeconds, showSeconds)
    showDate = v(.showDate, showDate)
    if let raw = try? c.decodeIfPresent([String].self, forKey: .details) { details = Set(raw.compactMap(ClockDetail.init)) }
    zones = Array(v(.zones, zones).filter { TimeZone(identifier: $0) != nil }.prefix(Self.zoneLimit))
  }
}

/// The time split into the parts a clock face draws.
public struct ClockTime: Equatable, Sendable {
  /// 0–23.
  public var hour: Int
  public var minute: Int
  public var second: Int

  public init(_ date: Date, timeZone: TimeZone = .current) {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = timeZone
    let c = calendar.dateComponents([.hour, .minute, .second], from: date)
    hour = c.hour ?? 0
    minute = c.minute ?? 0
    second = c.second ?? 0
  }

  public var isPM: Bool { hour >= 12 }

  /// "09" with a 24-hour clock, "9" with a 12-hour one, where midnight and noon are 12.
  public func hourText(twelveHour: Bool) -> String {
    twelveHour ? String((hour + 11) % 12 + 1) : Self.padded(hour)
  }

  public var minuteText: String { Self.padded(minute) }
  public var secondText: String { Self.padded(second) }

  public func text(twelveHour: Bool) -> String { "\(hourText(twelveHour: twelveHour)):\(minuteText)" }

  /// Hand angles in degrees clockwise from 12.
  public var hourAngle: Double { Double(hour % 12) * 30 + Double(minute) / 2 }
  public var minuteAngle: Double { Double(minute) * 6 + Double(second) / 10 }
  public var secondAngle: Double { Double(second) * 6 }

  /// Binary-coded decimal columns, most significant bit first, as tall as each digit can need.
  public func binaryColumns(twelveHour: Bool, seconds: Bool) -> [[Bool]] {
    let shown = twelveHour ? (hour + 11) % 12 + 1 : hour
    let pairs = [(shown, 2), (minute, 3)] + (seconds ? [(second, 3)] : [])
    return pairs.flatMap { value, tensBits in [Self.bits(value / 10, tensBits), Self.bits(value % 10, 4)] }
  }

  private static func bits(_ value: Int, _ count: Int) -> [Bool] {
    (0 ..< count).reversed().map { value >> $0 & 1 == 1 }
  }

  private static func padded(_ value: Int) -> String { value < 10 ? "0\(value)" : String(value) }
}

public enum ClockCalendar {
  /// ISO 8601 week number.
  public static func week(_ date: Date, timeZone: TimeZone = .current) -> Int {
    var calendar = Calendar(identifier: .iso8601)
    calendar.timeZone = timeZone
    return calendar.component(.weekOfYear, from: date)
  }

  /// Day of the year and how many the year has.
  public static func dayOfYear(_ date: Date, timeZone: TimeZone = .current) -> (day: Int, total: Int) {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = timeZone
    return (calendar.ordinality(of: .day, in: .year, for: date) ?? 1, calendar.range(of: .day, in: .year, for: date)?.count ?? 365)
  }

  /// "UTC−5", "UTC+5:30", "UTC".
  public static func offset(_ timeZone: TimeZone, at date: Date) -> String {
    let minutes = timeZone.secondsFromGMT(for: date) / 60
    guard minutes != 0 else { return "UTC" }
    let h = abs(minutes) / 60, m = abs(minutes) % 60
    return "UTC" + (minutes < 0 ? "\u{2212}" : "+") + String(h) + (m == 0 ? "" : String(format: ":%02d", m))
  }

  /// Calendar days `zone` is ahead of `home` (−1, 0 or 1).
  public static func dayDifference(_ zone: TimeZone, from home: TimeZone = .current, at date: Date) -> Int {
    func day(_ z: TimeZone) -> Int { Int(((date.timeIntervalSince1970 + Double(z.secondsFromGMT(for: date))) / 86400).rounded(.down)) }
    return day(zone) - day(home)
  }

  /// "New York" for "America/New_York".
  public static func city(_ identifier: String) -> String {
    (identifier.split(separator: "/").last.map(String.init) ?? identifier).replacingOccurrences(of: "_", with: " ")
  }
}

/// Sunrise and sunset worked out on the Mac (NOAA's equations, good to a minute or two).
public enum SunTimes: Equatable, Sendable {
  case day(sunrise: Date, sunset: Date)
  case alwaysUp, alwaysDown

  public init(on date: Date, latitude: Double, longitude: Double, timeZone: TimeZone) {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = timeZone
    let start = calendar.startOfDay(for: date)
    // Solar noon nearest to the place's own midday.
    let noon = start.addingTimeInterval(43200)
    let century = (noon.timeIntervalSince1970 / 86400 + 2440587.5 - 2451545) / 36525
    func rad(_ d: Double) -> Double { d * .pi / 180 }
    let meanLongitude = rad((280.46646 + century * (36000.76983 + century * 0.0003032)).truncatingRemainder(dividingBy: 360))
    let anomaly = rad(357.52911 + century * (35999.05029 - 0.0001537 * century))
    let eccentricity = 0.016708634 - century * (0.000042037 + 0.0000001267 * century)
    let center = sin(anomaly) * (1.914602 - century * (0.004817 + 0.000014 * century))
      + sin(2 * anomaly) * (0.019993 - 0.000101 * century) + sin(3 * anomaly) * 0.000289
    let node = rad(125.04 - 1934.136 * century)
    let apparent = meanLongitude + rad(center - 0.00569 - 0.00478 * sin(node))
    let tilt = rad(23.4392911 - 0.0130042 * century + 0.00256 * cos(node))
    let declination = asin(sin(tilt) * sin(apparent))
    let y = pow(tan(tilt / 2), 2)
    let equation = 4 * 180 / .pi * (y * sin(2 * meanLongitude) - 2 * eccentricity * sin(anomaly)
      + 4 * eccentricity * y * sin(anomaly) * cos(2 * meanLongitude)
      - 0.5 * y * y * sin(4 * meanLongitude) - 1.25 * eccentricity * eccentricity * sin(2 * anomaly))
    // 90.833°: the sun's upper edge on the horizon, with refraction.
    let cosine = cos(rad(90.833)) / (cos(rad(latitude)) * cos(declination)) - tan(rad(latitude)) * tan(declination)
    guard cosine <= 1 else { self = .alwaysDown; return }
    guard cosine >= -1 else { self = .alwaysUp; return }
    let half = acos(cosine) * 180 / .pi * 4
    // Minutes after 00:00 UTC, moved to the day whose solar noon is closest to local midday.
    let utcDay = (noon.timeIntervalSince1970 / 86400).rounded(.down) * 86400
    var transit = utcDay + (720 - 4 * longitude - equation) * 60
    transit += ((noon.timeIntervalSince1970 - transit) / 86400).rounded() * 86400
    self = .day(sunrise: Date(timeIntervalSince1970: transit - half * 60), sunset: Date(timeIntervalSince1970: transit + half * 60))
  }
}

public enum MoonPhase: Int, CaseIterable, Sendable {
  case new, waxingCrescent, firstQuarter, waxingGibbous, full, waningGibbous, lastQuarter, waningCrescent

  /// From the mean lunar month, so up to about half a day off.
  public init(at date: Date) {
    let month = 29.530588853
    let newMoon = 947182440.0   // 2000-01-06 18:14 UTC
    let age = ((date.timeIntervalSince1970 - newMoon) / 86400 / month)
    let fraction = age - age.rounded(.down)
    self = MoonPhase(rawValue: Int((fraction * 8).rounded()) % 8) ?? .new
  }

  public var symbol: String {
    switch self {
    case .new: return "moonphase.new.moon"
    case .waxingCrescent: return "moonphase.waxing.crescent"
    case .firstQuarter: return "moonphase.first.quarter"
    case .waxingGibbous: return "moonphase.waxing.gibbous"
    case .full: return "moonphase.full.moon"
    case .waningGibbous: return "moonphase.waning.gibbous"
    case .lastQuarter: return "moonphase.last.quarter"
    case .waningCrescent: return "moonphase.waning.crescent"
    }
  }
}
