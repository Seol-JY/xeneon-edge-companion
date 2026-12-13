import Foundation
import Testing
@testable import EdgeCore

@Suite struct WeatherTests {
  private static let forecastJSON = #"""
  {"utc_offset_seconds":3600,"timezone":"Europe/Berlin",
   "current":{"time":1796242500,"interval":900,"temperature_2m":4.8,"apparent_temperature":1.5,"relative_humidity_2m":76,"weather_code":3,"wind_speed_10m":8.7,"is_day":0},
   "hourly":{"time":[1796241600,1796245200,1796248800],"temperature_2m":[4.8,null,5.0],"weather_code":[3,3,61],"precipitation_probability":[18,0,null],"is_day":[0,0,1]},
   "daily":{"time":[1796166000,1796252400,1796338800],"weather_code":[61,0,null],"temperature_2m_max":[5.0,7.1,null],"temperature_2m_min":[-1.0,1.7,-0.1],"precipitation_probability_max":[55,13,0]}}
  """#

  private func forecast() throws -> WeatherForecast {
    try OpenMeteo.forecast(from: Data(Self.forecastJSON.utf8))
  }

  @Test func parsesForecast() throws {
    let f = try forecast()
    #expect(f.timeZone.identifier == "Europe/Berlin")
    #expect(f.current == WeatherForecast.Current(temperature: 4.8, apparent: 1.5, humidity: 76, wind: 8.7, condition: .cloudy, isDay: false))
    // The hour and the day without a temperature are dropped.
    #expect(f.hours.map(\.temperature) == [4.8, 5.0])
    #expect(f.hours[1].condition == .rain)
    #expect(f.hours[1].precipitation == nil)
    #expect(f.hours[1].isDay)
    #expect(f.days.map(\.high) == [5.0, 7.1])
    #expect(f.days[0].precipitation == 55)
  }

  @Test func dropsPastHoursAndDays() throws {
    let f = try forecast()
    let midnightInBerlin = Date(timeIntervalSince1970: 1796252400)
    #expect(f.days(from: midnightInBerlin.addingTimeInterval(-1)).count == 2)
    #expect(f.days(from: midnightInBerlin).map(\.high) == [7.1])
    #expect(f.hours(from: Date(timeIntervalSince1970: 1796245199)).count == 2)
    #expect(f.hours(from: Date(timeIntervalSince1970: 1796245200)).count == 1)
  }

  @Test func rejectsErrorReplies() {
    #expect(throws: (any Error).self) { try OpenMeteo.forecast(from: Data(#"{"error":true,"reason":"Daily API request limit exceeded"}"#.utf8)) }
    #expect(throws: (any Error).self) { try OpenMeteo.forecast(from: Data("<html>".utf8)) }
  }

  @Test func buildsRequests() throws {
    let url = try #require(OpenMeteo.forecastURL(for: WeatherPlace(name: "", region: "", latitude: -33.87, longitude: 151.2)))
    #expect(url.host == "api.open-meteo.com")
    #expect(url.absoluteString.contains("latitude=-33.87&longitude=151.2"))
    #expect(!url.absoluteString.contains("models="))
    let model = try #require(OpenMeteo.forecastURL(for: WeatherPlace(name: "", region: "", latitude: 37.57, longitude: 126.98), source: .ecmwf))
    #expect(model.absoluteString.contains("models=ecmwf_ifs025"))
  }

  @Test func saysWhatIsComing() {
    let start = Date(timeIntervalSince1970: 1_796_241_600)
    func forecast(now: WeatherCondition, hours: [WeatherCondition], highs: [Double]) -> WeatherForecast {
      WeatherForecast(
        timeZone: .gmt,
        current: .init(temperature: 5, apparent: nil, humidity: nil, wind: nil, condition: now, isDay: true),
        hours: hours.enumerated().map { .init(date: start.addingTimeInterval(Double($0) * 3600), temperature: 5, condition: $1, precipitation: nil, isDay: true) },
        days: highs.enumerated().map { .init(date: start.addingTimeInterval(Double($0) * 86400 - 43200), low: 0, high: $1, condition: nil, precipitation: nil) })
    }
    let hour = { (n: Double) in start.addingTimeInterval(n * 3600) }
    #expect(forecast(now: .cloudy, hours: [.cloudy, .cloudy, .rain, .rain], highs: [5, 9]).outlook(from: start) == .starts(.rain, at: hour(2)))
    #expect(forecast(now: .snow, hours: [.snow, .snow, .cloudy], highs: [5, 9]).outlook(from: start) == .clears(at: hour(2)))
    // Wet to the end of what is known falls back to the days.
    #expect(forecast(now: .rain, hours: [.rain, .rain], highs: [5, 9]).outlook(from: start) == .tomorrow(warmerBy: 4))
    #expect(forecast(now: .clear, hours: [.clear, .clear], highs: [5, 2]).outlook(from: start) == .tomorrow(warmerBy: -3))
    #expect(forecast(now: .clear, hours: [.clear, .clear], highs: [5, 6]).outlook(from: start) == nil)
    #expect(forecast(now: .clear, hours: [.clear], highs: [5]).outlook(from: start) == nil)
  }

  @Test func mapsEveryWMOCode() {
    for code in [0, 1, 2, 3, 45, 48, 51, 53, 55, 56, 57, 61, 63, 65, 66, 67, 71, 73, 75, 77, 80, 81, 82, 85, 86, 95, 96, 99] {
      #expect(WeatherCondition(wmoCode: code) != nil)
    }
    #expect(WeatherCondition(wmoCode: 42) == nil)
  }

  @Test func convertsUnits() {
    #expect(WeatherUnits.degrees(-0.4, fahrenheit: false) == 0)
    #expect(WeatherUnits.degrees(20, fahrenheit: true) == 68)
    #expect(WeatherUnits.degrees(-40, fahrenheit: true) == -40)
    #expect(WeatherUnits.wind(16.09, fahrenheit: true) == 10)
    #expect(WeatherUnits.wind(16.09, fahrenheit: false) == 16)
  }
}
