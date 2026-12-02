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
    #expect(throws: (any Error).self) { try OpenMeteo.places(from: Data("<html>".utf8)) }
  }

  @Test func parsesPlaces() throws {
    let json = #"{"results":[{"name":"Berlin","latitude":52.5,"longitude":13.4,"admin1":"State of Berlin","country":"Germany"},{"name":"Singapore","latitude":1.3,"longitude":103.9,"country":"Singapore"}]}"#
    #expect(try OpenMeteo.places(from: Data(json.utf8)) == [
      WeatherPlace(name: "Berlin", region: "State of Berlin, Germany", latitude: 52.5, longitude: 13.4),
      WeatherPlace(name: "Singapore", region: "", latitude: 1.3, longitude: 103.9),
    ])
    #expect(try OpenMeteo.places(from: Data(#"{"generationtime_ms":0.2}"#.utf8)).isEmpty)
  }

  @Test func buildsRequests() throws {
    #expect(OpenMeteo.searchURL(name: "  ", language: "en") == nil)
    let search = try #require(OpenMeteo.searchURL(name: " São Paulo ", language: "ko"))
    #expect(search.absoluteString.contains("name=S%C3%A3o%20Paulo"))
    #expect(search.absoluteString.contains("language=ko"))
    let url = try #require(OpenMeteo.forecastURL(for: WeatherPlace(name: "", region: "", latitude: -33.87, longitude: 151.2)))
    #expect(url.host == "api.open-meteo.com")
    #expect(url.absoluteString.contains("latitude=-33.87&longitude=151.2"))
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
